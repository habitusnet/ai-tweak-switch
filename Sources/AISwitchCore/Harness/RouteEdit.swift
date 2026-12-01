import Darwin
import Foundation

// Routing control, R3 option B (docs/superpowers/specs/2026-11-29-routing-control-and-servers.md).
//
// One recorded, restorable edit of one catalogued base-URL key in one user-owned JSON settings file. The file can
// hold secrets: it is parsed in memory only, and nothing but the key's old and new origin (scheme://host[:port])
// leaves this file. No subprocess, no network request, no harness launch.

// MARK: - Record

/// What the journal keeps about one route edit. Origins only; never other file content.
public struct RouteEditRecord: Codable, Sendable, Equatable {
    public static let capability = "harness.route"

    public let harnessID: String
    /// The catalogued display path (`~/…`).
    public let file: String
    public let keyPath: String
    /// The value before the change, exactly as it was (always `scheme://host[:port]`); nil when the key was absent.
    public let original: String?
    /// The value AI Switch wrote.
    public let applied: String
    /// Index into the key path of the first component AI Switch created (nil when the key already existed), so a
    /// restore to "absent" removes exactly what was added.
    public let createdDepth: Int?

    public init(harnessID: String, file: String, keyPath: String, original: String?, applied: String, createdDepth: Int?) {
        self.harnessID = harnessID; self.file = file; self.keyPath = keyPath
        self.original = original; self.applied = applied; self.createdDepth = createdDepth
    }
}

// MARK: - Errors

public enum RouteEditError: Error, Equatable, Sendable {
    case notEditable, missing, symbolicLink, folderNotPlain, notRegularFile, notOwner, hardLinked, tooLarge, unreadable
    case notJSON, unexpectedLayout, duplicateKey, unsupportedValue
    case changedSinceCheck, targetNotListening, writeFailed, readbackMismatch, groupNotKept, managedSetsEndpoint, notDurable

    /// A short reason; never a path or file content.
    public var message: String {
        switch self {
        case .notEditable: "This setting can't be changed by AI Switch."
        case .missing: "The settings file doesn't exist. AI Switch doesn't create it."
        case .symbolicLink: "The settings file is a symbolic link. AI Switch doesn't follow it."
        case .folderNotPlain: "The settings folder is a symbolic link or isn't yours."
        case .notRegularFile: "The settings file isn't a regular file."
        case .notOwner: "The settings file belongs to another user."
        case .hardLinked: "The settings file has other hard links."
        case .tooLarge: "The settings file is too large."
        case .unreadable: "The settings file couldn't be read."
        case .notJSON: "The settings file isn't valid JSON."
        case .unexpectedLayout: "The settings file has an unexpected layout."
        case .duplicateKey: "The settings file names the same key twice."
        case .unsupportedValue: "The current value isn't a plain address (scheme, host and port), so it couldn't be recorded exactly."
        case .changedSinceCheck: "The settings file changed since it was checked."
        case .targetNotListening: "The local server is no longer listening."
        case .writeFailed: "The settings file couldn't be written."
        case .readbackMismatch: "Reading the file back didn't show the expected value."
        case .groupNotKept: "The settings file's group couldn't be kept on the new copy, so nothing was changed."
        case .managedSetsEndpoint: "Managed settings set the endpoint, so a change to your settings wouldn't apply."
        case .notDurable: "The settings folder couldn't be flushed to disk, so the change might not survive a crash or power loss."
        }
    }
}

// MARK: - Targets

/// A recognized local server a harness can be pointed at: observed listening, with an API the harness speaks.
public struct RouteTarget: Sendable, Equatable, Hashable, Identifiable {
    public let serverID: String
    public let serverName: String
    public let port: Int
    /// `http://<loopback address>:<port>`: `127.0.0.1` when the server takes it, else the 127.x address it is bound to,
    /// else `[::1]` (issue #44).
    public let url: String
    public let documentationOnly: Bool
    public var id: String { url + "|" + serverID }

    public init(serverID: String, serverName: String, port: Int, url: String, documentationOnly: Bool) {
        self.serverID = serverID; self.serverName = serverName; self.port = port; self.url = url; self.documentationOnly = documentationOnly
    }

    /// Listeners on loopback or all interfaces of servers whose documented APIs include the setting's `api`.
    public static func targets(for setting: RouteSetting, servers: [LocalServerSpec], scan: ServerScan) -> [RouteTarget] {
        guard setting.scope == .user, let api = setting.api else { return [] }
        var out: [RouteTarget] = []
        for listener in scan.distinctListeners where listener.scope == .loopbackOnly || listener.scope == .allInterfaces {
            guard let server = servers.first(where: { $0.id == listener.serverID }), (server.apis ?? []).contains(api),
                  !server.processNames.isEmpty else { continue }
            let bound = scan.listeners.filter {
                $0.serverID == listener.serverID && $0.port == listener.port && ($0.scope == .loopbackOnly || $0.scope == .allInterfaces)
            }
            guard let host = loopbackHost(bound) else { continue }
            let url = "http://\(host):\(listener.port)"
            let target = RouteTarget(serverID: server.id, serverName: server.label, port: listener.port, url: url,
                                     documentationOnly: server.documentationOnly == true)
            if !out.contains(target) { out.append(target) }
        }
        return out
    }

    /// A fresh scan still shows this server listening on this port at the address the URL names (checked off the main
    /// actor before writing).
    public func stillListening(servers: [LocalServerSpec], sockets: SocketSource) -> Bool {
        ServerScanner.scan(servers: servers, source: sockets).listeners.contains {
            $0.serverID == serverID && $0.port == port && Self.reaches($0, host: host)
        }
    }

    /// Asked again in the editor's last check before the rename: the server still listens here, and no managed
    /// settings now set the endpoint.
    public func stillAllowed(servers: [LocalServerSpec], sockets: SocketSource, managedSetsEndpoint: () -> Bool) -> RouteEditError? {
        guard stillListening(servers: servers, sockets: sockets) else { return .targetNotListening }
        return managedSetsEndpoint() ? .managedSetsEndpoint : nil
    }

    /// The URL's host as written: `127.0.0.2` or `[::1]`.
    var host: String {
        let rest = url.dropFirst("http://".count)
        return rest.hasPrefix("[") ? String(rest.prefix { $0 != "]" }) + "]" : String(rest.prefix { $0 != ":" })
    }

    /// The host to write for a server's loopback and all-interface listeners on one port: `127.0.0.1` when one of them
    /// takes it, else the lowest 127.x address bound, else `[::1]`; nil when none is on loopback.
    static func loopbackHost(_ listeners: [ServerListener]) -> String? {
        if listeners.contains(where: { reaches($0, host: "127.0.0.1") }) { return "127.0.0.1" }
        let v4 = listeners.filter { $0.family == .ipv4 && $0.scope == .loopbackOnly }.compactMap(\.address)
        if let lowest = v4.min(by: { $0.split(separator: ".").compactMap { Int($0) }.lexicographicallyPrecedes($1.split(separator: ".").compactMap { Int($0) }) }) {
            return lowest
        }
        return listeners.contains(where: { reaches($0, host: "[::1]") }) ? "[::1]" : nil
    }

    /// Whether a connection to `host` (`127.x.x.x` or `[::1]`) reaches this listener. macOS routes only the loopback
    /// addresses assigned to an interface (127.0.0.1, plus any alias), so another 127 address reaches an
    /// all-interfaces listener only while it is assigned.
    static func reaches(_ listener: ServerListener, host: String) -> Bool {
        switch (listener.family, listener.scope) {
        case (.ipv4, .allInterfaces): return host == "127.0.0.1" || (host.hasPrefix("127.") && isAssigned(host))
        case (.ipv4, .loopbackOnly): return (listener.address ?? "127.0.0.1") == host
        case (.ipv6, .allInterfaces), (.ipv6, .loopbackOnly): return host == "[::1]"
        default: return false
        }
    }

    /// Whether `address` (dotted IPv4) is assigned to an interface on this Mac.
    static func isAssigned(_ address: String) -> Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return false }
        defer { freeifaddrs(list) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let raw = entry.pointee.ifa_addr, raw.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var inet = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &inet, &text, socklen_t(text.count)) != nil else { continue }
            if String(cString: text) == address { return true }
        }
        return false
    }
}

// MARK: - Restoration

/// `RestorationDecision` for a text value that may be absent: restore only while the file still holds what AI Switch wrote.
public enum RouteRestoration: Equatable, Sendable {
    case restore, alreadyRestored, conflict
    /// The current value couldn't be read; the error says why (eng review R12).
    case unavailable(RouteEditError)

    public static func evaluate(original: String?, applied: String, current: Result<String?, RouteEditError>) -> Self {
        let value: String?
        switch current {
        case .failure(let error): return .unavailable(error)
        case .success(let read): value = read
        }
        if value == original { return .alreadyRestored }
        if value == applied { return .restore }
        return .conflict
    }
}

// MARK: - Editor

public enum RouteWriteOutcome: Equatable, Sendable {
    /// Written and read back. `createdDepth` is what this write created (nil when the key already existed).
    case written(createdDepth: Int?)
    /// Nothing was written.
    case refused(RouteEditError)
    /// The file was replaced, but the readback didn't confirm the expected content.
    case uncertain(RouteEditError)
}

public struct RouteInspection: Equatable, Sendable {
    /// The exact current value; nil when the key is absent.
    public let current: String?
    /// The first key-path component a write would create; nil when the key exists.
    public let createdDepth: Int?
}

public enum RouteEditor {
    public static let cap = 1 << 20

    /// `~/x` against `home`; absolute paths unchanged.
    /// A fresh read of the managed settings, which take precedence over the user file: true when one sets the endpoint
    /// or can't be read. The same rule as the routing reading, taken now rather than from the last snapshot.
    public static func managedSetsEndpoint(_ settings: [RouteSetting], home: URL) -> Bool {
        settings.contains { $0.scope == .managed && RouteReader.setsOrMaySet($0, home: home) }
    }

    public static func expandedPath(_ setting: RouteSetting, home: URL) -> String { RoutingPaths.expand(setting.path, home: home) }

    /// A recordable value is exactly `scheme://host[:port]`: anything else (a path, query, user info, other case or
    /// whitespace) could not be restored from what the journal keeps.
    public static func isRecordable(_ value: String) -> Bool {
        guard let origin = Endpoint.reducedOrigin(value) else { return false }
        return origin == value
    }

    /// The current value and layout of one key. Refuses anything this editor wouldn't write.
    public static func inspect(path: String, keyPath: String, uid: uid_t = getuid()) -> Result<RouteInspection, RouteEditError> {
        switch load(path: path, uid: uid) {
        case .failure(let error): return .failure(error)
        case .success(let file):
            return locate(keyPath: components(keyPath), in: file.bytes).map { RouteInspection(current: $0.value, createdDepth: $0.createdDepth) }
        }
    }

    /// The current value only (nil when absent), with the same refusals.
    public static func readCurrent(path: String, keyPath: String, uid: uid_t = getuid()) -> Result<String?, RouteEditError> {
        inspect(path: path, keyPath: keyPath, uid: uid).map(\.current)
    }

    /// Sets the key to `value`, or removes it when `value` is nil (with any container from `removeCreatedFrom` on that
    /// is left empty), only while the key still holds `expected` and, when `expectedCreatedDepth` is given, the layout
    /// is unchanged. Every other key and value is proven preserved before the file is replaced. `stillAllowed` is asked
    /// again in the last check before the rename (a listener that stopped, managed settings that appeared), so a
    /// condition checked before the journal write can't go stale while it flushes.
    public static func write(path: String, keyPath: String, expected: String?, value: String?,
                             expectedCreatedDepth: Int?? = nil, removeCreatedFrom: Int? = nil,
                             uid: uid_t = getuid(), stillAllowed: () -> RouteEditError? = { nil }) -> RouteWriteOutcome {
        write(path: path, keyPath: keyPath, expected: expected, value: value, expectedCreatedDepth: expectedCreatedDepth,
              removeCreatedFrom: removeCreatedFrom, uid: uid, stillAllowed: stillAllowed, beforeFinalCheck: { _ in })
    }

    static func write(path: String, keyPath: String, expected: String?, value: String?,
                      expectedCreatedDepth: Int?? = nil, removeCreatedFrom: Int? = nil,
                      uid: uid_t = getuid(), stillAllowed: () -> RouteEditError? = { nil },
                      beforeFinalCheck: (URL) -> Void) -> RouteWriteOutcome {
        let keys = components(keyPath)
        let file: LoadedFile
        switch load(path: path, uid: uid) {
        case .failure(let error): return .refused(error)
        case .success(let loaded): file = loaded
        }
        let located: Located
        switch locate(keyPath: keys, in: file.bytes) {
        case .failure(let error): return .refused(error)
        case .success(let found): located = found
        }
        guard located.value == expected else { return .refused(.changedSinceCheck) }
        if let expectedCreatedDepth, expectedCreatedDepth != located.createdDepth { return .refused(.changedSinceCheck) }

        let edited: [UInt8]
        do {
            if let value {
                edited = try JSONEdit.set(keys, to: value, in: file.bytes)
            } else if located.value == nil {
                return .written(createdDepth: nil)
            } else {
                edited = try JSONEdit.remove(keys, pruneFrom: removeCreatedFrom, in: file.bytes)
            }
        } catch let error as RouteEditError { return .refused(error) } catch { return .refused(.unexpectedLayout) }

        // The whole document must equal the original with only this key changed.
        guard let expectedObject = expectedDocument(file.object, keys: keys, value: value, pruneFrom: removeCreatedFrom),
              let editedObject = try? JSONSerialization.jsonObject(with: Data(edited)) as? NSDictionary,
              editedObject.isEqual(expectedObject) else { return .refused(.unexpectedLayout) }

        var flushed = true
        do {
            try replace(path: path, with: edited, mode: file.mode & 0o777, group: file.group, beforeFinalCheck: beforeFinalCheck) {
                if let refusal = stillAllowed() { throw refusal }
                // Last check, right before the rename: the same file, with the same bytes, mode and group, is still
                // there. The new copy takes the mode and group read at the start, so a chmod or chgrp since would be undone.
                guard case .success(let again) = load(path: path, uid: uid), again.device == file.device,
                      again.inode == file.inode, again.bytes == file.bytes,
                      again.mode == file.mode, again.group == file.group else { throw RouteEditError.changedSinceCheck }
            }
        } catch DurableFile.Failure.directorySync {
            // Replaced, but the rename may not be on disk: never report it as done.
            flushed = false
        } catch let error as RouteEditError {
            return .refused(error)
        } catch {
            return .refused(.writeFailed)
        }

        guard case .success(let after) = load(path: path, uid: uid),
              let afterObject = try? JSONSerialization.jsonObject(with: Data(after.bytes)) as? NSDictionary,
              afterObject.isEqual(expectedObject),
              case .success(let readback) = locate(keyPath: keys, in: after.bytes), readback.value == value
        else { return .uncertain(.readbackMismatch) }
        guard flushed else { return .uncertain(.notDurable) }
        return .written(createdDepth: value == nil ? nil : located.createdDepth)
    }

    /// Like `DurableFile.replace`, but `finalCheck` runs after the temporary file is written, given `group` and `mode`, flushed
    /// and closed, immediately before the rename. `DurableFile` runs its hook before the flush, which can take a
    /// noticeable time (`F_FULLFSYNC`); a save another program makes during it would be lost. Moving the check here
    /// narrows that window to the check's own read and the rename; without a lock both programs honour, nothing
    /// closes it. Every failure before the rename removes the temporary file and leaves `path` untouched.
    static func replace(path: String, with bytes: [UInt8], mode: mode_t, group: gid_t,
                        beforeFinalCheck: (URL) -> Void, finalCheck: () throws -> Void) throws {
        let url = URL(fileURLWithPath: path)
        let directory = url.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DurableFile.Failure.create(errno) }
        var descriptor: Int32? = fd
        do {
            // The new file takes the folder's group; give it the original's (issue #45). A group this user isn't a
            // member of can't be set, and the edit is refused rather than changing it. Group first: changing it can
            // clear mode bits, so the mode is set after.
            guard fchown(fd, uid_t.max, group) == 0 else { throw RouteEditError.groupNotKept }
            guard fchmod(fd, mode) == 0 else { throw RouteEditError.writeFailed }
            try DurableFile.writeAll(fd, Data(bytes))
            guard DurableFile.flush(fd) else { throw DurableFile.Failure.sync(errno) }
            descriptor = nil
            guard close(fd) == 0 else { throw DurableFile.Failure.write(errno) }
            beforeFinalCheck(temporary)
            try finalCheck()
            guard rename(temporary.path, url.path) == 0 else { throw DurableFile.Failure.rename(errno) }
        } catch {
            if let descriptor { close(descriptor) }
            unlink(temporary.path)
            throw error
        }
        let parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { throw DurableFile.Failure.directorySync(errno) }
        defer { close(parent) }
        guard DurableFile.flush(parent) else { throw DurableFile.Failure.directorySync(errno) }
    }

    // MARK: Loading

    struct LoadedFile {
        let bytes: [UInt8]
        let object: NSDictionary
        let mode: mode_t
        let group: gid_t
        let device: dev_t
        let inode: ino_t
    }

    static func components(_ keyPath: String) -> [String] {
        keyPath.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    }

    static func load(path: String, uid: uid_t) -> Result<LoadedFile, RouteEditError> {
        // The folder must be a real folder owned by this user, so a rename lands where the reading came from.
        var folder = stat()
        let parent = (path as NSString).deletingLastPathComponent
        guard lstat(parent, &folder) == 0 else { return .failure(errno == ENOENT ? .missing : .unreadable) }
        guard folder.st_mode & S_IFMT == S_IFDIR, folder.st_uid == uid else { return .failure(.folderNotPlain) }

        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case ENOENT, ENOTDIR: return .failure(.missing)
            case ELOOP: return .failure(.symbolicLink)
            default: return .failure(.unreadable)
            }
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return .failure(.unreadable) }
        guard info.st_mode & S_IFMT == S_IFREG else { return .failure(.notRegularFile) }
        guard info.st_uid == uid else { return .failure(.notOwner) }
        guard info.st_nlink == 1 else { return .failure(.hardLinked) }
        guard info.st_size <= off_t(cap) else { return .failure(.tooLarge) }
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) == 0 else { return .failure(.unreadable) }
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while bytes.count <= cap {
            let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, min($0.count, cap + 1 - bytes.count)) }
            if n < 0 { if errno == EINTR { continue }; return .failure(.unreadable) }
            if n == 0 { break }
            bytes.append(contentsOf: buffer[0..<n])
        }
        guard bytes.count <= cap else { return .failure(.tooLarge) }
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(bytes)) else { return .failure(.notJSON) }
        guard let object = parsed as? NSDictionary else { return .failure(.unexpectedLayout) }
        return .success(LoadedFile(bytes: bytes, object: object, mode: info.st_mode, group: info.st_gid, device: info.st_dev, inode: info.st_ino))
    }

    struct Located: Equatable {
        let value: String?
        let createdDepth: Int?
    }

    /// Walks the key path through the byte scanner (so duplicate keys are seen, which a parsed dictionary hides).
    static func locate(keyPath: [String], in bytes: [UInt8]) -> Result<Located, RouteEditError> {
        do {
            var scanner = JSONScanner(bytes)
            var object = try scanner.rootObject()
            for (depth, key) in keyPath.enumerated() {
                let matches = object.members.filter { $0.key == key }
                guard matches.count <= 1 else { return .failure(.duplicateKey) }
                guard let member = matches.first else { return .success(Located(value: nil, createdDepth: depth)) }
                if depth == keyPath.count - 1 {
                    let literal = Array(bytes[member.valueStart..<member.valueEnd])
                    guard literal.first == UInt8(ascii: "\""),
                          let text = try? JSONSerialization.jsonObject(with: Data(literal), options: .fragmentsAllowed) as? String,
                          isRecordable(text) else { return .failure(.unsupportedValue) }
                    return .success(Located(value: text, createdDepth: nil))
                }
                guard bytes[member.valueStart] == UInt8(ascii: "{") else { return .failure(.unexpectedLayout) }
                object = try scanner.object(at: member.valueStart)
            }
            return .failure(.unexpectedLayout)
        } catch let error as RouteEditError {
            return .failure(error)
        } catch {
            return .failure(.unexpectedLayout)
        }
    }

    /// The parsed original with only the key path changed, for the before-and-after comparison.
    static func expectedDocument(_ original: NSDictionary, keys: [String], value: String?, pruneFrom: Int?) -> NSDictionary? {
        guard let copy = deepMutable(original) as? NSMutableDictionary else { return nil }
        var containers: [NSMutableDictionary] = [copy]
        for key in keys.dropLast() {
            if let next = containers.last?[key] as? NSMutableDictionary {
                containers.append(next)
            } else if value != nil {
                let created = NSMutableDictionary()
                containers.last?[key] = created
                containers.append(created)
            } else { return nil }
        }
        if let value { containers.last?[keys.last!] = value; return copy }
        containers.last?.removeObject(forKey: keys.last!)
        // Remove containers AI Switch created that are now empty, innermost first.
        if let pruneFrom {
            var depth = keys.count - 1
            while depth > pruneFrom, containers[depth].count == 0 {
                containers[depth - 1].removeObject(forKey: keys[depth - 1])
                depth -= 1
            }
        }
        return copy
    }

    private static func deepMutable(_ value: Any) -> Any {
        if let dictionary = value as? NSDictionary {
            let out = NSMutableDictionary()
            for (key, item) in dictionary { out[key] = deepMutable(item) }
            return out
        }
        if let array = value as? NSArray { return NSMutableArray(array: array.map(deepMutable)) }
        return value
    }
}

// MARK: - Byte-level JSON editing

/// Member spans of a JSON object, found without re-serializing, so edits touch only the bytes of one member.
struct JSONScanner {
    struct Member { let key: String; let start: Int; let valueStart: Int; let valueEnd: Int }
    struct Object { let open: Int; let close: Int; let members: [Member] }

    let bytes: [UInt8]
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func rootObject() throws -> Object {
        var i = 0
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
        i = skip(i)
        guard i < bytes.count, bytes[i] == UInt8(ascii: "{") else { throw RouteEditError.unexpectedLayout }
        return try object(at: i)
    }

    func object(at open: Int) throws -> Object {
        var members: [Member] = []
        var i = skip(open + 1)
        guard i < bytes.count else { throw RouteEditError.notJSON }
        if bytes[i] == UInt8(ascii: "}") { return Object(open: open, close: i, members: []) }
        while true {
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw RouteEditError.notJSON }
            let start = i
            let keyEnd = try stringEnd(i)
            guard let key = try? JSONSerialization.jsonObject(with: Data(bytes[start..<keyEnd]), options: .fragmentsAllowed) as? String
            else { throw RouteEditError.notJSON }
            i = skip(keyEnd)
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw RouteEditError.notJSON }
            let valueStart = skip(i + 1)
            let valueEnd = try valueEnd(valueStart)
            members.append(Member(key: key, start: start, valueStart: valueStart, valueEnd: valueEnd))
            i = skip(valueEnd)
            guard i < bytes.count else { throw RouteEditError.notJSON }
            if bytes[i] == UInt8(ascii: "}") { return Object(open: open, close: i, members: members) }
            guard bytes[i] == UInt8(ascii: ",") else { throw RouteEditError.notJSON }
            i = skip(i + 1)
        }
    }

    func skip(_ start: Int) -> Int {
        var i = start
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        return i
    }

    /// Index just past the closing quote of the string opening at `start`.
    func stringEnd(_ start: Int) throws -> Int {
        var i = start + 1
        while i < bytes.count {
            if bytes[i] == UInt8(ascii: "\\") { i += 2; continue }
            if bytes[i] == UInt8(ascii: "\"") { return i + 1 }
            i += 1
        }
        throw RouteEditError.notJSON
    }

    func valueEnd(_ start: Int) throws -> Int {
        guard start < bytes.count else { throw RouteEditError.notJSON }
        switch bytes[start] {
        case UInt8(ascii: "\""): return try stringEnd(start)
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            var depth = 0
            var i = start
            while i < bytes.count {
                switch bytes[i] {
                case UInt8(ascii: "\""): i = try stringEnd(i); continue
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    depth -= 1
                    if depth == 0 { return i + 1 }
                default: break
                }
                i += 1
            }
            throw RouteEditError.notJSON
        default:
            var i = start
            while i < bytes.count, ![UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), 0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
            guard i > start else { throw RouteEditError.notJSON }
            return i
        }
    }
}

enum JSONEdit {
    /// A JSON string literal; `/` is left as is.
    static func literal(_ text: String) -> [UInt8] {
        var out: [UInt8] = [UInt8(ascii: "\"")]
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += Array("\\\"".utf8)
            case "\\": out += Array("\\\\".utf8)
            case "\n": out += Array("\\n".utf8)
            case "\r": out += Array("\\r".utf8)
            case "\t": out += Array("\\t".utf8)
            default:
                if scalar.value < 0x20 { out += Array(String(format: "\\u%04x", scalar.value).utf8) }
                else { out += Array(String(scalar).utf8) }
            }
        }
        out.append(UInt8(ascii: "\""))
        return out
    }

    static func set(_ keys: [String], to value: String, in bytes: [UInt8]) throws -> [UInt8] {
        var scanner = JSONScanner(bytes)
        var object = try scanner.rootObject()
        for (depth, key) in keys.enumerated() {
            let matches = object.members.filter { $0.key == key }
            guard matches.count <= 1 else { throw RouteEditError.duplicateKey }
            if let member = matches.first {
                if depth == keys.count - 1 {
                    var out = bytes
                    out.replaceSubrange(member.valueStart..<member.valueEnd, with: literal(value))
                    return out
                }
                guard bytes[member.valueStart] == UInt8(ascii: "{") else { throw RouteEditError.unexpectedLayout }
                object = try scanner.object(at: member.valueStart)
                continue
            }
            // Build `"key": {"next": … "last": "value"}` for the rest of the path and insert it as a member.
            var nested = literal(value)
            for inner in keys[(depth + 1)...].reversed() {
                nested = Array("{".utf8) + literal(inner) + Array(": ".utf8) + nested + Array("}".utf8)
            }
            let member = literal(key) + Array(": ".utf8) + nested
            return insert(member, into: object, bytes: bytes)
        }
        throw RouteEditError.unexpectedLayout
    }

    /// Before the first member, followed by a comma and the same whitespace that preceded that member, so the new
    /// line takes the file's own indentation. An empty object gets the member alone.
    static func insert(_ member: [UInt8], into object: JSONScanner.Object, bytes: [UInt8]) -> [UInt8] {
        var out = bytes
        guard let first = object.members.first else {
            out.replaceSubrange((object.open + 1)..<object.close, with: member)
            return out
        }
        let leading = Array(bytes[(object.open + 1)..<first.start])
        out.insert(contentsOf: member + Array(",".utf8) + leading, at: first.start)
        return out
    }

    /// Removes the last key, then each container from `pruneFrom` on that the removal left empty.
    static func remove(_ keys: [String], pruneFrom: Int?, in bytes: [UInt8]) throws -> [UInt8] {
        var out = try removeMember(keys, in: bytes)
        guard let pruneFrom else { return out }
        var depth = keys.count - 1
        while depth > pruneFrom {
            let container = Array(keys[0..<depth])
            guard try members(at: container, in: out).isEmpty else { break }
            out = try removeMember(container, in: out)
            depth -= 1
        }
        return out
    }

    private static func object(at keys: [String], in bytes: [UInt8]) throws -> JSONScanner.Object {
        var scanner = JSONScanner(bytes)
        var object = try scanner.rootObject()
        for key in keys {
            let matches = object.members.filter { $0.key == key }
            guard matches.count == 1, let member = matches.first, bytes[member.valueStart] == UInt8(ascii: "{")
            else { throw RouteEditError.unexpectedLayout }
            object = try scanner.object(at: member.valueStart)
        }
        return object
    }

    private static func members(at keys: [String], in bytes: [UInt8]) throws -> [JSONScanner.Member] {
        try object(at: keys, in: bytes).members
    }

    /// The exact inverse of `insert` for a first member: the member, its comma and the whitespace up to the next one.
    private static func removeMember(_ keys: [String], in bytes: [UInt8]) throws -> [UInt8] {
        let container = try object(at: Array(keys.dropLast()), in: bytes)
        let matches = container.members.enumerated().filter { $0.element.key == keys.last }
        guard matches.count == 1, let (index, member) = matches.first.map({ ($0.offset, $0.element) }) else {
            throw RouteEditError.unexpectedLayout
        }
        var out = bytes
        if container.members.count == 1 {
            out.replaceSubrange((container.open + 1)..<container.close, with: [])
        } else if index < container.members.count - 1 {
            out.removeSubrange(member.start..<container.members[index + 1].start)
        } else {
            out.removeSubrange(container.members[index - 1].valueEnd..<member.valueEnd)
        }
        return out
    }
}

import Darwin
import Foundation

// Local-inference routing, R1 (docs/superpowers/specs/2026-11-21-local-inference-routing-design.md).
//
// Everything here is read from files and kernel socket state: no subprocess, no network request (not even to
// localhost), no process arguments or environment. A settings file is parsed in memory and only the one catalogued
// value leaves the reader, reduced to its host and port (D14). Unknown stays Unknown.

// MARK: - Public shape

/// One reading of where catalogued harnesses are pointed, which recognized local model servers listen, and which
/// cloud-forwarded models a server's model folder names. Ephemeral: never journaled or written to harness records.
public struct RoutingSnapshot: Sendable, Equatable {
    /// One route per catalogued harness id.
    public let harnessRoutes: [String: HarnessRoute]
    public let servers: ServerScan
    /// One per recognized local server that has a model folder.
    public let modelFolders: [ModelFolderReading]
    public let takenAt: Date

    public init(harnessRoutes: [String: HarnessRoute], servers: ServerScan, modelFolders: [ModelFolderReading], takenAt: Date) {
        self.harnessRoutes = harnessRoutes; self.servers = servers; self.modelFolders = modelFolders; self.takenAt = takenAt
    }

    /// Nothing read yet.
    public static let empty = RoutingSnapshot(harnessRoutes: [:], servers: ServerScan(listeners: [], someUnreadable: false),
                                              modelFolders: [], takenAt: .distantPast)

    /// Reads every catalogued route setting, the listening sockets of recognized servers, and their model folders.
    /// `~` expands against `home`. Blocking file and libproc work: never call on the main actor.
    public static func read(catalogue: HarnessCatalogue, home: URL, sockets: SocketSource, now: Date = Date()) -> RoutingSnapshot {
        let servers = catalogue.localServers ?? []
        let scan = ServerScanner.scan(servers: servers, source: sockets)
        var routes: [String: HarnessRoute] = [:]
        for entry in catalogue.harnesses {
            routes[entry.id] = RouteReader.route(for: entry.routeSettings ?? [], home: home, servers: servers, scan: scan)
        }
        let folders = servers.compactMap { server -> ModelFolderReading? in
            guard let folder = server.modelFolder else { return nil }
            return ModelFolderReading(serverID: server.id, serverName: server.label, folder: folder,
                                      state: OllamaModelReader.read(folder: RoutingPaths.expand(folder, home: home)))
        }
        return RoutingSnapshot(harnessRoutes: routes, servers: scan, modelFolders: folders, takenAt: now)
    }
}

public enum HarnessRoute: Sendable, Equatable {
    /// The harness has no route settings in the catalogue.
    case notCatalogued
    /// Every catalogued file was read (a missing file counts as not set) and none sets a value. Display paths, `~` kept.
    /// Never means "goes to the publisher": shell profiles, launch variables and project settings aren't read.
    case noRedirect(files: [String])
    /// Managed first; only files whose value is set or that couldn't be read.
    case readings([RouteReading])
}

public struct RouteReading: Sendable, Equatable {
    public let scope: RouteSettingScope
    /// The catalogued display path (`~/…` or absolute).
    public let file: String
    public let classification: RouteClassification

    public init(scope: RouteSettingScope, file: String, classification: RouteClassification) {
        self.scope = scope; self.file = file; self.classification = classification
    }
}

public enum RouteClassification: Sendable, Equatable {
    /// Loopback host and a recognized server's port: listening at the address the route names (`running`), or its
    /// default port with nothing listening there (`running == false`, D7).
    case localServer(serverID: String, name: String, port: Int, running: Bool)
    /// Loopback host and a port no recognized server uses.
    case localUnrecognized(port: Int?)
    /// Any non-loopback host, LAN addresses included. Host only (IPv6 without brackets); never path, query or user info.
    case otherHost(host: String, port: Int?)
    /// The file exists but couldn't be read, parsed, or holds a value that isn't a full URL. A short reason, no content.
    case unknown(reason: String)
}

/// The route category the diagnostic export carries: no host, port or model name.
public enum RouteCategory: String, Sendable {
    case none, localServer, otherHost, unknown, notCatalogued
}

extension RouteClassification {
    public var category: RouteCategory {
        switch self {
        case .localServer, .localUnrecognized: .localServer
        case .otherHost: .otherHost
        case .unknown: .unknown
        }
    }
}

extension HarnessRoute {
    /// One category per reading (managed first), for the diagnostic export.
    public var categories: [RouteCategory] {
        switch self {
        case .notCatalogued: [.notCatalogued]
        case .noRedirect: [.none]
        case .readings(let readings): readings.map(\.classification.category)
        }
    }
}

public struct ServerScan: Sendable, Equatable {
    /// One listener per server, port and scope, for display and export: a dual-stack `::` listener reports both
    /// families, which route matching needs but a person reading the list doesn't.
    public var distinctListeners: [ServerListener] {
        var out: [ServerListener] = []
        for listener in listeners where !out.contains(where: { $0.serverID == listener.serverID && $0.port == listener.port && $0.scope == listener.scope }) {
            out.append(listener)
        }
        return out
    }

    public let listeners: [ServerListener]
    /// A matched process whose sockets couldn't be listed (another user's, or libproc refused).
    public let someUnreadable: Bool

    public init(listeners: [ServerListener], someUnreadable: Bool) {
        self.listeners = listeners; self.someUnreadable = someUnreadable
    }
}

public struct ServerListener: Sendable, Equatable, Hashable {
    public let serverID: String
    public let name: String
    public let port: Int
    public let scope: ListenScope
    public let family: AddressFamily
    /// The bound address as libproc reports it (`127.0.0.2`, `::1`); nil when not known (taken as `127.0.0.1` or `::1`).
    public let address: String?

    public init(serverID: String, name: String, port: Int, scope: ListenScope, family: AddressFamily, address: String? = nil) {
        self.serverID = serverID; self.name = name; self.port = port; self.scope = scope; self.family = family; self.address = address
    }
}

public enum ListenScope: Sendable, Equatable, Hashable {
    /// `127.x.x.x` or `::1`.
    case loopbackOnly
    /// `0.0.0.0` or `::`.
    case allInterfaces
    /// Any other bound address.
    case specific(String)
}

public enum AddressFamily: Sendable, Equatable, Hashable { case ipv4, ipv6 }

/// A reading of a model folder, not of a running server (D13): nothing links a running server to the folder it uses.
public struct ModelFolderReading: Sendable, Equatable {
    public let serverID: String
    public let serverName: String
    /// The catalogued display path (`~/…` or absolute).
    public let folder: String
    public let state: ModelFolderState

    public init(serverID: String, serverName: String, folder: String, state: ModelFolderState) {
        self.serverID = serverID; self.serverName = serverName; self.folder = folder; self.state = state
    }
}

public enum ModelFolderState: Sendable, Equatable {
    case folderNotFound
    case unreadable(reason: String)
    /// Cloud-forwarded models found; `incompleteReasons` is empty when every manifest was read.
    case read(cloudModels: [CloudModel], incompleteReasons: [String])
}

/// A model whose configuration names a remote host. Evidence is the `remote_host` field, never a `:cloud` suffix.
public struct CloudModel: Sendable, Equatable, Hashable {
    /// For example `kimi-k2.6:cloud`.
    public let name: String
    /// Reduced to `scheme://host[:port]`.
    public let remoteHost: String

    public init(name: String, remoteHost: String) { self.name = name; self.remoteHost = remoteHost }
}

/// Where listening sockets come from: libproc in the app, injected records in tests.
public protocol SocketSource: Sendable {
    /// Listening TCP sockets of processes whose executable name is exactly one of `processNames`.
    func listeners(processNames: Set<String>) -> SocketListing
}

public struct SocketListing: Sendable {
    public var sockets: [ListeningSocket]
    /// A name-matched process whose sockets couldn't be listed.
    public var someUnreadable: Bool
    /// Every name-matched pid, including those with no listening socket; nil means "the pids in `sockets`".
    /// Used to recognize runner children whose parent has no listener of its own.
    public var matchedPIDs: Set<Int32>?

    public init(sockets: [ListeningSocket], someUnreadable: Bool, matchedPIDs: Set<Int32>? = nil) {
        self.sockets = sockets; self.someUnreadable = someUnreadable; self.matchedPIDs = matchedPIDs
    }
}

public struct ListeningSocket: Sendable, Equatable {
    public let pid: Int32
    public let parentPID: Int32
    public let processName: String
    /// The bound local address, without brackets (`127.0.0.1`, `::`, `192.168.1.5`).
    public let address: String
    public let port: Int
    public let family: AddressFamily

    public init(pid: Int32, parentPID: Int32, processName: String, address: String, port: Int, family: AddressFamily) {
        self.pid = pid; self.parentPID = parentPID; self.processName = processName
        self.address = address; self.port = port; self.family = family
    }
}

// MARK: - Paths

enum RoutingPaths {
    /// `~/x` against the injected home; absolute paths unchanged.
    static func expand(_ path: String, home: URL) -> String {
        guard path.hasPrefix("~/") else { return path }
        return home.appendingPathComponent(String(path.dropFirst(2))).path
    }
}

// MARK: - Route reader

/// A short reason a route value reads Unknown; never a path or file content.
struct ReadFailure: Error, Equatable {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

enum RouteReader {
    static let settingsCap = 1 << 20

    private enum Outcome {
        case notSet
        case set(RouteClassification)
    }

    static func route(for settings: [RouteSetting], home: URL, servers: [LocalServerSpec], scan: ServerScan) -> HarnessRoute {
        guard !settings.isEmpty else { return .notCatalogued }
        var readings: [RouteReading] = []
        for setting in settings {
            if case .set(let classification) = outcome(setting, home: home, servers: servers, scan: scan) {
                readings.append(RouteReading(scope: setting.scope, file: setting.path, classification: classification))
            }
        }
        guard !readings.isEmpty else { return .noRedirect(files: settings.map(\.path)) }
        let managed = readings.filter { $0.scope == .managed }
        return .readings(managed + readings.filter { $0.scope != .managed })
    }

    /// True when the file sets the key, or couldn't be read and so may set it: the rule the reading uses for a managed file.
    static func setsOrMaySet(_ setting: RouteSetting, home: URL) -> Bool {
        if case .notSet = outcome(setting, home: home, servers: [], scan: ServerScan(listeners: [], someUnreadable: false)) { return false }
        return true
    }

    private static func outcome(_ setting: RouteSetting, home: URL, servers: [LocalServerSpec], scan: ServerScan) -> Outcome {
        switch value(at: setting.keyPath, in: RoutingPaths.expand(setting.path, home: home)) {
        case .failure(let failure): return .set(.unknown(reason: failure.reason))
        case .success(nil): return .notSet
        case .success(let text?):
            switch Endpoint.parse(text) {
            case .failure(let failure): return .set(.unknown(reason: failure.reason))
            case .success(let endpoint): return .set(classify(endpoint, servers: servers, scan: scan))
            }
        }
    }

    /// The string at `keyPath`, nil when the file or key is missing. The parsed object never leaves this function.
    private static func value(at keyPath: String, in path: String) -> Result<String?, ReadFailure> {
        let data: Data
        switch BoundedFile.read(path, cap: settingsCap) {
        case .success(let read): data = read
        case .failure(.missing): return .success(nil)
        case .failure(let failure): return .failure(ReadFailure(failure.reason))
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return .failure(ReadFailure("Not valid JSON")) }
        var node: Any = root
        for key in keyPath.split(separator: ".", omittingEmptySubsequences: false) {
            guard let object = node as? [String: Any] else { return .failure(ReadFailure("Unexpected settings layout")) }
            guard let next = object[String(key)] else { return .success(nil) }
            node = next
        }
        if node is NSNull { return .success(nil) }
        guard let text = node as? String else { return .failure(ReadFailure("Not a text value")) }
        // An empty value is a cleared setting, not a malformed URL.
        return .success(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text)
    }

    static func classify(_ endpoint: Endpoint, servers: [LocalServerSpec], scan: ServerScan) -> RouteClassification {
        let hosts = endpoint.loopbackHosts
        guard !hosts.isEmpty else { return .otherHost(host: endpoint.host, port: endpoint.port) }
        guard let port = endpoint.port else { return .localUnrecognized(port: nil) }
        // The address the route names must reach the listener: a server bound only to 127.0.0.3 doesn't serve a
        // route to 127.0.0.2 on the same port.
        let serving = scan.listeners.first { listener in
            listener.port == port && hosts.contains { RouteTarget.reaches(listener, host: $0) }
        }
        if let serving {
            return .localServer(serverID: serving.serverID, name: serving.name, port: port, running: true)
        }
        // A server with no process names (mlx_lm.server runs inside Python) can never be seen listening, so its
        // default port can't support "(not running)"; it reads as unrecognized.
        if let server = servers.first(where: { $0.defaultPort == port && !$0.processNames.isEmpty }) {
            return .localServer(serverID: server.id, name: server.label, port: port, running: false)
        }
        return .localUnrecognized(port: port)
    }
}

/// A route value reduced to scheme, host and port. User info, path, query and fragment never get this far.
struct Endpoint: Equatable {
    let scheme: String
    let host: String
    /// The explicit port, or the scheme's default (http 80, https 443); nil when neither is known.
    let port: Int?

    /// The loopback addresses a connection to this endpoint can go to, in `RouteTarget.reaches` form (`127.x.x.x` or
    /// `[::1]`); empty when it doesn't connect to this Mac. Covers `localhost` (either family), 127/8 (including short
    /// forms such as `127.1`), `0.0.0.0` and `::` (connections go to 127.0.0.1 and ::1), `::1`, and IPv4-mapped forms.
    var loopbackHosts: [String] {
        if host == "localhost" || host == "localhost." { return ["127.0.0.1", "[::1]"] }
        if host.contains(":") {
            var v6 = in6_addr()
            guard inet_pton(AF_INET6, host, &v6) == 1 else { return [] }
            let bytes = withUnsafeBytes(of: v6) { Array($0) }
            if bytes == [UInt8](repeating: 0, count: 15) + [1] || bytes.allSatisfy({ $0 == 0 }) { return ["[::1]"] }
            guard bytes.prefix(12) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff][...] else { return [] }
            return Self.ipv4Loopback(bytes[12...].reduce(0) { $0 << 8 | UInt32($1) })
        }
        var v4 = in_addr()
        // inet_aton accepts the short forms (`127.1`) that URL clients also resolve; digits and dots only.
        guard host.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), inet_aton(host, &v4) == 1 else { return [] }
        return Self.ipv4Loopback(UInt32(bigEndian: v4.s_addr))
    }

    private static func ipv4Loopback(_ value: UInt32) -> [String] {
        if value == 0 { return ["127.0.0.1"] }
        guard value >> 24 == 127 else { return [] }
        return [(0..<4).map { String(value >> (24 - 8 * $0) & 0xff) }.joined(separator: ".")]
    }

    static func parse(_ text: String) -> Result<Endpoint, ReadFailure> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("://"), let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), !scheme.isEmpty,
              var host = components.host, !host.isEmpty else { return .failure(ReadFailure("Not a full URL")) }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        host = host.removingPercentEncoding?.lowercased() ?? host.lowercased()
        let port = components.port ?? ["http": 80, "https": 443][scheme]
        return .success(Endpoint(scheme: scheme, host: host, port: port))
    }

    /// `scheme://host[:port]`, brackets restored for IPv6; only the explicit port is shown.
    static func reducedOrigin(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("://"), let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), var host = components.host, !host.isEmpty else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        host = host.lowercased()
        let shownHost = host.contains(":") ? "[\(host)]" : host
        return "\(scheme)://\(shownHost)" + (components.port.map { ":\($0)" } ?? "")
    }
}

// MARK: - Server scan

enum ServerScanner {
    static func scan(servers: [LocalServerSpec], source: SocketSource) -> ServerScan {
        let names = Set(servers.flatMap(\.processNames))
        guard !names.isEmpty else { return ServerScan(listeners: [], someUnreadable: false) }
        let listing = source.listeners(processNames: names)
        let matched = listing.matchedPIDs ?? Set(listing.sockets.map(\.pid))
        var seen = Set<ServerListener>()
        var listeners: [ServerListener] = []
        for socket in listing.sockets where !matched.contains(socket.parentPID) || socket.parentPID == socket.pid {
            guard let server = servers.first(where: { $0.processNames.contains(socket.processName) }) else { continue }
            let listener = ServerListener(serverID: server.id, name: server.label, port: socket.port,
                                          scope: scope(of: socket.address, family: socket.family), family: socket.family,
                                          address: socket.address)
            if seen.insert(listener).inserted { listeners.append(listener) }
        }
        return ServerScan(listeners: listeners, someUnreadable: listing.someUnreadable)
    }

    static func scope(of address: String, family: AddressFamily) -> ListenScope {
        switch family {
        case .ipv4:
            var v4 = in_addr()
            guard inet_pton(AF_INET, address, &v4) == 1 else { return .specific(address) }
            let value = UInt32(bigEndian: v4.s_addr)
            if value == 0 { return .allInterfaces }
            return value >> 24 == 127 ? .loopbackOnly : .specific(address)
        case .ipv6:
            var v6 = in6_addr()
            guard inet_pton(AF_INET6, address, &v6) == 1 else { return .specific(address) }
            let bytes = withUnsafeBytes(of: v6) { Array($0) }
            if bytes.allSatisfy({ $0 == 0 }) { return .allInterfaces }
            return bytes == [UInt8](repeating: 0, count: 15) + [1] ? .loopbackOnly : .specific(address)
        }
    }
}

// MARK: - libproc socket source

/// Listening TCP sockets from libproc: names from the executable path (exact, case-sensitive), parents from
/// `proc_bsdinfo`, sockets from `PROC_PIDLISTFDS` + `PROC_PIDFDSOCKETINFO`. Never reads arguments or environment.
public struct LibprocSocketSource: SocketSource {
    public init() {}

    // From <sys/proc_info.h>; spelled out so the values don't depend on which macros the importer bridges.
    private static let fdTypeSocket: UInt32 = 2      // PROX_FDTYPE_SOCKET
    private static let sockInfoTCP: Int32 = 2        // SOCKINFO_TCP
    private static let tcpStateListen: Int32 = 1     // TSI_S_LISTEN
    private static let vflagIPv4: UInt8 = 0x1        // INI_IPV4
    private static let vflagIPv6: UInt8 = 0x2        // INI_IPV6

    public func listeners(processNames: Set<String>) -> SocketListing {
        var listing = SocketListing(sockets: [], someUnreadable: false, matchedPIDs: [])
        for pid in ProcessProbe.allPids() {
            guard let name = Self.name(of: pid), processNames.contains(name) else { continue }
            listing.matchedPIDs?.insert(pid)
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            let parent: Int32 = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? Int32(bitPattern: info.pbi_ppid) : 0
            guard let fds = Self.socketDescriptors(pid) else {
                // A process that exited mid-scan (ESRCH) isn't a refusal; only EPERM/EACCES makes the reading partial.
                if errno == EPERM || errno == EACCES { listing.someUnreadable = true }
                continue
            }
            for fd in fds {
                var socketInfo = socket_fdinfo()
                let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)
                guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &socketInfo, infoSize) == infoSize else {
                    // The descriptor may have closed since it was listed; only a refusal makes the reading partial.
                    if errno == EPERM || errno == EACCES { listing.someUnreadable = true }
                    continue
                }
                let si = socketInfo.psi
                guard si.soi_kind == Self.sockInfoTCP, si.soi_proto.pri_tcp.tcpsi_state == Self.tcpStateListen else { continue }
                let ini = si.soi_proto.pri_tcp.tcpsi_ini
                let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_lport)))
                if ini.insi_vflag & Self.vflagIPv6 != 0 {
                    var address = ini.insi_laddr.ina_6
                    listing.sockets.append(ListeningSocket(pid: pid, parentPID: parent, processName: name,
                                                           address: Self.text(&address, family: AF_INET6), port: port, family: .ipv6))
                }
                if ini.insi_vflag & Self.vflagIPv4 != 0 {
                    var address = ini.insi_laddr.ina_46.i46a_addr4
                    listing.sockets.append(ListeningSocket(pid: pid, parentPID: parent, processName: name,
                                                           address: Self.text(&address, family: AF_INET), port: port, family: .ipv4))
                }
            }
        }
        return listing
    }

    private static func name(of pid: pid_t) -> String? {
        if let name = ProcessProbe.executableName(pid), !name.isEmpty { return name }
        var buffer = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Socket descriptors of `pid`; nil when libproc won't list them (another user's process, EPERM).
    private static func socketDescriptors(_ pid: pid_t) -> [Int32]? {
        let estimate = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard estimate > 0 else { return nil }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(estimate) / stride + 16)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard got > 0 else { return nil }
        return fds.prefix(Int(got) / stride).filter { $0.proc_fdtype == fdTypeSocket }.map(\.proc_fd)
    }

    private static func text<T>(_ address: inout T, family: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let ok = withUnsafePointer(to: &address) { inet_ntop(family, $0, &buffer, socklen_t(buffer.count)) } != nil
        return ok ? String(cString: buffer) : "?"
    }
}

// MARK: - Ollama model reader

/// Walks `<folder>/manifests/<registry>/<namespace>/<model>/<tag>` and each manifest's config blob for `remote_host`.
/// Directory symlinks aren't descended and file reads go through `BoundedFile`, so nothing is followed (D8, D15).
enum OllamaModelReader {
    static let manifestCap = 500
    static let entryBudget = 10_000
    static let blobCap = 64 * 1024
    static let manifestFileCap = 64 * 1024

    enum Reason {
        static let cap = "Model list incomplete: more than 500 models"
        static let entries = "Model list incomplete: too many entries in the model folder"
        static let manifestUnreadable = "A model manifest couldn't be read"
        static let digest = "A model manifest names an unexpected configuration digest"
        static let blobMissing = "A model's configuration file is missing"
        static let blobTooLarge = "A model's configuration file is too large"
        static let blobUnreadable = "A model's configuration file couldn't be read"
        static let remoteHost = "A model's remote host isn't a text value"
        static let folderUnreadable = "A model folder couldn't be listed"
        static let symlinkSkipped = "A symbolic link in the model folder wasn't followed"
        static let blobsFolder = "The model configuration folder isn't a plain folder"
    }

    private static let defaultRegistry = "registry.ollama.ai"
    private static let defaultNamespace = "library"

    static func read(folder: String) -> ModelFolderState {
        switch kind(of: folder) {
        case .missing: return .folderNotFound
        case .symlink: return .unreadable(reason: BoundedFile.Failure.symbolicLink.reason)
        case .other: return .unreadable(reason: "Not a folder")
        case .unreadable: return .unreadable(reason: BoundedFile.Failure.unreadable(0).reason)
        case .directory: break
        }
        let manifests = folder + "/manifests"
        switch kind(of: manifests) {
        case .missing: return .read(cloudModels: [], incompleteReasons: [])
        case .symlink: return .unreadable(reason: BoundedFile.Failure.symbolicLink.reason)
        case .other: return .unreadable(reason: "Not a folder")
        case .unreadable: return .unreadable(reason: BoundedFile.Failure.unreadable(0).reason)
        case .directory: break
        }
        guard let top = entries(of: manifests) else { return .unreadable(reason: BoundedFile.Failure.unreadable(0).reason) }

        var walk = Walk(folder: folder)
        walk.budget -= top.count
        if walk.budget < 0 { walk.note(Reason.entries); walk.stopped = true }
        // Blobs are read by path, and O_NOFOLLOW covers only the last component, so the folder itself must be real.
        walk.blobsUsable = kind(of: folder + "/blobs") == .directory
        walk.descend(manifests, children: top, components: [])
        return .read(cloudModels: walk.models.sorted { $0.name < $1.name }, incompleteReasons: walk.reasons)
    }

    private struct Walk {
        let folder: String
        var budget = OllamaModelReader.entryBudget
        var manifestsSeen = 0
        var models: [CloudModel] = []
        var reasons: [String] = []
        var stopped = false
        var blobsUsable = true

        mutating func note(_ reason: String) { if !reasons.contains(reason) { reasons.append(reason) } }

        mutating func descend(_ path: String, children: [String], components: [String]) {
            for child in children.sorted() {
                if stopped { return }
                let childPath = path + "/" + child
                let parts = components + [child]
                if parts.count == 4 {
                    guard manifestsSeen < OllamaModelReader.manifestCap else { note(Reason.cap); stopped = true; return }
                    manifestsSeen += 1
                    readManifest(childPath, parts: parts)
                    continue
                }
                switch OllamaModelReader.kind(of: childPath) {
                case .directory: break
                case .symlink: note(Reason.symlinkSkipped); continue
                case .unreadable: note(Reason.folderUnreadable); continue
                case .missing, .other: continue
                }
                guard let grandchildren = OllamaModelReader.entries(of: childPath) else { note(Reason.folderUnreadable); continue }
                budget -= grandchildren.count
                guard budget >= 0 else { note(Reason.entries); stopped = true; return }
                descend(childPath, children: grandchildren, components: parts)
            }
        }

        mutating func readManifest(_ path: String, parts: [String]) {
            guard case .success(let data) = BoundedFile.read(path, cap: OllamaModelReader.manifestFileCap),
                  let manifest = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                note(Reason.manifestUnreadable); return
            }
            guard let config = manifest["config"] as? [String: Any], let digest = config["digest"] as? String,
                  let hex = OllamaModelReader.hex(fromDigest: digest) else { note(Reason.digest); return }
            guard blobsUsable else { note(Reason.blobsFolder); return }
            let blob: Data
            switch BoundedFile.read(folder + "/blobs/sha256-" + hex, cap: OllamaModelReader.blobCap) {
            case .success(let read): blob = read
            case .failure(.missing): note(Reason.blobMissing); return
            case .failure(.tooLarge): note(Reason.blobTooLarge); return
            case .failure: note(Reason.blobUnreadable); return
            }
            guard let object = (try? JSONSerialization.jsonObject(with: blob)) as? [String: Any] else {
                note(Reason.blobUnreadable); return
            }
            guard let remote = object["remote_host"] else { return }
            guard let text = remote as? String, !text.isEmpty else { note(Reason.remoteHost); return }
            models.append(CloudModel(name: OllamaModelReader.name(parts), remoteHost: Endpoint.reducedOrigin(text) ?? "Unrecognized address"))
        }
    }

    /// `registry.ollama.ai/library/m/t` → `m:t`; `registry.ollama.ai/ns/m/t` → `ns/m:t`; other registries keep theirs.
    static func name(_ parts: [String]) -> String {
        let (registry, namespace, model, tag) = (parts[0], parts[1], parts[2], parts[3])
        if registry == defaultRegistry {
            return namespace == defaultNamespace ? "\(model):\(tag)" : "\(namespace)/\(model):\(tag)"
        }
        return "\(registry)/\(namespace)/\(model):\(tag)"
    }

    /// The 64 lowercase hex characters of `sha256:<hex>`, or nil.
    static func hex(fromDigest digest: String) -> String? {
        guard digest.hasPrefix("sha256:") else { return nil }
        let hex = digest.dropFirst("sha256:".count)
        guard hex.count == 64, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return String(hex)
    }

    fileprivate enum Kind { case missing, directory, symlink, other, unreadable }

    fileprivate static func kind(of path: String) -> Kind {
        var info = stat()
        guard lstat(path, &info) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .missing : .unreadable }
        switch info.st_mode & S_IFMT {
        case S_IFDIR: return .directory
        case S_IFLNK: return .symlink
        default: return .other
        }
    }

    /// Entry names of a directory opened with `O_NOFOLLOW | O_DIRECTORY`, so a swapped-in link isn't listed.
    fileprivate static func entries(of path: String) -> [String]? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0, let dir = fdopendir(fd) else {
            if fd >= 0 { close(fd) }
            return nil
        }
        defer { closedir(dir) }
        var names: [String] = []
        while let entry = readdir(dir) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { raw in
                String(decoding: raw.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            if name == "." || name == ".." || name.hasPrefix(".") { continue }
            names.append(name)
            if names.count > entryBudget { break }
        }
        return names
    }
}

import Foundation

/// A small JSON file of app data kept next to the recovery journal: 0600 inside the 0700 journal
/// directory, written through a finalized temporary sibling that atomically replaces the destination.
/// Loading fails closed: a symlink, another user's file, an unaccepted version, or content that doesn't
/// decode throws, so callers never treat it as empty and never overwrite it except when the user asks.
public enum AppDataFile {
    private struct Header: Decodable { let version: Int; let uid: UInt32? }

    /// nil when no file exists.
    public static func load<T: Decodable>(_ type: T.Type, from url: URL, versions: Set<Int>, decoder: JSONDecoder = JSONDecoder()) throws -> T? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid() else { throw CocoaError(.fileReadNoPermission) }
        let data = try Data(contentsOf: url)
        let header = try decoder.decode(Header.self, from: data)
        guard versions.contains(header.version), header.uid.map({ $0 == getuid() }) ?? true else { throw CocoaError(.fileReadCorruptFile) }
        return try decoder.decode(T.self, from: data)
    }

    /// The default finalization: restrict the temporary file to its owner before it replaces the destination.
    public static func finalizePermissions(_ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// All fallible steps finish on the temporary file, so a thrown error always leaves the destination's
    /// prior bytes in place; the rename is the replacement itself and never observes a partial write.
    public static func save(_ data: Data, to url: URL, finalize: (URL) throws -> Void = finalizePermissions) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard (try directory.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else { throw CocoaError(.fileWriteNoPermission) }
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFREG { throw CocoaError(.fileWriteNoPermission) }
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: temporary)
            try finalize(temporary)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        guard rename(temporary.path, url.path) == 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}

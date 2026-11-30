import Darwin
import Foundation

/// Replaces a small file through a fully written and flushed temporary sibling, then flushes the directory that
/// holds the rename. On macOS `fsync` hands data to the drive but the drive may still hold it in a volatile cache;
/// `fcntl(F_FULLFSYNC)` also asks the drive to flush that cache. A volume that refuses `F_FULLFSYNC` falls back
/// to `fsync`, as SQLite does. This narrows the window a power loss leaves; it cannot prove the bytes survived one.
public enum DurableFile {
    public enum Failure: Error, Equatable, LocalizedError {
        /// The destination exists and is not a regular file, such as a symbolic link or a directory.
        case notRegularFile
        case create(Int32), write(Int32), sync(Int32), rename(Int32)
        /// The new file is in place, but its directory entry could not be flushed.
        case directorySync(Int32)

        public var errorDescription: String? {
            switch self {
            case .notRegularFile: return "The file to replace is not a regular file. Nothing was written."
            case .create(let code), .write(let code): return "The file could not be written (\(String(cString: strerror(code))))."
            case .sync(let code): return "The file could not be synchronized to disk (\(String(cString: strerror(code))))."
            case .rename(let code): return "The file could not be replaced (\(String(cString: strerror(code))))."
            case .directorySync(let code): return "The folder could not be synchronized to disk (\(String(cString: strerror(code))))."
            }
        }
    }

    /// Writes `data` to a new owner-only temporary file next to `url`, lets `beforeReplace` finish it, flushes it,
    /// renames it over `url`, and flushes the directory. Every failure before the rename removes the temporary
    /// file and leaves `url` untouched; only `Failure.directorySync` is thrown after the replacement.
    public static func replace(_ url: URL, with data: Data, beforeReplace: (URL) throws -> Void = { _ in }) throws {
        let directory = url.deletingLastPathComponent()
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFREG { throw Failure.notRegularFile }
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.create(errno) }
        var descriptor: Int32? = fd
        do {
            guard fchmod(fd, 0o600) == 0 else { throw Failure.write(errno) }
            try writeAll(fd, data)
            try beforeReplace(temporary)
            guard flush(fd) else { throw Failure.sync(errno) }
            descriptor = nil
            guard close(fd) == 0 else { throw Failure.write(errno) }
            guard rename(temporary.path, url.path) == 0 else { throw Failure.rename(errno) }
        } catch {
            if let descriptor { close(descriptor) }
            unlink(temporary.path)
            throw error
        }
        let parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { throw Failure.directorySync(errno) }
        defer { close(parent) }
        guard flush(parent) else { throw Failure.directorySync(errno) }
    }

    /// `F_FULLFSYNC`, or `fsync` on a volume that refuses it. Shared with `RouteEditor.replace`.
    static func flush(_ fd: Int32) -> Bool {
        fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard var pointer = buffer.baseAddress else { return }
            var remaining = buffer.count
            while remaining > 0 {
                let written = Darwin.write(fd, pointer, remaining)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw Failure.write(errno)
                }
                remaining -= written
                pointer += written
            }
        }
    }
}

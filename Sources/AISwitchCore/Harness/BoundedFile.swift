import Darwin
import Foundation

/// One bounded read of a file AI Switch doesn't own (a harness settings or state file, a model server's manifest).
///
/// Opens once with `O_NOFOLLOW | O_NONBLOCK` so neither a symbolic link nor a FIFO with no writer can redirect or
/// block the open, requires a regular file by `fstat` on that same descriptor, clears `O_NONBLOCK`, and reads at
/// most `cap` bytes from it. A file larger than the cap is refused, never truncated. (Routing D15, accounts D1/D7/D12.)
public enum BoundedFile {
    public enum Failure: Error, Equatable, Sendable {
        case missing
        case symbolicLink
        case notRegularFile
        case tooLarge
        case unreadable(Int32)

        /// A short reason for a caption; never includes a path or file content.
        public var reason: String {
            switch self {
            case .missing: "Not found"
            case .symbolicLink: "A symbolic link; not followed"
            case .notRegularFile: "Not a regular file"
            case .tooLarge: "File too large"
            case .unreadable: "Couldn't be read"
            }
        }
    }

    public static func read(_ path: String, cap: Int) -> Result<Data, Failure> {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case ENOENT, ENOTDIR: return .failure(.missing)
            case ELOOP: return .failure(.symbolicLink)
            default: return .failure(.unreadable(errno))
            }
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return .failure(.unreadable(errno)) }
        guard info.st_mode & S_IFMT == S_IFREG else { return .failure(.notRegularFile) }
        guard info.st_size <= off_t(cap) else { return .failure(.tooLarge) }
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) == 0 else { return .failure(.unreadable(errno)) }

        // Read up to cap + 1 bytes: a file that grew past the cap after fstat is still refused.
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count <= cap {
            let want = min(buffer.count, cap + 1 - data.count)
            let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, want) }
            if n < 0 {
                if errno == EINTR { continue }
                return .failure(.unreadable(errno))
            }
            if n == 0 { break }
            data.append(buffer, count: n)
        }
        guard data.count <= cap else { return .failure(.tooLarge) }
        return .success(data)
    }
}

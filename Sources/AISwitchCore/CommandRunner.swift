import Darwin
import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String
    public let error: String
}

public enum ControlError: LocalizedError {
    case message(String)
    public var errorDescription: String? {
        switch self { case .message(let value): return value }
    }
}

/// Bounded subprocess execution. Call from a worker, never from the UI executor.
public enum CommandRunner {
    public static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval = 5) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        let group = DispatchGroup()
        let output = BoundedOutput(), error = BoundedOutput()
        for (pipe, buffer) in [(stdout, output), (stderr, error)] {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                defer { group.leave() }
                while let data = try? pipe.fileHandleForReading.read(upToCount: 8192), !data.isEmpty {
                    buffer.append(data)
                }
            }
        }
        if ended.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if ended.wait(timeout: .now() + 1) == .timedOut {
                // This is our still-owned child, not a PID taken from a system snapshot.
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                _ = ended.wait(timeout: .now() + 1)
            }
            throw ControlError.message("\((tool as NSString).lastPathComponent) timed out. Refresh before trying again.")
        }
        guard group.wait(timeout: .now() + 1) == .success else {
            throw ControlError.message("Command output did not close.")
        }
        return CommandResult(status: process.terminationStatus, output: output.text, error: error.text)
    }
}

private final class BoundedOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(chunk.prefix(max(0, 1_048_576 - data.count)))
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

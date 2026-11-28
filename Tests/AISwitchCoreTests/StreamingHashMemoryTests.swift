@testable import AISwitchCore
import CryptoKit
import Darwin
import XCTest

/// Chunked hashing must release each chunk as it goes. On a background thread nothing drains the autorelease
/// pool until the work ends, so without a per-chunk pool every 1 MiB read stays allocated: hashing the coding
/// agents at launch peaked at about 2.3 GB of footprint on the qualification Mac.
final class StreamingHashMemoryTests: XCTestCase {
    static let fileSize = 192 * 1_048_576

    var file: URL!

    override func setUpWithError() throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("hash-\(UUID().uuidString).bin")
        let chunk = Data(repeating: 0xA5, count: 1_048_576)
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        for _ in 0..<(Self.fileSize / chunk.count) { try handle.write(contentsOf: chunk) }
        try handle.close()
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: file) }

    static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : -1
    }

    /// Runs `work` on a plain thread with no enclosing autorelease pool and returns the footprint growth measured
    /// before that thread ends.
    static func growth(_ work: @escaping @Sendable () -> Void) -> Int64 {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var delta: Int64 = 0
        let thread = Thread {
            let before = footprint()
            work()
            delta = footprint() - before
            done.signal()
        }
        thread.start()
        done.wait()
        return delta
    }

    func testHarnessHashReleasesChunksAsItReads() throws {
        let path = file.path
        nonisolated(unsafe) var hash: String?
        let delta = Self.growth { hash = HarnessEvidence.sha256(path) }
        XCTAssertNotNil(hash)
        XCTAssertLessThan(delta, 48 * 1_048_576, "Footprint grew \(delta / 1_048_576) MiB while hashing \(Self.fileSize / 1_048_576) MiB")
    }

    func testModelVerificationReleasesChunksAsItReads() throws {
        var hasher = SHA256()
        let chunk = Data(repeating: 0xA5, count: 1_048_576)
        for _ in 0..<(Self.fileSize / chunk.count) { hasher.update(data: chunk) }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let json = #"{"name":"weights.bin","size":\#(Self.fileSize),"digest":"\#(digest)","algorithm":"sha256"}"#
        let artifact = try JSONDecoder().decode(ModelArtifact.self, from: Data(json.utf8))
        let url = file!
        nonisolated(unsafe) var failure: Error?
        let delta = Self.growth { do { try ModelValidation.verify(url, artifact: artifact) } catch { failure = error } }
        XCTAssertNil(failure)
        XCTAssertLessThan(delta, 48 * 1_048_576, "Footprint grew \(delta / 1_048_576) MiB while verifying \(Self.fileSize / 1_048_576) MiB")
    }
}

import AISwitchCore
import Dispatch
import Foundation
import XCTest

final class MeasurementTests: XCTestCase {
    func testSnapshotCaptureWithoutSystemFootprints() throws {
        try requireMeasurements()
        for sample in 1...20 {
            let started = DispatchTime.now().uptimeNanoseconds
            _ = SystemSnapshot.capture(systemFootprints: false)
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
            try record(test: #function, sample: sample, seconds: seconds)
            XCTAssertGreaterThan(seconds, 0)
        }
    }

    func testSnapshotCaptureWithSystemFootprints() throws {
        try requireMeasurements()
        for sample in 1...5 {
            let started = DispatchTime.now().uptimeNanoseconds
            _ = SystemSnapshot.capture(systemFootprints: true)
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
            try record(test: #function, sample: sample, seconds: seconds)
            XCTAssertGreaterThan(seconds, 0)
        }
    }

    private func requireMeasurements() throws {
        guard ProcessInfo.processInfo.environment["AISWITCH_MEASURE"] == "1" else {
            throw XCTSkip("Set AISWITCH_MEASURE=1 to run measurement tests")
        }
    }

    private func record(test: String, sample: Int, seconds: Double) throws {
        guard let path = ProcessInfo.processInfo.environment["AISWITCH_MEASURE_OUT"] else { return }
        let output = URL(fileURLWithPath: path)
        if !FileManager.default.fileExists(atPath: output.path) {
            guard FileManager.default.createFile(atPath: output.path, contents: nil) else {
                throw MeasurementError.outputFileCouldNotBeCreated
            }
        }
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let row = "\(test),\(timestamp),\(sample),\(seconds)\n"
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(row.utf8))
    }
}

private enum MeasurementError: Error {
    case outputFileCouldNotBeCreated
}

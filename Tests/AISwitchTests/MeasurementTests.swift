@testable import AISwitch
import Dispatch
import Foundation
import XCTest

@MainActor
final class MeasurementTests: XCTestCase {
    func testPresetPublishRemoveCycles() async throws {
        try requireMeasurements()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }

        for sample in 1...50 {
            let started = DispatchTime.now().uptimeNanoseconds
            guard model.savePreset(named: "Measurement"), let preset = model.savedPresets.first else {
                throw MeasurementError.presetPublishFailed
            }
            model.removePreset(preset)
            guard model.savedPresets.isEmpty else { throw MeasurementError.presetRemovalFailed }
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
            try record(test: #function, sample: sample, seconds: seconds)
            XCTAssertGreaterThan(seconds, 0)
        }
    }

    func testRefreshRoundTrips() async throws {
        try requireMeasurements()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }

        for sample in 1...10 {
            let started = DispatchTime.now().uptimeNanoseconds
            model.refresh()
            try await wait { !model.refreshing }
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

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(30)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        guard condition() else { throw MeasurementError.operationDidNotSettle }
    }
}

private enum MeasurementError: Error {
    case operationDidNotSettle
    case outputFileCouldNotBeCreated
    case presetPublishFailed
    case presetRemovalFailed
}

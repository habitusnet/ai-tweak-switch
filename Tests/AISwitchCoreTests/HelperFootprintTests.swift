@testable import AISwitchCore
import Foundation
import XCTest

/// Helper memory is sampled with top(1) on demand; periodic snapshots keep the last sample for the same process.
final class HelperFootprintTests: XCTestCase {
    private func identity(_ started: UInt64) -> ProcessIdentity { ProcessIdentity(uid: 0, startedSeconds: started, startedMicroseconds: 0) }
    private func process(_ pid: pid_t, _ footprint: UInt64?, started: UInt64 = 1) -> ProcInfo {
        ProcInfo(pid: pid, name: "helper\(pid)", feature: Catalog.feature(of: "siriknowledged") ?? .siri, footprint: footprint, identity: identity(started))
    }
    private func snapshot(_ date: TimeInterval, _ processes: [ProcInfo], sampled: Bool) -> SystemSnapshot {
        var value = SystemSnapshot(date: Date(timeIntervalSince1970: date), processes: processes, siri: nil, intelligence: nil, pressure: .normal,
                                   physicalMemory: 1, appFootprint: nil, systemFootprints: sampled)
        value.helperFootprintsDate = sampled ? value.date : nil
        return value
    }

    func testUnsampledSnapshotKeepsTheLastHelperSampleAndItsTime() {
        let previous = snapshot(100, [process(10, 300), process(11, 50)], sampled: true)
        let merged = snapshot(105, [process(10, nil), process(11, 60), process(12, nil)], sampled: false).carryingHelperFootprints(from: previous)
        XCTAssertEqual(merged.processes.first { $0.pid == 10 }?.footprint, 300, "same process: last helper sample kept")
        XCTAssertEqual(merged.processes.first { $0.pid == 11 }?.footprint, 60, "a fresh reading wins")
        XCTAssertNil(merged.processes.first { $0.pid == 12 }?.footprint, "never sampled stays unmeasured")
        XCTAssertTrue(merged.systemFootprints)
        XCTAssertEqual(merged.helperFootprintsDate, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(merged.date, Date(timeIntervalSince1970: 105))
    }

    func testReusedPidDoesNotInheritAnotherProcessesFootprint() {
        let previous = snapshot(100, [process(10, 300, started: 1)], sampled: true)
        let merged = snapshot(105, [process(10, nil, started: 2)], sampled: false).carryingHelperFootprints(from: previous)
        XCTAssertNil(merged.processes[0].footprint)
    }

    func testNothingToCarryLeavesTheSnapshotUnsampled() {
        let merged = snapshot(105, [process(10, nil)], sampled: false).carryingHelperFootprints(from: nil)
        XCTAssertFalse(merged.systemFootprints)
        XCTAssertNil(merged.helperFootprintsDate)
    }

    func testSampledCaptureRecordsItsHelperSampleTime() {
        let fresh = snapshot(100, [process(10, 300)], sampled: true)
        XCTAssertEqual(fresh.carryingHelperFootprints(from: snapshot(50, [process(10, 1)], sampled: true)).helperFootprintsDate,
                       Date(timeIntervalSince1970: 100), "a sampled snapshot is not overwritten by an older one")
    }
}

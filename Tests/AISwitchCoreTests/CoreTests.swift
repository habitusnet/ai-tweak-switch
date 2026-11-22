import AISwitchCore
import Darwin
import XCTest

final class CoreTests: XCTestCase {
    func testCatalogGroupsAndReclaimableAreKnown() {
        XCTAssertEqual(Catalog.feature(of: "TGOnDeviceInferenceProviderService"), .intelligence)
        XCTAssertEqual(Catalog.feature(of: "Siri AI"), .intelligence)
        XCTAssertEqual(Catalog.feature(of: "siriactionsd"), .siri)
        XCTAssertNil(Catalog.feature(of: "Finder"))
        // every reclaimable helper is one the panel shows; nothing outside the catalog is ever signalled
        XCTAssertTrue(Catalog.reclaimable.allSatisfy { Catalog.feature(of: $0) != nil })
        XCTAssertFalse(Catalog.reclaimable.contains("modelmanagerd"))
        XCTAssertFalse(Catalog.reclaimable.contains("Siri"))
    }

    func testMacOS27_2AdditionsAreShownButNeverReclaimable() {
        let intelligence = ["modelcatalogd", "ModelCatalogAgent", "privatecloudcomputed", "intelligenceplatformd",
                            "visualintelligenced", "imageplaygroundd", "knowledge-agent"]
        for name in intelligence { XCTAssertEqual(Catalog.feature(of: name), .intelligence, name) }
        XCTAssertEqual(Catalog.feature(of: "siriappintentsd"), .siri)
        for name in intelligence + ["siriappintentsd"] { XCTAssertFalse(Catalog.reclaimable.contains(name), name) }
    }

    func testOptInReadsOnlyNumericFeatureKeys() {
        XCTAssertEqual(SystemSettings.intelligenceOptedIn(
            ["107146490": NSNumber(value: 1), "auto_opt_in": NSNumber(value: 1)]), true)
        XCTAssertEqual(SystemSettings.intelligenceOptedIn(
            ["107146490": NSNumber(value: 0), "auto_opt_in": NSNumber(value: 1)]), false)
        XCTAssertNil(SystemSettings.intelligenceOptedIn(["auto_opt_in": NSNumber(value: 1)]))
        XCTAssertNil(SystemSettings.intelligenceOptedIn([:]))
        XCTAssertNil(SystemSettings.intelligenceOptedIn(["": NSNumber(value: 1)]))
        // A feature key that is not a number makes the reading Unknown rather than dropping it.
        XCTAssertNil(SystemSettings.intelligenceOptedIn(["123": NSNumber(value: 0), "456": "x"]))
        XCTAssertNil(SystemSettings.intelligenceOptedIn(["123": NSNumber(value: 1), "456": "x"]))
    }

    func testGuardWarnsWhenOnAndNotifiesOncePerOS() {
        XCTAssertTrue(Guard.shouldWarn(keepOff: true, optedIn: true))
        XCTAssertFalse(Guard.shouldWarn(keepOff: false, optedIn: true))
        XCTAssertFalse(Guard.shouldWarn(keepOff: true, optedIn: nil))
        XCTAssertTrue(Guard.shouldNotify(keepOff: true, optedIn: true, os: "27.1.0", lastNotifiedOS: "27.0.1"))
        XCTAssertFalse(Guard.shouldNotify(keepOff: true, optedIn: true, os: "27.1.0", lastNotifiedOS: "27.1.0"))
    }

    func testTopOutputParses() {
        let out = "Processes: 700 total\nPID    MEM  \n42566  9808K\n16202  137M+\n7670   1.5G \n"
        XCTAssertEqual(ProcessProbe.parseTop(out), [42566: 9808 * 1024, 16202: 137 * 1_048_576,
                                                     7670: UInt64(1.5 * 1_073_741_824)])
        XCTAssertNil(ProcessProbe.parseSize("12Q"))
        XCTAssertEqual(ProcessProbe.adminKillCommand([7670, 16202]), "/bin/kill -TERM 7670 16202")
    }

    func testProbeReadsOwnProcess() {
        let me = getpid()
        XCTAssertTrue(ProcessProbe.allPids().contains(me))
        XCTAssertNotNil(ProcessProbe.executableName(me))
        XCTAssertGreaterThan(ProcessProbe.footprint(me) ?? 0, 0)
    }

    // Live check against this Mac: skipped when no catalogued process is running.
    func testSnapshotSeesLiveCataloguedProcesses() throws {
        let snap = ProcessProbe.snapshot()
        try XCTSkipIf(snap.isEmpty, "no Siri or Apple Intelligence process running")
        XCTAssertTrue(snap.allSatisfy { $0.pid > 0 && Catalog.feature(of: $0.name) != nil })
        // Cross-user memory may legitimately be unavailable on a supported system.
        for p in snap { print("live:", p.feature.rawValue, p.name, p.footprint?.megabytes ?? "-") }
    }

    func testModelFolderNamesResolveToReadableNames() {
        let folder = "mlx-community--SmolLM2-135M-Instruct-8bit--0f0d9b8218915bc34d401e1a340b8c049d300d5e"
        XCTAssertEqual(ModelDescriptor.displayName(forFolder: folder), "SmolLM2 · 135M")
        XCTAssertEqual(ModelDescriptor.displayName(forFolder: "org--Other-Model--" + String(repeating: "a", count: 40)), "org--Other-Model")
        XCTAssertEqual(ModelDescriptor.displayName(forFolder: "my-model"), "my-model")
        XCTAssertEqual(ModelDescriptor.readableTitle("Load \(folder)"), "Load SmolLM2 · 135M")
        XCTAssertEqual(ModelDescriptor.readableTitle("Local generation · org--Other--" + String(repeating: "b", count: 40)), "Local generation · org--Other")
    }
}

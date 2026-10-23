import AISwitchCore
import Foundation
import XCTest

final class ExposureMapTests: XCTestCase {
    // Shape observed on macOS 27.0.1; account identifiers replaced.
    private let waitlist = #"[{"value":{"status":"notYetQueued","ticket":"","featureIDs":["ai.enhanced-siri"]},"fetched":813759295.9,"dirty":false,"bootSessionID":"X","altDSID":"Y"}]"#

    func testBetaStatusReadsOnlyTheSiriFeature() {
        XCTAssertEqual(ExposureReader.betaStatus(waitlist: Data(waitlist.utf8)), "notYetQueued")
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data(#"[{"value":{"status":"x","featureIDs":["other"]}}]"#.utf8)))
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data("not json".utf8)))
        XCTAssertEqual(ExposureReader.betaLabel("notYetQueued", installed: true), "Available, not joined")
        XCTAssertEqual(ExposureReader.betaLabel("somethingNew", installed: true), "Observed status: somethingNew")
        XCTAssertEqual(ExposureReader.betaLabel(nil, installed: false), "Unknown")
    }

    func testProvidersReadFeaturesAndEnablement() throws {
        let list: [[String: Any]] = [["providerID": "p", "name": "ChatGPT", "appBundleID": "com.openai.chat",
                                      "agentIntentSupportedFeatures": ["features": ["writingTools", "shortcuts"]]]]
        let data = try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
        let settings: [String: Any] = ["externalProviders": data, "selectedLLMId": "com.apple.openai.chatgpt",
                                       "siriExtensionProvidersMetricsSnapshot": [["isEnabled": false, "isInstalled": true, "providerName": "ChatGPT"]]]
        let providers = try XCTUnwrap(ExposureReader.providers(settings: settings))
        XCTAssertEqual(providers, [.init(name: "ChatGPT", appBundleID: "com.openai.chat", features: ["writingTools", "shortcuts"], enabled: false)])
        XCTAssertNil(ExposureReader.providers(settings: nil))
        XCTAssertEqual(ExposureReader.providers(settings: [:]), [])
    }

    func testDataReachUsesInstalledExtensionsOnly() {
        XCTAssertEqual(ExposureReader.dataReach(installedExtensions: ["SiriPhotosAppIntentsExtension.appex", "SiriMessagesAppIntentsExtension.appex", "Other.appex"]),
                       ["Messages", "Photos"])
    }

    func testChangesAgainstReviewedBaseline() throws {
        var state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: "notYetQueued", siriAIAppInstalled: true,
                                  providers: [], siriDataReach: ["Photos"], hiddenFromSiriSuggestions: [])
        let baseline = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        XCTAssertEqual(ExposureChange.between(baseline: baseline.rows, current: baseline.rows), [])

        state.siri = false
        state.providers = [.init(name: "ChatGPT", appBundleID: nil, features: ["writingTools"], enabled: true)]
        let current = ExposureBaseline(reviewed: Date(), osVersion: "27.1", state: state).rows
        let changes = ExposureChange.between(baseline: baseline.rows, current: current)
        XCTAssertTrue(changes.contains(.init(kind: .changed, label: "Siri", before: "On", after: "Off")))
        XCTAssertTrue(changes.contains(.init(kind: .added, label: "ChatGPT extension", before: nil, after: "Enabled")))
        XCTAssertTrue(changes.contains(.init(kind: .changed, label: "Outside AI providers", before: "None", after: "ChatGPT")))
    }

    func testUnreadableSourcesStayUnknown() {
        let state = ExposureState(appleIntelligence: nil, siri: nil, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: nil, siriDataReach: [], hiddenFromSiriSuggestions: nil)
        let values = Dictionary(uniqueKeysWithValues: state.observations.map { ($0.label, $0.value) })
        XCTAssertEqual(values["Apple Intelligence"], "Unknown")
        XCTAssertEqual(values["Outside AI providers"], "Unknown")
        XCTAssertEqual(values["Apps hidden from Siri suggestions"], "Unknown")
    }

    func testBaselineRoundTripsAndRejectsCorruptFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertNil(try ExposureBaseline.load(from: directory))
        let state = ExposureState(appleIntelligence: false, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
        let baseline = ExposureBaseline(reviewed: Date(timeIntervalSince1970: 1_800_000_000), osVersion: "27.0.1", state: state)
        try baseline.save(to: directory)
        XCTAssertEqual(try ExposureBaseline.load(from: directory), baseline)
        let mode = try FileManager.default.attributesOfItem(atPath: ExposureBaseline.fileURL(in: directory).path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        try Data("{".utf8).write(to: ExposureBaseline.fileURL(in: directory))
        XCTAssertThrowsError(try ExposureBaseline.load(from: directory))
    }

    func testLiveCaptureOnThisMac() {
        let state = ExposureReader.capture(siri: SystemSettings.siriEnabled(), appleIntelligence: nil)
        for row in state.observations { print("EXPOSURE \(row.label): \(row.value)") }
        XCTAssertFalse(state.observations.isEmpty)
    }

    func testOnlyForcedFalseRestrictionsCountAsProfileBlocks() {
        let readings: [String: (Any?, Bool)] = [
            "allowWritingTools": (false, true),      // blocked by a profile
            "allowGenmoji": (false, false),          // unmanaged value: not a profile block
            "allowImagePlayground": (true, true),    // managed but allowed
            "allowAssistant": (false, true),
        ]
        let blocked = ExposureReader.blocked { key in
            let reading = readings[key] ?? (nil, false)
            return (reading.0, reading.1)
        }
        XCTAssertEqual(blocked, ["Siri", "Writing Tools"])
        let state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [], blockedByProfile: blocked)
        XCTAssertEqual(state.observations.first { $0.label == "Blocked by a configuration profile" }?.value, "Siri, Writing Tools")
    }

    func testRowsFirstObservedAsNoneAreNotChanges() {
        let baseline = [ExposureBaseline.Row(label: "Siri", value: "On")]
        let current = baseline + [ExposureBaseline.Row(label: "Blocked by a configuration profile", value: "None")]
        XCTAssertEqual(ExposureChange.between(baseline: baseline, current: current), [])
        let blocked = baseline + [ExposureBaseline.Row(label: "Blocked by a configuration profile", value: "Writing Tools")]
        XCTAssertEqual(ExposureChange.between(baseline: baseline, current: blocked).map(\.kind), [.added])
        XCTAssertEqual(ExposureChange.between(baseline: current, current: baseline), [])
    }

    func testSectionsGroupProvidersAndKeepUnknownEnabledStateVisible() {
        let state = ExposureState(appleIntelligence: nil, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [.init(name: "ChatGPT", appBundleID: nil, features: [], enabled: nil)],
                                  siriDataReach: ["Photos"], hiddenFromSiriSuggestions: nil)
        XCTAssertEqual(state.sections.map(\.id), [.apple, .providers, .siriReach])
        let providers = state.sections[1].rows
        XCTAssertEqual(providers.map(\.label), ["Outside AI providers", "ChatGPT extension"])
        XCTAssertEqual(providers.map(\.nested), [false, true])
        XCTAssertEqual(providers[1].value, "Installed; enabled state Unknown")
        XCTAssertEqual(state.sections[2].rows.first?.label, "Siri", "Siri sits with what it can reach")
        XCTAssertEqual(state.observations.map(\.label), state.sections.flatMap(\.rows).map(\.label))
    }

    func testMalformedReaderInputIsUnknownNotDropped() throws {
        // Waitlist: an entry that does not decode could be the Siri AI record.
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data(#"[{"value":"x"},{"value":{"status":"notYetQueued","featureIDs":["ai.enhanced-siri"]}}]"#.utf8)))
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data(#"[{"value":{"status":"x","featureIDs":"ai.enhanced-siri"}}]"#.utf8)))
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data(#"[{"value":{"status":7,"featureIDs":["ai.enhanced-siri"]}}]"#.utf8)))
        XCTAssertNil(ExposureReader.betaStatus(waitlist: Data("[]".utf8)), "No record stays Unknown")

        func settings(_ list: [[String: Any]], snapshot: Any? = nil) throws -> [String: Any] {
            var settings: [String: Any] = ["externalProviders": try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)]
            settings["siriExtensionProvidersMetricsSnapshot"] = snapshot
            return settings
        }
        let good: [String: Any] = ["name": "ChatGPT", "agentIntentSupportedFeatures": ["features": ["writingTools"]]]
        XCTAssertNil(ExposureReader.providers(settings: try settings([good, ["appBundleID": "x"]])), "A provider without a name")
        XCTAssertNil(ExposureReader.providers(settings: try settings([good.merging(["appBundleID": 3]) { $1 }])))
        XCTAssertNil(ExposureReader.providers(settings: try settings([good.merging(["agentIntentSupportedFeatures": ["features": "x"]]) { $1 }])))
        XCTAssertNil(ExposureReader.providers(settings: try settings([good], snapshot: "x")))
        XCTAssertNil(ExposureReader.providers(settings: try settings([good], snapshot: [["isEnabled": true]])))
        XCTAssertNil(ExposureReader.providers(settings: try settings([good], snapshot: [["providerName": "ChatGPT", "isEnabled": "yes"]])))
        XCTAssertNil(ExposureReader.providers(settings: ["externalProviders": "x"]))
        XCTAssertNil(ExposureReader.providers(settings: ["selectedLLMId": "x"]), "A non-empty domain without the list stays Unknown")
        // A provider whose record lists no features has Unknown features, not none.
        let bare = try XCTUnwrap(ExposureReader.providers(settings: try settings([["name": "ChatGPT"]])))
        XCTAssertEqual(bare, [.init(name: "ChatGPT", appBundleID: nil, features: nil, enabled: nil)])
        let state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: bare, siriDataReach: [], hiddenFromSiriSuggestions: [])
        XCTAssertEqual(state.observations.first { $0.label == "ChatGPT can be used in" }?.value, "Unknown")

        // Profile restrictions: a forced value that is not a Boolean.
        XCTAssertNil(ExposureReader.blocked { $0 == "allowGenmoji" ? ("false", true) : (nil, false) })
        XCTAssertNil(ExposureReader.blocked { $0 == "allowGenmoji" ? (NSNumber(value: 2), true) : (nil, false) })
        XCTAssertEqual(ExposureReader.blocked { $0 == "allowGenmoji" ? ("false", false) : (nil, false) }, [], "Unmanaged values never count")
        XCTAssertEqual(ExposureReader.blocked { _ in (nil, false) }, [])
        let unknown = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                    providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [], blockedByProfile: nil)
        XCTAssertEqual(unknown.observations.first { $0.label == "Blocked by a configuration profile" }?.value, "Unknown")
    }

    func testEveryVersion1LabelMapsToItsReader() {
        // Every label build 11 could save, including the label it renamed.
        let v1: [(String, ExposureReaderID)] = [
            ("Apple Intelligence", .appleIntelligence), ("Siri AI (Beta)", .siriAIBeta),
            ("Blocked by a configuration profile", .profileRestrictions), ("Outside AI providers", .providers),
            ("ChatGPT extension", .providers), ("ChatGPT can be used in", .providers), ("Siri", .siri),
            ("Siri actions installed for", .siriActions), ("Siri can act on", .siriActions),
            ("Apps hidden from Siri suggestions", .hiddenFromSuggestions),
        ]
        for (label, reader) in v1 { XCTAssertEqual(ExposureReaderID.v1(label: label), reader, label) }
        XCTAssertNil(ExposureReaderID.v1(label: "Something new"))

        let state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [.init(name: "ChatGPT", appBundleID: nil, features: ["writingTools"], enabled: true)],
                                  siriDataReach: ["Photos"], hiddenFromSiriSuggestions: [])
        for row in state.sections.flatMap(\.rows) { XCTAssertEqual(ExposureReaderID.v1(label: row.label), row.readerID, row.label) }
        XCTAssertEqual(Set(state.sections.flatMap(\.rows).map(\.readerID)), Set(ExposureReaderID.allCases))
    }

    func testRenamedLabelsInSavedBaselineAreNotReportedAsChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [], siriDataReach: ["Photos"], hiddenFromSiriSuggestions: [])
        let current = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        try current.save(to: directory)
        // Rewrite the saved file with the label an earlier version used.
        let url = ExposureBaseline.fileURL(in: directory)
        let old = try String(contentsOf: url, encoding: .utf8).replacingOccurrences(of: "Siri actions installed for", with: "Siri can act on")
        try old.write(to: url, atomically: true, encoding: .utf8)
        let loaded = try XCTUnwrap(try ExposureBaseline.load(from: directory))
        XCTAssertEqual(ExposureChange.between(baseline: loaded.rows, current: current.rows), [])
    }
}

final class MemoryCompositionTests: XCTestCase {
    func testCopiesMergeAndUnmeasuredCopiesAreNotZero() {
        let processes = [
            ProcInfo(pid: 1, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: 200),
            ProcInfo(pid: 2, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: 300),
            ProcInfo(pid: 3, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: nil),
            ProcInfo(pid: 4, name: "modelmanagerd", feature: .intelligence, footprint: 400),
            ProcInfo(pid: 5, name: "siriactionsd", feature: .siri, footprint: 50),
        ]
        let groups = MemoryComposition.groups(processes)
        XCTAssertEqual(groups.map(\.name), ["TGOnDeviceInferenceProviderService", "modelmanagerd", "siriactionsd"])
        XCTAssertEqual(groups[0].count, 3)
        XCTAssertEqual(groups[0].bytes, 500)
        XCTAssertEqual(groups[0].unmeasured, 1)
        XCTAssertTrue(groups[0].reclaimable)
        XCTAssertFalse(groups[1].reclaimable, "State-owning daemons are never reclaimable")
    }

    func testMemoryInUseIsWithinPhysicalMemory() throws {
        let used = try XCTUnwrap(MemoryComposition.inUse())
        XCTAssertGreaterThan(used, 0)
        XCTAssertLessThanOrEqual(used, ProcessInfo.processInfo.physicalMemory)
    }
}

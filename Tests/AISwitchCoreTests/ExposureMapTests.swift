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

    func testLiveAssetWalkOnThisMac() throws {
        let names = try XCTUnwrap(ExposureReader.assetFolders())
        let start = Date()
        let sizes = ExposureReader.measureAssetFolders(names)
        print("ASSETS \(names.count) folders, \(sizes.measuredBytes) bytes measured, \(sizes.unmeasured) can't be measured, \(Date().timeIntervalSince(start)) s")
        for folder in sizes.folders where folder.bytes == nil { print("ASSETS unmeasured \(folder.name)") }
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
        XCTAssertEqual(state.observations.first { $0.label == "Restricted by a configuration profile" }?.value, "Siri, Writing Tools")
        // No forced restriction is stored as "None"; the display wording is the view's.
        let none = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                 providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [], blockedByProfile: [])
        XCTAssertEqual(ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: none).rows.first { $0.label == "Restricted by a configuration profile" }?.value, "None")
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
        XCTAssertEqual(state.sections.map(\.id), [.apple, .providers, .siriReach, .moreSettings])
        let providers = state.sections[1].rows
        XCTAssertEqual(providers.map(\.label), ["Outside AI providers", "ChatGPT extension"])
        XCTAssertEqual(providers.map(\.nested), [false, true])
        XCTAssertEqual(providers[1].value, "Installed; enabled state Unknown")
        XCTAssertEqual(state.sections[2].rows.first?.label, "Siri", "Siri sits with what it can reach")
        XCTAssertEqual(state.observations.map(\.label), state.sections.flatMap(\.rows).filter(\.isCompared).map(\.label))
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
        XCTAssertEqual(unknown.observations.first { $0.label == "Restricted by a configuration profile" }?.value, "Unknown")

        // Booleans: only exact 0 or 1 numbers count; a fraction is not a Boolean preference.
        func forcedGenmoji(_ value: Any) -> [String]? { ExposureReader.blocked { $0 == "allowGenmoji" ? (value, true) : (nil, false) } }
        XCTAssertNil(forcedGenmoji(NSNumber(value: 0.5)), "0.5 must not read as allowed")
        XCTAssertNil(forcedGenmoji(NSNumber(value: 1.5)))
        XCTAssertEqual(forcedGenmoji(NSNumber(value: 1.0)), [], "1.0 is allowed")
        XCTAssertEqual(forcedGenmoji(NSNumber(value: 0)), ["Genmoji"])
    }

    private static let version1Readers: Set<ExposureReaderID> = [.appleIntelligence, .siriAIBeta, .profileRestrictions, .providers,
                                                                .siri, .siriActions, .hiddenFromSuggestions]

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    /// The build-11 fixture's observation as build 12 reads it on the same Mac.
    private var fixtureState: ExposureState {
        ExposureState(appleIntelligence: nil, siri: true, siriAIBeta: "notYetQueued", siriAIAppInstalled: true,
                      providers: [.init(name: "Example AI", appBundleID: nil, features: ["systemAssistant", "writingTools"], enabled: false)],
                      siriDataReach: ["Messages", "Photos"], hiddenFromSiriSuggestions: [])
    }

    func testV1BaselineLoadsAsV2WithNoBuildAndNoSuppression() throws {
        let directory = temporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = try XCTUnwrap(Bundle.module.url(forResource: "exposure-baseline-v1", withExtension: "json", subdirectory: "Fixtures"))
        try FileManager.default.copyItem(at: fixture, to: ExposureBaseline.fileURL(in: directory))
        let loaded = try XCTUnwrap(try ExposureBaseline.load(from: directory))
        XCTAssertEqual(loaded.version, 1)
        XCTAssertNil(loaded.osBuild)
        XCTAssertNil(loaded.uid)
        XCTAssertEqual(loaded.readers, Self.version1Readers, "Every reader build 11 had is compared")
        XCTAssertEqual(ExposureChange.between(loaded, current: fixtureState.rows), [], "The upgrade adds nothing")
        XCTAssertEqual(ExposureChange.uncompared(loaded, current: fixtureState.rows), [.dictation, .siriDataSharing, .downloadOverrides, .removeMacAIMarker, .privacyRestrictions],
                       "Readers added since build 11 wait for a review; settings AI Switch can't read never do")

        // Mark as Reviewed rewrites it as version 2 with the build and the readers.
        let reviewed = ExposureBaseline(reviewed: Date(timeIntervalSince1970: 1_800_000_000), osVersion: "27.0.1", osBuild: "26A434", state: fixtureState)
        try reviewed.save(to: directory)
        let reloaded = try XCTUnwrap(try ExposureBaseline.load(from: directory))
        XCTAssertEqual(reloaded, reviewed)
        XCTAssertEqual(reloaded.version, 2)
        XCTAssertEqual(reloaded.osBuild, "26A434")
        XCTAssertEqual(reloaded.uid, getuid())
    }

    func testFutureBaselineVersionFailsClosed() throws {
        let directory = temporaryDirectory()
        try ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: fixtureState).save(to: directory)
        let url = ExposureBaseline.fileURL(in: directory)
        let future = try String(contentsOf: url, encoding: .utf8).replacingOccurrences(of: #""version" : 2"#, with: #""version" : 3"#)
        XCTAssertNotEqual(future, try String(contentsOf: url, encoding: .utf8))
        try future.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ExposureBaseline.load(from: directory))
    }

    func testNewReaderRowsAreSuppressedButNewProviderRowsAreReported() throws {
        var state = fixtureState
        state.providers = []
        state.hiddenFromSiriSuggestions = ["com.example.notes"]
        // A review from a build that had no suggestions reader, saved before any provider was installed.
        let directory = temporaryDirectory()
        try ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state).save(to: directory)
        let url = ExposureBaseline.fileURL(in: directory)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["readers"] = (json["readers"] as? [String] ?? []).filter { $0 != ExposureReaderID.hiddenFromSuggestions.rawValue } + ["someFutureReader"]
        json["rows"] = (json["rows"] as? [[String: String]] ?? []).filter { $0["label"] != "Apps hidden from Siri suggestions" }
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let baseline = try XCTUnwrap(try ExposureBaseline.load(from: directory), "An unknown reader ID is ignored, not a load failure")

        state.providers = [.init(name: "Example AI", appBundleID: nil, features: ["writingTools"], enabled: true)]
        let changes = ExposureChange.between(baseline, current: state.rows)
        XCTAssertFalse(changes.contains { $0.label == "Apps hidden from Siri suggestions" }, "A new reader is not a change on this Mac")
        XCTAssertTrue(changes.contains(.init(kind: .added, label: "Example AI extension", before: nil, after: "Enabled")))
        XCTAssertTrue(changes.contains(.init(kind: .added, label: "Example AI can be used in", before: nil, after: "Writing Tools")))
        XCTAssertEqual(ExposureChange.uncompared(baseline, current: state.rows), [.hiddenFromSuggestions])
    }

    func testAppDataFileRejectsUIDMismatchAndCorruption() throws {
        let directory = temporaryDirectory()
        let url = directory.appendingPathComponent("data.json")
        XCTAssertNil(try AppDataFile.load([String: Int].self, from: url, versions: [1]))
        try AppDataFile.save(Data(#"{"version":1,"uid":\#(getuid())}"#.utf8), to: url)
        XCTAssertEqual(try AppDataFile.load([String: UInt32].self, from: url, versions: [1])?["version"], 1)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)

        try Data(#"{"version":1,"uid":\#(getuid() + 1)}"#.utf8).write(to: url)
        XCTAssertThrowsError(try AppDataFile.load([String: UInt32].self, from: url, versions: [1]), "Another user's data")
        try Data(#"{"version":2,"uid":\#(getuid())}"#.utf8).write(to: url)
        XCTAssertThrowsError(try AppDataFile.load([String: UInt32].self, from: url, versions: [1]), "An unaccepted version")
        try Data("{".utf8).write(to: url)
        XCTAssertThrowsError(try AppDataFile.load([String: UInt32].self, from: url, versions: [1]), "Corrupt content")

        let target = directory.appendingPathComponent("target.json")
        try Data(#"{"version":1}"#.utf8).write(to: target)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        XCTAssertThrowsError(try AppDataFile.load([String: Int].self, from: url, versions: [1]), "A symlink is never followed")
        XCTAssertThrowsError(try AppDataFile.save(Data("{}".utf8), to: url))
        XCTAssertEqual(try Data(contentsOf: target), Data(#"{"version":1}"#.utf8), "The link target is untouched")
    }

    func testAppDataFileSaveIsAllOrNothingThroughFinalization() throws {
        struct Failed: Error {}
        let directory = temporaryDirectory()
        let url = directory.appendingPathComponent("data.json")
        try AppDataFile.save(Data("first".utf8), to: url)
        let prior = try Data(contentsOf: url)

        // A finalizer that fails after the content is written must leave the prior file in place:
        // reporting failure while the new bytes are already on disk desynchronizes the caller.
        XCTAssertThrowsError(try AppDataFile.save(Data("second".utf8), to: url, finalize: { _ in throw Failed() })) {
            XCTAssertTrue($0 is Failed, "The finalizer's error reaches the caller")
        }
        XCTAssertEqual(try Data(contentsOf: url), prior, "A failed finalization keeps the prior bytes")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["data.json"],
                       "No temporary file remains after a failed save")

        try AppDataFile.save(Data("second".utf8), to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data("second".utf8))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600,
                       "The finalized permissions are in place before the replacement")
    }

    /// The release check on the owner's real baseline: `AISWITCH_BASELINE_DIR=<dir> swift test --filter testRealBaselineLoads`.
    func testRealBaselineLoads() throws {
        guard let path = ProcessInfo.processInfo.environment["AISWITCH_BASELINE_DIR"] else { throw XCTSkip("AISWITCH_BASELINE_DIR not set") }
        let baseline = try XCTUnwrap(try ExposureBaseline.load(from: URL(fileURLWithPath: path)))
        let current = ExposureReader.capture(siri: SystemSettings.siriEnabled(), appleIntelligence: SystemSettings.intelligenceOptedIn(SystemSettings.optInValues()))
        print("BASELINE v\(baseline.version) readers: \(baseline.readers.map(\.rawValue).sorted())")
        for change in ExposureChange.between(baseline, current: current.rows) { print("CHANGE \(change)") }
        print("UNCOMPARED \(ExposureChange.uncompared(baseline, current: current.rows).map(\.rawValue).sorted())")
    }

    func testSettingsAISwitchCantReadNeverEnterTheBaseline() throws {
        let state = fixtureState
        let unreadable = state.rows.filter(\.readerID.needsUserCheck)
        XCTAssertEqual(unreadable.count, 7)
        XCTAssertTrue(unreadable.allSatisfy { $0.value == "Needs checking" })
        XCTAssertFalse(state.observations.contains { $0.value == "Needs checking" })
        let baseline = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        XCTAssertTrue(baseline.readers.isDisjoint(with: unreadable.map(\.readerID)))
        XCTAssertEqual(ExposureChange.between(baseline, current: state.rows), [])
        XCTAssertEqual(ExposureChange.uncompared(baseline, current: state.rows), [])
    }

    func testNewSettingsReadOnOffAndRawStatus() {
        var state = fixtureState
        state.dictation = false
        state.siriDataSharing = 2
        let values = Dictionary(uniqueKeysWithValues: state.observations.map { ($0.label, $0.value) })
        XCTAssertEqual(values["Dictation"], "Off")
        XCTAssertEqual(values["Improve Siri & Dictation"], "Observed status: 2", "The number is shown, not mapped to On or Off")
        state.dictation = nil; state.siriDataSharing = nil
        let unknown = Dictionary(uniqueKeysWithValues: state.observations.map { ($0.label, $0.value) })
        XCTAssertEqual(unknown["Dictation"], "Unknown")
        XCTAssertEqual(unknown["Improve Siri & Dictation"], "Unknown")
    }

    func testSummaryBucketsAreExclusiveAndOmitEmptyOnes() {
        var state = fixtureState   // Apple Intelligence Unknown, Siri On, Dictation Unknown
        state.dictation = false
        var summary = ExposureSummary.buckets(rows: state.rows)
        XCTAssertEqual(summary, .init(observedOn: 1, observedOff: 1, confirmed: 0, needsChecking: 7, unknown: 1))
        XCTAssertEqual(summary.text, "Observed: 1 On, 1 Off · 7 need checking · 1 Unknown")
        XCTAssertEqual(summary.spoken, "1 observed On, 1 observed Off, 7 need checking, 1 Unknown")
        // A confirmed answer moves a setting out of Needs checking; it never counts as observed.
        summary = ExposureSummary.buckets(rows: state.rows, confirmed: [.writingTools, .siri])
        XCTAssertEqual(summary, .init(observedOn: 1, observedOff: 1, confirmed: 1, needsChecking: 6, unknown: 1))
        XCTAssertEqual(summary.text, "Observed: 1 On, 1 Off · 1 you confirmed · 6 need checking · 1 Unknown")
        // Lists, statuses, and profile keys are not counted.
        let counted = Set(state.rows.filter(\.readerID.countsInSummary).map(\.readerID))
        XCTAssertTrue(counted.isDisjoint(with: [.providers, .profileRestrictions, .hiddenFromSuggestions, .siriActions, .siriAIBeta, .siriDataSharing]))
        let onlyUnreadable = ExposureSummary.buckets(rows: state.rows.filter(\.readerID.needsUserCheck))
        XCTAssertEqual(onlyUnreadable.text, "7 need checking")
    }

    func testUnknownTransitionsUseReadableWording() {
        let lost = ExposureChange(kind: .changed, label: "Siri", before: "On", after: "Unknown")
        let back = ExposureChange(kind: .changed, label: "Dictation", before: "Unknown", after: "Off")
        let partly = ExposureChange(kind: .changed, label: "ChatGPT extension", before: "Enabled", after: "Installed; enabled state Unknown")
        let plain = ExposureChange(kind: .changed, label: "Apple Intelligence", before: "Off", after: "On")
        XCTAssertEqual(lost.transition, .couldNoLongerBeRead)
        XCTAssertEqual(back.transition, .canNowBeRead)
        XCTAssertEqual(partly.transition, .couldNoLongerBeRead)
        XCTAssertEqual(plain.transition, .value)
        XCTAssertEqual(lost.sentence, "Siri could no longer be read")
        XCTAssertEqual(back.sentence, "Dictation can now be read: Off")
        XCTAssertEqual(plain.sentence, "Apple Intelligence reads as On")
        XCTAssertEqual(ExposureChange(kind: .added, label: "Example AI extension", before: nil, after: "Enabled").sentence, "Example AI extension reads as Enabled")
        XCTAssertEqual(ExposureChange(kind: .added, label: "Example AI can be used in", before: nil, after: "Unknown").sentence, "Example AI can be used in could not be read")
        XCTAssertEqual(ExposureChange(kind: .removed, label: "Example AI extension", before: "Enabled", after: nil).sentence, "Example AI extension is no longer observed")
    }

    func testNotificationBodyNamesTwoReadingsThenCounts() {
        let siri = ExposureChange(kind: .changed, label: "Siri", before: "Off", after: "On")
        let dictation = ExposureChange(kind: .changed, label: "Dictation", before: "Unknown", after: "Off")
        let more = (1...3).map { ExposureChange(kind: .added, label: "Provider \($0) extension", before: nil, after: "Enabled") }
        XCTAssertEqual(ExposureChange.notificationBody([siri]), "Siri reads as On.")
        XCTAssertEqual(ExposureChange.notificationBody([siri, dictation]), "Siri reads as On; Dictation can now be read: Off.")
        XCTAssertEqual(ExposureChange.notificationBody([siri, dictation] + more), "Siri reads as On; Dictation can now be read: Off; and 3 more.")
        XCTAssertEqual(ExposureChange.notificationBody([ExposureChange(kind: .changed, label: "Siri", before: "On", after: "Unknown")]), "Siri could no longer be read.")
    }

    func testParentTurningUnknownDoesNotListItsDetailAsRemoved() {
        var state = fixtureState
        state.providers = [.init(name: "Example AI", appBundleID: nil, features: ["writingTools"], enabled: true)]
        let baseline = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        state.providers = nil
        XCTAssertEqual(ExposureChange.between(baseline, current: state.rows),
                       [.init(kind: .changed, label: "Outside AI providers", before: "Example AI", after: "Unknown")])
    }

    func testDetailOfARecoveredParentIsNotListedAsAdded() {
        var state = fixtureState
        state.providers = nil
        let unknownAtReview = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        state.providers = [.init(name: "Example AI", appBundleID: nil, features: ["writingTools"], enabled: true)]
        let recovered = ExposureChange.between(unknownAtReview, current: state.rows)
        XCTAssertEqual(recovered, [.init(kind: .changed, label: "Outside AI providers", before: "Unknown", after: "Example AI")])
        XCTAssertEqual(recovered.first?.transition, .canNowBeRead)

        // Against a known empty list, a new provider's rows are additions.
        var empty = fixtureState
        empty.providers = []
        let knownEmpty = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: empty)
        let added = ExposureChange.between(knownEmpty, current: state.rows)
        XCTAssertTrue(added.contains(.init(kind: .added, label: "Example AI extension", before: nil, after: "Enabled")))
        XCTAssertTrue(added.contains(.init(kind: .added, label: "Example AI can be used in", before: nil, after: "Writing Tools")))
    }

    func testAlertGateAnnouncesOnlyChangesThatHoldForTwoRefreshes() throws {
        let a = [ExposureChange(kind: .changed, label: "Siri", before: "Off", after: "On")]
        let b = [ExposureChange(kind: .changed, label: "Siri", before: "Off", after: "Unknown")]
        var gate = ExposureAlertGate()
        XCTAssertEqual(gate.step(aiOn: false, changes: a).changes, [], "Seen once")
        XCTAssertEqual(gate.step(aiOn: false, changes: a).changes, a, "Held for two refreshes")
        gate.didAnnounce(a)
        XCTAssertEqual(gate.step(aiOn: false, changes: a).changes, [], "Announced once")
        // A → B → A: B is announced once it holds; A is not announced again.
        XCTAssertEqual(gate.step(aiOn: false, changes: b).changes, [])
        XCTAssertEqual(gate.step(aiOn: false, changes: b).changes, b)
        gate.didAnnounce(b)
        XCTAssertEqual(gate.step(aiOn: false, changes: a).changes, [])
        XCTAssertEqual(gate.step(aiOn: false, changes: a).changes, [])
        // A one-refresh blip is never announced.
        var blip = ExposureAlertGate()
        XCTAssertEqual(blip.step(aiOn: false, changes: a).changes, [])
        XCTAssertEqual(blip.step(aiOn: false, changes: []).changes, [])
        XCTAssertEqual(blip.step(aiOn: false, changes: a).changes, [])
        // Undelivered changes stay eligible on the next refresh.
        var retry = ExposureAlertGate()
        _ = retry.step(aiOn: false, changes: a)
        XCTAssertEqual(retry.step(aiOn: false, changes: a).changes, a)
        XCTAssertEqual(retry.step(aiOn: false, changes: a).changes, a)
        // Mark as Reviewed clears what was announced; the announced set survives a relaunch.
        let saved = try JSONDecoder().decode(ExposureAlertGate.self, from: JSONEncoder().encode(gate))
        var relaunched = saved
        _ = relaunched.step(aiOn: false, changes: a)
        XCTAssertEqual(relaunched.step(aiOn: false, changes: a).changes, [], "Still announced after a relaunch")
        relaunched.reviewed()
        _ = relaunched.step(aiOn: false, changes: a)
        XCTAssertEqual(relaunched.step(aiOn: false, changes: a).changes, a)
    }

    func testAIOnWarningReplacesOnlyTheAppleIntelligenceChange() {
        let ai = ExposureChange(kind: .changed, label: "Apple Intelligence", before: "Off", after: "On")
        let siri = ExposureChange(kind: .changed, label: "Siri", before: "Off", after: "On")
        XCTAssertEqual(ExposureAlertGate.changesToPost([ai, siri], warned: true), [siri], "The warning already covers Apple Intelligence")
        XCTAssertEqual(ExposureAlertGate.changesToPost([ai, siri], warned: false), [ai, siri])
        XCTAssertEqual(ExposureAlertGate.changesToPost([ai], warned: true), [])
    }

    func testAlertGateWarnsAboutAIOnAfterTwoRefreshesWithoutABaselineChange() {
        // First launch: the baseline records On, so there is no change, yet the warning applies.
        var firstLaunch = ExposureAlertGate()
        XCTAssertFalse(firstLaunch.step(aiOn: true, changes: []).warnAIOn)
        XCTAssertTrue(firstLaunch.step(aiOn: true, changes: []).warnAIOn)
        // Turning warnings on against an unchanged On baseline.
        var enabled = ExposureAlertGate()
        XCTAssertFalse(enabled.step(aiOn: false, changes: []).warnAIOn)
        XCTAssertFalse(enabled.step(aiOn: true, changes: []).warnAIOn)
        XCTAssertTrue(enabled.step(aiOn: true, changes: []).warnAIOn)
        // A one-refresh On blip doesn't warn.
        var blip = ExposureAlertGate()
        XCTAssertFalse(blip.step(aiOn: true, changes: []).warnAIOn)
        XCTAssertFalse(blip.step(aiOn: false, changes: []).warnAIOn)
        XCTAssertFalse(blip.step(aiOn: true, changes: []).warnAIOn)
    }

    func testModelWalkReportsDeniedFoldersAsUnreadable() throws {
        let root = temporaryDirectory()
        let readable = root.appendingPathComponent("com_apple_MobileAsset_UAF_Readable")
        let denied = root.appendingPathComponent("com_apple_MobileAsset_UAF_Denied")
        let elsewhere = root.appendingPathComponent("elsewhere")
        for folder in [readable, denied, elsewhere] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data(count: 10_000).write(to: readable.appendingPathComponent("weights.bin"))
        try Data(count: 50_000).write(to: elsewhere.appendingPathComponent("big.bin"))
        try FileManager.default.createSymbolicLink(at: readable.appendingPathComponent("link"), withDestinationURL: elsewhere)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("com_apple_MobileAsset_UAF_Link"), withDestinationURL: elsewhere)
        try Data(count: 10).write(to: denied.appendingPathComponent("hidden.bin"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: denied.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: denied.path) }

        let names = try XCTUnwrap(ExposureReader.assetFolders(root: root))
        XCTAssertEqual(names, ["com_apple_MobileAsset_UAF_Denied", "com_apple_MobileAsset_UAF_Link", "com_apple_MobileAsset_UAF_Readable"])
        let sizes = ExposureReader.measureAssetFolders(names, root: root, at: Date(timeIntervalSince1970: 0))
        XCTAssertNil(sizes.folders[0].bytes, "A folder that can't be walked has no size")
        XCTAssertNil(sizes.folders[1].bytes, "A symlinked folder is not followed")
        let measured = try XCTUnwrap(sizes.folders[2].bytes)
        XCTAssertGreaterThanOrEqual(measured, 10_000)
        XCTAssertLessThan(measured, 50_000, "The symlink inside is not followed")
        XCTAssertEqual(sizes.unmeasured, 2)
        XCTAssertEqual(sizes.measuredBytes, measured)
    }

    func testZeroModelFoldersIsZeroNotUnknown() throws {
        let root = temporaryDirectory()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertEqual(ExposureReader.assetFolders(root: root), [])
        XCTAssertNil(ExposureReader.assetFolders(root: root.appendingPathComponent("missing")))
        var state = fixtureState
        state.assetFolders = []
        XCTAssertEqual(state.observations.first { $0.label == "AI asset folders" }?.value, "0")
    }

    func testAnAssetCountThatCouldntBeTakenIsNeverSavedOrCompared() {
        var state = fixtureState
        state.assetFolders = (1...28).map { "f\($0)" }
        let baseline = ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state)
        XCTAssertTrue(baseline.readers.contains(.assetFolders))
        state.assetFolders = nil
        XCTAssertEqual(ExposureChange.between(baseline, current: state.rows), [], "A failed listing is not a change")
        XCTAssertFalse(ExposureBaseline(reviewed: Date(), osVersion: "27.0.1", state: state).readers.contains(.assetFolders))
        state.assetFolders = (1...30).map { "f\($0)" }
        XCTAssertEqual(ExposureChange.between(baseline, current: state.rows),
                       [.init(kind: .changed, label: "AI asset folders", before: "28", after: "30")])
    }

    func testAssetSizesKnowWhichInventoryTheyMeasured() {
        let sizes = AssetFolderSizes(folders: [.init(name: "a", bytes: 5), .init(name: "b", bytes: nil)], measured: Date(timeIntervalSince1970: 0))
        XCTAssertFalse(sizes.isStale(current: ["a", "b"]))
        XCTAssertTrue(sizes.isStale(current: ["a", "b", "c"]))
        XCTAssertTrue(sizes.isStale(current: ["a"]))
        XCTAssertTrue(sizes.isStale(current: nil), "A listing that failed can't confirm the sizes")
    }

    func testProfileDetectionCountsOnlyForcedKeys() {
        let folders = ["com_apple_MobileAsset_UAF_FM_GenerativeModels", "com_apple_MobileAsset_UAF_Siri_TextToSpeech"]
        let forced: Set<String> = ["DownloadServerBaseURLOverride-com.apple.MobileAsset.UAF.FM.GenerativeModels"]
        XCTAssertEqual(ExposureReader.downloadOverrides(assetFolders: folders, isForced: forced.contains), ["FM_GenerativeModels"])
        XCTAssertEqual(ExposureReader.downloadOverrides(assetFolders: folders) { _ in false }, [])
        var state = fixtureState
        XCTAssertEqual(state.observations.first { $0.label == "Download server set by a profile" }?.value, "None")
        XCTAssertEqual(state.observations.first { $0.label == "RemoveMacAI marker" }?.value, "None")
        state.downloadOverrides = ["FM_GenerativeModels"]; state.removeMacAIMarker = true
        XCTAssertEqual(state.observations.first { $0.label == "Download server set by a profile" }?.value, "FM_GenerativeModels")
        XCTAssertEqual(state.observations.first { $0.label == "RemoveMacAI marker" }?.value, "Found")
        // Folders that can't be listed can't show which asset types are overridden: Unknown, not None.
        XCTAssertNil(ExposureReader.downloadOverrides(assetFolders: nil) { _ in true })
        state.downloadOverrides = nil
        XCTAssertEqual(state.observations.first { $0.label == "Download server set by a profile" }?.value, "Unknown")
        // RemoveMacAI's own key format (Catalog.swift): every asset type is dotted, so FM_GenerativeModels maps to FM.GenerativeModels.
        // A forced marker counts only when it is a Boolean; any other forced value is Unknown, never None.
        XCTAssertEqual(ExposureReader.removeMacAIMarker(isForced: true, value: true), true)
        XCTAssertEqual(ExposureReader.removeMacAIMarker(isForced: true, value: false), false)
        XCTAssertNil(ExposureReader.removeMacAIMarker(isForced: true, value: "yes"))
        XCTAssertNil(ExposureReader.removeMacAIMarker(isForced: true, value: 2))
        XCTAssertEqual(ExposureReader.removeMacAIMarker(isForced: false, value: "yes"), false)
        state.removeMacAIMarker = nil
        XCTAssertEqual(state.observations.first { $0.label == "RemoveMacAI marker" }?.value, "Unknown")
    }

    func testBuild11ProfileLabelIsRenamedNotChanged() throws {
        let directory = temporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = try XCTUnwrap(Bundle.module.url(forResource: "exposure-baseline-v1", withExtension: "json", subdirectory: "Fixtures"))
        try FileManager.default.copyItem(at: fixture, to: ExposureBaseline.fileURL(in: directory))
        let loaded = try XCTUnwrap(try ExposureBaseline.load(from: directory))
        XCTAssertTrue(loaded.rows.contains(.init(label: "Restricted by a configuration profile", value: "None")))
        XCTAssertFalse(loaded.rows.contains { $0.label == "Blocked by a configuration profile" })
    }

    func testVerifiedVersionsCompareMajorMinor() {
        XCTAssertTrue(ExposureReader.isVerified(osVersion: "27.0.1"))
        XCTAssertTrue(ExposureReader.isVerified(osVersion: "27.0.2"), "A point update keeps its readers")
        XCTAssertFalse(ExposureReader.isVerified(osVersion: "27.1"))
        XCTAssertFalse(ExposureReader.isVerified(osVersion: "26.4.1"), "A downgrade is unverified too")
        XCTAssertEqual(ExposureReader.minorVersion("27.1.0"), "27.1")
    }

    func testEveryReaderHasAPaneOrIsTheAssetCountAndEveryReadableOneASource() {
        for reader in ExposureReaderID.allCases {
            XCTAssertEqual(reader.pane == nil, reader == .assetFolders, reader.rawValue)
            XCTAssertEqual(reader.source == nil, reader.needsUserCheck, reader.rawValue)
        }
        XCTAssertEqual(SettingsPane.intelligenceAndSiri.url, SystemSettings.settingsURL)
        XCTAssertEqual(SettingsPane.allCases.filter { $0.url != nil }, [.intelligenceAndSiri], "Only verified links open a pane")
    }

    func testLiveAssetFoldersHavePinnedNames() throws {
        let names = try XCTUnwrap(ExposureReader.assetFolders())
        let unnamed = names.map(ExposureReader.assetShortName).filter { ExposureReader.assetFolderNames[$0] == nil }
        if !unnamed.isEmpty { print("ASSETS without a pinned name: \(unnamed)") }
    }

    func testBuildIsReadable() {
        XCTAssertFalse(SystemSettings.osBuild()?.isEmpty ?? true)
    }

    func testEveryVersion1LabelMapsToItsReader() {
        // Every label build 11 could save, including the label it renamed.
        let v1: [(String, ExposureReaderID)] = [
            ("Apple Intelligence", .appleIntelligence), ("Siri AI (Beta)", .siriAIBeta),
            ("Blocked by a configuration profile", .profileRestrictions), ("Outside AI providers", .providers),
            ("ChatGPT extension", .providers), ("ChatGPT can be used in", .providers), ("Siri", .siri),
            ("Siri actions installed for", .siriActions), ("Siri can act on", .siriActions),
            ("Apps hidden from Siri suggestions", .hiddenFromSuggestions), ("Restricted by a configuration profile", .profileRestrictions),
        ]
        for (label, reader) in v1 { XCTAssertEqual(ExposureReaderID.v1(label: label), reader, label) }
        XCTAssertNil(ExposureReaderID.v1(label: "Something new"))

        let state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [.init(name: "ChatGPT", appBundleID: nil, features: ["writingTools"], enabled: true)],
                                  siriDataReach: ["Photos"], hiddenFromSiriSuggestions: [])
        for row in state.rows where Self.version1Readers.contains(row.readerID) {
            XCTAssertEqual(ExposureReaderID.v1(label: row.label), row.readerID, row.label)
        }
        XCTAssertEqual(Set(state.rows.map(\.readerID)), Set(ExposureReaderID.allCases), "Every reader has a row")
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

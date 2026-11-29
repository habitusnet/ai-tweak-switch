import AISwitchCore
import Foundation
import XCTest

/// The privacy-restriction reader (0.8): five more `com.apple.applicationaccess` keys, counted only when a
/// profile forces them in their restricting direction. See docs/superpowers/specs/2026-11-29-more-macos-settings.md.
final class PrivacyRestrictionsTests: XCTestCase {
    private let label = "Privacy restrictions set by a profile"

    private func read(_ readings: [String: (Any?, Bool)]) -> [String]? {
        ExposureReader.privacyRestricted { key in
            let reading = readings[key] ?? (nil, false)
            return (reading.0, reading.1)
        }
    }

    private func state(_ restrictions: [String]?) -> ExposureState {
        var state = ExposureState(appleIntelligence: true, siri: true, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
        state.privacyRestrictions = restrictions
        return state
    }

    func testAllowKeysCountOnlyWhenForcedFalse() {
        XCTAssertEqual(read([
            "allowDictation": (false, true),               // forced off by a profile
            "allowDiagnosticSubmission": (false, false),   // unmanaged value: not a profile restriction
            "allowSiriServerLogging": (true, true),        // managed but allowed
            "allowSpotlightInternetResults": (false, true),
        ]), ["Dictation", "Spotlight internet results"])
        XCTAssertEqual(read([:]), [], "Nothing forced reads as no restriction, not Unknown")
    }

    func testForceKeyCountsOnlyWhenForcedTrue() {
        XCTAssertEqual(read(["forceOnDeviceOnlyDictation": (true, true)]), ["Dictation on this Mac only"])
        XCTAssertEqual(read(["forceOnDeviceOnlyDictation": (false, true)]), [])
        XCTAssertEqual(read(["forceOnDeviceOnlyDictation": (true, false)]), [], "An unforced value is the user's, not a profile's")
    }

    func testAForcedValueThatIsNotABooleanMakesTheReadingUnknown() {
        XCTAssertNil(read(["allowDictation": ("no", true)]))
        XCTAssertNil(read(["allowDiagnosticSubmission": (2, true)]))
        XCTAssertNil(read(["forceOnDeviceOnlyDictation": (nil, true)]), "Forced but unreadable is Unknown, never None")
        XCTAssertEqual(read(["allowDictation": ("no", false)]), [], "An unforced value is never read for its type")
    }

    func testKeysAreNewAndAIOrPrivacyRelated() {
        let existing = Set(ExposureReader.restrictionKeys.map(\.key))
        let keys = ExposureReader.privacyRestrictionKeys.map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count, "No key is listed twice")
        XCTAssertTrue(existing.isDisjoint(with: keys), "The 12 Apple Intelligence keys stay in their own reader")
        XCTAssertEqual(keys, ["allowDictation", "forceOnDeviceOnlyDictation", "allowSiriServerLogging",
                              "allowDiagnosticSubmission", "allowSpotlightInternetResults"])
    }

    func testRowReadsNoneListOrUnknown() throws {
        func row(_ restrictions: [String]?) throws -> ExposureState.Section.Row {
            try XCTUnwrap(state(restrictions).rows.first { $0.readerID == .privacyRestrictions })
        }
        XCTAssertEqual(try row([]).value, "None")
        XCTAssertEqual(try row(["Dictation", "Siri server logging"]).value, "Dictation, Siri server logging")
        XCTAssertEqual(try row(nil).value, "Unknown")
        XCTAssertTrue(try row(nil).isUnknown)
        XCTAssertEqual(try row([]).label, label)
        XCTAssertTrue(try row(nil).isCompared, "Unknown is saved and compared like the other profile readings")
        XCTAssertEqual(state(nil).sections.first { $0.rows.contains { $0.readerID == .privacyRestrictions } }?.id, .apple)
    }

    func testReaderIsAProfileReadingWithASourceAndNoDirectLink() {
        let reader = ExposureReaderID.privacyRestrictions
        XCTAssertEqual(reader.rawValue, "privacyRestrictions", "Raw values are stored in saved app data")
        XCTAssertEqual(reader.pane, .deviceManagement)
        XCTAssertNil(reader.pane?.url, "No verified link; System Settings opens at its default page")
        XCTAssertNotNil(reader.source)
        XCTAssertFalse(reader.needsUserCheck)
        XCTAssertFalse(reader.countsInSummary, "A list of profile keys is not an On/Off setting")
        XCTAssertNil(reader.reviewInstruction)
        XCTAssertNil(ExposureReaderID.v1(label: label), "No version-1 baseline had this row")
    }

    func testDefaultStateHasNoRestrictionAndDecodingAnOlderStateIsUnknown() throws {
        XCTAssertEqual(state([]).privacyRestrictions, [])
        let plain = ExposureState(appleIntelligence: nil, siri: nil, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: nil, siriDataReach: [], hiddenFromSiriSuggestions: nil)
        XCTAssertEqual(plain.privacyRestrictions, [], "Callers that don't read the keys keep the earlier default")
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        json["privacyRestrictions"] = nil
        let decoded = try JSONDecoder().decode(ExposureState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.privacyRestrictions, "A state saved before the reader existed is Unknown, never None")
    }

    func testAReviewFromBeforeThisReaderNeverReportsItAsAChange() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        // A build-12-style version-2 review: every current reader except this one.
        try ExposureBaseline(reviewed: Date(), osVersion: "27.2.1", osBuild: "26B131", state: state([])).save(to: directory)
        let url = ExposureBaseline.fileURL(in: directory)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["readers"] = (json["readers"] as? [String] ?? []).filter { $0 != ExposureReaderID.privacyRestrictions.rawValue }
        json["rows"] = (json["rows"] as? [[String: String]] ?? []).filter { $0["label"] != label }
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let baseline = try XCTUnwrap(try ExposureBaseline.load(from: directory))

        let restricted = state(["Dictation"]).rows
        XCTAssertFalse(ExposureChange.between(baseline, current: restricted).contains { $0.label == label },
                       "New to the app, not new on this Mac")
        XCTAssertEqual(ExposureChange.uncompared(baseline, current: restricted), [.privacyRestrictions])

        // After the next review it is compared like any other reading.
        let reviewed = ExposureBaseline(reviewed: Date(), osVersion: "27.2.1", osBuild: "26B131", state: state([]))
        XCTAssertTrue(reviewed.readers.contains(.privacyRestrictions))
        XCTAssertEqual(ExposureChange.between(reviewed, current: restricted),
                       [.init(kind: .changed, label: label, before: "None", after: "Dictation")])
        XCTAssertEqual(ExposureChange.between(reviewed, current: state(nil).rows).first { $0.label == label }?.transition, .couldNoLongerBeRead)
    }
}

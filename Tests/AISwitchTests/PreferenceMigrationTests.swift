@testable import AISwitch
import AISwitchCore
import AISwitchInference
import Foundation
import XCTest

@MainActor
final class PreferenceMigrationTests: XCTestCase {
    private func suite() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

    func testMigrationCopiesKnownPreferencesOnceAndIgnoresOthers() {
        let legacy = suite(), current = suite()
        let library = URL(fileURLWithPath: "/tmp/models", isDirectory: true)
        legacy.set(true, forKey: "keepIntelligenceOff")
        legacy.set(library, forKey: "modelLibrary")
        legacy.set(Data([1, 2, 3]), forKey: "generationPresets.v1")
        legacy.set("27.0.1", forKey: "notifiedOS")
        legacy.set("frame", forKey: "NSWindow Frame workspace")

        let copied = PreferenceMigration.run(from: legacy, to: current)

        XCTAssertEqual(Set(copied), ["keepIntelligenceOff", "modelLibrary", "generationPresets.v1", "notifiedOS"])
        XCTAssertTrue(current.bool(forKey: "keepIntelligenceOff"))
        XCTAssertEqual(current.object(forKey: "modelLibrary") as? NSObject, legacy.object(forKey: "modelLibrary") as? NSObject)
        XCTAssertEqual(current.url(forKey: "modelLibrary")?.standardizedFileURL.path, library.standardizedFileURL.path)
        XCTAssertEqual(current.data(forKey: "generationPresets.v1"), Data([1, 2, 3]))
        XCTAssertEqual(current.string(forKey: "notifiedOS"), "27.0.1")
        XCTAssertNil(current.object(forKey: "NSWindow Frame workspace"))
        // Legacy values stay in place so the previous build keeps working.
        XCTAssertTrue(legacy.bool(forKey: "keepIntelligenceOff"))

        legacy.set("28.0", forKey: "notifiedOS")
        XCTAssertEqual(PreferenceMigration.run(from: legacy, to: current), [])
        XCTAssertEqual(current.string(forKey: "notifiedOS"), "27.0.1")
    }

    func testMigrationNeverOverwritesCurrentPreferences() {
        let legacy = suite(), current = suite()
        legacy.set(true, forKey: "keepIntelligenceOff")
        legacy.set("27.0.1", forKey: "notifiedOS")
        current.set(false, forKey: "keepIntelligenceOff")

        XCTAssertEqual(PreferenceMigration.run(from: legacy, to: current), ["notifiedOS"])
        XCTAssertFalse(current.bool(forKey: "keepIntelligenceOff"))
    }

    func testAppModelStartsWithMigratedPreferences() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = suite(), current = suite()
        var settings = InferenceSettings(); settings.maxTokens = 64
        let preset = try GenerationPreset.make(name: "Short", settings: settings, existing: [])
        legacy.set(true, forKey: "keepIntelligenceOff")
        legacy.set(try JSONEncoder().encode([preset]), forKey: "generationPresets.v1")

        let model = AppModel(journalDirectory: directory, defaults: current, legacyDefaults: legacy, automaticMonitoring: false)

        XCTAssertTrue(model.keepOff)
        XCTAssertEqual(model.savedPresets.map(\.name), ["Short"])
    }
}

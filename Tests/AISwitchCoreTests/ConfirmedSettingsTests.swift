import AISwitchCore
import Foundation
import XCTest

final class ConfirmedSettingsTests: XCTestCase {
    // Whole seconds: the .iso8601 file format drops fractions, and a round trip must be exact.
    private let answered = Date(timeIntervalSince1970: 1_800_000_000)

    func testConfirmedSettingsRoundTrip() throws {
        let directory = temporaryDirectory()
        XCTAssertNil(try ConfirmedSettings.load(from: directory), "No file means no answers, not empty ones")

        var settings = ConfirmedSettings()
        XCTAssertEqual(settings.version, 1)
        XCTAssertEqual(settings.uid, getuid())
        XCTAssertTrue(settings.answers.isEmpty)
        XCTAssertNil(settings.answer(for: .writingTools), "A reader with no answer has none")
        settings.set(.writingTools, value: true, answered: answered, osBuild: "26A434")
        settings.set(.appAccess, value: false, answered: Date(timeIntervalSince1970: 1_800_000_100), osBuild: "26A434")
        XCTAssertEqual(settings.answer(for: .writingTools),
                       ConfirmedSettings.Answer(value: true, answered: answered, osBuild: "26A434"))
        // Setting the same reader again replaces the earlier answer.
        settings.set(.writingTools, value: false, answered: answered, osBuild: "26B999")
        XCTAssertEqual(settings.answer(for: .writingTools),
                       ConfirmedSettings.Answer(value: false, answered: answered, osBuild: "26B999"))
        settings.set(.writingTools, value: true, answered: answered, osBuild: "26A434")

        try settings.save(to: directory)
        let file = ConfirmedSettings.fileURL(in: directory)
        XCTAssertEqual(file.lastPathComponent, "confirmed-settings.json")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)

        var loaded = try XCTUnwrap(try ConfirmedSettings.load(from: directory))
        XCTAssertEqual(loaded, settings)
        XCTAssertEqual(loaded.answers, settings.answers)

        // Withdrawal removes only the requested reader, and persists that way.
        loaded.withdraw(.writingTools)
        XCTAssertNil(loaded.answer(for: .writingTools))
        XCTAssertEqual(loaded.answers.count, 1)
        XCTAssertEqual(loaded.answer(for: .appAccess), settings.answer(for: .appAccess),
                       "Withdrawal leaves every other answer untouched")
        loaded.withdraw(.mailSummaries)
        XCTAssertEqual(loaded.answers.count, 1, "Withdrawing an unanswered reader changes nothing")
        try loaded.save(to: directory)
        XCTAssertEqual(try ConfirmedSettings.load(from: directory), loaded)
    }

    func testConfirmedSettingsIgnoresUnknownReaderIDs() throws {
        let directory = temporaryDirectory()
        var settings = ConfirmedSettings()
        settings.set(.writingTools, value: true, answered: answered, osBuild: "26A434")
        settings.set(.appAccess, value: false, answered: answered, osBuild: "26A434")
        try settings.save(to: directory)

        // A file written by a build with a reader this build doesn't know still loads.
        let url = ConfirmedSettings.fileURL(in: directory)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var answers = try XCTUnwrap(json["answers"] as? [String: Any])
        answers["someFutureReader"] = answers["writingTools"]
        json["answers"] = answers
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        let loaded = try XCTUnwrap(try ConfirmedSettings.load(from: directory), "An unknown reader ID is ignored, not a load failure")
        XCTAssertEqual(loaded.answers, settings.answers, "The unknown raw ID is omitted")
        XCTAssertEqual(loaded.answer(for: .writingTools),
                       ConfirmedSettings.Answer(value: true, answered: answered, osBuild: "26A434"))
    }

    func testConfirmedSettingsFailClosedOnCorruptUnsupportedSymlinkAndForeignFiles() throws {
        // Corrupt content throws and the file is left untouched for inspection or a later answer.
        let corruptDirectory = temporaryDirectory()
        try FileManager.default.createDirectory(at: corruptDirectory, withIntermediateDirectories: true)
        let corruptFile = ConfirmedSettings.fileURL(in: corruptDirectory)
        try Data("{".utf8).write(to: corruptFile)
        XCTAssertThrowsError(try ConfirmedSettings.load(from: corruptDirectory))
        XCTAssertEqual(try Data(contentsOf: corruptFile), Data("{".utf8), "A failed load never rewrites the file")

        // A version this build doesn't accept.
        let unsupportedVersionDirectory = temporaryDirectory()
        try FileManager.default.createDirectory(at: unsupportedVersionDirectory, withIntermediateDirectories: true)
        try Data(#"{"version":2,"uid":\#(getuid()),"answers":{}}"#.utf8)
            .write(to: ConfirmedSettings.fileURL(in: unsupportedVersionDirectory))
        XCTAssertThrowsError(try ConfirmedSettings.load(from: unsupportedVersionDirectory))

        // Another user's file.
        let foreignUIDDirectory = temporaryDirectory()
        try FileManager.default.createDirectory(at: foreignUIDDirectory, withIntermediateDirectories: true)
        try Data(#"{"version":1,"uid":\#(getuid() + 1),"answers":{}}"#.utf8)
            .write(to: ConfirmedSettings.fileURL(in: foreignUIDDirectory))
        XCTAssertThrowsError(try ConfirmedSettings.load(from: foreignUIDDirectory))

        // A symlink is never followed by load or by save, even when its target is a valid file.
        let symlinkDirectory = temporaryDirectory()
        try FileManager.default.createDirectory(at: symlinkDirectory, withIntermediateDirectories: true)
        let symlinkTarget = symlinkDirectory.appendingPathComponent("target.json")
        let originalTargetData = Data(#"{"version":1,"uid":\#(getuid()),"answers":{}}"#.utf8)
        try originalTargetData.write(to: symlinkTarget)
        try FileManager.default.createSymbolicLink(at: ConfirmedSettings.fileURL(in: symlinkDirectory),
                                                   withDestinationURL: symlinkTarget)
        XCTAssertThrowsError(try ConfirmedSettings.load(from: symlinkDirectory))
        var settings = ConfirmedSettings()
        settings.set(.writingTools, value: true, answered: answered, osBuild: "26A434")
        XCTAssertThrowsError(try settings.save(to: symlinkDirectory))
        XCTAssertEqual(try Data(contentsOf: symlinkTarget), originalTargetData, "The link target is untouched")
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }
}

import XCTest
@testable import AISwitchCore

final class PluginEnablementTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("enablement-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func write(_ text: String) throws {
        try text.write(to: home.appendingPathComponent(".claude/settings.json"), atomically: true, encoding: .utf8)
    }
    private func origin(_ key: String) -> ItemOrigin {
        let parts = key.split(separator: "@").map(String.init)
        return ItemOrigin(marketplace: parts[1], plugin: parts[0], version: nil)
    }

    func testOnOffAndAbsentEntries() throws {
        try write(#"{"enabledPlugins":{"a@m":true,"b@m":false},"env":{"API_KEY":"sk-x"}}"#)
        let e = PluginEnablement.read(home: home)
        XCTAssertTrue(e.readable)
        XCTAssertEqual(e.state(origin("a@m")), .on)
        XCTAssertEqual(e.state(origin("b@m")), .off)
        XCTAssertEqual(e.state(origin("c@m")), .unknown)
    }

    func testOnlyEnabledPluginsIsKept() throws {
        try write(#"{"enabledPlugins":{"a@m":true},"env":{"API_KEY":"sk-x"}}"#)
        let e = PluginEnablement.read(home: home)
        XCTAssertFalse(String(describing: e).contains("sk-x"))
        XCTAssertEqual(e.values, ["a@m": true])
    }

    func testNonBooleanEntryIsUnknown() throws {
        try write(#"{"enabledPlugins":{"a@m":"yes","b@m":1}}"#)
        let e = PluginEnablement.read(home: home)
        XCTAssertEqual(e.state(origin("a@m")), .unknown)
        XCTAssertEqual(e.state(origin("b@m")), .unknown)
    }

    func testMissingOrMalformedFileIsUnreadable() throws {
        var e = PluginEnablement.read(home: home)
        XCTAssertFalse(e.readable)
        XCTAssertEqual(e.state(origin("a@m")), .unknown)
        try write("{")
        e = PluginEnablement.read(home: home)
        XCTAssertFalse(e.readable)
        let big = #"{"enabledPlugins":{"a@m":true},"pad":""# + String(repeating: "x", count: BaselineCapture.maxSettingsBytes) + #""}"#
        try write(big)
        e = PluginEnablement.read(home: home)
        XCTAssertFalse(e.readable)
        XCTAssertEqual(e.state(origin("a@m")), .unknown)
    }

    func testReadableFileWithoutEnabledPluginsHasNoValues() throws {
        try write(#"{"env":{"A":"b"}}"#)
        let e = PluginEnablement.read(home: home)
        XCTAssertTrue(e.readable)
        XCTAssertTrue(e.values.isEmpty)
    }
}

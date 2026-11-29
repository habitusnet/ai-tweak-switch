@testable import AISwitchCore
import XCTest

final class ConfigurationProfilesTests: XCTestCase {
    /// Shape assumed from administrator scripts, not from Apple documentation (spec, open gate 2).
    static let fixture = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>_computerLevel</key>
      <array>
        <dict>
          <key>ProfileDisplayName</key><string>AI Restrictions</string>
          <key>ProfileIdentifier</key><string>com.example.ai</string>
          <key>ProfileOrganization</key><string>Example Corp</string>
          <key>ProfileInstallDate</key><string>2026-10-01 08:30:00 +0000</string>
          <key>ProfileUUID</key><string>SECRET-UUID</string>
          <key>ProfileItems</key>
          <array>
            <dict>
              <key>PayloadType</key><string>com.apple.applicationaccess</string>
              <key>PayloadContent</key>
              <dict>
                <key>allowWritingTools</key><false/>
                <key>allowGenmoji</key><true/>
                <key>allowAssistant</key><false/>
                <key>allowCamera</key><false/>
              </dict>
            </dict>
            <dict>
              <key>PayloadType</key><string>com.apple.wifi.managed</string>
              <key>PayloadContent</key><dict><key>Password</key><string>hunter2</string></dict>
            </dict>
          </array>
        </dict>
      </array>
      <key>jane</key>
      <array>
        <dict>
          <key>ProfileDisplayName</key><string>Mail</string>
          <key>ProfileIdentifier</key><string>com.example.mail</string>
          <key>ProfileInstallDate</key><date>2026-09-01T10:00:00Z</date>
        </dict>
      </array>
    </dict>
    </plist>
    """

    func testParsesOnlyListedFields() throws {
        let profiles = try XCTUnwrap(ConfigurationProfiles.parse(Data(Self.fixture.utf8)))
        XCTAssertEqual(profiles.count, 2)
        let device = try XCTUnwrap(profiles.first { $0.identifier == "com.example.ai" })
        XCTAssertEqual(device.displayName, "AI Restrictions")
        XCTAssertEqual(device.organization, "Example Corp")
        XCTAssertEqual(device.scope, .device)
        XCTAssertEqual(device.installDate, ISO8601DateFormatter().date(from: "2026-10-01T08:30:00Z"))
        // Only documented restriction keys forced to false, in catalogue order; allowCamera isn't catalogued.
        XCTAssertEqual(device.restricts, ["Siri", "Writing Tools"])
        let user = try XCTUnwrap(profiles.first { $0.identifier == "com.example.mail" })
        XCTAssertEqual(user.scope, .user)
        XCTAssertNil(user.organization)
        XCTAssertEqual(user.installDate, ISO8601DateFormatter().date(from: "2026-09-01T10:00:00Z"))
        XCTAssertEqual(user.restricts, [])
        let dump = String(describing: profiles)
        for dropped in ["jane", "SECRET-UUID", "hunter2", "allowCamera", "wifi"] {
            XCTAssertFalse(dump.contains(dropped), dropped)
        }
    }

    func testMalformedOutputIsNilNotEmpty() {
        XCTAssertNil(ConfigurationProfiles.parse(Data("not a plist".utf8)))
        XCTAssertNil(ConfigurationProfiles.parse(Data("<plist version=\"1.0\"><array/></plist>".utf8)))
        let noName = """
        <plist version="1.0"><dict><key>_computerLevel</key><array><dict><key>ProfileIdentifier</key><string>x</string></dict></array></dict></plist>
        """
        XCTAssertNil(ConfigurationProfiles.parse(Data(noName.utf8)), "A profile that can't be read makes the list Unknown, never shorter")
        XCTAssertEqual(ConfigurationProfiles.parse(Data("<plist version=\"1.0\"><dict/></plist>".utf8)), [], "No profiles installed")
    }

    func testBoundsCountAndLength() throws {
        let long = String(repeating: "A", count: 1000)
        let item = "<dict><key>ProfileDisplayName</key><string>\(long)</string><key>ProfileIdentifier</key><string>i</string></dict>"
        let over = "<plist version=\"1.0\"><dict><key>_computerLevel</key><array>\(String(repeating: item, count: 300))</array></dict></plist>"
        XCTAssertNil(ConfigurationProfiles.parse(Data(over.utf8)), "More than the bound is Unknown, never a silently cut list")
        let xml = "<plist version=\"1.0\"><dict><key>_computerLevel</key><array>\(String(repeating: item, count: ConfigurationProfiles.maxProfiles))</array></dict></plist>"
        let profiles = try XCTUnwrap(ConfigurationProfiles.parse(Data(xml.utf8)))
        XCTAssertEqual(profiles.count, ConfigurationProfiles.maxProfiles)
        XCTAssertEqual(profiles[0].displayName.count, ConfigurationProfiles.maxLength)
    }

    func testRestrictedLabelsLinkToProfiles() throws {
        let profiles = try XCTUnwrap(ConfigurationProfiles.parse(Data(Self.fixture.utf8)))
        XCTAssertEqual(ConfigurationProfiles.profiles(restricting: "Writing Tools", in: profiles).map(\.displayName), ["AI Restrictions"])
        XCTAssertEqual(ConfigurationProfiles.profiles(restricting: "Genmoji", in: profiles), [])
    }
}

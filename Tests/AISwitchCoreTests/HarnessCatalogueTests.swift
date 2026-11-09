import XCTest
@testable import AISwitchCore

final class HarnessCatalogueTests: XCTestCase {
    func testBundledCatalogueLoadsAll13() throws {
        let catalogue = try HarnessCatalogue.bundled()
        XCTAssertEqual(catalogue.harnesses.map(\.id), ["claude-code", "codex-cli", "github-copilot", "antigravity", "cursor", "gemini-cli",
                                                     "grok-build", "hermes-agent", "kiro", "opencode", "pi-coding-agent", "mistral-vibe", "qoder"])
    }

    func testEveryRedirectHostIsBareHostname() throws {
        for entry in try HarnessCatalogue.bundled().harnesses {
            for host in entry.officialSources.flatMap(\.redirectHosts) {
                XCTAssertFalse(host.contains("/") || host.contains(":") || host.isEmpty, "\(entry.id): \(host)")
            }
        }
    }

    func testFirstFiveHaveOfficialSources() throws {
        let byID = Dictionary(uniqueKeysWithValues: try HarnessCatalogue.bundled().harnesses.map { ($0.id, $0) })
        for id in ["claude-code", "codex-cli", "gemini-cli", "opencode", "github-copilot"] {
            XCTAssertFalse(byID[id]?.officialSources.isEmpty ?? true, id)
        }
    }

    func testPatternsAreSafe() throws {
        for entry in try HarnessCatalogue.bundled().harnesses {
            for pattern in entry.installPlaces.map(\.pattern) + entry.extensionSources.map(\.path) {
                XCTAssertTrue(HarnessCatalogue.isSafePattern(pattern), "\(entry.id): \(pattern)")
            }
        }
        XCTAssertFalse(HarnessCatalogue.isSafePattern("~/../etc"))
        XCTAssertFalse(HarnessCatalogue.isSafePattern("~//x"))
        XCTAssertFalse(HarnessCatalogue.isSafePattern("relative/x"))
    }

    func testUnsafeCatalogueIsRejected() {
        let json = #"{"version":1,"harnesses":[{"id":"x","label":"X","executables":["x"],"installPlaces":[{"method":"unknown","pattern":"~/../x"}],"officialSources":[],"teamID":null,"extensionSources":[]}]}"#
        XCTAssertThrowsError(try HarnessCatalogue.decode(Data(json.utf8)))
    }
}

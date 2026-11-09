@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

final class HarnessViewTests: XCTestCase {
    private func verdict(_ harness: String, _ place: String, rank: Int?, level: EvidenceLevel = .unverified) -> CopyVerdict {
        CopyVerdict(copy: HarnessCopy(harnessID: harness, originalPath: "/p/\(place)", resolvedPath: "/p/\(place)", placeLabel: place, method: .homebrew,
                                      version: "1", pathRank: rank, oneOffTrace: false),
                    level: level, evidence: [], findings: [], sha256: nil)
    }

    func testLevelLabels() {
        XCTAssertEqual([EvidenceLevel.verifiedByPublisher, .unchangedSinceFirstSeen, .unverified, .failed].map(HarnessEvidence.label),
                       ["Verified by publisher", "Unchanged since first seen", "Unverified", "Failed"])
    }

    func testCopyRowsGroupedByHarnessInPathOrder() throws {
        let catalogue = try HarnessCatalogue.bundled()
        let groups = HarnessPresentation.groups([verdict("codex-cli", "~/c", rank: nil), verdict("claude-code", "~/b", rank: 1),
                                                 verdict("codex-cli", "~/a", rank: 0), verdict("claude-code", "~/a", rank: 0)],
                                                catalogue: catalogue, peer: nil)
        XCTAssertEqual(groups.map(\.label), ["Claude Code", "Codex CLI"], "catalogue order")
        XCTAssertEqual(groups[1].rows.map(\.verdict.copy.placeLabel), ["~/a", "~/c"], "PATH order, known places last")
    }

    func testPeerShownAsAlsoChecked() throws {
        let peer = HarnessReport.make(producer: "SonoYa 0.7", at: Date(), verdicts: [verdict("codex-cli", "~/a", rank: 0, level: .verifiedByPublisher)], items: [], findings: [])
        let groups = HarnessPresentation.groups([verdict("codex-cli", "~/a", rank: 0)], catalogue: try HarnessCatalogue.bundled(), peer: peer)
        XCTAssertEqual(groups[0].rows[0].peerLine, "SonoYa also checked this: Verified by publisher")
        XCTAssertEqual(groups[0].rows[0].verdict.level, .unverified)
    }

    func testDisclosureShownBeforeEnablingOnline() throws {
        let text = HarnessPresentation.onlineConfirmation(catalogue: try HarnessCatalogue.bundled())
        XCTAssertTrue(text.contains("registry.npmjs.org"))
        XCTAssertTrue(text.contains("never a path or file contents"))
    }

    func testHarnessCapabilitiesAreObservations() {
        for id in ["harness.integrity", "harness.baseline"] {
            let capability = Capabilities.all.first { $0.id == id }
            XCTAssertEqual(capability?.kind, .observation, id)
            XCTAssertEqual(capability?.destination, "Harnesses", id)
        }
    }

    func testNoCopyContainsSafe() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AISwitch/HarnessViews.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        let literals = try NSRegularExpression(pattern: #""([^"\\]|\\.)*""#).matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        XCTAssertGreaterThan(literals.count, 10)
        let banned = try NSRegularExpression(pattern: #"\b(safe|Safe|OK)\b"#)
        for literal in literals { XCTAssertNil(banned.firstMatch(in: literal, range: NSRange(literal.startIndex..., in: literal)), literal) }
    }
}

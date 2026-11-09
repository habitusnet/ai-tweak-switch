import XCTest
@testable import AISwitchCore

private struct FakeSignatures: SignatureReader {
    var readings: [String: SignatureReading] = [:]
    func read(_ path: String) -> SignatureReading { readings[path] ?? SignatureReading(state: .unsigned, teamID: nil) }
}

final class HarnessEvidenceTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let made = fm.temporaryDirectory.appendingPathComponent("evidence-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        dir = URL(fileURLWithPath: String(cString: realpath(made.path, nil)), isDirectory: true)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: dir) }

    private func catalogue() throws -> HarnessCatalogue { try HarnessCatalogue.bundled() }

    private func copy(_ name: String, contents: String = "binary", harness: String = "claude-code", version: String? = "1.0.0",
                      method: InstallMethod = .nativeInstaller, rank: Int? = 0) throws -> HarnessCopy {
        let url = dir.appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return HarnessCopy(harnessID: harness, originalPath: url.path, resolvedPath: url.path, placeLabel: "~/\(name)",
                           method: method, version: version, pathRank: rank, oneOffTrace: false)
    }

    private func judge(_ copies: [HarnessCopy], _ signatures: FakeSignatures = FakeSignatures(), records: HarnessRecords? = nil,
                       online: [String: OnlineResult] = [:]) throws -> (verdicts: [CopyVerdict], records: HarnessRecords) {
        HarnessEvidence.judge(copies: copies, catalogue: try catalogue(), signatures: signatures, records: records, online: online, now: Date(timeIntervalSince1970: 1_000))
    }

    func testValidSignatureExpectedTeamIsVerified() throws {
        let c = try copy("claude")
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .valid, teamID: "Q6L2SF6YDW")])).verdicts[0]
        XCTAssertEqual(v.level, .verifiedByPublisher)
        XCTAssertTrue(v.evidence.contains("Apple signature valid, team Q6L2SF6YDW"))
    }

    func testValidSignatureOtherTeamFails() throws {
        let c = try copy("claude")
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .valid, teamID: "ZZZZZZZZZZ")])).verdicts[0]
        XCTAssertEqual(v.level, .failed)
        XCTAssertEqual(v.findings.map(\.kind), [.wrongTeam])
    }

    func testAdhocSignatureIsNotWrongTeam() throws {
        let c = try copy("opencode", harness: "opencode", method: .homebrew)
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .valid, teamID: nil)])).verdicts[0]
        XCTAssertEqual(v.level, .unverified)
        XCTAssertTrue(v.findings.isEmpty)
        XCTAssertTrue(v.evidence.contains("Ad-hoc signature, no developer team"))
    }

    func testUnsignedCopyWherePublisherSignsFails() throws {
        let c = try copy("versions/9.9.9", harness: "claude-code", version: "9.9.9", method: .nativeInstaller)
        let v = try judge([c]).verdicts[0]
        XCTAssertEqual(v.level, .failed)
        XCTAssertEqual(v.findings.map(\.kind), [.wrongTeam])
    }

    func testAdhocCopyWherePublisherSignsFails() throws {
        let c = try copy("versions/9.9.9", harness: "claude-code", version: "9.9.9", method: .nativeInstaller)
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .valid, teamID: nil)])).verdicts[0]
        XCTAssertEqual(v.level, .failed)
        XCTAssertEqual(v.findings.map(\.kind), [.wrongTeam])
    }

    func testUnsignedCaskCopyFails() throws {
        let c = try copy("Caskroom/codex/1.0.0/codex", harness: "codex-cli", method: .homebrew)
        XCTAssertEqual(try judge([c]).verdicts[0].level, .failed)
    }

    func testUnsignedNpmCopyOfASignedHarnessIsNotFailed() throws {
        let c = try copy("lib/node_modules/@anthropic-ai/claude-code/cli.js", harness: "claude-code", method: .npmGlobal)
        XCTAssertEqual(try judge([c]).verdicts[0].level, .unverified)
    }

    func testInvalidSignatureFails() throws {
        let c = try copy("claude")
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .invalid, teamID: nil)])).verdicts[0]
        XCTAssertEqual(v.level, .failed)
        XCTAssertEqual(v.findings.map(\.kind), [.signatureInvalid])
    }

    func testUnsignedFirstSightingIsUnverified() throws {
        let c = try copy("gemini", harness: "gemini-cli")
        let result = try judge([c])
        XCTAssertEqual(result.verdicts[0].level, .unverified)
        XCTAssertEqual(result.records.copies[c.resolvedPath]?.version, "1.0.0")
        XCTAssertNotNil(result.records.copies[c.resolvedPath]?.sha256)
    }

    func testUnsignedSameHashLaterIsUnchangedSinceFirstSeen() throws {
        let c = try copy("gemini", harness: "gemini-cli")
        let first = try judge([c])
        XCTAssertEqual(try judge([c], records: first.records).verdicts[0].level, .unchangedSinceFirstSeen)
    }

    func testSameVersionDifferentHashFails() throws {
        let c = try copy("gemini", harness: "gemini-cli")
        let first = try judge([c])
        let changed = try copy("gemini", contents: "tampered", harness: "gemini-cli")
        let result = try judge([changed], records: first.records)
        XCTAssertEqual(result.verdicts[0].level, .failed)
        XCTAssertEqual(result.verdicts[0].findings.map(\.kind), [.changedSameVersion])
        XCTAssertEqual(result.records.copies[c.resolvedPath]?.sha256, first.records.copies[c.resolvedPath]?.sha256, "a failed copy never becomes first seen")
    }

    func testVersionChangeWithoutMethodMarkerChangeIsSilentUpdate() throws {
        let c = try copy("gemini", harness: "gemini-cli")
        let first = try judge([c])
        let updated = try copy("gemini", contents: "new build", harness: "gemini-cli", version: "1.1.0")
        let v = try judge([updated], records: first.records).verdicts[0]
        XCTAssertTrue(v.findings.map(\.kind).contains(.silentUpdate))
        XCTAssertEqual(v.level, .unverified)
    }

    func testVersionChangeWithMethodMarkerChangeIsNotSilent() throws {
        try Data("{}".utf8).write(to: dir.appendingPathComponent("package.json"))
        let c = try copy("gemini", harness: "gemini-cli", method: .npmGlobal)
        let first = try judge([c])
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 5_000_000)], ofItemAtPath: dir.appendingPathComponent("package.json").path)
        let updated = try copy("gemini", contents: "new build", harness: "gemini-cli", version: "1.1.0", method: .npmGlobal)
        XCTAssertFalse(try judge([updated], records: first.records).verdicts[0].findings.map(\.kind).contains(.silentUpdate))
    }

    func testShadowingWhenFirstOnPathIsWeaker() throws {
        let weak = try copy("a/claude", rank: 0)
        let strong = try copy("b/claude", rank: 1)
        let verdicts = try judge([weak, strong], FakeSignatures(readings: [strong.resolvedPath: .init(state: .valid, teamID: "Q6L2SF6YDW")])).verdicts
        XCTAssertTrue(verdicts[0].findings.map(\.kind).contains(.shadowing))
        XCTAssertFalse(verdicts[1].findings.map(\.kind).contains(.shadowing))
    }

    func testUnexpectedPlace() throws {
        let c = try copy("odd/claude", method: .unknown)
        XCTAssertTrue(try judge([c]).verdicts[0].findings.map(\.kind).contains(.unexpectedPlace))
    }

    func testOnlineResultsApply() throws {
        let a = try copy("a/gemini", harness: "gemini-cli"), b = try copy("b/gemini", harness: "gemini-cli", rank: 1), c = try copy("c/gemini", harness: "gemini-cli", rank: 2)
        let verdicts = try judge([a, b, c], online: [a.resolvedPath: .init(outcome: .matches, evidence: "matches npm 1.0.0"),
                                                     b.resolvedPath: .init(outcome: .differs, evidence: "cli.js differs"),
                                                     c.resolvedPath: .init(outcome: .unavailable, evidence: "registry unreachable")]).verdicts
        XCTAssertEqual(verdicts[0].level, .verifiedByPublisher)
        XCTAssertEqual(verdicts[1].level, .failed)
        XCTAssertEqual(verdicts[1].findings.map(\.kind), [.publisherMismatch])
        XCTAssertEqual(verdicts[2].level, .unverified)
        XCTAssertTrue(verdicts[2].evidence.contains("registry unreachable"))
    }

    func testNoLevelEverSaysSafe() throws {
        let entries = try catalogue().harnesses
        let copies = [try copy("a/claude"), try copy("b/claude", rank: 1, ), try copy("odd/claude", method: .unknown, rank: 2)]
        let verdicts = try judge(copies, FakeSignatures(readings: [copies[0].resolvedPath: .init(state: .invalid, teamID: nil),
                                                                    copies[1].resolvedPath: .init(state: .valid, teamID: "Q6L2SF6YDW")])).verdicts
        let pattern = try NSRegularExpression(pattern: #"\b(safe|OK)\b"#)
        for verdict in verdicts {
            let entry = try XCTUnwrap(entries.first { $0.id == verdict.copy.harnessID })
            for text in verdict.evidence + verdict.findings.map(\.detail) + HarnessEvidence.fixSteps(for: verdict, entry: entry) {
                XCTAssertNil(pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), text)
            }
        }
    }

    func testFailedCopyHasReinstallFixSteps() throws {
        let c = try copy("claude")
        let v = try judge([c], FakeSignatures(readings: [c.resolvedPath: .init(state: .invalid, teamID: nil)])).verdicts[0]
        let steps = HarnessEvidence.fixSteps(for: v, entry: try XCTUnwrap(try catalogue().harnesses.first { $0.id == "claude-code" }))
        XCTAssertTrue(steps.contains { $0.contains("Don't run") })
        XCTAssertTrue(steps.contains { $0.contains("claude.ai/install.sh") })
    }

    func testRecordsRoundTripAndFailClosed() throws {
        let records = HarnessRecords(copies: ["/x": CopyRecord(version: "1", sha256: "ab", firstSeen: Date(timeIntervalSince1970: 7), methodMarker: nil)])
        try records.save(to: dir)
        XCTAssertEqual(try HarnessRecords.load(from: dir)?.copies["/x"]?.sha256, "ab")
        let file = dir.appendingPathComponent(HarnessRecords.fileName)
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: dir.appendingPathComponent("elsewhere.json"))
        XCTAssertThrowsError(try HarnessRecords.load(from: dir))
    }

    func testSecStaticCodeReaderOnSystemBinaryAndScript() throws {
        let reader = SecStaticCodeReader()
        XCTAssertEqual(reader.read("/usr/bin/true").state, .valid)
        let script = try copy("script.sh", contents: "#!/bin/sh\necho\n")
        XCTAssertEqual(reader.read(script.resolvedPath).state, .unsigned)
    }
}

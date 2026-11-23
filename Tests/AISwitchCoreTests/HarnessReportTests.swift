import CryptoKit
import XCTest
@testable import AISwitchCore

final class HarnessReportTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default
    private static let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override func setUpWithError() throws {
        let made = fm.temporaryDirectory.appendingPathComponent("report-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        dir = URL(fileURLWithPath: String(cString: realpath(made.path, nil)), isDirectory: true)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: dir) }

    private func sample() -> HarnessReport {
        let copy = HarnessCopy(harnessID: "claude-code", originalPath: "/Users/someone/.local/bin/claude", resolvedPath: "/Users/someone/.local/share/claude/versions/2.1.0",
                               placeLabel: "~/.local/bin/claude", method: .nativeInstaller, version: "2.1.0", pathRank: 0, oneOffTrace: false)
        let verdict = CopyVerdict(copy: copy, level: .unverified, evidence: ["No Apple signature"],
                                  findings: [CopyFinding(kind: .shadowing, detail: "Your PATH finds this copy first.")], sha256: "ab")
        let item = BaselineItem(harnessID: "claude-code", kind: .skill, name: "deploy", placeLabel: "~/.claude/skills/deploy", linkTargetLabel: nil,
                                files: [BaselineFile(relativePath: "SKILL.md", sha256: "cd", text: "SECRET SKILL TEXT")])
        let finding = BaselineFinding(kind: .looksRisky, itemIDs: [item.id], rule: "pipe-to-shell", line: 3, detail: "Pipes a download straight into a shell (SKILL.md, line 3).")
        return HarnessReport.make(producer: "AI Switch 0.9", at: Date(timeIntervalSince1970: 0), verdicts: [verdict], items: [item], findings: [finding])
    }

    private func encoded(_ report: HarnessReport) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: try HarnessReport.encoder.encode(report)) as? [String: Any])
    }

    func testReportHasNoTextOrAbsolutePaths() throws {
        let data = try HarnessReport.encoder.encode(sample())
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("SECRET SKILL TEXT"))
        XCTAssertFalse(text.contains("\"text\""))
        XCTAssertFalse(text.contains("/Users/"))
    }

    func testSchemaMatchesEncoder() throws {
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: Self.repoRoot.appendingPathComponent("docs/contracts/HarnessIntegrity-v1.schema.json"))) as? [String: Any])
        let baselineSchema = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: Self.repoRoot.appendingPathComponent("docs/contracts/ExtensionBaseline-v1.schema.json"))) as? [String: Any])
        let report = try encoded(sample())
        try validate(report, schema, definitions: ["ExtensionBaseline": baselineSchema], path: "$")
    }

    /// Checks required keys, no unknown keys, and value kinds, which is all these schemas use.
    private func validate(_ value: Any, _ schema: [String: Any], definitions: [String: [String: Any]], path: String) throws {
        if let ref = schema["$ref"] as? String, let name = ref.split(separator: "/").last.flatMap({ String($0).replacingOccurrences(of: "-v1.schema.json", with: "") }),
           let target = definitions[name] { return try validate(value, target, definitions: definitions, path: path) }
        let types = (schema["type"] as? [String]) ?? [schema["type"] as? String].compactMap { $0 }
        if let constant = schema["const"] as? String { XCTAssertEqual(value as? String, constant, path) }
        if let options = schema["enum"] as? [String] { XCTAssertTrue(options.contains(value as? String ?? ""), "\(path): \(value)") }
        if value is NSNull { XCTAssertTrue(types.contains("null"), path); return }
        if let object = value as? [String: Any] {
            XCTAssertTrue(types.contains("object"), path)
            let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
            for key in schema["required"] as? [String] ?? [] { XCTAssertNotNil(object[key], "\(path).\(key) required") }
            if schema["additionalProperties"] as? Bool == false { for key in object.keys { XCTAssertNotNil(properties[key], "\(path).\(key) not in schema") } }
            for (key, inner) in object { if let sub = properties[key] { try validate(inner, sub, definitions: definitions, path: "\(path).\(key)") } }
        } else if let array = value as? [Any] {
            XCTAssertTrue(types.contains("array"), path)
            if let items = schema["items"] as? [String: Any] { for (i, inner) in array.enumerated() { try validate(inner, items, definitions: definitions, path: "\(path)[\(i)]") } }
        } else if value is String {
            if schema["const"] == nil && schema["enum"] == nil { XCTAssertTrue(types.contains("string"), path) }
        } else if let number = value as? NSNumber {
            XCTAssertTrue(types.contains("integer") || types.contains("number") || (types.contains("boolean") && CFGetTypeID(number) == CFBooleanGetTypeID()), path)
        }
    }

    func testSchemaHashMatchesVersion() throws {
        for (name, expected) in HarnessReport.schemaHashes {
            let data = try Data(contentsOf: Self.repoRoot.appendingPathComponent("docs/contracts/\(name)"))
            XCTAssertEqual(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), expected, name)
        }
        XCTAssertEqual(Set(HarnessReport.schemaHashes.keys), ["HarnessIntegrity-v1.schema.json", "ExtensionBaseline-v1.schema.json"])
    }

    func testWriteAndReadPeerRoundTrip() throws {
        try HarnessReport.write(sample(), to: dir)
        let read = try XCTUnwrap(HarnessReport.readPeer(at: dir.appendingPathComponent(HarnessReport.fileName)))
        XCTAssertEqual(read.copies.first?.level, .unverified)
        XCTAssertEqual((try fm.attributesOfItem(atPath: dir.appendingPathComponent(HarnessReport.fileName).path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testPeerReportNeverRaisesOwnLevel() throws {
        var peerReport = sample()
        peerReport = HarnessReport(contract: peerReport.contract, producer: "SonoYa 0.7.0", generatedAt: peerReport.generatedAt,
                                   copies: peerReport.copies.map { ReportCopy(harnessID: $0.harnessID, placeLabel: $0.placeLabel, method: $0.method, version: $0.version,
                                                                              level: .verifiedByPublisher, evidence: $0.evidence, findings: $0.findings) },
                                   baseline: peerReport.baseline)
        let own = sample().copies[0]
        XCTAssertEqual(HarnessReport.peerLine(for: own, peer: peerReport), "SonoYa also checked this: Verified by publisher")
        XCTAssertEqual(own.level, .unverified)
    }

    func testPeerUnknownContractIgnored() throws {
        let url = dir.appendingPathComponent("peer.json")
        var object = try encoded(sample()); object["contract"] = "HarnessIntegrity/v9"
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        XCTAssertNil(HarnessReport.readPeer(at: url))
        try Data("not json".utf8).write(to: url)
        XCTAssertNil(HarnessReport.readPeer(at: url))
        XCTAssertNil(HarnessReport.readPeer(at: dir.appendingPathComponent("missing.json")))
    }

    func testInstructionItemsNeverReachTheReport() throws {
        func instruction(_ place: String) -> BaselineItem {
            BaselineItem(harnessID: "claude-code", kind: .instructions, name: "CLAUDE.md", placeLabel: place, linkTargetLabel: nil,
                         files: [BaselineFile(relativePath: "CLAUDE.md", sha256: "ee", text: "SAME TEXT")])
        }
        let a = instruction("~/.claude/CLAUDE.md"), b = instruction("~/.claude/other/CLAUDE.md")
        let skill = BaselineItem(harnessID: "claude-code", kind: .skill, name: "deploy", placeLabel: "~/.claude/skills/deploy", linkTargetLabel: nil,
                                 files: [BaselineFile(relativePath: "SKILL.md", sha256: "cd", text: "x")])
        let findings = BaselineFindings.compare(reference: nil, current: [a, b, skill], since: "now")
            + [BaselineFinding(kind: .new, itemIDs: [a.id, skill.id], rule: nil, line: nil, detail: "mixed")]
        XCTAssertTrue(findings.contains { $0.itemIDs.contains(a.id) })
        let report = HarnessReport.make(producer: "AI Switch", at: Date(), verdicts: [], items: [a, b, skill], findings: findings)
        XCTAssertEqual(report.baseline.items.map(\.id), [skill.id])
        XCTAssertFalse(report.baseline.findings.contains { $0.itemIDs.isEmpty })
        XCTAssertFalse(report.baseline.findings.flatMap(\.itemIDs).contains { $0.contains("|instructions|") })
        // A non-duplicate finding that also named an instruction file is dropped: its detail may name that file.
        XCTAssertFalse(report.baseline.findings.contains { $0.detail == "mixed" })
    }

    func testRemovedInstructionFilesAndMixedDuplicatesLeaveNoTrace() throws {
        let instruction = BaselineItem(harnessID: "claude-code", kind: .instructions, name: "CLAUDE.md", placeLabel: "~/.claude/CLAUDE.md",
                                       linkTargetLabel: nil, files: [BaselineFile(relativePath: "CLAUDE.md", sha256: "ee", text: "SAME")])
        func skill(_ place: String) -> BaselineItem {
            BaselineItem(harnessID: "claude-code", kind: .skill, name: "deploy", placeLabel: place, linkTargetLabel: nil,
                         files: [BaselineFile(relativePath: "CLAUDE.md", sha256: "ee", text: "SAME")])
        }
        let a = skill("~/.claude/skills/a"), b = skill("~/.claude/skills/b")
        // The instruction file was reviewed and is now gone: it is absent from the items the report is made from.
        let reference = [instruction.id: ReviewedEntry(sha256: instruction.sha256, name: instruction.name)]
        let removed = BaselineFindings.compare(reference: reference, current: [a, b], since: "your last review")
        XCTAssertTrue(removed.contains { $0.kind == .removed && $0.itemIDs == [instruction.id] })
        let duplicate = BaselineFindings.compare(reference: nil, current: [instruction, a, b], since: "now")
        XCTAssertTrue(duplicate.contains { $0.kind == .duplicate && $0.itemIDs.count == 3 })
        let report = HarnessReport.make(producer: "AI Switch", at: Date(), verdicts: [], items: [a, b], findings: removed + duplicate)
        let text = try HarnessReport.encodedText(report)
        XCTAssertFalse(text.contains("CLAUDE.md\""), "no instruction id, name or place")
        XCTAssertFalse(text.contains("~/.claude/CLAUDE.md"))
        let rebuilt = try XCTUnwrap(report.baseline.findings.first { $0.kind == .duplicate })
        XCTAssertEqual(rebuilt.itemIDs, [a.id, b.id].sorted())
        XCTAssertEqual(rebuilt.detail, "The same content is installed in 2 places: ~/.claude/skills/a, ~/.claude/skills/b.")
        // One skill left with the instruction file is no longer a duplicate.
        let pair = BaselineFindings.compare(reference: nil, current: [instruction, a], since: "now")
        let single = HarnessReport.make(producer: "AI Switch", at: Date(), verdicts: [], items: [instruction, a], findings: pair)
        XCTAssertFalse(single.baseline.findings.contains { $0.kind == .duplicate })
    }
}

import Foundation

/// One copy as `HarnessIntegrity/v1` reports it: labels only, never an absolute path.
public struct ReportCopy: Codable, Sendable, Equatable {
    public let harnessID: String
    public let placeLabel: String
    public let method: InstallMethod
    public let version: String?
    public let level: EvidenceLevel
    public let evidence: [String]
    public let findings: [CopyFindingKind]
}

public struct ReportItem: Codable, Sendable, Equatable {
    public let id: String
    public let harnessID: String
    public let kind: ExtensionKind
    public let name: String
    public let placeLabel: String
    public let sha256: String
}

/// `ExtensionBaseline/v1`: item metadata, hashes and findings. The schema has no field for text.
public struct BaselineReport: Codable, Sendable, Equatable {
    public let contract: String
    public let items: [ReportItem]
    public let findings: [BaselineFinding]
}

/// The report AI Switch writes for other tools (SonoYa) to read, and the reader for theirs.
/// Contract definitions: `docs/contracts/` (canonical copies).
public struct HarnessReport: Codable, Sendable, Equatable {
    public static let contractName = "HarnessIntegrity/v1"
    public static let baselineContractName = "ExtensionBaseline/v1"
    public static let fileName = "harness-report.json"
    static let maxPeerBytes = 8 * 1_048_576
    /// SHA-256 of each schema file. A schema change without a new contract version fails the tests.
    public static let schemaHashes: [String: String] = [
        "HarnessIntegrity-v1.schema.json": "2f06e0f2dc6dae41cfa1eb05edbdc02d69ca5c407f2d6a5635fba6238c1b7abd",
        "ExtensionBaseline-v1.schema.json": "0c4e11b211d0092b955044d44f73aeab2e5847c0e87b99ffa8edd1f8b442cbaa",
    ]
    public static var sonoyaReportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SonoYa/\(fileName)")
    }

    public let contract: String
    public let producer: String
    public let generatedAt: Date
    public let copies: [ReportCopy]
    public let baseline: BaselineReport

    public init(contract: String, producer: String, generatedAt: Date, copies: [ReportCopy], baseline: BaselineReport) {
        self.contract = contract; self.producer = producer; self.generatedAt = generatedAt; self.copies = copies; self.baseline = baseline
    }

    public static func make(producer: String, at date: Date, verdicts: [CopyVerdict], items: [BaselineItem], findings: [BaselineFinding]) -> HarnessReport {
        // Instruction files are personal prose: they stay in the local baseline and never enter the shared report.
        let instructionIDs = Set(items.filter { $0.kind == .instructions }.map(\.id))
        let items = items.filter { $0.kind != .instructions }
        let findings = findings.compactMap { finding -> BaselineFinding? in
            let ids = finding.itemIDs.filter { !instructionIDs.contains($0) }
            guard !ids.isEmpty else { return nil }
            return BaselineFinding(kind: finding.kind, itemIDs: ids, rule: finding.rule, line: finding.line, detail: finding.detail)
        }
        return HarnessReport(
            contract: contractName, producer: producer, generatedAt: date,
            copies: verdicts.map { ReportCopy(harnessID: $0.copy.harnessID, placeLabel: $0.copy.placeLabel, method: $0.copy.method,
                                              version: $0.copy.version, level: $0.level, evidence: $0.evidence, findings: $0.findings.map(\.kind)) },
            baseline: BaselineReport(contract: baselineContractName,
                                     items: items.map { ReportItem(id: $0.id, harnessID: $0.harnessID, kind: $0.kind, name: $0.name, placeLabel: $0.placeLabel, sha256: $0.sha256) },
                                     findings: findings))
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return e }
    /// The report as text for a save panel, with the same encoding as the file the check writes.
    public static func encodedText(_ report: HarnessReport) throws -> String {
        String(decoding: try encoder.encode(report), as: UTF8.self)
    }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    public static func write(_ report: HarnessReport, to directory: URL) throws {
        try AppDataFile.save(try encoder.encode(report), to: directory.appendingPathComponent(fileName))
    }

    /// Reads another tool's report: a regular file owned by this user, bounded, with a known contract. Anything
    /// else reads as absent, never as an error the person must handle.
    public static func readPeer(at url: URL) -> HarnessReport? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size <= maxPeerBytes,
              let data = FileManager.default.contents(atPath: url.path),
              let report = try? decoder.decode(HarnessReport.self, from: data),
              report.contract == contractName, report.baseline.contract == baselineContractName else { return nil }
        return report
    }

    /// "<Producer> also checked this: <level>", for the same harness at the same place. Information only: the
    /// caller's own level is never changed by it.
    public static func peerLine(for copy: ReportCopy, peer: HarnessReport?) -> String? {
        guard let peer, let match = peer.copies.first(where: { $0.harnessID == copy.harnessID && $0.placeLabel == copy.placeLabel }) else { return nil }
        let name = peer.producer.split(separator: " ").first.map(String.init) ?? peer.producer
        return "\(name) also checked this: \(HarnessEvidence.label(match.level))"
    }
}

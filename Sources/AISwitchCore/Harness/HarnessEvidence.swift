import CryptoKit
import Foundation
import Security

/// How strongly a copy is shown to be what its publisher released. The best level states what was checked;
/// no level says a copy is harmless.
public enum EvidenceLevel: String, Codable, Sendable, Comparable {
    case verifiedByPublisher, unchangedSinceFirstSeen, unverified, failed

    var strength: Int {
        switch self { case .verifiedByPublisher: return 3; case .unchangedSinceFirstSeen: return 2; case .unverified: return 1; case .failed: return 0 }
    }
    public static func < (a: EvidenceLevel, b: EvidenceLevel) -> Bool { a.strength < b.strength }
}

public enum SignatureState: String, Codable, Sendable { case valid, invalid, unsigned, unsupported, unknown }

public struct SignatureReading: Codable, Sendable, Equatable {
    public let state: SignatureState
    public let teamID: String?
    public init(state: SignatureState, teamID: String?) { self.state = state; self.teamID = teamID }
}

public protocol SignatureReader: Sendable { func read(_ path: String) -> SignatureReading }

/// Reads Apple code signatures with the Security framework, offline. Nothing is executed and Gatekeeper is not consulted.
public struct SecStaticCodeReader: SignatureReader {
    public init() {}

    /// Statuses that mean the signature is present but broken. Anything not listed reads as `unknown`, never `invalid`.
    static let brokenStatuses: Set<OSStatus> = [errSecCSSignatureFailed, errSecCSSignatureInvalid, errSecCSBadResource,
                                                errSecCSResourcesNotSealed, errSecCSResourcesNotFound, errSecCSBadMainExecutable,
                                                errSecCSInfoPlistFailed, errSecCSResourceDirectoryFailed, errSecCSSignatureUnsupported]

    public func read(_ path: String) -> SignatureReading {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else {
            return SignatureReading(state: .unsupported, teamID: nil)
        }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        let status = SecStaticCodeCheckValidity(code, flags, nil)
        let state: SignatureState
        switch status {
        case errSecSuccess: state = .valid
        case errSecCSUnsigned: return SignatureReading(state: .unsigned, teamID: nil)
        default: state = Self.brokenStatuses.contains(status) ? .invalid : .unknown
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any] else { return SignatureReading(state: state, teamID: nil) }
        return SignatureReading(state: state, teamID: values[kSecCodeInfoTeamIdentifier as String] as? String)
    }
}

public enum CopyFindingKind: String, Codable, Sendable {
    case signatureInvalid, wrongTeam, changedSameVersion, shadowing, silentUpdate, unexpectedPlace, publisherMismatch
}

public struct CopyFinding: Codable, Sendable, Hashable {
    public let kind: CopyFindingKind
    public let detail: String
    public init(kind: CopyFindingKind, detail: String) { self.kind = kind; self.detail = detail }
}

public struct CopyVerdict: Codable, Sendable {
    public let copy: HarnessCopy
    public var level: EvidenceLevel
    public var evidence: [String]
    public var findings: [CopyFinding]
    public let sha256: String?
}

public enum OnlineOutcome: String, Codable, Sendable { case matches, differs, unavailable }

public struct OnlineResult: Codable, Sendable {
    public let outcome: OnlineOutcome
    public let evidence: String
    public init(outcome: OnlineOutcome, evidence: String) { self.outcome = outcome; self.evidence = evidence }
}

public enum HarnessEvidence {
    public static let maxHashBytes: Int64 = 512 * 1_048_576

    /// Install methods whose copies carry the publisher's team signature: its own installer, a Homebrew cask,
    /// an app bundle. Homebrew formulae (bottles are ad-hoc) and npm/Python packages do not.
    static func publisherSigns(_ copy: HarnessCopy) -> Bool {
        switch copy.method {
        case .nativeInstaller, .applications: return true
        case .homebrew: return copy.resolvedPath.contains("/Caskroom/")
        default: return false
        }
    }

    public static func judge(copies: [HarnessCopy], catalogue: HarnessCatalogue, signatures: SignatureReader, records: HarnessRecords?,
                             online: [String: OnlineResult], now: Date = Date()) -> (verdicts: [CopyVerdict], records: HarnessRecords) {
        var updated = records ?? HarnessRecords()
        let entries = Dictionary(uniqueKeysWithValues: catalogue.harnesses.map { ($0.id, $0) })
        var verdicts: [CopyVerdict] = copies.map { copy in
            let entry = entries[copy.harnessID]
            var evidence: [String] = []
            var findings: [CopyFinding] = []
            var level: EvidenceLevel?

            if !copy.oneOffTrace {
                let signature = signatures.read(copy.resolvedPath)
                switch signature.state {
                case .valid where signature.teamID == nil:
                    // Ad-hoc (as Homebrew bottles are): intact, but no publisher to compare with.
                    evidence.append("Ad-hoc signature, no developer team")
                case .valid:
                    let team = signature.teamID ?? "none"
                    if let expected = entry?.teamID {
                        if signature.teamID == expected {
                            level = .verifiedByPublisher
                            evidence.append("Apple signature valid, team \(team)")
                        } else {
                            level = .failed
                            findings.append(CopyFinding(kind: .wrongTeam, detail: "Signed by team \(team), but \(entry?.label ?? copy.harnessID) is signed by team \(expected)."))
                        }
                    } else {
                        evidence.append("Apple signature valid, team \(team); no expected team is on record for this harness")
                    }
                case .invalid:
                    level = .failed
                    findings.append(CopyFinding(kind: .signatureInvalid, detail: "Its Apple code signature is broken."))
                case .unsigned: evidence.append("No Apple signature")
                case .unsupported, .unknown: evidence.append("Apple signature could not be read")
                }
                // Where the publisher always signs (its own installer, its cask, an app bundle), a copy with no
                // team signature is not the publisher's build, whatever version folder it sits in.
                if let expected = entry?.teamID, signature.teamID == nil, [.unsigned, .valid].contains(signature.state),
                   publisherSigns(copy) {
                    level = .failed
                    findings.append(CopyFinding(kind: .wrongTeam, detail: "It has no publisher signature, but \(entry?.label ?? copy.harnessID) installed this way is signed by team \(expected)."))
                }
            }

            if let result = online[copy.resolvedPath] {
                evidence.append(result.evidence)
                switch result.outcome {
                case .matches where level != .failed: level = .verifiedByPublisher
                case .differs:
                    level = .failed
                    findings.append(CopyFinding(kind: .publisherMismatch, detail: "It differs from what the publisher released: \(result.evidence)."))
                default: break
                }
            }

            let digest = copy.oneOffTrace ? nil : sha256(copy.resolvedPath)
            if digest == nil, !copy.oneOffTrace { evidence.append("Too large or unreadable to hash") }
            let marker = methodMarker(for: copy)
            if let digest {
                let previous = updated.copies[copy.resolvedPath]
                if let previous, previous.version == copy.version {
                    if previous.sha256 == digest {
                        if level == nil { level = .unchangedSinceFirstSeen }
                    } else if level != .verifiedByPublisher {
                        level = .failed
                        findings.append(CopyFinding(kind: .changedSameVersion, detail: "The file changed while its version stayed \(copy.version ?? "unknown")."))
                    }
                } else if let previous {
                    if previous.methodMarker == nil || previous.methodMarker == marker {
                        findings.append(CopyFinding(kind: .silentUpdate, detail: "It changed from \(previous.version ?? "an unknown version") to \(copy.version ?? "an unknown version") without a change AI Switch can see in how it was installed."))
                    }
                }
                if level != .failed, previous == nil || previous?.version != copy.version || previous?.sha256 == digest {
                    let firstSeen = previous?.version == copy.version ? (previous?.firstSeen ?? now) : now
                    updated.copies[copy.resolvedPath] = CopyRecord(version: copy.version, sha256: digest, firstSeen: firstSeen, methodMarker: marker)
                }
            }
            if copy.method == .unknown {
                findings.append(CopyFinding(kind: .unexpectedPlace, detail: "It is outside every place \(entry?.label ?? copy.harnessID) is normally installed."))
            }
            return CopyVerdict(copy: copy, level: level ?? .unverified, evidence: evidence, findings: findings, sha256: digest)
        }

        // Shadowing: the copy PATH finds first is weaker than a later one of the same harness.
        for harness in Set(verdicts.map(\.copy.harnessID)) {
            let ranked = verdicts.indices.filter { verdicts[$0].copy.harnessID == harness && verdicts[$0].copy.pathRank != nil }
                .sorted { verdicts[$0].copy.pathRank! < verdicts[$1].copy.pathRank! }
            guard let first = ranked.first, let best = ranked.dropFirst().max(by: { verdicts[$0].level < verdicts[$1].level }),
                  verdicts[first].level < verdicts[best].level else { continue }
            let other = verdicts[best].copy.placeLabel
            verdicts[first].findings.append(CopyFinding(kind: .shadowing,
                detail: "Your PATH finds this copy first, but the copy at \(other) has stronger evidence (\(label(verdicts[best].level)))."))
        }
        return (verdicts, updated)
    }

    public static func label(_ level: EvidenceLevel) -> String {
        switch level {
        case .verifiedByPublisher: return "Verified by publisher"
        case .unchangedSinceFirstSeen: return "Unchanged since first seen"
        case .unverified: return "Unverified"
        case .failed: return "Failed"
        }
    }

    /// Steps the person can take; AI Switch never takes them itself.
    public static func fixSteps(for verdict: CopyVerdict, entry: HarnessEntry) -> [String] {
        var steps: [String] = []
        let kinds = Set(verdict.findings.map(\.kind))
        let reinstall = "Reinstall \(entry.label) from its official source: \(officialInstruction(entry, method: verdict.copy.method))."
        if verdict.level == .failed {
            steps.append("Don't run the copy at \(verdict.copy.placeLabel) until it is replaced.")
            steps.append("Remove it, then \(reinstall.prefix(1).lowercased() + reinstall.dropFirst())")
        }
        if kinds.contains(.shadowing), let finding = verdict.findings.first(where: { $0.kind == .shadowing }) {
            steps.append("\(finding.detail) Remove the first copy, or put the other copy's folder earlier in your PATH.")
        }
        if kinds.contains(.silentUpdate) {
            steps.append("If you didn't update \(entry.label) yourself, remove this copy and \(reinstall.prefix(1).lowercased() + reinstall.dropFirst())")
        }
        if kinds.contains(.unexpectedPlace), verdict.level != .failed {
            steps.append("If you didn't put this copy at \(verdict.copy.placeLabel), remove it. \(reinstall)")
        }
        if verdict.level == .unverified {
            let checkable = entry.officialSources.contains { [.npm, .githubRelease].contains($0.kind) }
            steps.append(checkable
                ? "No publisher proof could be checked for this copy. Turning on online checks may settle it."
                : "\(entry.label)'s publisher offers no proof AI Switch can check for this copy.")
        }
        return steps
    }

    static func officialInstruction(_ entry: HarnessEntry, method: InstallMethod) -> String {
        guard let source = entry.officialSources.first(where: { $0.method == method }) ?? entry.officialSources.first else {
            return "the publisher's own download page"
        }
        switch source.kind {
        case .npm: return "npm install -g \(source.name)"
        case .homebrewCask: return "brew install --cask \(source.name)"
        case .homebrewFormula: return "brew install \(source.name)"
        case .githubRelease: return "the releases at github.com/\(source.name)"
        case .vendorDownload: return "the installer at \(source.name)"
        case .pypi: return "uv tool install \(source.name)"
        }
    }

    static func sha256(_ path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, Int64(info.st_size) <= maxHashBytes,
              let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        // A pool per chunk: on a background thread each read's buffer otherwise stays allocated until the check
        // ends, which held every hashed byte of every coding agent in memory at once (about 2.3 GB at launch).
        while autoreleasepool(invoking: {
            guard let chunk = try? handle.read(upToCount: 1_048_576), !chunk.isEmpty else { return false }
            hasher.update(data: chunk); return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The install method's own record nearest the copy: a Homebrew receipt or cask metadata, or an npm manifest;
    /// otherwise the containing folder. Path and modification time, so an update made through the method changes it.
    static func methodMarker(for copy: HarnessCopy) -> String? {
        var directory = (copy.resolvedPath as NSString).deletingLastPathComponent
        for _ in 0..<5 {
            for name in ["INSTALL_RECEIPT.json", ".metadata", "package.json"] {
                let candidate = (directory as NSString).appendingPathComponent(name)
                if let date = modified(candidate) { return "\(candidate)@\(date.timeIntervalSince1970)" }
            }
            directory = (directory as NSString).deletingLastPathComponent
        }
        let parent = (copy.resolvedPath as NSString).deletingLastPathComponent
        return copy.method == .nativeInstaller ? modified(parent).map { "\(parent)@\($0.timeIntervalSince1970)" } : nil
    }

    private static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}

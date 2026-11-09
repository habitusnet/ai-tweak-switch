import CryptoKit
import Foundation
import Security

public protocol NotarizationReader: Sendable {
    /// true / false when Apple's notarization requirement could be evaluated, nil when it could not. May contact Apple.
    func isNotarized(_ path: String) -> Bool?
}

/// Evaluates the `notarized` code requirement. For a program without a stapled ticket the Security framework may
/// ask Apple, sending the program's code hash, so this runs only when online checks are on.
public struct SecNotarizationReader: NotarizationReader {
    public init() {}
    public func isNotarized(_ path: String) -> Bool? {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("notarized" as CFString, [], &requirement) == errSecSuccess else { return nil }
        switch SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) {
        case errSecSuccess: return true
        case errSecCSReqFailed: return false
        default: return nil
        }
    }
}

/// Opt-in checks against a publisher's own release records. Each source contacts only its fixed hosts plus the
/// catalogue's redirect hosts; a redirect anywhere else stops the check. Archives are compared only where the
/// published proof covers the installed files, so a missing match never reads as tampering.
public struct OnlineVerifier: Sendable {
    public static let tarballLimit = 64 * 1_048_576
    static let maxComparedFiles = 20_000

    let session: URLSession
    let tar: String
    let notarization: NotarizationReader

    public init(session: URLSession, tar: String = "/usr/bin/tar", notarization: NotarizationReader = SecNotarizationReader()) {
        self.session = session; self.tar = tar; self.notarization = notarization
    }

    public func verify(_ copy: HarnessCopy, source: OfficialSource) async -> OnlineResult {
        var result: OnlineResult
        switch source.kind {
        case .npm: result = await verifyNPM(copy, source: source)
        case .githubRelease: result = await verifyRelease(copy, source: source)
        default: result = OnlineResult(outcome: .unavailable, evidence: "No online check for this install method yet")
        }
        if !copy.oneOffTrace, let notarized = notarization.isNotarized(copy.resolvedPath) {
            let note = notarized ? "Notarized by Apple" : "Apple has no notarization on record for this file"
            result = OnlineResult(outcome: result.outcome, evidence: "\(result.evidence); \(note)")
        }
        return result
    }

    /// What turning on online checks discloses, one line per host.
    public static func disclosure(for catalogue: HarnessCatalogue) -> [String] {
        let sources = catalogue.harnesses.flatMap(\.officialSources)
        var lines: [String] = []
        if sources.contains(where: { $0.kind == .npm }) { lines.append("registry.npmjs.org: a package name and version") }
        if sources.contains(where: { $0.kind == .githubRelease }) {
            lines.append("api.github.com and github.com: a release repository and version")
        }
        let redirects = Set(sources.filter { [.npm, .githubRelease].contains($0.kind) }.flatMap(\.redirectHosts)).sorted()
        lines += redirects.map { "\($0): the release file requested" }
        lines.append("Apple (notarization lookup): a program's code hash")
        return lines
    }

    // MARK: - npm

    private struct Packument: Decodable { struct Dist: Decodable { let tarball: String; let integrity: String? }; let dist: Dist }

    private func verifyNPM(_ copy: HarnessCopy, source: OfficialSource) async -> OnlineResult {
        guard let version = copy.version else { return .init(outcome: .unavailable, evidence: "Its version is unknown, so npm has nothing to compare") }
        guard let root = installedPackageRoot(copy, name: source.name) else {
            return .init(outcome: .unavailable, evidence: "Its npm package folder could not be found")
        }
        let allowed = Set(["registry.npmjs.org"] + source.redirectHosts)
        guard let metadataURL = URL(string: "https://registry.npmjs.org/\(source.name)/\(version)") else {
            return .init(outcome: .unavailable, evidence: "The package name can't form a registry address")
        }
        let metadata: Data
        switch await fetch(metadataURL, allowed: allowed, limit: 4 * 1_048_576) {
        case .failure(let problem): return .init(outcome: .unavailable, evidence: "npm registry: \(problem.text)")
        case .success(let data): metadata = data
        }
        guard let packument = try? JSONDecoder().decode(Packument.self, from: metadata), let tarballURL = URL(string: packument.dist.tarball),
              let integrity = packument.dist.integrity else {
            return .init(outcome: .unavailable, evidence: "npm registry: no integrity value for \(source.name)@\(version)")
        }
        let tarball: Data
        switch await fetch(tarballURL, allowed: allowed, limit: Self.tarballLimit) {
        case .failure(let problem): return .init(outcome: .unavailable, evidence: "npm tarball: \(problem.text)")
        case .success(let data): tarball = data
        }
        guard Self.integrityMatches(integrity, data: tarball) else {
            return .init(outcome: .unavailable, evidence: "The downloaded package didn't match the registry's integrity value")
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("aiswitch-npm-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            try FileManager.default.createDirectory(at: work.appendingPathComponent("out"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let archive = work.appendingPathComponent("package.tgz")
            try tarball.write(to: archive)
            let run = try CommandRunner.run(tar, ["-xzf", archive.path, "-C", work.appendingPathComponent("out").path], timeout: 30)
            guard run.status == 0 else { return .init(outcome: .unavailable, evidence: "The package could not be unpacked") }
        } catch {
            return .init(outcome: .unavailable, evidence: "The package could not be unpacked")
        }
        let out = work.appendingPathComponent("out").path
        guard let top = (try? FileManager.default.contentsOfDirectory(atPath: out))?.first(where: { !$0.hasPrefix(".") }) else {
            return .init(outcome: .unavailable, evidence: "The package was empty")
        }
        let differences = compare(published: (out as NSString).appendingPathComponent(top), installed: root)
        if differences.isEmpty { return .init(outcome: .matches, evidence: "Matches npm \(source.name)@\(version) file by file") }
        return .init(outcome: .differs, evidence: differences.prefix(3).joined(separator: ", ") + " differ from npm \(source.name)@\(version)")
    }

    static func integrityMatches(_ integrity: String, data: Data) -> Bool {
        let sha512 = Data(SHA512.hash(data: data)).base64EncodedString()
        return integrity.split(separator: " ").contains { $0 == "sha512-\(sha512)" }
    }

    /// The installed package folder: the trace folder itself, or the nearest folder above the program whose
    /// `package.json` names the package.
    func installedPackageRoot(_ copy: HarnessCopy, name: String) -> String? {
        var directory = copy.oneOffTrace ? copy.resolvedPath : (copy.resolvedPath as NSString).deletingLastPathComponent
        for _ in 0..<5 {
            let manifest = (directory as NSString).appendingPathComponent("package.json")
            if let data = FileManager.default.contents(atPath: manifest),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["name"] as? String == name { return directory }
            directory = (directory as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// Relative paths of published files that are missing from, or different in, the installed folder.
    func compare(published: String, installed: String) -> [String] {
        var differences: [String] = []
        guard let walker = FileManager.default.enumerator(atPath: published) else { return ["the package"] }
        var count = 0
        while let relative = walker.nextObject() as? String {
            let path = (published as NSString).appendingPathComponent(relative)
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
            count += 1
            if count > Self.maxComparedFiles { differences.append("files beyond the comparison limit"); break }
            let target = (installed as NSString).appendingPathComponent(relative)
            guard let ours = FileManager.default.contents(atPath: target), let theirs = FileManager.default.contents(atPath: path) else {
                differences.append(relative); continue
            }
            if ours == theirs { continue }
            if relative == "package.json", Self.manifestsMatch(ours, theirs) { continue }
            differences.append(relative)
        }
        return differences.sorted()
    }

    /// npm's own bookkeeping fields (`_resolved`, `_integrity`, `_from`, …) aren't part of the published package.
    static func manifestsMatch(_ a: Data, _ b: Data) -> Bool {
        func clean(_ data: Data) -> NSDictionary? {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return object.filter { !$0.key.hasPrefix("_") } as NSDictionary
        }
        guard let left = clean(a), let right = clean(b) else { return false }
        return left == right
    }

    // MARK: - GitHub releases

    private struct Release: Decodable { struct Asset: Decodable { let name: String; let browser_download_url: String }; let assets: [Asset] }

    private func verifyRelease(_ copy: HarnessCopy, source: OfficialSource) async -> OnlineResult {
        guard let version = copy.version else { return .init(outcome: .unavailable, evidence: "Its version is unknown, so the release can't be found") }
        guard let digest = HarnessEvidence.sha256(copy.resolvedPath) else { return .init(outcome: .unavailable, evidence: "The file could not be hashed") }
        let allowed = Set(["api.github.com", "github.com"] + source.redirectHosts)
        var release: Release?
        for tag in ["v\(version)", version, "rust-v\(version)"] {
            guard let url = URL(string: "https://api.github.com/repos/\(source.name)/releases/tags/\(tag)") else { continue }
            if case .success(let data) = await fetch(url, allowed: allowed, limit: 4 * 1_048_576),
               let decoded = try? JSONDecoder().decode(Release.self, from: data) { release = decoded; break }
        }
        guard let release else { return .init(outcome: .unavailable, evidence: "No GitHub release found for \(version)") }
        let pattern = try! NSRegularExpression(pattern: #"(sha256sums|checksums?)[^/]*$|\.sha256$"#, options: [.caseInsensitive])
        let assets = release.assets.filter { pattern.firstMatch(in: $0.name, range: NSRange($0.name.startIndex..., in: $0.name)) != nil }
        guard !assets.isEmpty else { return .init(outcome: .unavailable, evidence: "The release publishes no checksum file") }
        for asset in assets {
            guard let url = URL(string: asset.browser_download_url) else { continue }
            switch await fetch(url, allowed: allowed, limit: 4 * 1_048_576) {
            case .failure(let problem): return .init(outcome: .unavailable, evidence: "Release checksums: \(problem.text)")
            case .success(let data):
                let text = String(decoding: data, as: UTF8.self).lowercased()
                if text.contains(digest) { return .init(outcome: .matches, evidence: "Matches the checksum published with release \(version)") }
            }
        }
        return .init(outcome: .unavailable, evidence: "The release's checksums cover its downloads, not this installed file")
    }

    // MARK: - Fetching

    struct FetchProblem: Error { let text: String }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let allowed: Set<String>
        private let lock = NSLock()
        private var _blocked = false
        var blocked: Bool { lock.lock(); defer { lock.unlock() }; return _blocked }
        init(allowed: Set<String>) { self.allowed = allowed }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            if let host = request.url?.host, allowed.contains(host), request.url?.scheme == "https" { completionHandler(request); return }
            lock.lock(); _blocked = true; lock.unlock()
            completionHandler(nil)
        }
    }

    func fetch(_ url: URL, allowed: Set<String>, limit: Int) async -> Result<Data, FetchProblem> {
        guard url.scheme == "https", let host = url.host, allowed.contains(host) else {
            return .failure(FetchProblem(text: "refused an address on an unlisted host"))
        }
        let guardian = RedirectGuard(allowed: allowed)
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("AI Switch", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: guardian)
            if guardian.blocked { return .failure(FetchProblem(text: "redirected to an unlisted host, so the check stopped")) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return .failure(FetchProblem(text: "the server answered \((response as? HTTPURLResponse)?.statusCode ?? 0)"))
            }
            if response.expectedContentLength > Int64(limit) {
                return .failure(FetchProblem(text: "larger than the \(limit / 1_048_576) MiB check limit"))
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { return .failure(FetchProblem(text: "larger than the \(limit / 1_048_576) MiB check limit")) }
            }
            return .success(data)
        } catch {
            return .failure(FetchProblem(text: guardian.blocked ? "redirected to an unlisted host, so the check stopped" : "not reachable"))
        }
    }
}

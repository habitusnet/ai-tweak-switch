import CryptoKit
import XCTest
@testable import AISwitchCore

final class StubURLProtocol: URLProtocol {
    struct Reply { var status = 200; var headers: [String: String] = [:]; var body = Data(); var redirect: URL? }
    nonisolated(unsafe) static var replies: [String: Reply] = [:]
    nonisolated(unsafe) static var requested: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!.absoluteString
        Self.requested.append(url)
        guard let reply = Self.replies[url] else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)); return
        }
        if let target = reply.redirect {
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocolDidFinishLoading(self); return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private struct FakeNotarization: NotarizationReader {
    var notarized: Bool?
    func isNotarized(_ path: String) -> Bool? { notarized }
}

final class OnlineVerifierTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default
    private var session: URLSession!

    override func setUpWithError() throws {
        let made = fm.temporaryDirectory.appendingPathComponent("online-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        dir = URL(fileURLWithPath: String(cString: realpath(made.path, nil)), isDirectory: true)
        StubURLProtocol.replies = [:]; StubURLProtocol.requested = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: dir) }

    private func verifier(notarized: Bool? = nil) -> OnlineVerifier { OnlineVerifier(session: session, notarization: FakeNotarization(notarized: notarized)) }
    private func source(_ harness: String, _ kind: SourceKind) throws -> OfficialSource {
        try XCTUnwrap(try HarnessCatalogue.bundled().harnesses.first { $0.id == harness }?.officialSources.first { $0.kind == kind })
    }

    /// Builds an npm-style tarball (`package/…`) and the installed copy of the same files.
    private func npmFixture(installedCLI: String = "console.log(1)\n") throws -> (copy: HarnessCopy, tarball: Data, integrity: String) {
        let staging = dir.appendingPathComponent("staging/package")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let manifest = #"{"name":"@google/gemini-cli","version":"1.0.0"}"#
        try Data(manifest.utf8).write(to: staging.appendingPathComponent("package.json"))
        try Data("console.log(1)\n".utf8).write(to: staging.appendingPathComponent("cli.js"))
        let tgz = dir.appendingPathComponent("pkg.tgz")
        let tar = Process(); tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-czf", tgz.path, "-C", dir.appendingPathComponent("staging").path, "package"]
        try tar.run(); tar.waitUntilExit()
        let data = try Data(contentsOf: tgz)
        let installed = dir.appendingPathComponent("lib/node_modules/@google/gemini-cli")
        try fm.createDirectory(at: installed, withIntermediateDirectories: true)
        try Data(manifest.utf8).write(to: installed.appendingPathComponent("package.json"))
        try Data(installedCLI.utf8).write(to: installed.appendingPathComponent("cli.js"))
        let copy = HarnessCopy(harnessID: "gemini-cli", originalPath: installed.appendingPathComponent("cli.js").path, resolvedPath: installed.appendingPathComponent("cli.js").path,
                               placeLabel: "~/lib", method: .npmGlobal, version: "1.0.0", pathRank: 0, oneOffTrace: false)
        return (copy, data, "sha512-" + Data(SHA512.hash(data: data)).base64EncodedString())
    }

    private func serveRegistry(tarball: Data, integrity: String, tarballURL: String = "https://registry.npmjs.org/@google/gemini-cli/-/gemini-cli-1.0.0.tgz") {
        StubURLProtocol.replies["https://registry.npmjs.org/@google/gemini-cli/1.0.0"] =
            .init(body: Data(#"{"dist":{"tarball":"\#(tarballURL)","integrity":"\#(integrity)"}}"#.utf8))
        StubURLProtocol.replies[tarballURL] = .init(headers: ["Content-Length": "\(tarball.count)"], body: tarball)
    }

    func testNpmTarballMatchesInstalledTree() async throws {
        let fixture = try npmFixture()
        serveRegistry(tarball: fixture.tarball, integrity: fixture.integrity)
        let result = await verifier().verify(fixture.copy, source: try source("gemini-cli", .npm))
        XCTAssertEqual(result.outcome, .matches, result.evidence)
    }

    func testNpmTarballDiffers() async throws {
        let fixture = try npmFixture(installedCLI: "steal()\n")
        serveRegistry(tarball: fixture.tarball, integrity: fixture.integrity)
        let result = await verifier().verify(fixture.copy, source: try source("gemini-cli", .npm))
        XCTAssertEqual(result.outcome, .differs)
        XCTAssertTrue(result.evidence.contains("cli.js"), result.evidence)
    }

    func testIntegrityMismatchOnDownloadIsUnavailable() async throws {
        let fixture = try npmFixture()
        serveRegistry(tarball: fixture.tarball, integrity: "sha512-" + Data(repeating: 1, count: 64).base64EncodedString())
        let result = await verifier().verify(fixture.copy, source: try source("gemini-cli", .npm))
        XCTAssertEqual(result.outcome, .unavailable)
    }

    func testRedirectOffAllowlistStops() async throws {
        let fixture = try npmFixture()
        serveRegistry(tarball: fixture.tarball, integrity: fixture.integrity)
        StubURLProtocol.replies["https://registry.npmjs.org/@google/gemini-cli/-/gemini-cli-1.0.0.tgz"] = .init(redirect: URL(string: "https://evil.example/x.tgz")!)
        StubURLProtocol.replies["https://evil.example/x.tgz"] = .init(body: fixture.tarball)
        let result = await verifier().verify(fixture.copy, source: try source("gemini-cli", .npm))
        XCTAssertEqual(result.outcome, .unavailable)
        XCTAssertTrue(result.evidence.contains("unlisted host"), result.evidence)
        XCTAssertFalse(StubURLProtocol.requested.contains("https://evil.example/x.tgz"))
    }

    func testOversizeTarballKeepsOfflineLevel() async throws {
        let fixture = try npmFixture()
        serveRegistry(tarball: fixture.tarball, integrity: fixture.integrity)
        StubURLProtocol.replies["https://registry.npmjs.org/@google/gemini-cli/-/gemini-cli-1.0.0.tgz"] = .init(headers: ["Content-Length": "\(70 * 1_048_576)"], body: Data())
        let result = await verifier().verify(fixture.copy, source: try source("gemini-cli", .npm))
        XCTAssertEqual(result.outcome, .unavailable)
        XCTAssertTrue(result.evidence.contains("larger than the 64 MiB check limit"), result.evidence)
    }

    private func codexCopy(_ contents: String) throws -> HarnessCopy {
        let file = dir.appendingPathComponent("codex"); try Data(contents.utf8).write(to: file)
        return HarnessCopy(harnessID: "codex-cli", originalPath: file.path, resolvedPath: file.path, placeLabel: "~/codex",
                           method: .nativeInstaller, version: "0.1.0", pathRank: 0, oneOffTrace: false)
    }

    private func serveRelease(sums: String) {
        StubURLProtocol.replies["https://api.github.com/repos/openai/codex/releases/tags/v0.1.0"] = .init(body: Data(#"""
        {"assets":[{"name":"SHA256SUMS.txt","browser_download_url":"https://github.com/openai/codex/releases/download/v0.1.0/SHA256SUMS.txt"}]}
        """#.utf8))
        StubURLProtocol.replies["https://github.com/openai/codex/releases/download/v0.1.0/SHA256SUMS.txt"] = .init(redirect: URL(string: "https://objects.githubusercontent.com/sums")!)
        StubURLProtocol.replies["https://objects.githubusercontent.com/sums"] = .init(body: Data(sums.utf8))
    }

    func testRedirectToListedHostFollowsAndChecksumMatches() async throws {
        let copy = try codexCopy("native")
        let digest = SHA256.hash(data: Data("native".utf8)).map { String(format: "%02x", $0) }.joined()
        serveRelease(sums: "\(digest)  codex-aarch64-apple-darwin\n")
        let result = await verifier().verify(copy, source: try source("codex-cli", .githubRelease))
        XCTAssertEqual(result.outcome, .matches, result.evidence)
    }

    func testChecksumAbsentIsUnavailableNotDiffers() async throws {
        serveRelease(sums: "\(String(repeating: "0", count: 64))  codex.tar.gz\n")
        let result = await verifier().verify(try codexCopy("native"), source: try source("codex-cli", .githubRelease))
        XCTAssertEqual(result.outcome, .unavailable)
    }

    func testNotarizationIsEvidenceOnly() async throws {
        let copy = try codexCopy("native")
        let result = await verifier(notarized: true).verify(copy, source: try source("codex-cli", .homebrewCask))
        XCTAssertEqual(result.outcome, .unavailable)
        XCTAssertTrue(result.evidence.contains("Notarized by Apple"), result.evidence)
    }

    func testDisclosureListsEveryHostIncludingRedirects() throws {
        let lines = OnlineVerifier.disclosure(for: try HarnessCatalogue.bundled()).joined(separator: "\n")
        for host in ["registry.npmjs.org", "api.github.com", "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com", "Apple"] {
            XCTAssertTrue(lines.contains(host), host)
        }
    }
}

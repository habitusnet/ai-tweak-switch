import Darwin
import XCTest
@testable import AISwitchCore

/// Injected socket records: filters by exact, case-sensitive name the way `LibprocSocketSource` does.
private struct FakeSockets: SocketSource {
    var sockets: [ListeningSocket] = []
    var someUnreadable = false
    var matchedPIDs: Set<Int32>? = nil

    func listeners(processNames: Set<String>) -> SocketListing {
        SocketListing(sockets: sockets.filter { processNames.contains($0.processName) }, someUnreadable: someUnreadable,
                      matchedPIDs: matchedPIDs)
    }
}

private func socket(_ pid: Int32, parent: Int32 = 1, name: String = "ollama", _ address: String, _ port: Int,
                    _ family: AddressFamily = .ipv4) -> ListeningSocket {
    ListeningSocket(pid: pid, parentPID: parent, processName: name, address: address, port: port, family: family)
}

final class RoutingTests: XCTestCase {
    private var home: URL!
    private var managedPath: String { home.appendingPathComponent("managed/managed-settings.json").path }
    private var userPath: String { home.appendingPathComponent(".claude/settings.json").path }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("routing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    // MARK: Helpers

    private func catalogue(routeSettings: String? = nil, modelFolder: String? = "~/.ollama/models") throws -> HarnessCatalogue {
        let routes = routeSettings ?? """
            [{"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL"},
             {"scope":"managed","path":"\(managedPath)","keyPath":"env.ANTHROPIC_BASE_URL"}]
            """
        let folder = modelFolder.map { "\"\($0)\"" } ?? "null"
        let json = """
            {"version":1,"oneOffRunnerRoots":[],
             "localServers":[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"modelFolder":\(folder)}],
             "harnesses":[
              {"id":"claude-code","label":"Claude Code","executables":["claude"],"installPlaces":[],"officialSources":[],
               "teamID":null,"extensionSources":[],"publisher":"Anthropic","routeSettings":\(routes)},
              {"id":"codex-cli","label":"Codex CLI","executables":["codex"],"installPlaces":[],"officialSources":[],
               "teamID":null,"extensionSources":[]}]}
            """
        return try HarnessCatalogue.decode(Data(json.utf8))
    }

    private func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    private func settings(baseURL: String, extra: String = "") -> String {
        #"{"env":{"ANTHROPIC_AUTH_TOKEN":"sk-sibling-secret-123","ANTHROPIC_BASE_URL":"\#(baseURL)"\#(extra)},"apiKeyHelper":"sk-helper-secret-456"}"#
    }

    private func snapshot(_ sockets: FakeSockets = FakeSockets()) throws -> RoutingSnapshot {
        try RoutingSnapshot.read(catalogue: catalogue(), home: home, sockets: sockets, now: Date(timeIntervalSince1970: 100))
    }

    /// The single user-settings classification for `baseURL`.
    private func classify(_ baseURL: String, _ sockets: FakeSockets = FakeSockets()) throws -> RouteClassification? {
        try write(settings(baseURL: baseURL), to: userPath)
        guard case .readings(let readings) = try snapshot(sockets).harnessRoutes["claude-code"], readings.count == 1 else { return nil }
        return readings[0].classification
    }

    private var ollamaV4: FakeSockets { FakeSockets(sockets: [socket(100, "127.0.0.1", 11434)]) }

    // MARK: Route reader

    func testKeyPathExtractionAndNoRedirect() throws {
        var snap = try snapshot()
        XCTAssertEqual(snap.harnessRoutes["claude-code"], .noRedirect(files: ["~/.claude/settings.json", managedPath]))
        XCTAssertEqual(snap.harnessRoutes["codex-cli"], .notCatalogued)
        XCTAssertEqual(snap.takenAt, Date(timeIntervalSince1970: 100))

        // A file without the key, and a sibling key, still read as not set.
        try write(#"{"env":{"OTHER":"http://example.com"},"model":"x"}"#, to: userPath)
        try write(#"{"permissions":{}}"#, to: managedPath)
        snap = try snapshot()
        XCTAssertEqual(snap.harnessRoutes["claude-code"], .noRedirect(files: ["~/.claude/settings.json", managedPath]))
        XCTAssertEqual(snap.harnessRoutes["claude-code"]?.categories, [.none])

        try write(settings(baseURL: "https://gateway.example.com"), to: userPath)
        snap = try snapshot()
        XCTAssertEqual(snap.harnessRoutes["claude-code"],
                       .readings([RouteReading(scope: .user, file: "~/.claude/settings.json",
                                               classification: .otherHost(host: "gateway.example.com", port: 443))]))
    }

    func testUserInfoPathQueryAndFragmentAreStripped() throws {
        XCTAssertEqual(try classify("https://user:sk-in-userinfo@Proxy.Example.com:8443/v1/sk-in-path?key=sk-in-query#sk-in-fragment"),
                       .otherHost(host: "proxy.example.com", port: 8443))
        let snap = try snapshot()
        let text = String(describing: snap) + String(reflecting: snap)
        for secret in ["sk-in-userinfo", "sk-in-path", "sk-in-query", "sk-in-fragment", "Proxy", "v1"] {
            XCTAssertFalse(text.contains(secret), secret)
        }
    }

    func testValueWithoutSchemeReadsUnknown() throws {
        XCTAssertEqual(try classify("localhost:11434", ollamaV4), .unknown(reason: "Not a full URL"))
        XCTAssertEqual(try classify("127.0.0.1"), .unknown(reason: "Not a full URL"))
        XCTAssertEqual(try classify("file:///tmp/x"), .unknown(reason: "Not a full URL"))
        XCTAssertNil(try classify(""), "an empty value is a cleared setting (see testEmptyOrNullRouteValueIsNotSet)")
    }

    func testSiblingSecretsNeverReachTheSnapshot() throws {
        try write(settings(baseURL: "http://127.0.0.1:11434", extra: #","ANTHROPIC_API_KEY":"sk-ant-api-secret-789""#), to: userPath)
        try write(settings(baseURL: "http://gateway.corp.example"), to: managedPath)
        let snap = try snapshot(ollamaV4)
        let text = String(describing: snap) + String(reflecting: snap) + String(describing: snap.harnessRoutes)
        for secret in ["sk-sibling-secret-123", "sk-helper-secret-456", "sk-ant-api-secret-789", "ANTHROPIC_AUTH_TOKEN", "apiKeyHelper"] {
            XCTAssertFalse(text.contains(secret), secret)
        }
    }

    func testUnreadableAndMalformedFilesReadUnknown() throws {
        try write("{not json", to: userPath)
        XCTAssertEqual(try readings(), [RouteReading(scope: .user, file: "~/.claude/settings.json", classification: .unknown(reason: "Not valid JSON"))])

        try write(#"{"env":{"ANTHROPIC_BASE_URL":42}}"#, to: userPath)
        XCTAssertEqual(try readings().first?.classification, .unknown(reason: "Not a text value"))

        try write(#"{"env":"ANTHROPIC_BASE_URL=http://x"}"#, to: userPath)
        XCTAssertEqual(try readings().first?.classification, .unknown(reason: "Unexpected settings layout"))

        try write(#"{"env":{"ANTHROPIC_BASE_URL":"http://x"}}"#, to: userPath)
        chmod(userPath, 0)
        defer { chmod(userPath, 0o600) }
        if getuid() != 0 {
            XCTAssertEqual(try readings().first?.classification, .unknown(reason: BoundedFile.Failure.unreadable(EACCES).reason))
            XCTAssertEqual(try snapshot().harnessRoutes["claude-code"]?.categories, [.unknown])
        }
    }

    private func readings() throws -> [RouteReading] {
        guard case .readings(let readings) = try snapshot().harnessRoutes["claude-code"] else { return [] }
        return readings
    }

    func testDifferingUserAndManagedProduceTwoReadingsManagedFirst() throws {
        try write(settings(baseURL: "http://localhost:11434"), to: userPath)
        try write(settings(baseURL: "https://gateway.corp.example"), to: managedPath)
        let route = try snapshot(ollamaV4).harnessRoutes["claude-code"]
        XCTAssertEqual(route, .readings([
            RouteReading(scope: .managed, file: managedPath, classification: .otherHost(host: "gateway.corp.example", port: 443)),
            RouteReading(scope: .user, file: "~/.claude/settings.json",
                         classification: .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true)),
        ]))
        XCTAssertEqual(route?.categories, [.otherHost, .localServer])
    }

    func testTildeExpandsAgainstInjectedHomeOnly() throws {
        // Nothing under the injected home: the real ~/.claude/settings.json is never consulted.
        XCTAssertEqual(try snapshot().harnessRoutes["claude-code"], .noRedirect(files: ["~/.claude/settings.json", managedPath]))
        XCTAssertEqual(RoutingPaths.expand("~/.ollama/models", home: URL(fileURLWithPath: "/x/home")), "/x/home/.ollama/models")
        XCTAssertEqual(RoutingPaths.expand("/Library/a.json", home: URL(fileURLWithPath: "/x/home")), "/Library/a.json")
    }

    // MARK: Classification table

    func testClassificationRows() throws {
        let served = FakeSockets(sockets: [socket(100, "127.0.0.1", 11434), socket(100, "::1", 11434, .ipv6)])
        XCTAssertEqual(try classify("http://localhost:11434", ollamaV4), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true))
        XCTAssertEqual(try classify("http://127.0.0.1:11434/v1", served), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true))
        // macOS routes only assigned loopback addresses: 127.8.9.10 doesn't reach a listener on 127.0.0.1.
        XCTAssertEqual(try classify("http://127.8.9.10:11434", served), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        XCTAssertEqual(try classify("http://[::1]:11434", served), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true))
        // Not running: loopback host, the default port, nothing listening.
        XCTAssertEqual(try classify("http://localhost:11434"), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        XCTAssertEqual(try classify("http://[::1]:11434"), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        // A recognized server listening on another port.
        XCTAssertEqual(try classify("http://127.0.0.1:12000", FakeSockets(sockets: [socket(100, "127.0.0.1", 12000)])),
                       .localServer(serverID: "ollama", name: "Ollama", port: 12000, running: true))
        // Local, unrecognized.
        XCTAssertEqual(try classify("http://localhost:8000", ollamaV4), .localUnrecognized(port: 8000))
        XCTAssertEqual(try classify("http://localhost"), .localUnrecognized(port: 80))
        XCTAssertEqual(try classify("custom://localhost"), .localUnrecognized(port: nil))
        // Other host, LAN addresses included, even when a local server listens on every interface.
        let exposed = FakeSockets(sockets: [socket(100, "0.0.0.0", 11434)])
        XCTAssertEqual(try classify("http://192.168.1.20:11434", exposed), .otherHost(host: "192.168.1.20", port: 11434))
        XCTAssertEqual(try classify("http://mac-mini.local:11434", exposed), .otherHost(host: "mac-mini.local", port: 11434))
        XCTAssertEqual(try classify("http://[fe80::1]:11434", exposed), .otherHost(host: "fe80::1", port: 11434))
        XCTAssertEqual(try classify("https://api.anthropic.com"), .otherHost(host: "api.anthropic.com", port: 443))
        XCTAssertEqual(try classify("http://128.0.0.1"), .otherHost(host: "128.0.0.1", port: 80))
        // An all-interfaces listener serves loopback too.
        XCTAssertEqual(try classify("http://127.0.0.1:11434", exposed), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true))
    }

    func testAddressFamiliesAreMatchedSeparately() throws {
        // An IPv4-only listener doesn't satisfy an [::1] route, and an IPv6-only one doesn't satisfy 127.0.0.1.
        XCTAssertEqual(try classify("http://[::1]:11434", ollamaV4), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        let v6Only = FakeSockets(sockets: [socket(100, "::1", 11434, .ipv6)])
        XCTAssertEqual(try classify("http://127.0.0.1:11434", v6Only), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        XCTAssertEqual(try classify("http://localhost:11434", v6Only), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true))
        // An IPv4-only listener on a non-default port leaves an [::1] route unrecognized.
        XCTAssertEqual(try classify("http://[::1]:12000", FakeSockets(sockets: [socket(100, "127.0.0.1", 12000)])), .localUnrecognized(port: 12000))
    }

    /// Codex review of 0.8.1: the route's own loopback address must reach the listener, not just its port and family.
    func testRouteToAnotherLoopbackAddressMatchesOnlyThatAddress() throws {
        let running = RouteClassification.localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true)
        let stopped = RouteClassification.localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false)
        let onThree = FakeSockets(sockets: [socket(100, "127.0.0.3", 11434)])
        XCTAssertEqual(try classify("http://127.0.0.2:11434", onThree), stopped, "nothing listens at 127.0.0.2")
        XCTAssertEqual(try classify("http://127.0.0.3:11434", onThree), running)
        XCTAssertEqual(try classify("http://127.0.0.1:11434", onThree), stopped)
        XCTAssertEqual(try classify("http://localhost:11434", onThree), stopped, "localhost goes to 127.0.0.1 or ::1")
        XCTAssertEqual(try classify("http://127.1:11434", ollamaV4), running, "a short form names 127.0.0.1")
        XCTAssertEqual(try classify("http://[::ffff:127.0.0.1]:11434", ollamaV4), running)
        let everywhere = FakeSockets(sockets: [socket(100, "0.0.0.0", 11434)])
        XCTAssertEqual(try classify("http://127.0.0.1:11434", everywhere), running)
        XCTAssertEqual(try classify("http://127.0.0.2:11434", everywhere), RouteTarget.isAssigned("127.0.0.2") ? running : stopped,
                       "an all-interfaces listener serves another 127 address only while it is assigned")
    }

    func testListenerOnSpecificAddressDoesNotServeLoopback() throws {
        let lan = FakeSockets(sockets: [socket(100, "192.168.1.5", 11434)])
        XCTAssertEqual(try classify("http://127.0.0.1:11434", lan), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
    }

    func testCategoriesForExport() throws {
        XCTAssertEqual(HarnessRoute.notCatalogued.categories, [.notCatalogued])
        XCTAssertEqual(HarnessRoute.noRedirect(files: ["~/a"]).categories, [.none])
        let route = HarnessRoute.readings([
            RouteReading(scope: .managed, file: "/a", classification: .unknown(reason: "Not valid JSON")),
            RouteReading(scope: .user, file: "~/b", classification: .localUnrecognized(port: 1)),
            RouteReading(scope: .user, file: "~/c", classification: .localServer(serverID: "ollama", name: "Ollama", port: 2, running: false)),
            RouteReading(scope: .user, file: "~/d", classification: .otherHost(host: "h", port: nil)),
        ])
        XCTAssertEqual(route.categories, [.unknown, .localServer, .localServer, .otherHost])
        XCTAssertEqual(route.categories.map(\.rawValue), ["unknown", "localServer", "localServer", "otherHost"])
    }

    // MARK: Bounded reads

    func testSymlinkFIFOAndOversizeSettingsAreRefused() throws {
        let target = home.appendingPathComponent("real.json").path
        try write(settings(baseURL: "https://elsewhere.example"), to: target)
        try FileManager.default.createDirectory(atPath: (userPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: userPath, withDestinationPath: target)
        XCTAssertEqual(try readings().first?.classification, .unknown(reason: "A symbolic link; not followed"))

        try FileManager.default.removeItem(atPath: userPath)
        XCTAssertEqual(mkfifo(userPath, 0o600), 0)
        let catalogue = try catalogue()
        let home = home!
        let done = expectation(description: "FIFO read returns")
        let result = LockedBox<HarnessRoute?>(nil)
        DispatchQueue.global().async {
            result.value = RoutingSnapshot.read(catalogue: catalogue, home: home, sockets: FakeSockets()).harnessRoutes["claude-code"]
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(result.value, .readings([RouteReading(scope: .user, file: "~/.claude/settings.json",
                                                             classification: .unknown(reason: "Not a regular file"))]))

        try FileManager.default.removeItem(atPath: userPath)
        let padding = String(repeating: " ", count: RouteReader.settingsCap)
        try write(settings(baseURL: "https://elsewhere.example") + padding, to: userPath)
        XCTAssertEqual(try readings().first?.classification, .unknown(reason: "File too large"))
    }

    func testCatalogueRejectsRoutePathWithParentComponent() throws {
        XCTAssertNoThrow(try catalogue())
        XCTAssertThrowsError(try catalogue(routeSettings: #"[{"scope":"user","path":"~/../etc/settings.json","keyPath":"env.X"}]"#))
        XCTAssertThrowsError(try catalogue(routeSettings: #"[{"scope":"user","path":"*/settings.json","keyPath":"env.X"}]"#))
        XCTAssertThrowsError(try catalogue(modelFolder: "~/.ollama/../models"))
    }

    // MARK: Server scan

    func testLiveProbeShapeOnlyTheServeProcessIsReported() throws {
        // Owner Mac, 2026-11-22: `ollama serve` on 127.0.0.1:11434; its loaded-model runner `llama-server` (a child)
        // on an ephemeral loopback port; the Ollama.app process `Ollama` on another ephemeral port.
        let sockets = FakeSockets(sockets: [
            socket(4100, parent: 4000, name: "ollama", "127.0.0.1", 11434),
            socket(4200, parent: 4100, name: "llama-server", "127.0.0.1", 53001),
            socket(4000, parent: 1, name: "Ollama", "127.0.0.1", 53002),
            socket(4300, parent: 4100, name: "ollama", "127.0.0.1", 53003),  // an `ollama runner` child
        ])
        let scan = try snapshot(sockets).servers
        XCTAssertEqual(scan.listeners, [ServerListener(serverID: "ollama", name: "Ollama", port: 11434, scope: .loopbackOnly, family: .ipv4, address: "127.0.0.1")])
        XCTAssertFalse(scan.someUnreadable)
    }

    func testRunnerChildrenExcludedByParentEvenWithoutParentListener() throws {
        let sockets = FakeSockets(sockets: [socket(4300, parent: 4100, "127.0.0.1", 53003)], matchedPIDs: [4100, 4300])
        XCTAssertEqual(try snapshot(sockets).servers.listeners, [])
    }

    func testTwoIndependentInstancesAndScopes() throws {
        let sockets = FakeSockets(sockets: [
            socket(100, "127.0.0.1", 11434),
            socket(100, "::1", 11434, .ipv6),
            socket(200, "0.0.0.0", 11500),
            socket(200, "::", 11500, .ipv6),
            socket(300, "192.168.1.5", 11600),
            socket(300, "fe80::1", 11600, .ipv6),
        ])
        let listeners = try snapshot(sockets).servers.listeners
        XCTAssertEqual(listeners.map(\.scope), [.loopbackOnly, .loopbackOnly, .allInterfaces, .allInterfaces,
                                                .specific("192.168.1.5"), .specific("fe80::1")])
        XCTAssertEqual(listeners.map(\.family), [.ipv4, .ipv6, .ipv4, .ipv6, .ipv4, .ipv6])
        XCTAssertEqual(Set(listeners.map(\.port)), [11434, 11500, 11600])
    }

    func testOtherUserProcessMarksScanUnreadable() throws {
        let scan = try snapshot(FakeSockets(sockets: [socket(100, "127.0.0.1", 11434)], someUnreadable: true)).servers
        XCTAssertTrue(scan.someUnreadable)
        XCTAssertEqual(scan.listeners.count, 1)
        XCTAssertTrue(try snapshot(FakeSockets(someUnreadable: true)).servers.someUnreadable)
    }

    // MARK: Ollama model reader

    private var models: String { home.appendingPathComponent(".ollama/models").path }

    private func digest(_ seed: Int) -> String { String(format: "%064x", seed) }

    @discardableResult
    private func manifest(_ path: String, digest: String, blob: String?) throws -> String {
        try write(#"{"schemaVersion":2,"config":{"digest":"\#(digest)","size":1},"layers":null}"#, to: "\(models)/manifests/\(path)")
        if let blob, digest.hasPrefix("sha256:") {
            try write(blob, to: "\(models)/blobs/sha256-\(digest.dropFirst(7))")
        }
        return digest
    }

    private func folderState() throws -> ModelFolderState? {
        let folders = try snapshot().modelFolders
        XCTAssertEqual(folders.map(\.folder), ["~/.ollama/models"])
        XCTAssertEqual(folders.first?.serverName, "Ollama")
        return folders.first?.state
    }

    func testLocalAndCloudModels() throws {
        try manifest("registry.ollama.ai/library/llama3.2/latest", digest: "sha256:" + digest(1), blob: #"{"model_format":"gguf"}"#)
        try manifest("registry.ollama.ai/library/kimi-k2.6/cloud", digest: "sha256:" + digest(2),
                     blob: #"{"remote_host":"https://user:sk-blob@ollama.com:443/api?x=1","remote_model":"kimi-k2.6"}"#)
        try manifest("registry.ollama.ai/someone/coder/cloud", digest: "sha256:" + digest(3), blob: #"{"remote_host":"https://ollama.com"}"#)
        // A ":cloud" name alone is not evidence.
        try manifest("registry.ollama.ai/library/fake/cloud", digest: "sha256:" + digest(4), blob: #"{"model_format":"gguf"}"#)
        XCTAssertEqual(try folderState(), .read(cloudModels: [
            CloudModel(name: "kimi-k2.6:cloud", remoteHost: "https://ollama.com:443"),
            CloudModel(name: "someone/coder:cloud", remoteHost: "https://ollama.com"),
        ], incompleteReasons: []))
        XCTAssertFalse(String(describing: try snapshot()).contains("sk-blob"))
    }

    func testMissingBlobOversizeBlobAndMalformedDigestAreIncompleteNotFatal() throws {
        try manifest("registry.ollama.ai/library/kimi-k2.6/cloud", digest: "sha256:" + digest(2), blob: #"{"remote_host":"https://ollama.com:443"}"#)
        try manifest("registry.ollama.ai/library/missing/latest", digest: "sha256:" + digest(5), blob: nil)
        try manifest("registry.ollama.ai/library/huge/latest", digest: "sha256:" + digest(6),
                     blob: #"{"remote_host":"https://ollama.com","pad":""# + String(repeating: "x", count: OllamaModelReader.blobCap) + #""}"#)
        try manifest("registry.ollama.ai/library/odd/latest", digest: "sha256:../../etc/passwd", blob: nil)
        try manifest("registry.ollama.ai/library/upper/latest", digest: "sha256:" + digest(7).uppercased().replacingOccurrences(of: "0", with: "A"), blob: nil)
        try write("not json", to: "\(models)/manifests/registry.ollama.ai/library/broken/latest")
        guard case .read(let cloud, let reasons) = try folderState() else { return XCTFail("expected a read") }
        XCTAssertEqual(cloud, [CloudModel(name: "kimi-k2.6:cloud", remoteHost: "https://ollama.com:443")])
        XCTAssertEqual(Set(reasons), [OllamaModelReader.Reason.blobMissing, OllamaModelReader.Reason.blobTooLarge,
                                      OllamaModelReader.Reason.digest, OllamaModelReader.Reason.manifestUnreadable])
    }

    func testMissingFolderAndMissingManifests() throws {
        XCTAssertEqual(try folderState(), .folderNotFound)
        try FileManager.default.createDirectory(atPath: models, withIntermediateDirectories: true)
        XCTAssertEqual(try folderState(), .read(cloudModels: [], incompleteReasons: []))
    }

    func testSymlinkedFolderAndDirectoriesAreNotFollowed() throws {
        let elsewhere = home.appendingPathComponent("elsewhere").path
        try write(#"{"config":{"digest":"sha256:\#(digest(9))"}}"#, to: "\(elsewhere)/tag")
        try FileManager.default.createDirectory(atPath: "\(models)/manifests/registry.ollama.ai/library", withIntermediateDirectories: true)
        try write(#"{"remote_host":"https://ollama.com"}"#, to: "\(models)/blobs/sha256-\(digest(9))")
        try FileManager.default.createSymbolicLink(atPath: "\(models)/manifests/registry.ollama.ai/library/linked", withDestinationPath: elsewhere)
        // A skipped link makes the list incomplete, never a silent "no cloud models".
        XCTAssertEqual(try folderState(), .read(cloudModels: [], incompleteReasons: [OllamaModelReader.Reason.symlinkSkipped]))
        try FileManager.default.removeItem(atPath: "\(models)/manifests/registry.ollama.ai/library/linked")

        // A symlinked manifest file is refused by BoundedFile and noted.
        try FileManager.default.createDirectory(atPath: "\(models)/manifests/registry.ollama.ai/library/m", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: "\(models)/manifests/registry.ollama.ai/library/m/t", withDestinationPath: "\(elsewhere)/tag")
        XCTAssertEqual(try folderState(), .read(cloudModels: [], incompleteReasons: [OllamaModelReader.Reason.manifestUnreadable]))

        // The model folder itself as a symlink reads Unknown, never "not found" or "no cloud models".
        try FileManager.default.removeItem(atPath: models)
        try FileManager.default.createSymbolicLink(atPath: models, withDestinationPath: elsewhere)
        XCTAssertEqual(try folderState(), .unreadable(reason: "A symbolic link; not followed"))
    }

    func testSymlinkedBlobsFolderIsNotFollowed() throws {
        let elsewhere = home.appendingPathComponent("elsewhere-blobs").path
        try write(#"{"remote_host":"https://ollama.com"}"#, to: "\(elsewhere)/sha256-\(digest(2))")
        try write(#"{"config":{"digest":"sha256:\#(digest(2))"}}"#, to: "\(models)/manifests/registry.ollama.ai/library/kimi/cloud")
        try FileManager.default.createSymbolicLink(atPath: "\(models)/blobs", withDestinationPath: elsewhere)
        XCTAssertEqual(try folderState(), .read(cloudModels: [], incompleteReasons: [OllamaModelReader.Reason.blobsFolder]))
    }

    func testEmptyOrNullRouteValueIsNotSet() throws {
        for value in [#""""#, #""  ""#, "null"] {
            try write(#"{"env":{"ANTHROPIC_BASE_URL":\#(value)}}"#, to: userPath)
            guard case .noRedirect? = try snapshot().harnessRoutes["claude-code"] else { return XCTFail(value) }
        }
    }

    func testAddressesThatReachThisMacAreLocal() throws {
        for url in ["http://0.0.0.0:11434", "http://127.1:11434", "http://[::ffff:127.0.0.1]:11434", "http://[::ffff:0.0.0.0]:11434"] {
            XCTAssertEqual(try classify(url, ollamaV4), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true), url)
        }
        XCTAssertEqual(try classify("http://[::]:11434"), .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false))
        XCTAssertEqual(try classify("http://127.example.com:11434"), .otherHost(host: "127.example.com", port: 11434))
        XCTAssertEqual(try classify("http://[::ffff:10.0.0.1]:11434"), .otherHost(host: "::ffff:10.0.0.1", port: 11434))
    }

    func testDualStackListenerIsOneDisplayedRow() throws {
        let scan = try snapshot(FakeSockets(sockets: [socket(100, "::", 11434, .ipv6), socket(100, "0.0.0.0", 11434, .ipv4)])).servers
        XCTAssertEqual(scan.listeners.count, 2, "both families stay for route matching")
        XCTAssertEqual(scan.distinctListeners.count, 1)
    }

    func testManifestCapStopsWithIncompleteReason() throws {
        let hex = digest(42)
        try write(#"{"remote_host":"https://ollama.com:443"}"#, to: "\(models)/blobs/sha256-\(hex)")
        let manifestJSON = Data(#"{"config":{"digest":"sha256:\#(hex)"}}"#.utf8)
        let dir = "\(models)/manifests/registry.ollama.ai/library/many"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for index in 0...OllamaModelReader.manifestCap {
            try manifestJSON.write(to: URL(fileURLWithPath: "\(dir)/t\(String(format: "%04d", index))"))
        }
        guard case .read(let cloud, let reasons) = try folderState() else { return XCTFail("expected a read") }
        XCTAssertEqual(cloud.count, OllamaModelReader.manifestCap)
        XCTAssertEqual(reasons, [OllamaModelReader.Reason.cap])
    }

    func testModelNamesAndDigestValidation() {
        XCTAssertEqual(OllamaModelReader.name(["registry.ollama.ai", "library", "kimi-k2.6", "cloud"]), "kimi-k2.6:cloud")
        XCTAssertEqual(OllamaModelReader.name(["registry.ollama.ai", "ns", "m", "t"]), "ns/m:t")
        XCTAssertEqual(OllamaModelReader.name(["hf.co", "org", "m", "q4"]), "hf.co/org/m:q4")
        XCTAssertNotNil(OllamaModelReader.hex(fromDigest: "sha256:" + digest(1)))
        XCTAssertNil(OllamaModelReader.hex(fromDigest: "sha256:" + digest(1).dropLast()))
        XCTAssertNil(OllamaModelReader.hex(fromDigest: "sha512:" + digest(1)))
        XCTAssertNil(OllamaModelReader.hex(fromDigest: "sha256:" + String(repeating: "g", count: 64)))
    }

    func testServerWithoutModelFolderHasNoReading() throws {
        let snap = try RoutingSnapshot.read(catalogue: catalogue(modelFolder: nil), home: home, sockets: FakeSockets())
        XCTAssertEqual(snap.modelFolders, [])
    }

    // MARK: Whole snapshot

    func testEmptySnapshotAndBundledCatalogue() throws {
        XCTAssertEqual(RoutingSnapshot.empty.takenAt, .distantPast)
        XCTAssertTrue(RoutingSnapshot.empty.harnessRoutes.isEmpty)
        let bundled = try HarnessCatalogue.bundled()
        let snap = RoutingSnapshot.read(catalogue: bundled, home: home, sockets: FakeSockets())
        XCTAssertEqual(Set(snap.harnessRoutes.keys), Set(bundled.harnesses.map(\.id)))
        for entry in bundled.harnesses where entry.routeSettings?.isEmpty ?? true {
            XCTAssertEqual(snap.harnessRoutes[entry.id], .notCatalogued, entry.id)
        }
        XCTAssertEqual(snap.modelFolders, [ModelFolderReading(serverID: "ollama", serverName: "Ollama", folder: "~/.ollama/models", state: .folderNotFound)])
        XCTAssertEqual(snap.servers, ServerScan(listeners: [], someUnreadable: false))
    }

    // MARK: Live (libproc)

    /// Opens a loopback listener in this test process and finds it through libproc; also reports a running Ollama if any.
    func testLibprocSourceSeesOwnListener() throws {
        guard let name = ProcessProbe.executableName(getpid()) else { throw XCTSkip("Own executable name unavailable") }
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw XCTSkip("Couldn't create a socket") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, length) == 0 && Darwin.getsockname(fd, $0, &length) == 0 }
        }
        guard bound, Darwin.listen(fd, 1) == 0 else { throw XCTSkip("Couldn't listen on loopback") }
        let port = Int(UInt16(bigEndian: address.sin_port))

        let listing = LibprocSocketSource().listeners(processNames: [name])
        let mine = listing.sockets.filter { $0.pid == getpid() && $0.port == port }
        XCTAssertEqual(mine, [ListeningSocket(pid: getpid(), parentPID: getppid(), processName: name, address: "127.0.0.1", port: port, family: .ipv4)])
        XCTAssertTrue(listing.matchedPIDs?.contains(getpid()) ?? false)

        // Matching is exact and case-sensitive.
        XCTAssertTrue(LibprocSocketSource().listeners(processNames: [name.uppercased() == name ? name.lowercased() : name.uppercased()])
            .sockets.filter { $0.pid == getpid() }.isEmpty)

        let ollama = LibprocSocketSource().listeners(processNames: ["ollama"])
        if !ollama.sockets.isEmpty {
            print("Live Ollama listeners: \(ollama.sockets.map { "\($0.address):\($0.port) parent \($0.parentPID)" })")
        }
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

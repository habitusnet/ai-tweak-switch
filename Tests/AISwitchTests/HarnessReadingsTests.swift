@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

/// App behaviour of the routing and account readings (routing and accounts specs, eng re-run test lists).
@MainActor
final class HarnessReadingsTests: XCTestCase {
    nonisolated private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var claude: HarnessEntry { HarnessPresentation.catalogue.harnesses.first { $0.id == "claude-code" }! }
    private var codex: HarnessEntry { HarnessPresentation.catalogue.harnesses.first { $0.id == "codex-cli" }! }

    nonisolated private static var exposure: ExposureState {
        .init(appleIntelligence: true, siri: false, siriAIBeta: nil, siriAIAppInstalled: false, providers: [],
              siriDataReach: [], hiddenFromSiriSuggestions: [], dictation: true, siriDataSharing: 2, assetFolders: [])
    }

    nonisolated private static var snapshot: SystemSnapshot {
        .init(date: Date(), processes: [], siri: false, intelligence: true, pressure: .normal,
              physicalMemory: 24 * 1024 * 1024 * 1024, appFootprint: 64 * 1024 * 1024, memoryInUse: 12 * 1024 * 1024 * 1024)
    }

    nonisolated private func routing(_ takenAt: Date, routes: [String: HarnessRoute] = [:]) -> RoutingSnapshot {
        RoutingSnapshot(harnessRoutes: routes, servers: ServerScan(listeners: [], someUnreadable: false), modelFolders: [], takenAt: takenAt)
    }

    private func model(routing: (@Sendable () -> RoutingSnapshot)? = nil, accounts: (@Sendable () -> AccountSnapshot)? = nil,
                       monitoring: Bool = false, capture: (@Sendable (Bool) -> SystemSnapshot)? = nil) -> (AppModel, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: monitoring,
                             captureSnapshot: capture ?? { _ in Self.snapshot },
                             captureExposure: { _ in Self.exposure },
                             readRouting: routing, readAccounts: accounts)
        return (model, directory)
    }

    // MARK: D17: one read at a time, merged follow-up, newer only

    func testOverlappingRequestsMakeExactlyOneFollowUpRead() async throws {
        let gate = Gate()
        let (model, directory) = model(routing: { [now] in gate.pass(); return RoutingSnapshot(harnessRoutes: [:],
            servers: ServerScan(listeners: [], someUnreadable: false), modelFolders: [], takenAt: now.addingTimeInterval(Double(gate.calls))) })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.requestRoutingSnapshot()
        try await wait { gate.calls == 1 }
        model.requestRoutingSnapshot(); model.requestRoutingSnapshot(); model.requestRoutingSnapshot()
        gate.open()
        try await wait { gate.calls == 2 && !model.routingReading }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(gate.calls, 2, "three requests during a read merge into one follow-up")
    }

    func testOlderResultNeverReplacesNewer() async throws {
        let times = Sequence([now.addingTimeInterval(100), now])
        let (model, directory) = model(routing: { [self] in routing(times.next()) })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt == now.addingTimeInterval(100) && !model.routingReading }
        model.requestRoutingSnapshot()
        try await wait { times.calls == 2 && !model.routingReading }
        XCTAssertEqual(model.routing.takenAt, now.addingTimeInterval(100))
    }

    // MARK: D18: Harnesses' caption shows the older snapshot

    func testHarnessesCaptionUsesOlderSnapshotAfterRoutingOnlyRead() async throws {
        let routingTimes = Sequence([now, now.addingTimeInterval(600)])
        let (model, directory) = model(routing: { [self] in routing(routingTimes.next()) },
                                       accounts: { [now] in AccountSnapshot(harnesses: [:], takenAt: now) })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.requestRoutingSnapshot(); model.requestAccountsSnapshot()
        try await wait { model.harnessReadingsCheckedAt == now && !model.routingReading && !model.accountsReading }
        model.checkLocalServers()
        try await wait { model.localServersCheckedAt == now.addingTimeInterval(600) }
        XCTAssertEqual(model.harnessReadingsCheckedAt, now, "Check Again refreshes routing alone, so Harnesses shows the accounts time")
    }

    // MARK: DR5, DR17, J6, K3, K5: what triggers a read

    func testCheckAgainReadsRoutingOnlyWithoutAHarnessCheck() async throws {
        let routingCalls = Counter(), accountCalls = Counter()
        let (model, directory) = model(routing: { [self] in routingCalls.bump(); return routing(now) },
                                       accounts: { accountCalls.bump(); return .empty })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.checkLocalServers()
        try await wait { routingCalls.value == 1 && !model.routingReading }
        XCTAssertEqual(accountCalls.value, 0)
        XCTAssertFalse(model.harnessChecking)
        XCTAssertNil(model.harness, "no harness integrity check ran")
    }

    func testPeriodicRefreshNeverReadsAndUserRefreshReadsTheVisibleSection() async throws {
        let routingCalls = Counter(), accountCalls = Counter()
        let gate = CaptureBlock()
        let (model, directory) = model(routing: { [self] in routingCalls.bump(); return routing(now) },
                                       accounts: { accountCalls.bump(); return .empty },
                                       capture: { _ in gate.capture() })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.perspective = .advanced
        model.section = .harnesses
        model.refresh()
        try await wait { gate.calls == 1 }
        XCTAssertEqual(routingCalls.value + accountCalls.value, 0, "the periodic refresh never takes the snapshots (D4)")
        // ⌘R while that periodic refresh is still running still reads (J6).
        model.userRefresh()
        try await wait { routingCalls.value == 1 && accountCalls.value == 1 }
        gate.open()
        try await wait { !model.refreshing && gate.calls == 2 }
        model.section = .localAI
        try await wait { !model.routingReading && !model.accountsReading }
        model.userRefresh()
        try await wait { routingCalls.value == 2 }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(accountCalls.value, 1, "Local AI shows routing only")
        model.section = .overview
        model.userRefresh()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(routingCalls.value, 2, "other sections read nothing")
    }

    func testAppearanceNeverReadsInAnIsolatedModel() async throws {
        let calls = Counter()
        let (model, directory) = model(routing: { [self] in calls.bump(); return routing(now) })
        defer { try? FileManager.default.removeItem(at: directory) }
        model.sectionAppeared(.harnesses); model.sectionAppeared(.localAI)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(calls.value, 0, "automaticMonitoring off: appearance and visibility never read (K5)")
    }

    func testIsolatedModelWithoutInjectedReadersNeverReadsTheHomeFolder() async throws {
        let (model, directory) = model()
        defer { try? FileManager.default.removeItem(at: directory) }
        model.checkLocalServers()
        try await wait { !model.routingReading }
        XCTAssertEqual(model.routing, .empty)
    }

    // MARK: J1, DR10: groups before the first check and without copies

    func testToolWithReadingsButNoCopyKeepsItsGroup() {
        let routes: [String: HarnessRoute] = ["claude-code": .readings([RouteReading(scope: .user, file: "~/.claude/settings.json",
            classification: .otherHost(host: "proxy.example.net", port: nil))]), "codex-cli": .notCatalogued]
        let groups = HarnessPresentation.groups([], catalogue: HarnessPresentation.catalogue, peer: nil, routing: routing(now, routes: routes))
        XCTAssertEqual(groups.map(\.id), ["claude-code"])
        XCTAssertTrue(groups[0].rows.isEmpty)
        let none = HarnessPresentation.groups([], catalogue: HarnessPresentation.catalogue, peer: nil,
                                              routing: routing(now, routes: ["claude-code": .noRedirect(files: ["~/.claude/settings.json"])]),
                                              accounts: AccountSnapshot(harnesses: ["claude-code": .fileMissing, "codex-cli": .planInCredentialFile], takenAt: now))
        XCTAssertTrue(none.isEmpty, "nothing found keeps no group for a tool that isn't installed")
    }

    // MARK: J8, DR14, K2: the model-files focus case

    func testCloudModelsFocusOpensLocalAIInAdvancedWithBack() {
        let (model, directory) = model()
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertEqual(WorkspaceFocus.cloudModels.section, .localAI)
        XCTAssertTrue(WorkspaceFocus.cloudModels.requiresAdvanced)
        model.perspective = .standard
        model.reveal(.cloudModels)
        XCTAssertEqual(model.perspective, .advanced)
        XCTAssertEqual(model.section, .localAI)
        XCTAssertEqual(model.focusedTarget, .cloudModels)
        XCTAssertEqual(model.origin?.section, .overview)
        model.goBack()
        XCTAssertEqual(model.perspective, .standard)
        XCTAssertNil(model.focusedTarget)
    }

    // MARK: Endpoint wording (DR6, DR19, D21)

    func testEndpointWording() {
        XCTAssertTrue(ReadingPresentation.endpointLines(.notCatalogued, entry: codex).isEmpty, "uncatalogued tools show no endpoint line")
        let none = ReadingPresentation.endpointLines(.noRedirect(files: ["~/.claude/settings.json"]), entry: claude)[0]
        XCTAssertEqual(none.value, "none set")
        XCTAssertEqual(none.sentence, "Claude Code likely uses Anthropic's service.")
        XCTAssertTrue(none.caption.hasPrefix("Actual request destination not verified"))
        let local = ReadingPresentation.endpointLine(RouteReading(scope: .user, file: "~/.claude/settings.json",
            classification: .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: true)))
        XCTAssertEqual(local.sentence, "Points at Ollama on this Mac.")
        XCTAssertTrue(local.showsCloudModelsLink)
        let stopped = ReadingPresentation.endpointLine(RouteReading(scope: .user, file: "f",
            classification: .localServer(serverID: "ollama", name: "Ollama", port: 11434, running: false)))
        XCTAssertEqual(stopped.value, "Ollama (not running)")
        // A setting naming the publisher's own endpoint never claims whose service it is (D21, DR19).
        let publisher = ReadingPresentation.endpointLine(RouteReading(scope: .user, file: "f",
            classification: .otherHost(host: "api.anthropic.com", port: nil)))
        XCTAssertEqual(publisher.sentence, "Requests may leave this Mac.")
        XCTAssertFalse(publisher.accessibilityLabel.contains("not Anthropic"))
        XCTAssertTrue(publisher.accessibilityLabel.hasSuffix("Actual request destination not verified"))
        let unknown = ReadingPresentation.endpointLine(RouteReading(scope: .managed, file: "m", classification: .unknown(reason: "Not a full URL")))
        XCTAssertEqual(unknown.value, "Unknown")
        XCTAssertEqual(unknown.problem, "Not a full URL")
    }

    // MARK: Usage wording (DR9, DR11, DR16, DR20, D22)

    private func reading(identity: CacheIdentity = .matches, fetchedAt: Date?, resetsIn: TimeInterval = 3600,
                         windows: [UsageWindowState]? = nil) -> AccountReading {
        let states = windows ?? [.value(utilization: 42, resetsAt: now.addingTimeInterval(resetsIn)), .value(utilization: 18, resetsAt: now.addingTimeInterval(resetsIn * 24))]
        return AccountReading(profile: .fields([ProfileField(label: "Plan", value: .unrecognizedValue)]), profileFetchedAt: now.addingTimeInterval(-60),
                              identity: identity,
                              usageWindows: zip(["5-hour window", "7-day window"], states).map { UsageWindowReading(id: $0.0, label: $0.0, state: $0.1) },
                              usageFetchedAt: fetchedAt)
    }

    func testUsageLineSaysMeaningNotConfirmedUntilGateSeven() {
        guard case .readings(let lines, let caption, let warning, let details, _) =
            ReadingPresentation.accountBlock(.read(reading(fetchedAt: now.addingTimeInterval(-7200))), entry: claude, now: now) else { return XCTFail() }
        XCTAssertFalse(ReadingPresentation.usageMeaningConfirmed)
        XCTAssertTrue(lines[0].text.hasPrefix("5-hour window: 42% (meaning not confirmed) · resets "), lines[0].text)
        XCTAssertTrue(lines[0].text.contains("fetched by Claude Code"))
        XCTAssertFalse(lines[0].text.contains("used"))
        XCTAssertEqual(caption, "May be from another sign-in")
        XCTAssertNil(warning)
        XCTAssertTrue(details.contains("Plan: Unrecognized value"))
        XCTAssertTrue(details.contains { $0.hasPrefix("Usage cache matches the cached profile") })
    }

    func testUnknownFetchTimeKeepsBothWindows() {
        for fetched in [nil, now.addingTimeInterval(60)] as [Date?] {
            guard case .readings(let lines, _, _, _, _) = ReadingPresentation.accountBlock(.read(reading(fetchedAt: fetched)), entry: claude, now: now)
            else { return XCTFail() }
            XCTAssertEqual(lines.map(\.text), ["5-hour window: 42% · fetch time unknown", "7-day window: 18% · fetch time unknown"])
        }
    }

    func testPassedResetOutranksUnknownFetchTime() {
        let line = ReadingPresentation.usageLine(UsageWindowReading(id: "w", label: "5-hour window", state: .value(utilization: 87, resetsAt: now.addingTimeInterval(-1))),
                                                 fetchedAt: nil, harness: "Claude Code", differs: false, now: now)
        XCTAssertEqual(line.text, "5-hour window: Window reset since Claude Code fetched this (was 87%)")
    }

    func testDifferingCachesShowOneWarningAndNoCurrentPercentage() {
        for fetched in [now.addingTimeInterval(-60), nil] as [Date?] {
            guard case .readings(let lines, let caption, let warning, _, _) =
                ReadingPresentation.accountBlock(.read(reading(identity: .differs, fetchedAt: fetched)), entry: claude, now: now) else { return XCTFail() }
            XCTAssertEqual(warning, "Usage is from a different account than the cached profile")
            XCTAssertNil(caption, "the warning replaces the caption")
            for line in lines {
                XCTAssertTrue(line.text.contains("was "), line.text)
                XCTAssertTrue(line.accessibilityLabel.hasSuffix("Different account than the cached profile."))
            }
        }
        let reset = ReadingPresentation.usageLine(UsageWindowReading(id: "w", label: "5-hour window", state: .value(utilization: 87, resetsAt: now.addingTimeInterval(-1))),
                                                  fetchedAt: now.addingTimeInterval(-7200), harness: "Claude Code", differs: true, now: now)
        XCTAssertEqual(reset.text, "5-hour window: Window reset since Claude Code fetched this (was 87%)")
    }

    func testWindowTurnsResetAsTheClockCrossesWithoutRereading() {
        let window = UsageWindowReading(id: "w", label: "5-hour window", state: .value(utilization: 42, resetsAt: now.addingTimeInterval(60)))
        let before = ReadingPresentation.usageLine(window, fetchedAt: now.addingTimeInterval(-60), harness: "Claude Code", differs: false, now: now)
        let after = ReadingPresentation.usageLine(window, fetchedAt: now.addingTimeInterval(-60), harness: "Claude Code", differs: false, now: now.addingTimeInterval(61))
        XCTAssertTrue(before.text.contains("42% (meaning not confirmed)"))
        XCTAssertEqual(after.text, "5-hour window: Window reset since Claude Code fetched this (was 42%)")
    }

    func testAccountStates() {
        XCTAssertEqual(ReadingPresentation.accountBlock(.planInCredentialFile, entry: codex, now: now),
                       .line("Plan: not readable. Codex keeps it in its sign-in file, which AI Switch doesn't open."))
        XCTAssertEqual(ReadingPresentation.accountBlock(.fileMissing, entry: claude, now: now), .line("No account information found"))
        XCTAssertEqual(ReadingPresentation.accountBlock(.notCatalogued, entry: claude, now: now), ReadingPresentation.AccountBlock.none)
        let broken = reading(fetchedAt: now, windows: [.formatNotRecognized, .value(utilization: 3, resetsAt: now.addingTimeInterval(9))])
        guard case .readings(let lines, _, _, _, _) = ReadingPresentation.accountBlock(.read(broken), entry: claude, now: now) else { return XCTFail() }
        XCTAssertEqual(lines[0].text, "5-hour window: Format not recognized")
        XCTAssertTrue(lines[1].text.hasPrefix("7-day window: 3%"))
    }

    // MARK: Capabilities and export

    func testRefreshGuidanceCapabilityIsListedOnlyWithGuidance() {
        XCTAssertTrue(Capabilities.accountRefreshGuidance.isEmpty)
        XCTAssertFalse(Capabilities.all.contains { $0.id == "harness.accounts.refresh" }, "no A2 text, no capability (D19)")
        XCTAssertEqual(Capabilities.accountRefreshCapabilities(guidance: ["claude-code": "text"]).map(\.id), ["harness.accounts.refresh"])
        for id in ["harness.routing", "harness.routing.guidance", "local.servers", "harness.accounts"] {
            XCTAssertTrue(Capabilities.all.contains { $0.id == id }, id)
        }
    }

    func testExportCarriesCategoriesAndStatesOnly() throws {
        let routes: [String: HarnessRoute] = ["claude-code": .readings([RouteReading(scope: .user, file: "~/.claude/settings.json",
            classification: .otherHost(host: "proxy.example.net", port: 8443))])]
        let snapshot = RoutingSnapshot(harnessRoutes: routes,
            servers: ServerScan(listeners: [ServerListener(serverID: "ollama", name: "Ollama", port: 11434, scope: .loopbackOnly, family: .ipv4)], someUnreadable: false),
            modelFolders: [ModelFolderReading(serverID: "ollama", serverName: "Ollama", folder: "~/.ollama/models",
                                              state: .read(cloudModels: [CloudModel(name: "secret-model:cloud", remoteHost: "https://ollama.com:443")], incompleteReasons: []))],
            takenAt: now)
        let accounts = AccountSnapshot(harnesses: ["claude-code": .read(reading(fetchedAt: now.addingTimeInterval(-60)))], takenAt: now)
        let export = AppModel.readingsExport(routing: snapshot, accounts: accounts)
        let text = String(decoding: try JSONSerialization.data(withJSONObject: export, options: .sortedKeys), as: UTF8.self)
        for secret in ["proxy.example.net", "8443", "11434", "secret-model", "ollama.com", "42", "18"] {
            XCTAssertFalse(text.contains(secret), "\(secret) in \(text)")
        }
        XCTAssertTrue(text.contains("otherHost"))
        XCTAssertTrue(text.contains("loopback only"))
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func bump() { lock.withLock { count += 1 } }
}

/// Blocks the first call until opened.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private let released = DispatchSemaphore(value: 0)
    private var count = 0
    var calls: Int { lock.withLock { count } }
    func pass() {
        let first = lock.withLock { count += 1; return count == 1 }
        if first { released.wait() }
    }
    func open() { released.signal() }
}

/// Returns its dates in order, then the last one.
private final class Sequence: @unchecked Sendable {
    private let lock = NSLock()
    private let dates: [Date]
    private var index = 0
    init(_ dates: [Date]) { self.dates = dates }
    var calls: Int { lock.withLock { index } }
    func next() -> Date { lock.withLock { defer { index += 1 }; return dates[min(index, dates.count - 1)] } }
}

/// A system capture that blocks its first call until opened.
private final class CaptureBlock: @unchecked Sendable {
    private let gate = Gate()
    var calls: Int { gate.calls }
    func capture() -> SystemSnapshot {
        gate.pass()
        return .init(date: Date(), processes: [], siri: false, intelligence: true, pressure: .normal,
                     physicalMemory: 1 << 34, appFootprint: 1 << 26, memoryInUse: 1 << 33)
    }
    func open() { gate.open() }
}

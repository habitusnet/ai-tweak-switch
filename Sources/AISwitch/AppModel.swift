import AISwitchCore
import AISwitchInference
import AppKit
import CryptoKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum WorkspaceSection: String, CaseIterable, Identifiable {
    case overview = "Overview", discover = "Discover", privacy = "Privacy", localAI = "Local AI", harnesses = "Harnesses", history = "History"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: return "waveform.path.ecg"
        case .discover: return "safari"
        case .privacy: return "hand.raised"
        case .localAI: return "bubble.left.and.text.bubble.right"
        case .harnesses: return "checkmark.shield"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

/// Standard serves people limiting AI exposure; Advanced adds performance, process detail, and local AI.
enum Perspective: String, CaseIterable, Identifiable {
    case standard = "Standard", advanced = "Advanced"
    var id: String { rawValue }
    var sections: [WorkspaceSection] { self == .advanced ? WorkspaceSection.allCases : [.overview, .privacy, .history] }
}

enum MessageSeverity: Equatable {
    case info, success, warning, failure
    var symbol: String {
        switch self {
        case .info: return "info.circle"
        case .success: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .failure: return "xmark.octagon"
        }
    }
}

/// `nothingPending` is the normal state: Overview says so calmly instead of inventing a task.
enum NextStep: Equatable { case reviewRecovery, activeWork, reviewChanges, reviewHarnesses, continueLocal, nothingPending }

/// The most pressing harness finding, for Overview's one line and the menu. Failed copies come first.
enum HarnessAttention: Equatable {
    case failed(count: Int), shadowed(count: Int), looksRisky(count: Int), baselineChanged(count: Int)
}

/// The two panes of Harnesses. Remembered for the session only.
enum HarnessPane: String, CaseIterable, Identifiable {
    case copies = "Copies", skills = "Skills & agents", apps = "Apps"
    var id: String { rawValue }
}

/// History rows: single records, or a run of consecutive resolved local generations shown together.
enum HistoryEntry: Identifiable {
    case record(OperationRecord)
    case generations([OperationRecord])
    var id: UUID {
        switch self {
        case .record(let record): return record.id
        case .generations(let records): return records[0].id
        }
    }

    /// Records the journal keeps until resolved; shown first and never removed by Clear Resolved History.
    static func needsReview(_ record: OperationRecord) -> Bool { record.state.needsRecovery }
    private static func groupable(_ record: OperationRecord) -> Bool {
        record.capability == "mlx.generation" && !record.state.needsRecovery && record.state != .failed
    }

    /// Groups newest-first records; only consecutive, resolved generations with the same title are combined.
    static func entries(_ records: [OperationRecord]) -> [HistoryEntry] {
        var result: [HistoryEntry] = []
        var run: [OperationRecord] = []
        func flush() {
            if run.count > 1 { result.append(.generations(run)) } else if let only = run.first { result.append(.record(only)) }
            run = []
        }
        for record in records {
            if groupable(record), run.isEmpty || run[0].title == record.title {
                run.append(record)
            } else {
                flush()
                if groupable(record) { run.append(record) } else { result.append(.record(record)) }
            }
        }
        flush()
        return result
    }
}

struct ChatLine: Identifiable {
    enum State { case complete, streaming, stopped, failed }
    let id = UUID()
    let role: String
    var text: String
    var state: State = .complete
    var contextEnded = false
    var startsFreshContext = false
}

@MainActor
final class AppModel: ObservableObject {
    @Published var section: WorkspaceSection = .overview {
        didSet { if oldValue != section { clearFocus() } }
    }
    @Published private(set) var focusedTarget: WorkspaceFocus?
    /// Where a revealed task was opened from; Back returns there. One entry, cleared by any other navigation.
    @Published private(set) var origin: WorkspaceLocation?
    var location: WorkspaceLocation { .init(section: section, focus: focusedTarget, perspective: perspective) }
    @Published var perspective: Perspective = .standard {
        didSet {
            clearFocus()
            defaults.set(perspective.rawValue, forKey: "perspective")
            if !perspective.sections.contains(section) { section = .overview }
            refreshIfNeeded()
        }
    }
    var visibleSections: [WorkspaceSection] { perspective.sections }
    @Published private(set) var exposure: ExposureState? { didSet { compareExposure() } }
    @Published private(set) var exposureBaseline: ExposureBaseline? { didSet { compareExposure() } }
    /// Observed rows that differ from the last reviewed baseline; empty without a trusted baseline.
    /// Computed once per new reading or review, because views read it many times per render.
    private(set) var exposureChanges: [ExposureChange] = []
    /// Readers whose rows the saved review didn't include, so they aren't compared until the next review.
    private(set) var uncomparedReaders: Set<ExposureReaderID> = []

    private func compareExposure() {
        guard let exposure, let exposureBaseline else { exposureChanges = []; uncomparedReaders = []; return }
        let rows = exposure.rows
        exposureChanges = ExposureChange.between(exposureBaseline, current: rows)
        uncomparedReaders = ExposureChange.uncompared(exposureBaseline, current: rows)
    }
    /// Set when a saved review exists but cannot be trusted; changes are not listed until the user reviews again.
    @Published private(set) var exposureBaselineProblem: String?
    @Published private(set) var baselineRecordedThisSession = false
    @Published private(set) var reviewedThisSession = false
    /// Readings the last Mark as Reviewed included for the first time, for "N readings included in future comparisons".
    @Published private(set) var enrolledThisSession = 0
    /// The user's answers for the settings AI Switch can't read; nil when none exist or the file can't be trusted.
    @Published private(set) var confirmedSettings: ConfirmedSettings?
    /// Set when saved answers exist but cannot be read or a new answer cannot be saved; a successful save clears it.
    @Published private(set) var confirmedSettingsProblem: String?
    /// True once the startup load finished, successfully or not; no answer applies before that.
    @Published private(set) var confirmedSettingsLoaded = false
    /// True while an answer save is being written; only one save runs at a time.
    @Published private(set) var confirmedSettingsSaving = false
    /// The open guided-review session, published only while the review sheet is open.
    @Published private(set) var guidedReview: GuidedReviewSession?
    /// The run's session, kept while the sheet is closed so Done for Now resumes; never persisted.
    private var retainedGuidedReview: GuidedReviewSession?
    /// AI asset folder sizes from the last walk; measured once per launch when Privacy is first shown, and on Refresh.
    @Published private(set) var assetSizes: AssetFolderSizes?
    @Published private(set) var measuringAssets = false
    /// Navigates to a section, switching to Advanced first when Standard hides it.
    func show(_ destination: WorkspaceSection) {
        clearFocus()
        if !perspective.sections.contains(destination) { perspective = .advanced }
        section = destination
    }

    /// Shows one task. The origin is captured before the transition and published after it, because
    /// changing perspective or section clears both the task and the origin.
    func reveal(_ target: WorkspaceFocus) {
        let from = location
        if target.requiresAdvanced, perspective != .advanced { perspective = .advanced }
        show(target.section)
        origin = from
        focusedTarget = target
    }

    /// Back (⌘[): returns to the origin, undoing an automatic switch to Advanced.
    func goBack() {
        guard let from = origin else { clearFocus(); return }
        perspective = from.perspective
        section = from.section
        focusedTarget = from.focus
    }

    /// The sidebar: choosing the section already shown shows all of it, as in Mail and Finder.
    func selectSection(_ destination: WorkspaceSection) {
        if destination == section { clearFocus() } else { section = destination }
    }

    private func clearFocus() { focusedTarget = nil; origin = nil }

    func openCapability(_ capability: Capability) {
        if let target = capability.workspaceFocus { reveal(target) }
        else { show(WorkspaceSection(rawValue: capability.destination) ?? .overview) }
    }

    func showFullSection() { clearFocus() }
    @Published private(set) var snapshot: SystemSnapshot?
    /// Not published: no view reads it, and each publish re-lays out the window (qualification B12.2).
    private(set) var refreshing = false
    private var refreshQueued = false
    /// A ⌘R or toolbar Refresh that arrived during a refresh; it runs as user-initiated once that one ends.
    private var userRefreshQueued = false
    /// The menu panel's window. SwiftUI keeps MenuBarExtra content alive between openings, so its
    /// appearance callbacks do not report closing; the window's own visibility does.
    private weak var menuWindow: NSWindow?
    private var occlusionObserver: NSObjectProtocol?
    /// Every message carries a severity; assignments without one are informational.
    @Published var message = "" {
        didSet {
            messageSeverity = pendingSeverity ?? .info; pendingSeverity = nil
            if message != oldValue || forceAnnouncement { announceStatus() }
            forceAnnouncement = false
        }
    }
    @Published private(set) var messageSeverity: MessageSeverity = .info
    var pendingSeverity: MessageSeverity?
    /// Set when identical message text must still announce again, such as consecutive saved answers.
    private var forceAnnouncement = false
    @Published private(set) var records: [OperationRecord] = []
    /// The last harness check. Skill text in it stays in memory and in the owner-only baseline folder only.
    @Published private(set) var harness: HarnessCheckResult? {
        didSet {
            harnessSkillsAttention = HarnessPresentation.skillsAttention(harness)
            Self.refreshSummaries(for: harness, into: &harnessImpactSummaries, lines: &harnessSummaryLines)
        }
    }
    /// Each agent with captured items: its impact summary, computed once per check result.
    private(set) var harnessImpactSummaries: [String: ImpactSummary] = [:]
    private var harnessSummaryLines: [OverviewSummaryLine] = []
    /// One row per agent with items, catalogue order. Advanced Overview only; Standard shows nothing.
    var overviewHarnessSummaryLines: [OverviewSummaryLine] { perspective == .advanced ? harnessSummaryLines : [] }
    /// An agent the Skills & agents pane should open on; the view applies it and clears it.
    @Published var harnessFocus: String?
    /// The Skills & agents segment count, computed once per check result rather than on every redraw.
    private(set) var harnessSkillsAttention = 0
    @Published private(set) var harnessChecking = false
    /// The profile-name read while its password prompt is open; quitting waits for it.
    var profileReadTask: Task<Void, Never>?
    /// Which Harnesses pane shows; session only, never persisted.
    @Published var harnessPane: HarnessPane = .copies
    /// Where each harness's settings point and which local model servers listen (routing spec). Ephemeral.
    @Published private(set) var routing: RoutingSnapshot = .empty
    /// Each harness's cached plan and usage (accounts spec). Ephemeral; identifiers never leave the reader.
    @Published private(set) var accounts: AccountSnapshot = .empty
    @Published private(set) var routingReading = false
    @Published private(set) var accountsReading = false
    private var routingQueued = false
    private var accountsQueued = false
    private let readRouting: @Sendable () -> RoutingSnapshot
    private let readAccounts: @Sendable () -> AccountSnapshot
    /// Whether a window was on screen at the last occlusion change, so a window coming back requests readings once.
    private var wasOnScreen = false
    /// Off by default: turning it on lets checks contact the hosts `OnlineVerifier.disclosure` lists.
    @Published var harnessOnlineChecks = false {
        didSet { defaults.set(harnessOnlineChecks, forKey: "harnessOnlineChecks") }
    }
    @Published private(set) var busy = false
    @Published private(set) var inferencePhase: InferencePhase = .idle
    var inferenceState: String { inferencePhase.rawValue }
    @Published private(set) var loadedName: String?
    @Published private(set) var selectedDirectory: URL?
    @Published private(set) var importedName: String?
    @Published private(set) var progress = 0.0
    @Published private(set) var progressDetail = ""
    @Published private(set) var transcript: [ChatLine] = []
    @Published private(set) var metrics: InferenceMetrics?
    @Published private(set) var runs: [WorkloadRun] = []
    @Published private(set) var savedPresets: [GenerationPreset] = []
    @Published private(set) var releaseReadings: (before: ResourceObservation, after: ResourceObservation)?
    @Published private(set) var reclaimResults: [ReclaimResult] = []
    /// One-shot administrator actions (admin quit, profile names); see AdminActions.swift.
    let admin: AdminActions
    @Published var selectedModelID = ModelDescriptor.catalog.first?.id ?? ""
    @Published var settings = InferenceSettings()
    @Published var prompt = ""
    @Published var keepAwake = false
    @Published var freshContext = false
    @Published private(set) var loginItemState: LoginItemState = .checking
    @Published private(set) var notificationPermission: NotificationPermission = .checking
    @Published private(set) var notificationsEnabled = false
    @Published private(set) var permissionsBusy = false
    @Published private(set) var recoveryStatus = "Opening recovery history…"
    @Published var keepOff: Bool {
        didSet { defaults.set(keepOff, forKey: "keepIntelligenceOff") }
    }
    @Published private(set) var libraryRoot: URL
    @Published private(set) var canWrite = false
    @Published var exportPreview: String?
    /// The exposure report being previewed; set by `openExposureReport()` (AppModel+ExposureReport.swift).
    @Published var exposureReportDraft: ExposureReportDraft?
    /// The macOS build as the answers see it, for the exposure report.
    var exposureReportOSBuild: String? { osBuild() }
    /// Reports an exposure report save outcome through the shared status line.
    func exposureReportStatus(_ text: String, succeeded: Bool) { pendingSeverity = succeeded ? .success : .failure; message = text }
    private let journal: JournalService
    private let defaults: UserDefaults
    private let automaticMonitoring: Bool
    private let registerLoginItem: @Sendable (Bool) async throws -> Void
    private let captureResources: @Sendable () -> ResourceObservation
    private let captureExposure: @Sendable (SystemSnapshot) -> ExposureState
    let captureSnapshot: @Sendable (Bool) -> SystemSnapshot
    private let osBuild: @Sendable () -> String?
    /// Writes confirmed answers off the main actor; tests gate the write or fail it after the content stage.
    private let saveConfirmedSettings: @Sendable (ConfirmedSettings, URL) throws -> Void
    /// When set, status announcements go here even with monitoring off (tests); otherwise VoiceOver posts.
    private let announcementSink: ((String, MessageSeverity) -> Void)?
    let readSiriPreference: @Sendable () -> Bool?
    let writeSiriPreference: @Sendable (Bool) throws -> Void
    private let journalDirectory: URL
    private var baselineLoaded = false
    /// Initial observations wait for the ownership decision before trying to create a baseline.
    private var journalOpening: Task<Void, Never>?
    private var exposureNotificationPending = false
    private var alertGate = ExposureAlertGate()
    private var modelSessionID: UUID?
    private var runtimeContextFresh = true
    private var comparisonPrompt = ""
    private var comparisonReferenceID: UUID?
    private var journalRevision: UInt64 = 0
    private var lastPruned = Date.distantPast
    private var maintaining = false
    private var permissionRefresh = false
    private var lastPermissionCheck = Date.distantPast
    private var announcementTask: Task<Void, Never>?
    /// True while a status message waits to be announced; a selection announcement then doesn't replace it.
    private var statusAnnouncementPending = false
    private var outputFlushTask: Task<Void, Never>?
    private var pendingOutput = ""
    private let runtime: any InferenceRuntime
    private let assertion = WorkloadAssertion()
    private var task: Task<Void, Never>?
    /// Where routing control (R3) reads and writes; nil in an isolated model unless a test sets it (AppModel+RouteControl).
    lazy var routeControl: RouteControlEnvironment? = automaticMonitoring ? .live : nil
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var lastPrompt = ""
    private var notificationPending = false
    /// In the app, only `requestQuit()` sets or clears this. Internal so tests can set it and check that nothing new starts after Stop Work and Quit.
    var quitting = false
    private var harnessServiceOverride: HarnessService?
    /// Per-agent oversight for the Apps pane (`AgentAppsModel.swift`).
    let oversight: OversightController
    private lazy var harnessService: HarnessService = harnessServiceOverride ?? HarnessService(
        catalogue: (try? HarnessCatalogue.bundled()) ?? HarnessCatalogue(version: 0, oneOffRunnerRoots: [], harnesses: []),
        home: FileManager.default.homeDirectoryForCurrentUser,
        path: HarnessService.searchPath(processPath: ProcessInfo.processInfo.environment["PATH"] ?? "",
                                        home: FileManager.default.homeDirectoryForCurrentUser),
        dataDirectory: journalDirectory, signatures: SecStaticCodeReader())
    private var harnessSchedule: Task<Void, Never>?
    static let harnessInterval: TimeInterval = 6 * 3600
    var quitApproved = false
    var openWorkspace: (() -> Void)?
    let os = SystemSettings.osVersion()

    init(runtime: any InferenceRuntime = NativeRuntime(),
         journalDirectory: URL = OperationJournal.defaultDirectory,
         defaults: UserDefaults = .standard, legacyDefaults: UserDefaults? = nil, automaticMonitoring: Bool = true,
         registerLoginItem: @escaping @Sendable (Bool) async throws -> Void = { value in
             if value { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
         },
         captureResources: @escaping @Sendable () -> ResourceObservation = { ResourceObservation.capture() },
         captureSnapshot: @escaping @Sendable (Bool) -> SystemSnapshot = { SystemSnapshot.capture(systemFootprints: $0) },
         captureExposure: @escaping @Sendable (SystemSnapshot) -> ExposureState = {
             ExposureReader.capture(siri: $0.siri, appleIntelligence: $0.intelligence) },
         osBuild: @escaping @Sendable () -> String? = { SystemSettings.osBuild() },
         saveConfirmedSettings: @escaping @Sendable (ConfirmedSettings, URL) throws -> Void = { try $0.save(to: $1) },
         announcementSink: ((String, MessageSeverity) -> Void)? = nil,
         readSiriPreference: @escaping @Sendable () -> Bool? = { SystemSettings.siriEnabled() },
         writeSiriPreference: @escaping @Sendable (Bool) throws -> Void = { try SystemSettings.setSiri($0) },
         harnessService: HarnessService? = nil,
         readRouting: (@Sendable () -> RoutingSnapshot)? = nil,
         readAccounts: (@Sendable () -> AccountSnapshot)? = nil,
         adminActions: AdminActions? = nil,
         makeOversightWatcher: OversightController.MakeWatcher? = nil,
         journal injectedJournal: JournalService? = nil) {
        harnessServiceOverride = harnessService
        // An isolated model never asks macOS for the administrator password unless a test injects an authorizer.
        admin = adminActions ?? AdminActions(authorizer: automaticMonitoring ? OsascriptAdminAuthorizer() : RefusingAdminAuthorizer())
        oversight = OversightController(defaults: defaults,
                                        makeWatcher: makeOversightWatcher ?? (automaticMonitoring ? OversightController.liveWatcher : nil))
        // An isolated model (automaticMonitoring off) never reads the home folder unless a test injects a reader.
        self.readRouting = readRouting ?? (automaticMonitoring ? Self.liveRouting : Self.noRouting)
        self.readAccounts = readAccounts ?? (automaticMonitoring ? Self.liveAccounts : Self.noAccounts)
        if let legacyDefaults { PreferenceMigration.run(from: legacyDefaults, to: defaults) }
        self.runtime = runtime; self.defaults = defaults; self.automaticMonitoring = automaticMonitoring
        self.registerLoginItem = registerLoginItem
        self.captureResources = captureResources; self.captureExposure = captureExposure; self.captureSnapshot = captureSnapshot
        self.osBuild = osBuild
        self.saveConfirmedSettings = saveConfirmedSettings; self.announcementSink = announcementSink
        self.readSiriPreference = readSiriPreference; self.writeSiriPreference = writeSiriPreference
        self.journalDirectory = journalDirectory
        // A test may inject a journal for the same folder whose writes fail; the app always uses the default.
        journal = injectedJournal ?? JournalService(directory: journalDirectory)
        keepOff = defaults.bool(forKey: "keepIntelligenceOff")
        harnessOnlineChecks = defaults.bool(forKey: "harnessOnlineChecks")
        if let data = defaults.data(forKey: "exposureAlertGate"), let gate = try? JSONDecoder().decode(ExposureAlertGate.self, from: data) {
            alertGate = gate
        } else if let signature = defaults.string(forKey: "notifiedExposureChanges") {
            // Save the migrated gate before removing the legacy key, so a relaunch can't notify the same set again.
            alertGate = ExposureAlertGate(announced: [signature])
            if let data = try? JSONEncoder().encode(alertGate) { defaults.set(data, forKey: "exposureAlertGate") }
        }
        if defaults.data(forKey: "exposureAlertGate") != nil { defaults.removeObject(forKey: "notifiedExposureChanges") }
        perspective = Perspective(rawValue: defaults.string(forKey: "perspective") ?? "") ?? .standard
        libraryRoot = defaults.url(forKey: "modelLibrary")
            ?? journalDirectory.appendingPathComponent("Models", isDirectory: true)
        if let data = defaults.data(forKey: "generationPresets.v1") {
            do {
                let loaded = try JSONDecoder().decode([GenerationPreset].self, from: data)
                var checked: [GenerationPreset] = []
                for preset in loaded {
                    _ = try GenerationPreset.make(name: preset.name, settings: preset.settings, existing: checked)
                    guard !checked.contains(where: { $0.id == preset.id }) else { throw ControlError.message("Duplicate saved preset identity.") }
                    checked.append(preset)
                }
                savedPresets = checked
            } catch { pendingSeverity = .warning; message = "Saved presets could not be read. Built-in settings remain available. \(error.localizedDescription)" }
        }
        journalOpening = Task {
            do {
                applyJournal(try await journal.open())
                lastPruned = Date()
            } catch {
                applyJournal(await journal.snapshot())
                recoveryStatus = "Recovery storage needs attention. New changes are disabled. \(error.localizedDescription)"
                pendingSeverity = .warning; message = recoveryStatus
            }
        }
        connectOversight()
        guard automaticMonitoring else { return }
        refresh()
        refreshPermissions()
        // Harness checks run only while AI Switch is open: at launch, then every six hours. No helper.
        harnessSchedule = Task { [weak self] in
            await self?.journalOpening?.value
            while !Task.isCancelled {
                await self?.checkHarnesses()
                try? await Task.sleep(for: .seconds(Self.harnessInterval))
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let interval = Self.refreshInterval(onScreen: self.onScreen, advanced: self.perspective == .advanced)
                if Date().timeIntervalSince(self.snapshot?.date ?? .distantPast) >= interval - 1 { self.refresh() }
                if Date().timeIntervalSince(self.lastPermissionCheck) >= 30 { self.refreshPermissions() }
                self.maintainHistory()
            }
        }
        // A window or the menu panel coming on screen gets current readings without waiting for a tick.
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                                   object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.windowVisibilityChanged() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applicationActivated() }
        }
    }

    func applicationActivated() {
        guard automaticMonitoring else { return }
        refresh(); refreshPermissions(); maintainHistory()
    }

    private func applyJournal(_ value: JournalSnapshot) {
        guard value.revision >= journalRevision else { return }
        journalRevision = value.revision
        records = value.records; canWrite = value.canWrite
        recoveryStatus = value.canWrite ? "Recovery history ready"
            : "New changes are disabled. Another instance may own recovery history, or storage needs attention. Monitoring and app-owned resource cleanup remain available."
    }

    private func maintainHistory() {
        guard canWrite, !maintaining, !quitting, Date().timeIntervalSince(lastPruned) >= 3600 else { return }
        maintaining = true
        Task {
            defer { maintaining = false }
            do { applyJournal(try await journal.prune()); lastPruned = Date() }
            catch {
                applyJournal(await journal.snapshot())
                recoveryStatus = "History cleanup could not finish. Older entries are retained. \(error.localizedDescription)"
                pendingSeverity = .warning; message = recoveryStatus
            }
        }
    }

    private func announceStatus() {
        announcementTask?.cancel(); statusAnnouncementPending = false
        guard !message.isEmpty else { return }
        let announcement = message
        schedule(announcement, severity: messageSeverity, status: true) { [weak self] in self?.message == announcement }
    }

    /// Posts one VoiceOver announcement after a short pause; a newer one replaces one still waiting, so quick
    /// selections are read once. Status messages take priority: while one is waiting, a selection isn't announced.
    func announce(_ text: String, severity: MessageSeverity = .info, stillCurrent: @escaping @MainActor () -> Bool = { true }) {
        guard !statusAnnouncementPending else { return }
        schedule(text, severity: severity, status: false, stillCurrent: stillCurrent)
    }

    private func schedule(_ text: String, severity: MessageSeverity, status: Bool, stillCurrent: @escaping @MainActor () -> Bool) {
        announcementTask?.cancel(); statusAnnouncementPending = false
        guard !text.isEmpty, automaticMonitoring || announcementSink != nil else { return }
        statusAnnouncementPending = status
        announcementTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            // Not cancelled, so this is still the newest announcement.
            if status { self.statusAnnouncementPending = false }
            guard stillCurrent() else { return }
            if let sink = self.announcementSink { sink(text, severity) } else {
                NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                    userInfo: [.announcement: text, .priority: (severity == .failure || severity == .warning ? NSAccessibilityPriorityLevel.high : .medium).rawValue])
            }
        }
    }

    var warning: Bool { Guard.shouldWarn(keepOff: keepOff, optedIn: snapshot?.intelligence) }
    var recoveryRecords: [OperationRecord] { records.filter { $0.state.needsRecovery && $0.capability == "siri.preference" } }
    /// Overview offers one prominent action, chosen from the most pressing state.
    var nextStep: NextStep {
        if !recoveryRecords.isEmpty || !routeRecords.isEmpty { return .reviewRecovery }
        if inferencePhase.isWorking { return .activeWork }
        // What changed owns this step's action, so Overview shows no competing next step.
        if exposureReviewPending { return .reviewChanges }
        if harnessAttention != nil { return .reviewHarnesses }
        if loadedName != nil { return .continueLocal }
        return .nothingPending
    }

    var nextStepLeads: Bool { nextStep == .reviewRecovery || nextStep == .activeWork }
    var selectedModel: ModelDescriptor? { ModelDescriptor.catalog.first { $0.id == selectedModelID } }
    var modelLibrary: ModelLibrary { ModelLibrary(root: libraryRoot) }
    var hasAwakeAssertion: Bool { assertion.isActive }
    var availability: ActionAvailability { ActionAvailability(canWrite: canWrite, busy: busy, quitting: quitting) }
    var canAct: Bool { availability.canMutate }
    var canRelease: Bool { availability.canRelease }
    var launchAtLogin: Bool { loginItemState.isRegistered }
    var notificationStatus: String {
        notificationPermission.status(deliveryEnabled: notificationsEnabled)
    }
    var canGenerate: Bool { canAct && inferencePhase == .ready && loadedName != nil && NativeRuntime.readiness == nil }
    /// Where a reason is shown, so it can point to Data and recovery from where the user is (design D11).
    enum ReasonSurface { case workspace, settings }

    /// Match the action gates so help doesn't send a user to an unrelated prerequisite. These block every
    /// change, so each surface prints them once; per-control preconditions stay in tooltips (design D10).
    func mutationDisabledReason(in surface: ReasonSurface) -> String? {
        if quitting { return "AI Switch is stopping work before quitting." }
        if !canWrite {
            return "Recovery storage cannot record new changes. "
                + (surface == .settings ? "See Data and recovery below." : "Review Data and recovery in Settings.")
        }
        if busy { return "Wait for active work to finish, or use Stop Work when available." }
        return nil
    }
    var mutationDisabledReason: String? { mutationDisabledReason(in: .workspace) }
    /// The Settings window's blocking reason, which is also the one line it prints.
    var permissionDisabledReason: String? {
        permissionsBusy ? "Wait for the permission request to finish." : mutationDisabledReason(in: .settings)
    }
    var loginDisabledReason: String? {
        permissionDisabledReason ?? (loginItemState.canRequest ? nil : loginItemState.explanation)
    }
    var libraryDisabledReason: String? {
        mutationDisabledReason(in: .settings) ?? (loadedName != nil ? "Unload the current model before changing the library location." : nil)
    }
    var modelSelectionDisabledReason: String? {
        mutationDisabledReason ?? (loadedName != nil ? "Unload the current model before selecting or importing another model." : nil)
    }
    var modelRemovalDisabledReason: String? {
        mutationDisabledReason ?? (loadedName != nil ? "Unload the current model before removing its files."
            : importedName != nil ? "Imported folders are user-owned and cannot be removed here." : nil)
    }
    /// Why the guided review can't open right now; nil when it can. Saving answers needs the startup
    /// load settled, writable storage, and a readable macOS build — the same gates confirm applies.
    /// Other work in progress doesn't close the review, just as confirm never sets `busy`.
    var guidedReviewDisabledReason: String? {
        if !confirmedSettingsLoaded { return "Saved answers are still loading." }
        if !canWrite { return "Recovery storage cannot record new changes. Review Data and recovery in Settings." }
        if osBuild() == nil { return "The macOS build could not be read, so answers cannot be saved." }
        return nil
    }
    /// "1 Siri change" / "2 Siri changes", for every place that counts records awaiting recovery.
    static func siriChanges(_ count: Int) -> String { "\(count) Siri \(count == 1 ? "change" : "changes")" }
    /// "1 Siri change can be restored" / "2 Siri changes can be restored".
    static func recoveryLine(_ count: Int) -> String { "\(siriChanges(count)) can be restored" }
    static func endpointChanges(_ count: Int) -> String { "\(count) endpoint \(count == 1 ? "change" : "changes")" }
    /// The Overview line for recorded changes: Siri and endpoint changes, each named only when present.
    static func recoveryLine(siri: Int, routes: Int) -> String {
        let parts = [siri > 0 ? siriChanges(siri) : nil, routes > 0 ? endpointChanges(routes) : nil].compactMap { $0 }
        return "\(parts.joined(separator: " and ")) can be restored"
    }
    /// The quit confirmation; the recovery sentence appears only when a Siri change is still recorded.
    static func quitAlertText(recoveryCount count: Int, routeCount: Int = 0) -> String {
        let base = "Active work will stop and the model will unload. Unsaved conversations will be lost."
        let parts = [count > 0 ? siriChanges(count) : nil, routeCount > 0 ? endpointChanges(routeCount) : nil].compactMap { $0 }
        guard !parts.isEmpty else { return base }
        return base + " \(parts.joined(separator: " and ")) \(count + routeCount == 1 ? "remains" : "remain") recorded for recovery; quitting does not restore them."
    }

    /// Why Stop is unavailable; nil when it can stop the current work.
    var stopDisabledReason: String? {
        if !busy { return "Nothing is running." }
        if inferencePhase == .stopping { return "Waiting for runtime work to settle." }
        if !inferencePhase.canStop { return "This work can't be stopped partway; wait for it to finish." }
        return nil
    }
    /// Why a resource-release action (Unload, Clear Conversation) is unavailable.
    var releaseDisabledReason: String? {
        canRelease ? nil : quitting ? "AI Switch is stopping work before quitting." : "Wait for active work to settle."
    }
    var clearConversationDisabledReason: String? {
        releaseDisabledReason ?? (transcript.isEmpty ? "The conversation is empty." : nil)
    }
    var saveConversationDisabledReason: String? {
        busy ? "Wait for active work to finish." : transcript.isEmpty ? "The conversation is empty." : nil
    }

    var generationDisabledReason: String? {
        if let reason = mutationDisabledReason { return reason }
        if let reason = NativeRuntime.readiness { return reason }
        if loadedName == nil { return "Load a model first." }
        if inferencePhase != .ready { return "Wait until the model is ready for generation." }
        return nil
    }
    var repeatPromptDisabledReason: String? {
        generationDisabledReason ?? (hasLastPrompt ? nil : "Generate once to set the prompt to repeat.")
    }
    var repeatConditionsDisabledReason: String? {
        generationDisabledReason ?? (canRepeatConditions ? nil : "Complete a run with the loaded model first; the reference must come from this session.")
    }
    var canLoad: Bool {
        guard canAct, loadedName == nil, NativeRuntime.readiness == nil,
              let folder = selectedDirectory ?? selectedModel.map({ modelLibrary.directory(for: $0) }) else { return false }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("config.json").path)
    }
    var processList: [ProcInfo] { snapshot?.processes ?? [] }
    var hasLastPrompt: Bool { !lastPrompt.isEmpty }
    var presets: [GenerationPreset] { GenerationPreset.builtIns + savedPresets }
    var comparisonReference: WorkloadRun? { runs.first { $0.id == comparisonReferenceID } }
    var canRepeatConditions: Bool {
        canGenerate && !comparisonPrompt.isEmpty && comparisonReference?.modelSession == modelSessionID
    }
    var latestComparison: RunComparison? {
        guard runs.count >= 2 else { return nil }
        return RunComparison.evaluate(reference: runs[runs.count - 2], candidate: runs[runs.count - 1])
    }

    func applyPreset(_ preset: GenerationPreset) {
        guard canAct else { return }
        settings = preset.settings
        message = "\(preset.name) settings selected for the next generation. Context and idle-sleep options are unchanged."
    }

    @discardableResult func savePreset(named name: String) -> Bool {
        guard canAct else { return false }
        do {
            let preset = try GenerationPreset.make(name: name, settings: settings, existing: savedPresets)
            let next = savedPresets + [preset]
            let data = try JSONEncoder().encode(next)
            defaults.set(data, forKey: "generationPresets.v1"); savedPresets = next
            pendingSeverity = .success; message = "Preset saved locally. It contains generation settings, not prompts or conversations."
            return true
        } catch { pendingSeverity = .failure; message = error.localizedDescription; return false }
    }

    func removePreset(_ preset: GenerationPreset) {
        guard canAct, savedPresets.contains(where: { $0.id == preset.id }) else { return }
        let next = savedPresets.filter { $0.id != preset.id }
        do {
            defaults.set(try JSONEncoder().encode(next), forKey: "generationPresets.v1"); savedPresets = next
            pendingSeverity = .success; message = "Personal preset removed. Current generation settings were kept."
        } catch { pendingSeverity = .failure; message = error.localizedDescription }
    }

    func repeatSameConditions() {
        guard canRepeatConditions, let reference = comparisonReference else { return }
        settings = reference.settings; keepAwake = reference.keepAwake
        startGeneration(input: comparisonPrompt, parameters: reference.settings,
                        reset: true, preventSleep: reference.keepAwake, preserveDraft: true)
    }
    func reading(_ feature: Feature) -> MemoryReading { MemoryReading(processList.filter { $0.feature == feature }) }
    func status(_ value: Bool?) -> String { value.map { $0 ? "On" : "Off" } ?? "Unknown" }

    /// top(1) costs about 0.8 s of CPU per run on macOS 27 (qualification B12.2b), so helper memory is sampled
    /// only when Advanced comes on screen, when no sample exists yet, or on Refresh; ticks keep the last sample.
    static func samplesHelperMemory(measuring: Bool, wasMeasuring: Bool, userInitiated: Bool, hasHelperSample: Bool) -> Bool {
        measuring && (userInitiated || !wasMeasuring || !hasHelperSample)
    }

    /// 5 s while a window or the menu shows readings, 15 s in Advanced (its window lays out more per refresh:
    /// 1.45% of one core at 5 s against 0.48% at 15 s, qualification B12.2b), otherwise 30 s for warnings.
    static func refreshInterval(onScreen: Bool, advanced: Bool) -> TimeInterval { !onScreen ? 30 : advanced ? 15 : 5 }

    /// "Helpers sampled …" when the helper footprints shown are older than the snapshot; nil otherwise.
    static func helperSampleCaption(_ snapshot: SystemSnapshot) -> String? {
        guard let sampled = snapshot.helperFootprintsDate, sampled < snapshot.date else { return nil }
        return "Helpers sampled \(sampled.formatted(date: .omitted, time: .standard)); Refresh samples again"
    }

    /// Whether helper memory was on screen at the last refresh, to sample when it comes on screen.
    private var helperMemoryShown = false

    func refresh() { refresh(userInitiated: false) }

    /// Refresh (⌘R and the toolbar) also samples helper memory when it is shown.
    func refresh(userInitiated: Bool) {
        guard !refreshing else {
            if userInitiated { userRefreshQueued = true } else { refreshQueued = true }
            return
        }
        refreshing = true
        let measuring = measuresHelperMemory
        let footprints = Self.samplesHelperMemory(measuring: measuring, wasMeasuring: helperMemoryShown,
                                                  userInitiated: userInitiated, hasHelperSample: snapshot?.helperFootprintsDate != nil)
        helperMemoryShown = measuring
        let capture = captureSnapshot
        Task {
            let next = await Task.detached(priority: .utility) { capture(footprints) }.value
            snapshot = next.carryingHelperFootprints(from: snapshot)
            await observeExposure(next)
            refreshing = false
            await runAlerts()
            if userRefreshQueued {
                // The person asked for fresh readings (and a helper-memory sample); never drop it as "recent".
                userRefreshQueued = false; refreshQueued = false
                refresh(userInitiated: true)
            } else if refreshQueued { refreshQueued = false; refreshIfNeeded() }
        }
    }

    /// Occlusion, not isVisible: AppKit reports the menu bar item's window and SwiftUI's placeholder
    /// window as visible while nothing is shown. Occlusion also covers minimized and covered windows.
    private var onScreen: Bool {
        (NSApp?.windows ?? []).contains { $0.occlusionState.contains(.visible) && ($0.level == .normal || $0 === menuWindow) }
    }

    private var workspaceOnScreen: Bool {
        (NSApp?.windows ?? []).contains { $0.occlusionState.contains(.visible) && $0.level == .normal && $0 !== menuWindow }
    }

    /// Helper memory is shown only in Advanced, so only then is top(1) sampled.
    private var measuresHelperMemory: Bool { perspective == .advanced && onScreen }

    /// Brings readings up to date when they become visible, without waiting for the next tick.
    private func refreshIfNeeded() {
        guard automaticMonitoring else { return }
        let stale = Date().timeIntervalSince(snapshot?.date ?? .distantPast) >= 4
        if stale || (measuresHelperMemory && !helperMemoryShown) { refresh() }
    }

    /// A window or the menu panel changed occlusion: refresh if stale, and when a window comes back on screen with
    /// Harnesses or Local AI selected, re-read that section's snapshots (routing spec K5).
    private func windowVisibilityChanged() {
        refreshIfNeeded()
        // The workspace window only: the menu panel shows neither Harnesses nor Local AI.
        let visible = workspaceOnScreen
        defer { wasOnScreen = visible }
        if visible, !wasOnScreen { sectionAppeared(section) }
    }

    func attachMenuWindow(_ window: NSWindow?) {
        guard let window else { return }
        menuWindow = window
        refreshIfNeeded()
    }

    /// Memory text for one process. Samples taken while helper memory was not shown read "Measuring…"
    /// because showing it requests a measured sample.
    func footprint(_ process: ProcInfo) -> String {
        process.footprint?.megabytes ?? (snapshot?.systemFootprints == false ? "Measuring…" : "Unavailable")
    }

    func footprintGroupText(_ group: HelperGroup) -> String {
        snapshot?.systemFootprints == false ? "Measuring…" : "Unavailable"
    }

    func readingSummary(_ feature: Feature) -> String {
        let value = reading(feature)
        return snapshot?.systemFootprints == false && value.unavailable > 0 ? "Measuring…" : value.summary
    }

    /// Display labels of the readings not compared yet, in map order.
    var uncomparedLabels: [String] {
        let readers = uncomparedReaders
        var seen = Set<ExposureReaderID>()
        return (exposure?.rows ?? []).filter { readers.contains($0.readerID) && seen.insert($0.readerID).inserted }.map(\.label)
    }

    /// The count line: the pinned On/Off settings in exclusive buckets, with applicable answers confirmed.
    var exposureSummary: ExposureSummary? { exposure.map { ExposureSummary.buckets(rows: $0.rows, confirmed: confirmedReaderSet) } }

    /// The standing of the stored answer for one reader against the current build and an optional observed
    /// reading. An observed reading always stays primary; no answer applies before the startup load settles.
    func confirmation(for reader: ExposureReaderID, observed: Bool? = nil) -> ConfirmedResolution {
        confirmedSettings?.resolve(reader, observed: observed, currentBuild: osBuild()) ?? .none
    }

    /// The settings AI Switch can't read, in stable map order; these are the guided-review steps.
    var reviewableReaders: [ExposureReaderID] { ExposureReaderID.allCases.filter(\.needsUserCheck) }

    /// Readers whose answer applies right now; an expired, unreadable, or conflicting answer is not confirmed.
    var confirmedReaderSet: Set<ExposureReaderID> {
        Set(reviewableReaders.filter { confirmation(for: $0).confirmedValue != nil })
    }

    /// Confirmed and still-unchecked counts over the reviewable readers.
    var confirmedReviewCounts: (confirmed: Int, remaining: Int) {
        let confirmed = confirmedReaderSet.count
        return (confirmed, reviewableReaders.count - confirmed)
    }

    /// The latest answer date among expired answers, for the expiry callout; nil when no answer has expired.
    var expiredConfirmationDate: Date? {
        reviewableReaders.compactMap { reader -> Date? in
            guard case .expired(let answered) = confirmation(for: reader) else { return nil }
            return answered
        }.max()
    }

    /// Whether every reader was checked on this macOS version (decision 10A).
    var osVerified: Bool { ExposureReader.isVerified(osVersion: os) }

    var assetSizesStale: Bool { assetSizes.map { $0.isStale(current: exposure?.assetFolders) } ?? false }

    /// Walks the asset folders off the main actor. The first call each launch comes from Privacy; Refresh repeats it.
    func measureAssets(force: Bool = false) {
        guard !measuringAssets, force || assetSizes == nil, let names = exposure?.assetFolders else { return }
        measuringAssets = true
        Task {
            assetSizes = await Task.detached(priority: .utility) { ExposureReader.measureAssetFolders(names) }.value
            measuringAssets = false
        }
    }

    /// What changed has something for the user: changes, a baseline that can't be read, or new readings.
    var exposureReviewPending: Bool { !exposureChanges.isEmpty || exposureBaselineProblem != nil || !uncomparedReaders.isEmpty }

    /// Set when a notification is clicked: Overview with What changed leading. The workspace takes it when it
    /// appears, or at once when it is already open. Taking it never marks anything reviewed.
    @Published private(set) var changesRequested = false

    func requestChangesOnOverview() {
        show(.overview); changesRequested = true
        openWorkspace?()
    }

    func takeChangesRequest() -> Bool {
        defer { changesRequested = false }
        return changesRequested
    }

    struct ExposureChangeGroup: Equatable {
        struct Item: Equatable { let change: ExposureChange; let nested: Bool }
        let title: String
        let items: [Item]
    }

    /// Changes grouped under the map section that shows them, with provider detail nested. Rows no
    /// longer in the map have no current section, so they form their own group.
    var exposureChangeGroups: [ExposureChangeGroup] {
        let changes = exposureChanges
        guard !changes.isEmpty else { return [] }
        var placed = Set<String>()
        var groups: [ExposureChangeGroup] = []
        for section in exposure?.sections ?? [] {
            let items = section.rows.compactMap { row -> ExposureChangeGroup.Item? in
                guard let change = changes.first(where: { $0.label == row.label }) else { return nil }
                placed.insert(row.label)
                return .init(change: change, nested: row.nested)
            }
            if !items.isEmpty { groups.append(.init(title: section.title, items: items)) }
        }
        let rest = changes.filter { !placed.contains($0.label) }.map { ExposureChangeGroup.Item(change: $0, nested: false) }
        if !rest.isEmpty { groups.append(.init(title: "No longer observed", items: rest)) }
        return groups
    }

    func observeExposure(_ snapshot: SystemSnapshot) async {
        let capture = captureExposure
        let next = await Task.detached(priority: .utility) { capture(snapshot) }.value
        // An unchanged reading isn't republished: every publish re-lays out the window (qualification B12.2).
        if next != exposure { exposure = next }
        if !baselineLoaded {
            // A fast reader can finish before journal.open; startup is not a storage failure.
            await journalOpening?.value
            let directory = journalDirectory
            let loaded = await Task.detached(priority: .utility) { Result { try ExposureBaseline.load(from: directory) } }.value
            baselineLoaded = true
            switch loaded {
            case .success(let baseline?): exposureBaseline = baseline
            case .success(nil): await recordBaseline(firstLaunch: true)
            case .failure(let error):
                exposureBaselineProblem = "The saved review could not be read, so changes cannot be listed. Mark as Reviewed starts a new baseline. \(error.localizedDescription)"
            }
            let answers = await Task.detached(priority: .utility) { Result { try ConfirmedSettings.load(from: directory) } }.value
            switch answers {
            case .success(let settings): confirmedSettings = settings
            case .failure(let error):
                confirmedSettingsProblem = "Your saved answers could not be read, so the settings they cover still need checking. Answering again replaces the unreadable answers. \(error.localizedDescription)"
            }
            confirmedSettingsLoaded = true
        }
    }

    /// Confirms the user's answer for a setting AI Switch can't read. Answers are app data, not operation
    /// records: no journal entry, and `busy` stays false, so Stop, Unload, and Clear Conversation remain
    /// available. The answer publishes only after a successful save; a failed save changes nothing.
    func confirm(_ reader: ExposureReaderID, value: Bool) { confirm(reader, value: value, completion: nil) }

    /// Removes a saved answer, leaving the setting Needs checking. Like confirm, the removal publishes
    /// only after it is saved, and never touches the journal or `busy`.
    func withdraw(_ reader: ExposureReaderID) { withdraw(reader, completion: nil) }

    /// Task 6 save-completion plumbing: the completion runs once, with true only after a successful save
    /// has published, so the guided review advances only then. A blocked or failed attempt reports false.
    /// An answer is refused before the initial load settles (a late load must not overwrite it), while
    /// another save runs, for a reader AI Switch can observe, without a readable build, or when storage
    /// is read-only.
    private func confirm(_ reader: ExposureReaderID, value: Bool, completion: ((Bool) -> Void)?) {
        guard confirmedSettingsLoaded, !confirmedSettingsSaving, reader.needsUserCheck, canWrite,
              let build = osBuild() else { completion?(false); return }
        // An unreadable saved file left confirmedSettings nil: the fresh save holds only the answers this
        // session produced; content that could not be read is never merged.
        var next = confirmedSettings ?? ConfirmedSettings()
        next.set(reader, value: value, answered: Date(), osBuild: build)
        saveConfirmedAnswers(next, success: "Answer saved for \(readerLabel(reader)). It applies on this macOS build; after an update the setting needs checking again.",
                             completion: completion)
    }

    private func withdraw(_ reader: ExposureReaderID, completion: ((Bool) -> Void)?) {
        guard confirmedSettingsLoaded, !confirmedSettingsSaving, reader.needsUserCheck, canWrite, osBuild() != nil,
              var next = confirmedSettings, next.answer(for: reader) != nil else { completion?(false); return }
        next.withdraw(reader)
        saveConfirmedAnswers(next, success: "Answer removed for \(readerLabel(reader)). The setting needs checking again.", completion: completion)
    }

    /// The map label naming the setting in messages; the stable ID is a last resort before any row loads.
    private func readerLabel(_ reader: ExposureReaderID) -> String {
        exposure?.rows.first { $0.readerID == reader }?.label ?? reader.rawValue
    }

    /// Writes the mutated copy off the main actor and publishes it only when the write succeeds. A failure
    /// leaves the published answers, the review position, and the file that could not be written untouched.
    private func saveConfirmedAnswers(_ next: ConfirmedSettings, success: String, completion: ((Bool) -> Void)?) {
        confirmedSettingsSaving = true
        let directory = journalDirectory, perform = saveConfirmedSettings
        Task {
            let saved = await Task.detached(priority: .utility) { Result { try perform(next, directory) } }.value
            switch saved {
            case .success:
                confirmedSettings = next
                confirmedSettingsProblem = nil
                confirmedSettingsSaving = false
                forceAnnouncement = true
                pendingSeverity = .success; message = success
                completion?(true)
            case .failure(let error):
                confirmedSettingsSaving = false
                confirmedSettingsProblem = "The answer could not be saved. Your previous answers are unchanged. \(error.localizedDescription)"
                pendingSeverity = .failure; message = confirmedSettingsProblem ?? ""
                completion?(false)
            }
        }
    }

    /// Opens the review sheet. A retained session resumes at its first unvisited step, or its first
    /// unresolved step when every step was visited; a new session starts at the first step without a
    /// live saved answer. Opening an already-open sheet leaves the position alone.
    func openGuidedReview() {
        guard guidedReview == nil, guidedReviewDisabledReason == nil else { return }
        var session = retainedGuidedReview ?? GuidedReviewSession(answered: confirmedReaderSet)
        if retainedGuidedReview != nil { session.resume(resolved: confirmedReaderSet) }
        retainedGuidedReview = session
        guidedReview = session
    }

    /// Done for Now: the sheet closes and the session is retained for the rest of the app run.
    func closeGuidedReview() {
        guidedReview = nil
    }

    /// Saves the answer for the current setting and advances only after the save publishes.
    func guidedReviewAnswer(_ value: Bool) {
        guard let session = guidedReview, !confirmedSettingsSaving else { return }
        let reader = session.current
        confirm(reader, value: value) { [weak self] saved in
            guard let self, saved else { return }
            advanceGuidedReview(past: reader)
        }
    }

    /// Not sure withdraws an existing answer and advances only after that save succeeds; without an
    /// answer it advances without writing anything.
    func guidedReviewNotSure() {
        guard let session = guidedReview, !confirmedSettingsSaving else { return }
        let reader = session.current
        guard confirmedSettings?.answer(for: reader) != nil else {
            advanceGuidedReview(past: reader)
            return
        }
        withdraw(reader) { [weak self] saved in
            guard let self, saved else { return }
            advanceGuidedReview(past: reader)
        }
    }

    /// Skip records the current step as visited and moves on without saving an answer.
    func guidedReviewSkip() {
        guard let session = guidedReview, !confirmedSettingsSaving else { return }
        advanceGuidedReview(past: session.current)
    }

    /// Back revisits the previous step; saved answers and the visited set are untouched.
    func guidedReviewBack() {
        guard var session = guidedReview, !confirmedSettingsSaving else { return }
        session.back()
        retainedGuidedReview = session
        guidedReview = session
    }

    /// Advances the session past a step, whether the sheet is still open or the save finished after
    /// Done for Now. A position that no longer matches, such as after navigation moved on, is left alone.
    private func advanceGuidedReview(past reader: ExposureReaderID) {
        if var session = guidedReview, session.current == reader {
            session.markVisitedAndAdvance()
            retainedGuidedReview = session
            guidedReview = session
        } else if guidedReview == nil, var session = retainedGuidedReview, session.current == reader {
            session.markVisitedAndAdvance()
            retainedGuidedReview = session
        }
    }

    /// Saves the current observation as the reviewed baseline. Local app data, not an OS change.
    func markExposureReviewed() {
        Task { await recordBaseline(firstLaunch: false) }
    }

    private func recordBaseline(firstLaunch: Bool) async {
        guard let exposure else { return }
        guard canWrite else {
            exposureBaselineProblem = "The review baseline could not be saved because recovery storage is not writable."
            return
        }
        let baseline = ExposureBaseline(reviewed: Date(), osVersion: os, osBuild: SystemSettings.osBuild(), state: exposure)
        let enrolled = uncomparedReaders.count
        let directory = journalDirectory
        do {
            try await Task.detached(priority: .utility) { try baseline.save(to: directory) }.value
            exposureBaseline = baseline; exposureBaselineProblem = nil
            alertGate.reviewed(); saveAlertGate()
            if firstLaunch { baselineRecordedThisSession = true }
            else {
                reviewedThisSession = true; enrolledThisSession = enrolled
                pendingSeverity = .success; message = "Marked as reviewed. Later changes are compared with what you see now."
            }
        } catch {
            exposureBaselineProblem = "The review baseline could not be saved. \(error.localizedDescription)"
            if !firstLaunch { pendingSeverity = .failure; message = exposureBaselineProblem ?? "" }
        }
    }

    /// Both notifiers pass through one gate per refresh: each posts only after its reading holds for two
    /// refreshes. When the AI-On warning posts, the change notification leaves out Apple Intelligence.
    /// One attempt per change set: a set the gate releases is recorded whether or not it was delivered,
    /// so a refused post shows its error once. What changed keeps listing it until the review.
    func runAlerts() async {
        let output = alertGate.step(aiOn: Guard.shouldWarn(keepOff: keepOff, optedIn: snapshot?.intelligence),
                                    changes: keepOff ? exposureChanges : [])
        let warned = output.warnAIOn ? await checkNotification() : false
        guard !output.changes.isEmpty else { return }
        let changes = ExposureAlertGate.changesToPost(output.changes, warned: warned)
        if !changes.isEmpty { _ = await notifyExposureChanges(changes) }
        alertGate.didAnnounce(output.changes); saveAlertGate()
    }

    private func saveAlertGate() {
        if let data = try? JSONEncoder().encode(alertGate) { defaults.set(data, forKey: "exposureAlertGate") }
    }

    /// One notification per distinct set of changes, only when the warning preference is on; true once delivered.
    private func notifyExposureChanges(_ changes: [ExposureChange]) async -> Bool {
        // Isolated test mode never touches the notification center, including the permission read.
        guard automaticMonitoring, keepOff, !changes.isEmpty, !exposureNotificationPending else { return false }
        exposureNotificationPending = true; defer { exposureNotificationPending = false }
        await readNotificationPermission()
        guard notificationPermission.canDeliver, notificationsEnabled else { return false }
        let content = UNMutableNotificationContent()
        content.title = changes.count == 1 ? "1 AI change since your last review" : "\(changes.count) AI changes since your last review"
        content.body = ExposureChange.notificationBody(changes)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "exposure-changes", content: content, trigger: nil))
            return true
        } catch { pendingSeverity = .failure; message = "Could not schedule the notification: \(error.localizedDescription)"; return false }
    }

    /// View lifecycle refreshes respect isolated test mode; an explicit Refresh Status still probes.
    func refreshPermissionsOnAppearance() {
        guard automaticMonitoring else { return }
        refreshPermissions()
    }

    func refreshPermissions() {
        guard !permissionRefresh else { return }
        permissionRefresh = true
        updateLoginStatus()
        Task {
            await readNotificationPermission()
            permissionRefresh = false; lastPermissionCheck = Date()
        }
    }

    private func updateLoginStatus() {
        let state: LoginItemState
        switch SMAppService.mainApp.status {
        case .enabled: state = .enabled
        case .requiresApproval: state = .approvalNeeded
        case .notRegistered: state = .notRegistered
        case .notFound: state = .unavailable
        @unknown default: state = .unknown
        }
        applyPermissionReading(login: state)
    }

    private func readNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let permission: NotificationPermission
        switch settings.authorizationStatus {
        case .notDetermined: permission = .notRequested
        case .denied: permission = .denied
        case .authorized: permission = .allowed
        case .provisional: permission = .quiet
        case .ephemeral: permission = .temporary
        @unknown default: permission = .unknown
        }
        applyPermissionReading(notification: permission,
                               deliveryEnabled: settings.alertSetting == .enabled || settings.notificationCenterSetting == .enabled)
    }

    /// Assigns only values that changed: the permission check runs every 30 seconds, and each publish re-lays out
    /// the window (qualification 2026-11-27: Standard idle CPU).
    func applyPermissionReading(login: LoginItemState? = nil, notification: NotificationPermission? = nil, deliveryEnabled: Bool? = nil) {
        if let login, login != loginItemState { loginItemState = login }
        if let notification, notification != notificationPermission { notificationPermission = notification }
        if let deliveryEnabled, deliveryEnabled != notificationsEnabled { notificationsEnabled = deliveryEnabled }
    }

    func enableWarnings(_ enabled: Bool) {
        guard canAct, !permissionsBusy else { return }
        keepOff = enabled
        guard enabled else { return }
        permissionsBusy = true
        Task {
            defer { permissionsBusy = false }
            await readNotificationPermission()
            if notificationPermission == .notRequested {
                do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) }
                catch {
                    pendingSeverity = .failure; message = "Could not request notifications. Review System Settings. \(error.localizedDescription)"
                    await readNotificationPermission()
                    return
                }
                await readNotificationPermission()
            }
            // The warning itself comes from the alert gate once the reading holds for two refreshes.
            if !notificationPermission.canDeliver || !notificationsEnabled {
                message = "In-app warnings are enabled. Notifications need permission or alert delivery in System Settings."
            }
        }
    }

    func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    /// A verified pane opens directly; any other opens System Settings, and the map's path text names the pane.
    func openPane(_ pane: SettingsPane) {
        openSystemURL(pane.url ?? URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
    func openNotificationSettings() {
        openSystemURL(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    /// The AI-On warning, once per macOS version; true once delivered.
    private func checkNotification() async -> Bool {
        guard canWrite, !notificationPending,
              Guard.shouldNotify(keepOff: keepOff, optedIn: snapshot?.intelligence, os: os,
                                 lastNotifiedOS: defaults.string(forKey: "notifiedOS")) else { return false }
        notificationPending = true; defer { notificationPending = false }
        let center = UNUserNotificationCenter.current()
        await readNotificationPermission()
        guard notificationPermission.canDeliver, notificationsEnabled, keepOff else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Apple Intelligence preferences read as On"
        content.body = "Your warning preference is active. Review Apple Intelligence in System Settings."
        // One attempt per macOS version: a refused post shows its error once. The in-app warning is unchanged.
        defer { defaults.set(os, forKey: "notifiedOS") }
        do {
            try await center.add(UNNotificationRequest(identifier: "ai-on-\(os)", content: content, trigger: nil))
            return true
        } catch { pendingSeverity = .failure; message = "Could not schedule the notification: \(error.localizedDescription)"; return false }
    }

    func begin(_ record: OperationRecord) async throws {
        // Nothing new starts after Stop Work and Quit: a check that was already running must not then write.
        guard !quitting else { throw ControlError.message("AI Switch is quitting, so nothing was changed.") }
        guard canWrite else { throw ControlError.message("New changes require writable recovery history. Monitoring and resource cleanup remain available.") }
        do { applyJournal(try await journal.append(record)) }
        catch { applyJournal(await journal.snapshot()); throw error }
    }
    /// Records the outcome. Returns whether the history write succeeded: after a failed folder flush the in-memory
    /// records already hold the new state, so a caller must not infer success from them (eng review R18).
    @discardableResult
    func finish(_ record: OperationRecord, state: OperationRecord.State, detail: String) async -> Bool {
        do { applyJournal(try await journal.update(record.id, state: state, detail: detail)); return true }
        catch {
            applyJournal(await journal.snapshot())
            recoveryStatus = "Recovery history could not record the result. New changes are disabled; Unload and Clear remain available when work settles. \(error.localizedDescription)"
            pendingSeverity = .warning; message = recoveryStatus
            return false
        }
    }

    /// Runs one mutation defined in an extension file: busy while it runs, then a refresh, like `setSiri`.
    func runMutation(_ work: @escaping @MainActor () async -> Void) {
        busy = true
        task = Task { await work(); busy = false; refresh() }
    }

    func setSiri(_ value: Bool) {
        guard canAct, recoveryRecords.isEmpty else { return }
        busy = true; message = "Checking and recording the original Siri preference…"
        let read = readSiriPreference, write = writeSiriPreference
        task = Task {
            let original = await Task.detached { read() }.value
            guard let original else { pendingSeverity = .warning; message = "Siri is Unknown. Open System Settings; no preference was written."; busy = false; return }
            guard original != value else { message = "The preference already matches."; busy = false; refresh(); return }
            let record = OperationRecord(capability: "siri.preference", title: "Siri preference \(value ? "On" : "Off")", original: original, intended: value)
            do {
                try await begin(record)
                try await Task.detached {
                    guard read() == original else { throw ControlError.message("Siri changed since the preview. Refresh before trying again.") }
                    try write(value)
                }.value
                pendingSeverity = .success; message = "Siri preference readback verified. Functional behavior is not independently verified. Restore is available in History."
                await finish(record, state: .applied, detail: message)
            } catch {
                pendingSeverity = .failure; message = error.localizedDescription
                if records.contains(where: { $0.id == record.id }) { await finish(record, state: .needsReview, detail: message) }
            }
            busy = false; refresh()
        }
    }

    func restore(_ stale: OperationRecord) {
        // Decide from the journal's current copy, not the caller's possibly stale one, so a record resolved
        // elsewhere (another window, the menu) is never overwritten.
        guard canAct, let record = recoveryRecords.first(where: { $0.id == stale.id }) else { return }
        busy = true; message = "Checking the current value before restoring…"
        let read = readSiriPreference, write = writeSiriPreference
        task = Task {
            do {
                let result = try await Task.detached {
                    let decision = RestorationDecision.evaluate(original: record.original, applied: record.intended,
                                                                 current: read())
                    if case .restore(let value) = decision { try write(value) }
                    return decision
                }.value
                switch result {
                case .restore, .alreadyRestored:
                    pendingSeverity = .success; message = "Original Siri preference verified."
                    await finish(record, state: .restored, detail: message)
                case .conflict, .unavailable:
                    pendingSeverity = .warning; message = "Cannot safely restore the current preference. Review System Settings; no write was made."
                    await finish(record, state: .conflict, detail: message)
                }
            } catch { pendingSeverity = .failure; message = error.localizedDescription; await finish(record, state: .needsReview, detail: message) }
            busy = false; refresh()
        }
    }

    /// Dismisses only a Siri record that is still awaiting recovery, judged by the journal's current copy rather
    /// than the caller's possibly stale value, so a resolved or non-Siri record is never rewritten as Completed.
    func keepCurrent(_ record: OperationRecord) {
        guard canAct, recoveryRecords.contains(where: { $0.id == record.id }) else { return }
        busy = true
        task = Task {
            let detail = "User kept the current preference and dismissed restoration. No setting was changed."
            pendingSeverity = .success; message = "Kept the current Siri preference. No setting was changed."
            await finish(record, state: .completed, detail: detail)
            busy = false
        }
    }

    func reclaim() {
        guard canAct else { return }
        let targets = processList.filter { Catalog.reclaimable.contains($0.name) }
        guard !targets.isEmpty else { message = "No catalogued reclaimable helpers are running."; return }
        let record = OperationRecord(capability: "helpers.reclaim", title: "Request helper termination")
        busy = true
        task = Task {
            do { try await begin(record) } catch { pendingSeverity = .failure; message = error.localizedDescription; busy = false; return }
            let results = await Task.detached { ProcessProbe.reclaim(targets) }.value
            reclaimResults = results
            let requested = results.filter { $0.outcome == .requested }.count
            message = "Requested termination of \(requested) helper(s); \(results.count - requested) skipped or failed. Helpers can restart. No memory saving is guaranteed."
            await finish(record, state: .completed, detail: results.map { "\($0.target.name): \($0.outcome.description)" }.joined(separator: "\n"))
            busy = false; refresh()
        }
    }

    func downloadModel() {
        guard canAct, loadedName == nil, let model = selectedModel else { return }
        let record = OperationRecord(capability: "mlx.download", title: "Prepare \(model.name)")
        busy = true; inferencePhase = .downloading; progress = 0
        let library = modelLibrary
        task = Task {
            do {
                try await begin(record)
                let folder = try await library.download(model) { [weak self] value, detail in
                    await self?.receiveProgress(value, detail: detail)
                }
                try Task.checkCancellation()
                selectedDirectory = folder; importedName = nil
                pendingSeverity = .success; message = "Model files verified against the pinned revision. Ready to load."
                await finish(record, state: .completed, detail: "Verified \(model.id) at \(model.revision).")
            } catch {
                pendingSeverity = Task.isCancelled ? .info : .failure; message = Task.isCancelled ? "Download stopped. Retry to reuse verified files." : error.localizedDescription
                if records.contains(where: { $0.id == record.id }) { await finish(record, state: .failed, detail: message) }
            }
            busy = false; inferencePhase = .idle
        }
    }

    func importModel() {
        guard canAct, loadedName == nil else { return }
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.message = "Select a complete data-only MLX folder. Imported files stay yours; AI Switch will never delete them."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importModel(from: url)
    }

    func importModel(from url: URL) {
        guard canAct, loadedName == nil else { return }
        busy = true; inferencePhase = .validating
        task = Task {
            do {
                _ = try await Task.detached { try ModelValidation.inspect(url) }.value
                selectedDirectory = url; importedName = ModelDescriptor.displayName(forFolder: url.lastPathComponent)
                pendingSeverity = .success; message = "Imported folder validated for structure. Publisher identity and model quality are not verified."
            } catch { pendingSeverity = .failure; message = error.localizedDescription }
            busy = false; inferencePhase = .idle
        }
    }

    func selectCatalogModel() {
        guard !busy, loadedName == nil else { return }
        importedName = nil; selectedDirectory = nil
    }

    func loadModel() {
        guard canAct, loadedName == nil else { return }
        let descriptor = importedName == nil ? selectedModel : nil
        guard let folder = selectedDirectory ?? descriptor.map({ modelLibrary.directory(for: $0) }) else { return }
        let name = importedName ?? descriptor?.name ?? "Imported model"
        let record = OperationRecord(capability: "mlx.load", title: "Load \(name)")
        busy = true; inferencePhase = .loading; message = "Validating weights and loading locally…"
        task = Task {
            do {
                try await begin(record)
                if let descriptor {
                    // Runs off the main actor as part of this task, so Stop cancels hashing mid-file.
                    try await ModelValidation.verify(descriptor.files, in: folder)
                }
                try Task.checkCancellation()
                try await runtime.load(directory: folder)
                try Task.checkCancellation()
                loadedName = name; selectedDirectory = folder; inferencePhase = .ready
                modelSessionID = UUID(); runtimeContextFresh = true
                comparisonPrompt = ""; comparisonReferenceID = nil; releaseReadings = nil
                transcript = []; metrics = nil
                pendingSeverity = .success; message = "Model loaded. Prompts stay in this process; transcripts are not saved automatically."
                await finish(record, state: .completed, detail: "Model loaded locally. Unload to release app-owned model resources.")
            } catch {
                await runtime.unload()
                modelSessionID = nil
                let cancelled = Task.isCancelled || error is CancellationError
                pendingSeverity = cancelled ? .info : .failure; message = cancelled ? "Loading cancelled." : error.localizedDescription
                inferencePhase = .idle
                // A load the user stopped is recorded as Cancelled, as generation does, not as Failed.
                if records.contains(where: { $0.id == record.id }) { await finish(record, state: cancelled ? .cancelled : .failed, detail: message) }
            }
            busy = false; refresh()
        }
    }

    func generate(repeatLast: Bool = false) {
        guard canGenerate else { return }
        let input = repeatLast ? lastPrompt : prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        startGeneration(input: input, parameters: settings, reset: freshContext || repeatLast || runtimeContextFresh,
                        preventSleep: keepAwake, preserveDraft: repeatLast)
    }

    private func startGeneration(input: String, parameters: InferenceSettings, reset: Bool,
                                 preventSleep: Bool, preserveDraft: Bool) {
        guard canGenerate, let modelSession = modelSessionID, let modelName = loadedName else { return }
        guard !input.isEmpty else { return }
        guard input.utf8.count <= 16_384 else {
            pendingSeverity = .warning; message = "Enter a prompt up to 16 KB. Your draft and existing conversation context were kept."
            return
        }
        do { try parameters.validate() } catch { pendingSeverity = .failure; message = error.localizedDescription; return }
        let record = OperationRecord(capability: "mlx.generation", title: "Local generation · \(loadedName ?? "model")")
        let capture = captureResources
        let fingerprint = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        busy = true; inferencePhase = .preparing
        task = Task {
            let before: ResourceObservation
            do {
                try await begin(record)
                before = await Task.detached(priority: .utility) { capture() }.value
                try Task.checkCancellation()
                if preventSleep { try assertion.start() }
            } catch {
                pendingSeverity = Task.isCancelled ? .info : .failure; message = Task.isCancelled ? "Generation preparation stopped. Your draft and conversation were kept." : error.localizedDescription
                if records.contains(where: { $0.id == record.id }) {
                    await finish(record, state: Task.isCancelled ? .cancelled : .failed, detail: message)
                }
                inferencePhase = .ready; busy = false
                return
            }
            inferencePhase = .generating; lastPrompt = input
            if !preserveDraft { prompt = "" }
            transcript.append(ChatLine(role: "You", text: input, startsFreshContext: reset))
            transcript.append(ChatLine(role: "AI Switch", text: "", state: .streaming))
            metrics = nil
            message = preventSleep ? "Generating locally. Idle sleep is prevented until this task ends." : "Generating locally. Normal macOS sleep behavior applies."
            if reset { await runtime.clear() }
            var outcome: OperationRecord.State = .completed
            var runOutcome: RunOutcome = .completed
            var resultDetail = "Generation completed. The model remains loaded."
            do {
                try await runtime.generate(prompt: input, settings: parameters) { [weak self] event in
                    await self?.receive(event)
                }
                flushOutput()
                if !transcript.isEmpty { transcript[transcript.count - 1].state = .complete }
                runtimeContextFresh = false
                pendingSeverity = .success; message = "Generation finished. The model remains loaded for another turn."
            } catch {
                flushOutput()
                outcome = Task.isCancelled ? .cancelled : .failed
                runOutcome = Task.isCancelled ? .cancelled : .failed
                runtimeContextFresh = true
                if !transcript.isEmpty {
                    transcript[transcript.count - 1].state = Task.isCancelled ? .stopped : .failed
                    transcript[transcript.count - 1].contextEnded = true
                }
                pendingSeverity = Task.isCancelled ? .info : .failure; message = Task.isCancelled ? "Generation stopped; runtime work settled. Conversation context was reset."
                    : "\(error.localizedDescription) Conversation context was reset."
                resultDetail = message
            }
            do { try assertion.stop() }
            catch { pendingSeverity = .failure; message = error.localizedDescription; outcome = .needsReview; runOutcome = .needsReview; resultDetail = message }
            let after = await Task.detached(priority: .utility) { capture() }.value
            let run = WorkloadRun(id: record.id, modelSession: modelSession, modelName: modelName,
                promptFingerprint: fingerprint, settings: parameters, freshContext: reset, keepAwake: preventSleep,
                before: before, after: after, metrics: metrics, outcome: runOutcome, detail: resultDetail)
            runs.append(run)
            if runs.count > 20 { runs.removeFirst(runs.count - 20) }
            if runOutcome == .completed, metrics != nil {
                comparisonPrompt = input; comparisonReferenceID = run.id
            }
            let measured = metrics.map { "\($0.tokens) tokens; \(String(format: "%.1f", $0.tokensPerSecond)) tokens/s; \(String(format: "%.2f", $0.seconds)) s." } ?? "No completed generation metrics."
            await finish(record, state: outcome, detail: "\(runOutcome.historySummary) \(measured) Limit \(parameters.maxTokens), temperature \(parameters.temperature), top-p \(parameters.topP), seed \(parameters.seed). \(reset ? "Fresh context." : "Continuing context.") No prompt or output stored.")
            inferencePhase = .ready; busy = false; refresh()
        }
    }

    func stop() {
        guard busy, inferencePhase.canStop else { return }
        task?.cancel(); inferencePhase = .stopping; message = "Stop requested. Waiting for active work to settle…"
    }

    // MARK: Several actions together (AppModel+ActionPlan.swift). The plan is ephemeral; only step records persist.
    @Published var actionPlan: ActionPlanSession?
    /// Tests replace the signal so no real process is ever signalled; the app uses the one reclamation path.
    var planReclaimSignal: @Sendable ([ProcInfo]) -> [ReclaimResult] = { ProcessProbe.reclaim($0) }
    /// Runs plan work on the shared task with `busy` held, so quitting cancels and awaits it like other work.
    func runPlanWork(_ work: @escaping @MainActor () async -> Void) {
        busy = true
        task = Task { await work(); busy = false; refresh() }
    }
    func cancelPlanWork() { if busy, actionPlan?.isWorking == true { task?.cancel() } }

    private func receiveProgress(_ value: Double, detail: String) { progress = value; progressDetail = detail }
    private func receive(_ event: InferenceEvent) {
        switch event {
        case .text(let text):
            pendingOutput += text
            guard outputFlushTask == nil else { return }
            outputFlushTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                self?.flushOutput()
            }
        case .metrics(let value): flushOutput(); metrics = value.hasValidMeasurements ? value : nil
        }
    }

    private func flushOutput() {
        outputFlushTask?.cancel(); outputFlushTask = nil
        if !pendingOutput.isEmpty, !transcript.isEmpty { transcript[transcript.count - 1].text += pendingOutput }
        pendingOutput = ""
    }

    func unload() {
        guard canRelease, loadedName != nil else { return }
        busy = true; inferencePhase = .unloading
        let capture = captureResources
        task = Task {
            let before = await Task.detached(priority: .utility) { capture() }.value
            await runtime.unload()
            let after = await Task.detached(priority: .utility) { capture() }.value
            releaseReadings = (before, after)
            modelSessionID = nil; runtimeContextFresh = true; comparisonPrompt = ""; comparisonReferenceID = nil
            loadedName = nil; inferencePhase = .idle; busy = false
            pendingSeverity = .success; message = "Model references and MLX cache released. macOS memory readings may settle later."; refresh()
        }
    }

    func clearConversation() {
        guard canRelease else { return }
        busy = true; inferencePhase = .clearing
        task = Task {
            await runtime.clear(); transcript = []; lastPrompt = ""
            runtimeContextFresh = true; comparisonPrompt = ""; comparisonReferenceID = nil
            inferencePhase = loadedName == nil ? .idle : .ready; busy = false
        }
    }

    func chooseLibrary() {
        guard canAct, loadedName == nil else { return }
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.message = "Choose a folder for future downloads. Existing models will not be moved or deleted."
        if panel.runModal() == .OK, let url = panel.url {
            libraryRoot = url; defaults.set(url, forKey: "modelLibrary")
            selectedDirectory = nil; importedName = nil
        }
    }

    func removeModel() {
        guard canAct, loadedName == nil, importedName == nil, let model = selectedModel else { return }
        busy = true
        let library = modelLibrary
        task = Task {
            do { try await library.remove(model); selectedDirectory = nil; pendingSeverity = .success; message = "App-managed files for \(model.name) removed. Imported files were not touched." }
            catch { pendingSeverity = .failure; message = error.localizedDescription }
            busy = false
        }
    }

    func setLaunchAtLogin(_ value: Bool) {
        guard canAct, !permissionsBusy else { return }
        permissionsBusy = true; busy = true
        let register = registerLoginItem
        task = Task {
            do {
                // Registration and unregistration can contact a system service.
                try await Task.detached {
                    try await register(value)
                }.value
            } catch { pendingSeverity = .failure; message = "Could not change launch at login. Review Login Items in System Settings. \(error.localizedDescription)" }
            updateLoginStatus(); permissionsBusy = false; busy = false
        }
    }
    func openSettings(privacy: Bool = false) {
        openSystemURL(privacy ? URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")! : SystemSettings.settingsURL)
    }
    private func openSystemURL(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            pendingSeverity = .failure; message = "Could not open System Settings. Open it from the Apple menu and navigate to the requested section."
        }
    }
    func clearHistory() {
        guard canAct else { return }
        busy = true
        task = Task {
            do {
                applyJournal(try await journal.prune(clearResolved: true)); lastPruned = Date()
                pendingSeverity = .success; message = "Resolved history cleared. Recovery records retained."
            } catch { applyJournal(await journal.snapshot()); pendingSeverity = .failure; message = error.localizedDescription }
            busy = false
        }
    }
    func previewExport() {
        Task {
            do {
                // Operation outcomes plus the reviewed exposure baseline (setting values and identifiers only).
                var export: [String: Any] = ["operations": try JSONSerialization.jsonObject(with: try await journal.redactedExport())]
                let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
                if let exposureBaseline {
                    export["exposureBaseline"] = try JSONSerialization.jsonObject(with: try encoder.encode(exposureBaseline))
                }
                if let confirmedSettings, !confirmedSettings.answers.isEmpty {
                    // Only the approved answer data: reader IDs, values, answered dates, and the macOS
                    // build each answer was given on. The version envelope and storage UID never export.
                    let answers = Dictionary(uniqueKeysWithValues: confirmedSettings.answers.map { ($0.key.rawValue, $0.value) })
                    export["confirmedSettings"] = try JSONSerialization.jsonObject(with: try encoder.encode(["answers": answers]))
                }
                if let harness {
                    // Counts only: no paths, names, skill text or evidence sentences.
                    let levels = Dictionary(grouping: harness.verdicts, by: \.level.rawValue).mapValues(\.count)
                    let copyFindings = Dictionary(grouping: harness.verdicts.flatMap(\.findings), by: \.kind.rawValue).mapValues(\.count)
                    let baselineFindings = Dictionary(grouping: harness.baselineFindings, by: \.kind.rawValue).mapValues(\.count)
                    export["harnesses"] = ["copiesByLevel": levels, "copyFindings": copyFindings,
                                           "baselineItems": harness.baselineItems.count, "baselineFindings": baselineFindings,
                                           "onlineChecks": harnessOnlineChecks]
                }
                if harnessReadingsCheckedAt != nil || localServersCheckedAt != nil {
                    // Categories and states only: no hosts, ports, model names, plan names, tiers, percentages or dates.
                    export["harnessReadings"] = Self.readingsExport(routing: routing, accounts: accounts)
                }
                exportPreview = String(decoding: try JSONSerialization.data(withJSONObject: export, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
            }
            catch { pendingSeverity = .failure; message = "Diagnostic export is unavailable. \(error.localizedDescription)" }
        }
    }
    /// The diagnostic export's routing and account part (routing and accounts specs, "Persistence and export").
    static func readingsExport(routing: RoutingSnapshot, accounts: AccountSnapshot) -> [String: Any] {
        var out: [String: Any] = [:]
        if routing.takenAt != .distantPast {
            out["routeCategories"] = routing.harnessRoutes.filter { $0.value != .notCatalogued }
                .mapValues { $0.categories.map(\.rawValue) }
            out["serverScopes"] = routing.servers.distinctListeners.map { listener -> String in
                switch listener.scope {
                case .loopbackOnly: "loopback only"
                case .allInterfaces: "all interfaces"
                case .specific: "specific address"
                }
            }
            out["serverDetailsUnreadable"] = routing.servers.someUnreadable
        }
        if accounts.takenAt != .distantPast {
            out["accountStates"] = accounts.harnesses.filter { $0.value != .notCatalogued }.mapValues { $0.exportState(now: Date()) }
        }
        return out
    }

    // MARK: - Harnesses

    var harnessAttention: HarnessAttention? { Self.harnessAttention(harness) }

    /// Opens Harnesses on the pane that owns the finding: copies for failed or shadowed, skills for the rest.
    /// With nothing pending the pane chosen earlier in the session stays.
    func showHarnesses(for attention: HarnessAttention?) {
        switch attention {
        case .failed?, .shadowed?: harnessPane = .copies
        case .looksRisky?, .baselineChanged?: harnessPane = .skills
        case nil: break
        }
        show(.harnesses)
    }

    /// Opens the Skills & agents pane on one agent.
    func showSkills(for harnessID: String) {
        harnessPane = .skills
        harnessFocus = harnessID
        show(.harnesses)
    }

    private static func refreshSummaries(for result: HarnessCheckResult?, into summaries: inout [String: ImpactSummary],
                                         lines: inout [OverviewSummaryLine]) {
        guard let result else { summaries = [:]; lines = []; return }
        let grouped = Dictionary(grouping: result.impacts.values, by: \.harnessID)
        summaries = grouped.mapValues { ImpactSummary.make($0) }
        lines = HarnessFlow.harnesses(in: result.baselineItems).compactMap { id in
            summaries[id].map { OverviewSummaryLine(label: HarnessPresentation.harnessLabel(id), line: $0.line) }
        }
    }

    /// The menu shows a harness line only for a failed publisher check.
    var harnessFailureLine: String? {
        if case .failed = harnessAttention, let attention = harnessAttention { return Self.harnessOverviewLine(attention) }
        return nil
    }

    static func harnessAttention(_ result: HarnessCheckResult?) -> HarnessAttention? {
        guard let result else { return nil }
        let failed = result.verdicts.filter { $0.level == .failed }.count
        if failed > 0 { return .failed(count: failed) }
        let shadowed = result.verdicts.filter { $0.findings.contains { $0.kind == .shadowing } }.count
        if shadowed > 0 { return .shadowed(count: shadowed) }
        if result.newlyRisky > 0 { return .looksRisky(count: result.newlyRisky) }
        let changed = result.baselineFindings.filter { $0.kind == .changed }.count
        return changed > 0 ? .baselineChanged(count: changed) : nil
    }

    static func harnessOverviewLine(_ attention: HarnessAttention) -> String {
        switch attention {
        case .failed(let n): return "\(n) coding-agent \(n == 1 ? "copy" : "copies") failed its publisher check."
        case .shadowed(let n): return "Your PATH finds a less-proven copy of \(n == 1 ? "a coding agent" : "\(n) coding agents") first."
        case .looksRisky(let n): return "\(n) new or changed \(n == 1 ? "skill or agent looks" : "skills or agents look") worth reading."
        case .baselineChanged(let n): return "\(n) \(n == 1 ? "skill or agent" : "skills or agents") changed since your last review."
        }
    }

    func harnessOnlineVerifier() -> OnlineVerifier? {
        guard harnessOnlineChecks else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        return OnlineVerifier(session: URLSession(configuration: configuration))
    }

    /// Runs one check now. App data is written only while recovery storage is writable. Returns false when it didn't
    /// start because a check is already running or AI Switch is quitting.
    @discardableResult
    func checkHarnesses() async -> Bool {
        guard !harnessChecking, !quitting else { return false }
        // Routing and account readings are taken with each harness check and on Check Now (routing D4).
        requestRoutingSnapshot(); requestAccountsSnapshot()
        harnessChecking = true; defer { harnessChecking = false }
        let service = harnessService
        let result = await service.check(online: harnessOnlineVerifier(), persist: canWrite)
        applyHarnessResult(result)
        await notifyHarnessFailures(result)
        return true
    }

    func applyHarnessResult(_ result: HarnessCheckResult) { harness = result }

    // MARK: - Routing and account snapshots

    static let liveRouting: @Sendable () -> RoutingSnapshot = {
        RoutingSnapshot.read(catalogue: HarnessPresentation.catalogue, home: FileManager.default.homeDirectoryForCurrentUser,
                             sockets: LibprocSocketSource())
    }
    static let liveAccounts: @Sendable () -> AccountSnapshot = {
        AccountSnapshot.read(catalogue: HarnessPresentation.catalogue, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static let noRouting: @Sendable () -> RoutingSnapshot = { .empty }
    static let noAccounts: @Sendable () -> AccountSnapshot = { .empty }

    /// One routing read at a time, off the main actor. A request during a read becomes one follow-up read, and a
    /// result replaces the one shown only when it is newer (D17).
    func requestRoutingSnapshot() {
        guard !routingReading else { routingQueued = true; return }
        routingReading = true
        let read = readRouting
        Task {
            let next = await Task.detached(priority: .utility) { read() }.value
            if next.takenAt > routing.takenAt { routing = next }
            routingReading = false
            if routingQueued { routingQueued = false; requestRoutingSnapshot() }
        }
    }

    /// The same discipline for the account snapshot (D17).
    func requestAccountsSnapshot() {
        guard !accountsReading else { accountsQueued = true; return }
        accountsReading = true
        let read = readAccounts
        Task {
            let next = await Task.detached(priority: .utility) { read() }.value
            if next.takenAt > accounts.takenAt { accounts = next }
            accountsReading = false
            if accountsQueued { accountsQueued = false; requestAccountsSnapshot() }
        }
    }

    /// Harnesses or Local AI came on screen. Honors automaticMonitoring, like permissions on appearance (K5).
    func sectionAppeared(_ shown: WorkspaceSection) {
        guard automaticMonitoring else { return }
        requestSnapshots(for: shown)
    }

    private func requestSnapshots(for shown: WorkspaceSection) {
        switch shown {
        case .harnesses: requestRoutingSnapshot(); requestAccountsSnapshot()
        case .localAI: requestRoutingSnapshot()
        default: break
        }
    }

    /// The one user-refresh entry point for ⌘R and the toolbar Refresh: re-reads the snapshots the visible section
    /// shows before the refresh guard, so a refresh that overlaps a periodic one still reads (DR17, J6, K3).
    /// The periodic `refresh()` never reads them.
    func userRefresh() {
        requestSnapshots(for: section)
        refresh(userInitiated: true)
    }

    /// Local AI's servers-only Check Again: the routing snapshot alone, no harness check and no network (DR5).
    func checkLocalServers() { requestRoutingSnapshot() }

    /// Harnesses' one "Readings checked" time: the older of the two snapshots, since Check Again in Local AI
    /// refreshes routing alone (D18). Nil until both have been read.
    var harnessReadingsCheckedAt: Date? {
        let older = min(routing.takenAt, accounts.takenAt)
        return older == .distantPast ? nil : older
    }

    var localServersCheckedAt: Date? { routing.takenAt == .distantPast ? nil : routing.takenAt }

    /// Accepts the current skills baseline as reviewed, then checks again so the lists and Overview update.
    /// App data, not an operation record; refused while recovery storage isn't writable.
    func markHarnessesReviewed() async {
        guard canWrite, !harnessChecking, !quitting else { return }
        do { try await harnessService.markReviewed() } catch {
            pendingSeverity = .failure; message = "The skills baseline could not be marked as reviewed. \(error.localizedDescription)"
            return
        }
        await checkHarnesses()
    }

    func resetHarnessRecords() {
        let service = harnessService
        Task {
            do { try await service.resetRecords(); pendingSeverity = .success; message = "Harness records cleared. The next check starts them again." }
            catch { pendingSeverity = .failure; message = "Harness records could not be cleared. \(error.localizedDescription)" }
        }
    }

    /// Failed copies not yet announced; each failure (place and hash) is announced once.
    static func newFailures(_ verdicts: [CopyVerdict], notified: inout Set<String>) -> [CopyVerdict] {
        verdicts.filter { $0.level == .failed && notified.insert("\($0.copy.resolvedPath)|\($0.sha256 ?? "")").inserted }
    }

    private func notifyHarnessFailures(_ result: HarnessCheckResult) async {
        guard automaticMonitoring else { return }
        var notified = Set(defaults.stringArray(forKey: "harnessNotifiedFailures") ?? [])
        let fresh = Self.newFailures(result.verdicts, notified: &notified)
        defaults.set(Array(notified), forKey: "harnessNotifiedFailures")
        guard !fresh.isEmpty else { return }
        await readNotificationPermission()
        guard notificationPermission.canDeliver, notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = Self.harnessOverviewLine(.failed(count: fresh.count))
        content.body = "Open Harnesses in AI Switch for what was checked and how to fix it."
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "harness-failures", content: content, trigger: nil))
    }

    func saveText(_ text: String, name: String, type: UTType) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.allowedContentTypes = [type]
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); pendingSeverity = .success; message = "Saved \(url.lastPathComponent)." }
            catch { pendingSeverity = .failure; message = error.localizedDescription }
        }
    }
    var saveHarnessReportDisabledReason: String? { harness == nil ? "No check has run yet." : nil }
    /// The shared report for the last check, built through `HarnessReport.make` so instruction files never enter it.
    func harnessReportText() throws -> String? {
        guard let harness else { return nil }
        let report = HarnessReport.make(producer: "AI Switch", at: harness.checkedAt, verdicts: harness.verdicts,
                                        items: harness.baselineItems, findings: harness.baselineFindings)
        return try HarnessReport.encodedText(report)
    }
    func saveHarnessReport() {
        do {
            guard let text = try harnessReportText() else { return }
            saveText(text, name: "AI Switch harness report.json", type: .json)
        } catch { pendingSeverity = .failure; message = error.localizedDescription }
    }
    func saveTranscript() { saveText(transcript.map { "\($0.role):\n\($0.text)" }.joined(separator: "\n\n"), name: "AI Switch conversation.txt", type: .plainText) }

    func requestQuit() {
        guard !quitApproved else { NSApp.terminate(nil); return }
        guard !quitting else { return }
        let pendingChanges = recoveryRecords.count + routeRecords.count
        if busy || loadedName != nil || pendingChanges > 0 || !transcript.isEmpty || !prompt.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Quit AI Switch?"
            alert.informativeText = Self.quitAlertText(recoveryCount: recoveryRecords.count, routeCount: routeRecords.count)
            alert.addButton(withTitle: "Stop Work and Quit"); alert.addButton(withTitle: "Keep Open")
            if pendingChanges > 0 { alert.addButton(withTitle: "Review Changes") }
            let answer = alert.runModal()
            if answer == .alertThirdButtonReturn { section = .history; openWorkspace?(); return }
            guard answer == .alertFirstButtonReturn else { return }
        }
        let activeTask = task
        activeTask?.cancel()
        harnessSchedule?.cancel()
        oversight.stopAll()
        quitting = true
        busy = true
        let profileRead = profileReadTask
        Task {
            await activeTask?.value
            await profileRead?.value
            await runtime.unload()
            do { try assertion.stop() } catch {
                pendingSeverity = .failure; message = error.localizedDescription; busy = false; quitting = false
                oversight.resume()
                return
            }
            quitApproved = true; NSApp.terminate(nil)
        }
    }
}

extension AppModel {
    /// Bridge for feature files: runs one recorded action. The record is begun in the journal before `work`
    /// starts and finished with its outcome; `busy` covers the whole action, and quitting waits for it.
    func runRecorded(_ record: OperationRecord, progress: String,
                     work: @escaping @MainActor () async -> (state: OperationRecord.State, detail: String, severity: MessageSeverity)) {
        guard canAct else { return }
        busy = true; message = progress
        task = Task {
            do { try await begin(record) } catch { pendingSeverity = .failure; message = error.localizedDescription; busy = false; return }
            let outcome = await work()
            pendingSeverity = outcome.severity; message = outcome.detail
            await finish(record, state: outcome.state, detail: outcome.detail)
            busy = false; refresh()
        }
    }
}

/// One "Coding agents" row on the Advanced Overview.
struct OverviewSummaryLine: Equatable {
    let label: String
    let line: String
}

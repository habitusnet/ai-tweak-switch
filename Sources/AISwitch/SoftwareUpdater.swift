import AISwitchCore
import AppKit
import Foundation
import Sparkle

/// The built-in updater (Sparkle 2), behind the person's consent (spec 2026-11-29-sparkle-updater).
///
/// Sparkle is started only once the build carries a valid key and the person has allowed checks, and its
/// delegate refuses every check otherwise. Installs always go through Sparkle's own dialog
/// (`SUAllowsAutomaticUpdates` is false in `Info.plist`), and the relaunch is postponed while `AppModel` is busy.
@MainActor
final class SoftwareUpdater: NSObject, ObservableObject {
    @Published private(set) var consent: UpdateConsent
    @Published private(set) var automaticChecks: Bool
    @Published private(set) var isStarted = false
    @Published private(set) var hasPostponedInstall = false
    @Published private(set) var postponementReason: String?

    let configuration: UpdateConfiguration
    private let preferences: UpdatePreferences
    private let blocker: @MainActor () -> String?
    private let startUpdater: @MainActor (SoftwareUpdater) -> Void
    private var gate = UpdateInstallGate()
    private var controller: SPUStandardUpdaterController?

    /// `startUpdater` stands in for Sparkle in tests; the default starts the standard controller.
    init(defaults: UserDefaults = .standard, infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
         blocker: @escaping @MainActor () -> String?, startUpdater: (@MainActor (SoftwareUpdater) -> Void)? = nil) {
        preferences = UpdatePreferences(defaults: defaults)
        configuration = UpdateConfiguration(infoDictionary: infoDictionary)
        consent = preferences.consent
        automaticChecks = preferences.automaticChecks
        self.blocker = blocker
        self.startUpdater = startUpdater ?? { $0.startSparkle() }
        super.init()
        startIfAllowed()
    }

    var policy: UpdatePolicy {
        UpdatePolicy(consent: consent, automaticChecks: automaticChecks, configuration: configuration)
    }
    /// Why Check for Updates is unavailable; nil when it may run.
    var checkDisabledReason: String? { policy.checkDisabledReason }

    func setConsent(_ value: UpdateConsent) {
        preferences.consent = value
        consent = preferences.consent
        automaticChecks = preferences.automaticChecks
        applyAutomaticChecks()
        startIfAllowed()
    }

    func setAutomaticChecks(_ value: Bool) {
        guard consent == .allowed || !value else { return }
        preferences.automaticChecks = value
        automaticChecks = preferences.automaticChecks
        applyAutomaticChecks()
    }

    /// Starts a user-initiated check; false when none was started.
    @discardableResult
    func checkForUpdates() -> Bool {
        guard policy.mayCheck, let controller else { return false }
        controller.checkForUpdates(nil)
        return true
    }

    /// Throws while a check may not be made; Sparkle's delegate calls it before every check.
    func permitCheck() throws {
        if let reason = policy.checkDisabledReason {
            throw NSError(domain: "AISwitchUpdates", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
        }
    }

    /// Keeps Sparkle's install handler while work runs; true when the relaunch was postponed.
    func postponeRelaunch(install: @escaping () -> Void) -> Bool {
        let postponed = gate.postpone(blocker: blocker(), install: install)
        publishGate()
        return postponed
    }

    /// Runs the kept install handler once, only when the person asks and nothing is busy.
    func installPostponedUpdate() {
        guard let install = gate.takeHandler(blocker: blocker()) else { return }
        publishGate()
        install()
    }

    private func publishGate() {
        hasPostponedInstall = gate.hasPendingInstall
        postponementReason = gate.reason
    }

    private func startIfAllowed() {
        guard !isStarted, policy.shouldStartUpdater else { return }
        isStarted = true
        startUpdater(self)
    }

    private func startSparkle() {
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        controller.updater.automaticallyChecksForUpdates = policy.checksAutomatically
        controller.updater.automaticallyDownloadsUpdates = false
        controller.updater.sendsSystemProfile = false
        controller.startUpdater()
    }

    private func applyAutomaticChecks() {
        controller?.updater.automaticallyChecksForUpdates = policy.checksAutomatically
    }

    private func explainPostponement() {
        guard let reason = postponementReason else { return }
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "The update is ready"
            alert.informativeText = reason + " Install it from Settings or the menu bar once the work finishes."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
}

extension SoftwareUpdater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        try permitCheck()
    }

    /// AI Switch asks its own question in Settings; Sparkle's second-launch prompt never appears.
    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        let postponed = postponeRelaunch(install: installHandler)
        if postponed { explainPostponement() }
        return postponed
    }
}

extension SoftwareUpdater: SPUStandardUserDriverDelegate {
    /// AI Switch runs from the menu bar, so scheduled update alerts shouldn't steal focus.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}

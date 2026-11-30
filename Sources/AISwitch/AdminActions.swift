import AISwitchCore
import Darwin
import Foundation

/// One-shot administrator actions (decision of 2026-11-29, item 2): quitting an approved system-owned helper and
/// reading configuration-profile names. Each asks macOS for the password once; nothing is installed or kept.
/// Profile names live only here, in memory, and never reach the journal, the baseline or the diagnostic export.
@MainActor
final class AdminActions: ObservableObject {
    enum ProfileNames: Equatable {
        case hidden, reading, cancelled, unreadable
        case failed(String)
        case shown([ConfigurationProfileSummary], Date)

        var message: String? {
            switch self {
            case .hidden, .reading, .shown: nil
            case .cancelled: "Cancelled. Nothing was read."
            case .unreadable: "Profile names couldn't be read from this output."
            case .failed(let reason): reason
            }
        }
    }

    @Published private(set) var profileNames: ProfileNames = .hidden
    /// The last outcome per PID in this app run. Not persisted; the journal holds the record.
    @Published var quitResults: [pid_t: AdminQuitOutcome] = [:]
    let authorizer: any AdminAuthorizing
    let allowlist: Set<String>
    let lookup: ProcessLookup

    init(authorizer: any AdminAuthorizing, allowlist: Set<String> = Catalog.adminReclaimable, lookup: ProcessLookup = .live) {
        self.authorizer = authorizer; self.allowlist = allowlist; self.lookup = lookup
    }

    var readingProfiles: Bool { profileNames == .reading }

    func isEligible(_ target: ProcInfo) -> Bool {
        AdminReclaimer.isEligible(target, allowlist: allowlist, currentUID: getuid())
    }

    /// `allowed` is the app's release availability (not quitting, no other work), so two password
    /// dialogs never overlap. Reading changes nothing and creates no operation record.
    func readProfileNames(allowed: Bool) async {
        guard allowed, !readingProfiles else { return }
        profileNames = .reading
        let authorizer = authorizer
        let result = await Task.detached { authorizer.run(.readConfigurationProfiles) }.value
        switch result {
        case .completed(let output):
            // The raw output is parsed and dropped here; only the listed fields survive.
            if let profiles = ConfigurationProfiles.parse(Data(output.utf8)) { profileNames = .shown(profiles, Date()) }
            else { profileNames = .unreadable }
        case .cancelled: profileNames = .cancelled
        case .failed(.timedOut): profileNames = .failed("The password request timed out. Nothing was read.")
        case .failed(.unavailable): profileNames = .failed("Administrator authorization is unavailable here. Nothing was read.")
        case .failed: profileNames = .failed("macOS reported an error. No profile names were read.")
        }
    }

    func hideProfileNames() {
        guard !readingProfiles else { return }
        profileNames = .hidden
    }

    func profiles(restricting label: String) -> [ConfigurationProfileSummary] {
        guard case .shown(let profiles, _) = profileNames else { return [] }
        return ConfigurationProfiles.profiles(restricting: label, in: profiles)
    }
}

extension AppModel {
    /// Reads the profile names once, tracked so plans, quitting and update install wait for it (eng review R6).
    func readProfileNames() {
        guard profileReadTask == nil else { return }
        // Availability is read when the task runs, not when it is created, so a plan or quit started in between
        // stops the prompt; `readProfileNames` marks the read as running before its first suspension.
        profileReadTask = Task { [weak self] in
            guard let self else { return }
            await self.admin.readProfileNames(allowed: self.canRelease)
            self.profileReadTask = nil
        }
    }

    /// Running helpers that may be asked to quit with the administrator password.
    var adminQuitTargets: [ProcInfo] { processList.filter { admin.isEligible($0) } }

    /// Why Ask to Quit is unavailable right now, or nil.
    var adminQuitDisabledReason: String? {
        if admin.readingProfiles { return "Wait for the profile read to finish." }
        return canAct ? nil : "New changes are unavailable while work is active or recovery storage is not writable."
    }

    /// One SIGTERM to one approved system-owned helper, recorded like reclamation: the record is begun before
    /// anything runs, the PID is re-checked, macOS asks for the password, and the outcome is recorded.
    func askToQuitAsAdmin(_ target: ProcInfo) {
        guard adminQuitDisabledReason == nil, admin.isEligible(target) else { return }
        let record = OperationRecord(capability: "helpers.adminQuit", title: "Ask to quit \(target.name) (administrator)")
        let admin = admin
        let authorizer = admin.authorizer, allowlist = admin.allowlist, lookup = admin.lookup
        runRecorded(record, progress: "Waiting for the administrator password…") {
            let outcome = await Task.detached {
                AdminReclaimer.quit(target, allowlist: allowlist, authorizer: authorizer, lookup: lookup)
            }.value
            admin.quitResults[target.pid] = outcome
            let severity: MessageSeverity = switch outcome {
            case .requested, .gone: .success
            case .cancelled, .stale, .notEligible: .info
            case .replaced: .warning
            case .failed: .failure
            }
            return (outcome.state, "\(target.name): \(outcome.description)", severity)
        }
    }
}

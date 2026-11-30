import Darwin
import Foundation

/// The only commands AI Switch ever asks macOS to run with administrator rights. A closed set of fixed
/// templates: the one variable part is a validated positive PID printed from an integer. There is no
/// arbitrary command, no installed helper, and no right kept after the call (decision of 2026-11-29).
public enum AdminCommand: Equatable, Sendable {
    case terminatePID(Int32)
    case readConfigurationProfiles

    /// One SIGTERM for one positive PID; nil for anything else.
    public static func terminate(_ pid: pid_t) -> AdminCommand? {
        pid > 0 ? .terminatePID(pid) : nil
    }

    public var shellText: String {
        switch self {
        case .terminatePID(let pid): "/bin/kill -TERM \(String(pid))"
        // Flags from `man profiles` (macOS 27.2.1): -all lists every installed profile when run as root,
        // stdout-xml writes an XML plist to standard output.
        case .readConfigurationProfiles: "/usr/bin/profiles show -type configuration -all -output stdout-xml"
        }
    }

    /// Fixed text for the macOS password dialog. Never interpolated; holds no quotation mark.
    public var prompt: String {
        switch self {
        case .terminatePID: "AI Switch asks to quit one system AI helper once. Nothing is installed or kept."
        case .readConfigurationProfiles: "AI Switch asks to read configuration profile names once. Nothing is installed or kept."
        }
    }
}

public enum AdminRunResult: Equatable, Sendable {
    public enum Failure: Equatable, Sendable { case noSuchProcess, timedOut, unavailable, other }
    case completed(output: String)
    /// The person dismissed the password dialog; nothing ran.
    case cancelled
    case failed(Failure)
}

/// Runs one `AdminCommand` with a one-shot administrator authorization. Blocking: call from a worker,
/// never from the main actor. Tests inject their own conformance so they never prompt.
public protocol AdminAuthorizing: Sendable {
    func run(_ command: AdminCommand) -> AdminRunResult
}

/// Never runs anything. The default for isolated app models (tests, previews).
public struct RefusingAdminAuthorizer: AdminAuthorizing {
    public init() {}
    public func run(_ command: AdminCommand) -> AdminRunResult { .failed(.unavailable) }
}

/// `osascript` with `do shell script … with administrator privileges`: macOS shows its own password dialog
/// for this one call and keeps no right for AI Switch afterwards. Runs through `CommandRunner`.
public struct OsascriptAdminAuthorizer: AdminAuthorizing {
    /// Long enough for a person to read the dialog and type a password, short enough to keep the window in
    /// which the checked PID could exit and be reused small.
    public static let timeout: TimeInterval = 60
    public typealias Launch = @Sendable (String, [String], TimeInterval) throws -> CommandResult
    private let launch: Launch

    /// `launch` is `CommandRunner.run`; tests count launches without running anything.
    public init(launch: @escaping Launch = { try CommandRunner.run($0, $1, timeout: $2) }) { self.launch = launch }

    public static func arguments(for command: AdminCommand) -> [String] {
        ["-e", "do shell script \"\(command.shellText)\" with prompt \"\(command.prompt)\" with administrator privileges"]
    }

    /// AppleScript error -128 is "User canceled" (unverified on macOS 27; spec, open gate 4).
    public static func map(status: Int32, output: String, error: String) -> AdminRunResult {
        if status == 0 { return .completed(output: output) }
        if error.contains("(-128)") { return .cancelled }
        if error.contains("No such process") { return .failed(.noSuchProcess) }
        return .failed(.other)
    }

    public func run(_ command: AdminCommand) -> AdminRunResult {
        // `.terminatePID` can be built with any value; `kill -TERM -1` would signal every process the call can reach.
        if case .terminatePID(let pid) = command, pid <= 0 { return .failed(.other) }
        do {
            let result = try launch("/usr/bin/osascript", Self.arguments(for: command), Self.timeout)
            return Self.map(status: result.status, output: result.output, error: result.error)
        } catch ControlError.message(let text) where text.contains("timed out") {
            return .failed(.timedOut)
        } catch {
            return .failed(.other)
        }
    }
}

/// Fresh reads of a PID's identity and executable name; tests substitute their own.
public struct ProcessLookup: Sendable {
    public let identity: @Sendable (pid_t) -> ProcessIdentity?
    public let name: @Sendable (pid_t) -> String?
    public init(identity: @escaping @Sendable (pid_t) -> ProcessIdentity?, name: @escaping @Sendable (pid_t) -> String?) {
        self.identity = identity; self.name = name
    }
    public static let live = ProcessLookup(identity: { ProcessProbe.identity($0) }, name: { ProcessProbe.executableName($0) })
}

public enum AdminQuitOutcome: Equatable, Sendable {
    case requested, cancelled, stale, notEligible, gone, replaced, failed(String)

    public var description: String {
        switch self {
        case .requested: "Termination requested. macOS may start it again."
        case .cancelled: "Cancelled. Nothing changed."
        case .stale: "Skipped: identity changed or unavailable. Nothing was run."
        case .notEligible: "Skipped: not approved for administrator quit. Nothing was run."
        case .gone: "Already exited."
        case .replaced: "The process at this PID changed during the password request. Review Activity Monitor."
        case .failed(let reason): reason
        }
    }

    public var state: OperationRecord.State {
        switch self {
        case .requested, .gone: .completed
        case .cancelled, .stale, .notEligible: .cancelled
        case .replaced: .needsReview
        case .failed: .failed
        }
    }
}

public enum AdminReclaimer {
    /// macOS gives people UIDs from 501 up; lower UIDs are system accounts (a convention, not an API).
    public static func isSystemAccount(_ uid: uid_t, currentUID: uid_t) -> Bool { uid < 500 && uid != currentUID }

    /// Only names in both the admin allowlist and the reviewed same-user list qualify, owned by a system account.
    public static func isEligible(_ target: ProcInfo, allowlist: Set<String>, currentUID: uid_t) -> Bool {
        guard target.pid > 0, allowlist.contains(target.name), Catalog.reclaimable.contains(target.name),
              let identity = target.identity else { return false }
        return isSystemAccount(identity.uid, currentUID: currentUID)
    }

    /// Re-checks the sampled identity, name and owner immediately before asking macOS, then sends one SIGTERM
    /// through `authorizer`. The prompt sits between the check and the signal (spec, residual race), so the
    /// identity is read again afterwards and a change is reported, never hidden.
    public static func quit(_ target: ProcInfo, allowlist: Set<String>, currentUID: uid_t = getuid(),
                            authorizer: any AdminAuthorizing, lookup: ProcessLookup = .live) -> AdminQuitOutcome {
        guard isEligible(target, allowlist: allowlist, currentUID: currentUID),
              let command = AdminCommand.terminate(target.pid), let saved = target.identity else { return .notEligible }
        guard lookup.identity(target.pid) == saved, lookup.name(target.pid) == target.name else { return .stale }
        switch authorizer.run(command) {
        case .completed:
            // No process afterwards is the expected result of SIGTERM. Residual race (spec, open gate): if the checked
            // helper exits during the prompt and its PID is reused by a process the signal then ends, this can't be
            // told apart from success. It must be closed (an identity check inside the one privileged call) before
            // `Catalog.adminReclaimable` lists any helper.
            if let now = lookup.identity(target.pid), now != saved { return .replaced }
            return .requested
        case .cancelled: return .cancelled
        case .failed(.noSuchProcess): return .gone
        case .failed(.timedOut): return .failed("The password request timed out. Nothing is confirmed.")
        case .failed(.unavailable): return .failed("Administrator authorization is unavailable here. Nothing was run.")
        case .failed(.other): return .failed("macOS reported an error. Nothing is confirmed.")
        }
    }
}

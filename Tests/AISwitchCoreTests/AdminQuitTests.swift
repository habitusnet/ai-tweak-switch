@testable import AISwitchCore
import Darwin
import XCTest

/// Records every command it is asked to run and answers with a scripted result. Never prompts.
final class ScriptedAuthorizer: AdminAuthorizing, @unchecked Sendable {
    private let lock = NSLock()
    private var _commands: [AdminCommand] = []
    var result: AdminRunResult
    var onRun: (() -> Void)?
    init(_ result: AdminRunResult) { self.result = result }
    var commands: [AdminCommand] { lock.lock(); defer { lock.unlock() }; return _commands }
    func run(_ command: AdminCommand) -> AdminRunResult {
        lock.lock(); _commands.append(command); lock.unlock()
        onRun?()
        return result
    }
}

final class LookupBox: @unchecked Sendable {
    var value: ProcessLookup
    init(_ value: ProcessLookup) { self.value = value }
}

final class AdminQuitTests: XCTestCase {
    private let system = ProcessIdentity(uid: 262, startedSeconds: 100, startedMicroseconds: 5)
    private var helper: ProcInfo {
        ProcInfo(pid: 4242, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: nil, identity: system)
    }
    private let allow: Set<String> = ["TGOnDeviceInferenceProviderService"]

    private func lookup(identity: ProcessIdentity?, name: String?) -> ProcessLookup {
        ProcessLookup(identity: { _ in identity }, name: { _ in name })
    }

    func testCommandTextIsFixedAndPIDValidated() {
        XCTAssertEqual(AdminCommand.terminate(4242)?.shellText, "/bin/kill -TERM 4242")
        XCTAssertNil(AdminCommand.terminate(0))
        XCTAssertNil(AdminCommand.terminate(-1))
        XCTAssertEqual(AdminCommand.readConfigurationProfiles.shellText,
                       "/usr/bin/profiles show -type configuration -all -output stdout-xml")
    }

    func testAppleScriptIsOneFixedArgumentWithAdministratorPrivileges() {
        let args = OsascriptAdminAuthorizer.arguments(for: .terminate(17)!)
        XCTAssertEqual(args.count, 2)
        XCTAssertEqual(args[0], "-e")
        XCTAssertEqual(args[1], "do shell script \"/bin/kill -TERM 17\" with prompt \"\(AdminCommand.terminate(17)!.prompt)\" with administrator privileges")
        XCTAssertFalse(AdminCommand.readConfigurationProfiles.prompt.contains("\""))
        XCTAssertFalse(AdminCommand.terminate(17)!.prompt.contains("\""))
    }

    /// R7 (eng review 2026-11-29): `.terminatePID` can be built directly with any value, so the authorizer itself
    /// refuses a PID that isn't positive before anything launches (`kill -TERM -1` would signal every process).
    func testOsascriptRefusesANonPositivePIDWithoutLaunching() {
        let launches = LaunchCounter()
        let authorizer = OsascriptAdminAuthorizer(launch: { _, _, _ in launches.add(); return CommandResult(status: 0, output: "", error: "") })
        XCTAssertEqual(authorizer.run(.terminatePID(-1)), .failed(.other))
        XCTAssertEqual(authorizer.run(.terminatePID(0)), .failed(.other))
        XCTAssertEqual(launches.count, 0, "osascript never launched")
        XCTAssertEqual(authorizer.run(.terminatePID(17)), .completed(output: ""))
        XCTAssertEqual(launches.count, 1)
    }

    func testOsascriptResultMapping() {
        XCTAssertEqual(OsascriptAdminAuthorizer.map(status: 0, output: "x", error: ""), .completed(output: "x"))
        XCTAssertEqual(OsascriptAdminAuthorizer.map(status: 1, output: "", error: "0:30: execution error: User canceled. (-128)"), .cancelled)
        XCTAssertEqual(OsascriptAdminAuthorizer.map(status: 1, output: "", error: "0:40: execution error: kill: 99: No such process (1)"),
                       .failed(.noSuchProcess))
        XCTAssertEqual(OsascriptAdminAuthorizer.map(status: 1, output: "", error: "something else"), .failed(.other))
    }

    func testAdminAllowlistIsReviewedSubsetAndExcludesStateOwners() {
        XCTAssertTrue(Catalog.adminReclaimable.isSubset(of: Catalog.reclaimable))
        for owner in ["modelmanagerd", "modelcatalogd", "intelligenceflowd", "Siri", "intelligenceplatformd"] {
            XCTAssertFalse(Catalog.adminReclaimable.contains(owner))
        }
        // Empty until quitting each candidate is observed safe on the owner's Mac (spec, open gate 1).
        XCTAssertTrue(Catalog.adminReclaimable.isEmpty)
    }

    func testEligibilityNeedsAllowlistAndSystemOwner() {
        XCTAssertTrue(AdminReclaimer.isEligible(helper, allowlist: allow, currentUID: 501))
        XCTAssertFalse(AdminReclaimer.isEligible(helper, allowlist: [], currentUID: 501))
        let mine = ProcInfo(pid: 9, name: helper.name, feature: .intelligence, footprint: nil,
                            identity: ProcessIdentity(uid: 501, startedSeconds: 1, startedMicroseconds: 1))
        XCTAssertFalse(AdminReclaimer.isEligible(mine, allowlist: allow, currentUID: 501), "Same-user helpers use ordinary reclamation")
        let otherPerson = ProcInfo(pid: 9, name: helper.name, feature: .intelligence, footprint: nil,
                                   identity: ProcessIdentity(uid: 502, startedSeconds: 1, startedMicroseconds: 1))
        XCTAssertFalse(AdminReclaimer.isEligible(otherPerson, allowlist: allow, currentUID: 501), "Another person's processes are never eligible")
        let noIdentity = ProcInfo(pid: 9, name: helper.name, feature: .intelligence, footprint: nil, identity: nil)
        XCTAssertFalse(AdminReclaimer.isEligible(noIdentity, allowlist: allow, currentUID: 501))
    }

    func testStaleTargetsRunNothing() {
        let auth = ScriptedAuthorizer(.completed(output: ""))
        let changed = ProcessIdentity(uid: 262, startedSeconds: 101, startedMicroseconds: 5)
        let cases: [(ProcessLookup, Set<String>)] = [
            (lookup(identity: changed, name: helper.name), allow),
            (lookup(identity: nil, name: helper.name), allow),
            (lookup(identity: system, name: "modelmanagerd"), allow),
            (lookup(identity: system, name: helper.name), []),
        ]
        for (probe, allowlist) in cases {
            let outcome = AdminReclaimer.quit(helper, allowlist: allowlist, currentUID: 501, authorizer: auth, lookup: probe)
            XCTAssertTrue(outcome == .stale || outcome == .notEligible, "\(outcome)")
        }
        XCTAssertTrue(auth.commands.isEmpty)
    }

    func testOutcomesMapFromTheAuthorizer() {
        let probe = lookup(identity: system, name: helper.name)
        func run(_ result: AdminRunResult, after: ProcessLookup? = nil) -> AdminQuitOutcome {
            let auth = ScriptedAuthorizer(result)
            let current = LookupBox(probe)
            if let after { auth.onRun = { current.value = after } }
            let outcome = AdminReclaimer.quit(helper, allowlist: allow, currentUID: 501, authorizer: auth,
                                              lookup: ProcessLookup(identity: { current.value.identity($0) }, name: { current.value.name($0) }))
            XCTAssertEqual(auth.commands, [AdminCommand.terminate(4242)!])
            return outcome
        }
        XCTAssertEqual(run(.completed(output: "")), .requested)
        XCTAssertEqual(run(.cancelled), .cancelled)
        XCTAssertEqual(run(.failed(.noSuchProcess)), .gone)
        XCTAssertEqual(run(.failed(.timedOut)), .failed("The password request timed out. Nothing is confirmed."))
        XCTAssertEqual(run(.failed(.other)), .failed("macOS reported an error. Nothing is confirmed."))
        let replaced = ProcessIdentity(uid: 0, startedSeconds: 900, startedMicroseconds: 0)
        XCTAssertEqual(run(.completed(output: ""), after: lookup(identity: replaced, name: "other")), .replaced)
        XCTAssertEqual(AdminQuitOutcome.cancelled.description, "Cancelled. Nothing changed.")
        XCTAssertEqual(AdminQuitOutcome.replaced.state, .needsReview)
        XCTAssertEqual(AdminQuitOutcome.requested.state, .completed)
        XCTAssertEqual(AdminQuitOutcome.cancelled.state, .cancelled)
    }

    func testRefusingAuthorizerNeverRuns() {
        XCTAssertEqual(RefusingAdminAuthorizer().run(.readConfigurationProfiles), .failed(.unavailable))
    }
}

private final class LaunchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func add() { lock.lock(); value += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

# Several actions together: a reviewed action plan

Status: draft 29 Nov 2026, built on branch `feat/0.8-action-plan` for 0.8.0 (scope item 4 of the 2026-11-29 decision in `docs/DECISIONS.md`). Not yet checked in the packaged app.

## Behavior

1. **Choose.** "Plan several changes…" (Overview helper reclamation block, and History) opens a sheet listing the actions AI Switch can take today: the Siri preference change (towards the opposite of the observed value; not offered while Siri reads Unknown) and same-user helper termination. The person ticks two or more.
2. **Review.** AI Switch orders the ticked steps by their dependencies (topological sort, ties keep the offered order; a cycle, a duplicate step or an unknown dependency rejects the plan with no step run) and runs every step's **preflight**: a fresh, read-only check that returns either a reading (a fingerprint plus a one-line summary) or a reason the step can't run. The sheet lists each step in run order with what it waits for, its preflight summary, and whether it can be undone. Run stays disabled while any step is blocked.
3. **Run.** Steps run one at a time. Before each step AI Switch re-runs its preflight; a block, or a reading that differs from the reviewed one, stops the plan before that step writes anything ("changed since review"). Each step creates and finishes **its own** `OperationRecord` through the existing `JournalService` begin/finish path, so History shows one record per step with the same capability IDs and titles as the single actions, and the detail starts "Plan step n of m.". The plan stops at the first failure, block, cancellation (Stop) or failed history write; later steps are shown "Not run".
4. **Restore completed changes.** Afterwards (stopped or finished) the sheet offers "Restore Completed Changes" when a restorable step completed. Restorable steps are restored **in reverse run order**, each by updating its existing record with `RestorationDecision` semantics: write only while the current value still equals what AI Switch applied; already original counts as restored; anything else is a conflict and stops the restore with no write. A step whose record was already resolved elsewhere (History) is left alone. Steps that can't be undone (helper termination) are listed as such and skipped.

## Safety boundaries

- Availability guards: no plan opens or starts unless `canAct` (writable recovery storage, nothing busy, not quitting). The plan holds `busy` for its whole run, so no other change starts meanwhile. Stop stays available in the sheet and cancels between steps; quitting cancels and awaits the plan like other work (it runs on the model's shared task).
- Adapters reuse the existing paths, not copies of new logic: the Siri step uses the same injected read/write closures as `setSiri` (`SystemSettings.setSiri`, which verifies readback), the same "unchanged since check" guard, record shape (`siri.preference`, original/intended) and `.applied` outcome, and `RestorationDecision.evaluate` for restore; one unresolved Siri change at a time still applies. The reclaim step uses `ProcessProbe.reclaim` (allowlist, same UID, SIGTERM, fresh PID/name/start-time/UID checks) and the `helpers.reclaim` record with a `.completed` outcome. No new privilege, executor or write path is added.
- A thrown error after a step's record was begun leaves that record `needsReview`, as the single actions do.
- Order is a sequencing choice, not a claim of effect: when both are ticked, helper termination runs after the Siri change. The UI says "Runs after", never that one step makes another work.

## Data kept

The plan itself (choices, order, preflight readings, progress) is in memory only and gone when the sheet closes or the app quits. Only the per-step operation records persist, under the existing journal rules (30-day pruning of resolved records; unresolved Siri records kept). No new file, defaults key or export field.

## Extending: adapters for other builders' actions

An action joins a plan by conforming to `PlannableAction` (`Sources/AISwitchCore/ActionPlan.swift`):

```swift
struct AdminQuitStep: PlannableAction {          // integrator, a few lines
    let id: PlanStepID = "helpers.adminQuit"; let title = "Quit system helper (administrator)"
    var dependencies: [PlanStepID] = []; let isRestorable = false
    let undoNote = "Can't be undone. The helper may restart."
    func preflight() async -> PreflightResult { /* fresh PID check → .ready(fingerprint:summary:) */ }
    func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        try await recorder.begin(OperationRecord(capability: "helpers.adminQuit", title: title))
        /* call the admin-quit path */; await recorder.finish(.completed, detail: "…")
    }
}
```

A restorable action (routing edit) also implements `restore(record:recorder:)` and finishes the existing record `.restored` or `.conflict`; then it appears in `AppModel.planOptions()` with one more `PlanOption`. Steps must begin their record before any write, and must not throw after a write without leaving the record for review.

## Evidence-gated / open

- Not run in the packaged app; no screenshot or VoiceOver pass yet.
- Fixed order (Siri change before helper termination) is a conservative choice, not sourced evidence of any effect.
- Admin quit and routing edit adapters are not written here; the integrator adds them once those branches merge.

## Tests

`ActionPlanTests` (AISwitchCoreTests): ordering and stable ties, cycle / duplicate / unknown-dependency rejection, stop on failure with later steps not run, thrown-after-begin leaves `needsReview`, preflight change and block abort before any record, cancellation between steps, reverse-order restore skipping non-restorable steps and stopping on conflict, unwritable history stops the plan, and the Siri and reclaim adapters against spies (never a real signal or preference). `ActionPlanModelTests` (AISwitchTests): busy/unwritable guard, a Siri + reclaim plan recording two records in order and restoring only the Siri change, and a value changed after review aborting with no write.

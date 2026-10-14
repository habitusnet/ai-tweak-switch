# UI and Settings Hardening

2026-10-13 · Owner alpha 0.2.1 · Impeccable harden, adapted to native macOS.

## Implemented Behavior

- **Cleanup survives storage failure:** new recorded work requires writable recovery storage; stopping active work and releasing an already-loaded model do not. Clear Conversation remains available after work settles.
- **Preparation preserves input:** generation records durable intent before clearing the draft or changing the transcript. Failed or cancelled preparation keeps both. Busy state is set before the first suspension, preventing duplicate submissions.
- **Explicit permissions:** startup distinguishes Enabled, Approval needed, Off, Unavailable, and Unknown. Notification delivery is shown separately from the warning preference. Activation, periodic checks, and Refresh Status update observed permissions; denied permission does not trigger repeated requests.
- **Standard Settings:** `⌘,` opens native grouped settings for startup, warnings, storage, and recovery. Contextual controls remain available in the workspace.
- **Ordered background persistence:** a serial journal actor owns opening, reconciliation, durable writes, pruning, and export. Revision checks reject stale UI snapshots. Resolved entries older than 30 days are checked hourly and on launch; unresolved recovery survives.
- **Scalable feedback:** transcript/history use lazy stacks; text updates are buffered for 50 ms. Significant messages request coalesced native accessibility announcements, and workspace/block titles expose heading semantics.
- **Useful errors and units:** download failures distinguish offline/timeout, authorization, missing artifacts, throttling, and server errors. Oversized UTF-8 input is explained inline. Memory readings use locale-formatted MiB; file sizes retain their file-size convention. Adaptive action groups can stack when labels need more room.

## Verification

`swift test` passed **24 XCTest cases**: 21 core and three app-model regressions. Injected storage failures verified durable intent, blocked new generation, preserved drafts, duplicate-submission prevention, buffered output, and successful Clear/Unload through a fake runtime. A separate test stopped preparation before inference could start. Tests did not write OS preferences or terminate helpers.

`./build.sh --no-install` produced version 0.2.1; strict signature verification passed. The bundled small-model smoke check passed prepare/validate/load/generate/clear/cancel/unload/reload using prepared local files without a download.

Live light-appearance inspection confirmed `⌘,`, permission refresh, persistent Not requested/Unavailable labels, Settings headings, workspace heading semantics, and MiB readings. The development copy's login service remains unavailable; actual registration is not qualified by these checks.

## Remaining Qualification

VoiceOver speech and focus traversal, dark/high-contrast appearance, minimum-window layouts, translation/RTL coverage, long-history stress, actual permission approval/denial/revocation, hourly wall-clock expiry, real mutation failure boundaries, and numerical performance budgets remain unverified. This batch adds resilience; it does not qualify a public release.

The next design pass is `$impeccable polish`, followed by a fresh audit when the remaining native states have evidence. The baseline score is unchanged until reassessed. See [audit follow-up](UI_SETTINGS_AUDIT.md) and [validation](VALIDATION.md).

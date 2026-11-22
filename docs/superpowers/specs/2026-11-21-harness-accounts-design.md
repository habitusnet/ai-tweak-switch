# Harness accounts: plan, subscription and usage as cached by each harness (design, 21 Nov 2026)

Status: **accepted by the owner and built on 22 Nov 2026 (DECISIONS.md amendment of that date; see IMPLEMENTATION_PLAN.md for what remains); previously proposed, amended by the eng review of 21 Nov 2026 (decisions D1 to D13 at the end), by the design review of 21 Nov 2026, its re-run and its 22 Nov re-check (DR3 to DR20), and by the eng re-run of 21 Nov 2026 (D17 to D22, shared with the routing spec).** Post-preview work: the preview's feature freeze (DECISIONS.md, 2026-10-30) stands, and nothing here is built before the preview ships. The harness-integrity decision (DECISIONS.md, 2026-11-09) names "quota reading" as later work; adopting this needs a DECISIONS.md amendment (see "Decisions this changes"). Sibling of [the local-inference routing design](2026-11-21-local-inference-routing-design.md), whose eng-review lessons (D1 to D16) are applied here from the start.

## Why

A person running several coding agents has no single place that says which plan each one is on, which account it is signed in to, and how much of its usage window is left. Each harness shows this only inside itself (`/status`, `/usage`), one at a time. AI Switch already inventories the harnesses; their account state is the next question.

The constraint is AI Switch's own rule: harness checks never read a credential. Live usage figures come from the vendor's servers, authenticated with the user's login token. So this design reports **only what each harness has already cached on disk, outside its credential files**, and says how old it is.

## Phases

| Phase | Kind | Fits current decisions? |
| --- | --- | --- |
| A1. Cached account and usage readings | Observation | Needs an amendment (reading listed non-secret fields from a harness state file) |
| A2. Freshness guidance | Guidance | Same amendment |
| A3. Live usage | Observation with network | Needs a new decision: requires the user's credential; not proposed |

A1 and A2 are this design's scope.

## Goals (A1 and A2)

1. **Plan and subscription.** For each catalogued harness: the plan and seat tier, billing type, organization type, rate-limit tier, subscription start date, and whether extra usage is enabled, as the harness cached them.
2. **Usage windows.** Each cached usage window the harness reports (for Claude Code: five-hour and seven-day), as a percentage with its reset time.
3. **Freshness.** When the harness last fetched each reading, shown as "Fetched by Claude Code *relative time*", and an Unknown or Stale state when that can't be trusted.
4. **How to refresh.** Plain text saying how to make the harness update its own cache (for example, opening its usage view). AI Switch runs nothing.

## Non-goals

- Fetching usage from any vendor server, with or without the user's token (A3).
- Reading any credential file or keychain item (`~/.codex/auth.json`, Claude Code's keychain entry, tokens in settings).
- Showing the email address, display name, full name, account or organization UUIDs, or organization name.
- Spend or billing amounts. The cache has dollar fields; they are null on the owner's Mac and are left out until a decision says otherwise.
- Alerts or notifications on usage thresholds.

## Anti-goals (a failure even if it works)

- Retaining, logging, storing or showing a token, an email address, a name or an account identifier. The state file is parsed in memory for a moment; only the listed fields survive the reader (the same boundary as routing D14).
- Presenting a cached figure as live. Every usage number carries the time the harness fetched it.
- Presenting a reading from a different account as the current one (see "Account match").
- Reading the internal codename keys in the usage cache. On 2026-11-21 the cache held about 25 null-valued keys with codenames (`tangelo`, `iguana_necktie`, `amber_cistern` and others). They are undocumented and unstable; the reader ignores everything it doesn't list.
- Calling a plan "Free" or "None" because a field is missing. Missing reads Unknown.

## Constraints carried over

- Unknown stays Unknown; undocumented formats fail closed (the same posture as the exposure map's undocumented preference keys).
- Bounded reads through the shared `Harness/BoundedFile.swift` (D1): open once with `O_NOFOLLOW` and `O_NONBLOCK` (so a FIFO can't block the open), require a regular file by `fstat`, clear `O_NONBLOCK`, then read at most 8 MB (D12) for `~/.claude.json` (258 KB on the owner's Mac), and read "File too large" Unknown past it (D7). On a parse failure the reader reads once more after 200 ms before reading Unknown, in case Claude Code was mid-rewrite (D5).
- Catalogue paths go through `HarnessCatalogue.decode`'s `isSafePattern` check (routing D3).
- No `OperationRecord`; no subprocess; no network.
- Each field path is a third-party fact and needs a source in `docs/THIRD_PARTY_FACTS.md`. Because the cache format is internal to Claude Code, the source is an observation record (harness version seen, date, field present), not vendor documentation. The file doesn't record which version wrote it, so instead of a version gate the reader checks the shape of three groups independently: the profile fields, the identity comparison, and each usage window. A group with a missing field or a wrong type reads "Format not recognized" on its own; the other groups still show (D4, refined by D11). A usage window's shape is its int utilization and a parsable `resets_at`; the shared `fetchedAtMs` is not part of it, and a missing, unparsable or future fetch time gives DR16's line instead (D22).

## How it works

### Account fields in the harness catalogue

`Resources/Harnesses.json` gains an optional `accountState` entry per harness: one JSON file, the list of field paths to keep with their expected types, each timestamp's unit, the path of the cache's fetch time, and the account-match paths (D3, D4). For Claude Code, observed on 2026-11-21 (Claude Code 2.1.319, key names and types only):

| Field path in `~/.claude.json` | Type | Shown as |
| --- | --- | --- |
| `oauthAccount.billingType` | string | Billing |
| `oauthAccount.seatTier` | string | Plan |
| `oauthAccount.userRateLimitTier` | string | Your rate-limit tier |
| `oauthAccount.organizationRateLimitTier` | string | Organization rate-limit tier |
| `oauthAccount.organizationType` | string | Account type |
| `oauthAccount.subscriptionCreatedAt` | string (date) | Subscribed since |
| `oauthAccount.hasExtraUsageEnabled` | bool | Extra usage |
| `oauthAccount.profileFetchedAt` | int (ms, despite the name) | Plan fetched at |
| `cachedUsageUtilization.fetchedAtMs` | int (ms) | Usage fetched at |
| `cachedUsageUtilization.utilization.five_hour.utilization` / `.resets_at` | int / string | Five-hour window |
| `cachedUsageUtilization.utilization.seven_day.utilization` / `.resets_at` | int / string | Seven-day window |
| `cachedUsageUtilization.accountUuid`, `oauthAccount.accountUuid` | string | Not shown; account match only |

String values are shown only when they are on a sourced allowlist, with their display names; any other value reads "Unrecognized value" and the raw string is not retained, so nothing unexpected inside a field (an email, a token) can reach the screen (D9). Booleans, dates and percentages show as values. Until the allowlist is sourced (owner gate 4), most plan strings read "Unrecognized value".

**Codex reads Unknown in A1.** Its plan is believed to sit inside the login token in `~/.codex/auth.json`, a credential file. No other Codex file has been checked for a cached plan; that check, by key name only, is an owner gate. Other harnesses read "Not catalogued" until each has a sourced, non-credential cache.

### Account match

The usage cache carries its own `accountUuid`, and the cached profile carries another. Both live in the same file, so comparing them proves only whether the two caches agree, not which account Claude Code is signed in to now, nor which cache is newer (D8). The technical reading is **"Usage cache matches the cached profile"** or **"Usage cache differs from the cached profile"**, or Unknown when either identifier is missing; it sits in the details disclosure. On screen the usage lines carry the plain caption "May be from another sign-in"; when the caches differ, one orange `exclamationmark.triangle` line, "Usage is from a different account than the cached profile", sits under the usage lines in place of that caption, once per tool because one comparison covers both windows, and no percentage is shown as current (DR11, placement refined by DR20). Neither identifier leaves the reader; only the comparison result does.

### Freshness

Dates are ISO 8601 with fractional seconds (`subscriptionCreatedAt`, `resets_at`, observed with microseconds and a numeric offset). The reader parses with fractional seconds first and without them second; anything else reads Unknown (D2). Integer timestamps use the unit the catalogue states; a converted date outside the years 2000 to 2100 reads Unknown (D3).

| Reading | When |
| --- | --- |
| Fetched *relative time* | Fetch time present and in the past |
| Stale | Now is past the window's `resets_at`: the window has reset since the harness fetched it (D6). Before that, the number shows with its fetch age |
| Unknown | Fetch time missing, unparsable, or in the future |

A stale usage window still shows its number so the person can see what the harness last knew. "Stale" is the internal state name; on screen it reads "Window reset since Claude Code fetched this (was 87%)" (DR9).

### Snapshot and timing

Stale and every relative age are computed from the current clock when the view draws, from the stored snapshot, without rereading the file; the view redraws about once a minute while visible, so a window that resets while the screen is open turns Stale on its own (D13).

One `AccountSnapshot.read(catalogue:home:)` in the same core file as routing, or beside it (the builder decides; one public entry point either way). It is taken with each harness check, on Check Now, when Harnesses comes on screen, and on a user-initiated ⌘R while Harnesses is on screen, never in the periodic refresh (routing D4, DR17). Like routing, it reads off the main actor one read at a time, merging requests made during a read into one follow-up and applying only a newer result (D17); Check Again in Local AI does not read it, so Harnesses' caption shows the older of the two snapshot times (D18). AI Switch's read and the harness's own fetch are different facts and both are shown, each in one place (DR8, see "Presentation").

### Where it appears

- **Harnesses (Advanced):** a per-tool summary under each tool's heading, described under "Presentation" (DR3, DR4).
- **Overview and the menu bar:** nothing in A1. A usage summary there is a later decision once the readings prove stable.

### Presentation (design review, 21 Nov 2026)

**Per-tool summary in Harnesses (DR3, DR4).** Routing and account readings come from one settings or state file per tool, not per installed copy, so they sit once under each tool's heading (`Text(group.label).font(.headline)` in `HarnessViews.swift`), above that tool's installed-copy rows, in this order:

1. **Endpoint in settings** (routing spec): the value, a plain sentence, and the visible caption "Actual request destination not verified" (DR6).
2. **One usage line per window** (accounts spec), always visible: "5-hour window: 42% used · resets Sat 15:30 · fetched by Claude Code 2 h ago" (DR9), with the caption "May be from another sign-in" (DR11).
3. **"Plan and account details"** disclosure: plan fields, billing and tier values, subscription date, plan fetch age as a caption, and the technical cache comparison (DR4, DR11).
4. The installed-copy rows, unchanged.

A tool with readings but no installed copy found keeps its group, with the copy list replaced by "No installed copy found" (DR10). Readings show from the snapshot taken when Harnesses appears, before the first full harness check has run; the integrity rows keep their own "not checked yet" state (DR10). DESIGN.md "Harnesses" gets a paragraph describing the summary when this is built (Copies then holds a per-tool summary plus copy rows).

**Usage line wording (DR9).** "*Window*: *N*% used · resets *weekday HH:mm* · fetched by *harness* *relative time*". The word "used" appears only after owner gate 7 confirms the meaning; until then the line reads "*N*% (meaning not confirmed)". Reset times are absolute. After `resets_at` passes: "Window reset since *harness* fetched this (was *N*%)".

**One time per meaning (DR8).** Each section shows one "Readings checked *relative time*" caption (under the Copies heading in Harnesses; under the Local model servers heading in Local AI) for AI Switch's local read. "Fetched by *harness* *relative time*" appears only on usage lines, and the plan fetch age only as a caption inside the details disclosure. Status keeps its own "Last check" for the integrity run. Check Now's help text adds "Re-reads local information; does not refresh provider usage." 

**States (DR10).**

| State | What shows |
| --- | --- |
| Tool not catalogued for accounts | No usage lines and no disclosure |
| Every field Unknown (Codex) | One line: "Plan: not readable. Codex keeps it in its sign-in file, which AI Switch doesn't open." No disclosure |
| Field value outside the allowlist | "Unrecognized value" in the details disclosure; usage lines unaffected |
| Group fails its shape check (D11) | "Format not recognized" in place of that group's lines; other groups still show |
| File missing | "No account information found" |
| File unreadable or over the cap | "Couldn't read account information" with the reason in the disclosure |
| Caches differ | One orange warning line under the usage lines, replacing "May be from another sign-in"; no percentage shown as current (DR11, DR20) |
| Fetch time missing, unparsable or in the future | "*Window*: *N*% · fetch time unknown"; the window still shows (DR16, D22) |
| Window reset since the fetch | "Window reset since *harness* fetched this (was *N*%)"; outranks fetch time unknown (DR9, D22) |
| Before the first full harness check | Readings show from the on-appear snapshot |
| Readings but no installed copy | Group kept; "No installed copy found" in place of copy rows |

**Accessibility and long values (DR13).** Each reading's VoiceOver label combines label, value and caveat in one element (for example "Endpoint in settings: none set. Claude Code likely uses Anthropic's service. Actual request destination not verified."). Every warning is a symbol plus words, never color alone. Long hosts, URLs and model names wrap and stay selectable, never truncated. Percentages use `.monospacedDigit()`. The once-a-minute redraw (accounts D13) changes text without VoiceOver announcements. Owner gates add a VoiceOver pass and a largest-text-size pass over both views.

**Screen structure (re-run, restating DR3, DR4, DR7, DR12).**

```
Harnesses (Advanced)
  Copies                                    Readings checked 2 min ago
    Claude Code                             (.headline)
      Endpoint in settings: none set
        Claude Code likely uses Anthropic's service.
        Actual request destination not verified · Set in ~/.claude/settings.json
      5-hour window: 42% used · resets Sat 15:30 · fetched by Claude Code 2 h ago
      7-day window:  18% used · resets Tue 09:00 · fetched by Claude Code 2 h ago
        May be from another sign-in
      > Plan and account details             (DisclosureGroup)
      [installed-copy rows, unchanged]
    Codex
      Endpoint in settings: ...
      Plan: not readable. Codex keeps it in its sign-in file, which AI Switch doesn't open.
      [installed-copy rows]
  Skills & agents
  Status        Last check · Check Now

Local AI (Advanced)
  [AI Switch's own runtime blocks, unchanged]
  Local model servers                       (.title3)
    Other apps · observed by AI Switch · Readings checked 2 min ago   [Check Again]
    Ollama  11434  This Mac only
    Cloud-forwarding model files in ~/.ollama/models
      Not linked to a running server or current request
      - model-a:cloud
```

**Journey storyboard (re-run, restating accepted decisions).**

| Step | Person does | Person feels | Spec supports it with |
| --- | --- | --- | --- |
| 1 | Opens Harnesses wondering "is Claude Code going to the cloud?" | Uncertain | Endpoint reading first under the tool heading, plain sentence (DR3, DR6) |
| 2 | Reads "likely uses Anthropic's service" | Oriented, not falsely reassured | Visible "Actual request destination not verified" (DR6) |
| 3 | Glances at usage | Wants a number quickly | One visible usage line per window with fetch age (DR4, DR9) |
| 4 | Sees a reset or another-account warning | Cautious, not alarmed | Plain reset wording; orange warning only when caches differ (DR9, DR11) |
| 5 | Follows "See cloud-forwarded models in Local AI" | Curious | Focused task with a Back link (DR14) |
| 6 | Presses Check Again or ⌘R | Wants fresh local facts | "Checking…" state, caption updates; help text says provider usage isn't refreshed (DR8, DR15, DR17) |
| 7 | Returns weeks later after a Claude Code update | Expects it still works | "Format not recognized" per group instead of wrong values (accounts D11) |

5-second read: endpoint and usage. 5-minute: details disclosure and Local AI. Long term: honest states survive format changes.

**Cross-section link (DR14).** "See cloud-forwarded models in Local AI" uses DESIGN.md's typed, ephemeral focus target: it selects Local AI and shows the model-files subsection as a task ("Cloud-forwarding model files · one part of Local AI"), with a native "Back to Harnesses" link (⌘[) and **Show all of Local AI**. The heading requests VoiceOver focus on arrival.

**In progress and done (DR15).** While a snapshot is being read, the action reads "Checking…", is disabled with its reason as tooltip and VoiceOver hint, and shows a small `ProgressView`; the previous readings stay visible. On completion no message appears: only the "Readings checked" caption updates. A failed read uses the states table, not a message.

**Command-R (DR17).** A user-initiated Refresh (⌘R or the Refresh action) while Harnesses or Local AI is on screen also re-reads the snapshot through its own call; the periodic refresh still never takes it (D4 unchanged, and its test that `refresh()` does not take the snapshot stays). Check Again gets no shortcut of its own.

**Narrow widths (DR18).** At the 840-point minimum window width the usage line wraps as one sentence (concatenated `Text`, not separate views), the endpoint caption wraps under its value, and the Local model servers heading row uses `ViewThatFits`, stacking Check Again below the caption before any label compresses.

**Unknown fetch time (DR16).** When the fetch time is missing, unparsable or in the future, the usage line reads "*Window*: *N*% · fetch time unknown": it never says "used" and is never presented as current.

**When states coincide (D22).** A passed reset shows "Window reset since… (was *N*%)" first, then "fetch time unknown", then the normal line. The differing-caches warning (DR11) shows with any of them as its own line under the usage lines, once per tool, and no percentage is presented as current while it does (DR20). Each usage line's VoiceOver label ends with "Different account than the cached profile." so the warning is heard on every line without being drawn twice.

### Guidance (A2)

For each catalogued harness, one line on how to make it refresh its own cache, with its source. Text only. For Claude Code the wording waits for the cache lifecycle check (owner gate 7): until it shows which action rewrites the cache, A2 says nothing about refreshing (D10).

### Persistence and export

Readings are ephemeral: not written to `harness-records.json`, `harness-reviewed.json` or `harness-report.json`, and no report contract change. The diagnostic export includes, per harness, whether a plan reading exists, the freshness state, and the account-match state, but no plan names, tiers, percentages or dates.

### Capabilities

- `harness.accounts`, "Harness plans and usage", Observation, destination Harnesses.
- `harness.accounts.refresh`, "Refresh a harness's usage", Guidance, destination Harnesses: listed only when A2 has sourced text for at least one harness; if owner gate 7 finds no action that refreshes the cache, the capability and A2 are both left out (D19).

### Testing

- Field extraction from fixture files: every listed field present, each missing, wrong types, and the codename keys present with values, asserting none appears in the snapshot.
- Non-disclosure: a fixture with an email address, names, UUIDs and a token-shaped string; none appears in the snapshot, its description or the export.
- Account match: equal, different, and one side missing (reads Unknown), each with the "May be from another sign-in" caption (DR11; corrected from the pre-design wording, J5).
- Allowlist: an email address and a token-shaped string placed inside `seatTier` and `billingType` read "Unrecognized value" and appear nowhere in the snapshot (D9).
- Independent groups: a missing subscription date still shows usage; a missing usage cache still shows the plan (D11).
- A FIFO with no writer at the file path is refused within a test deadline (D12).
- With one snapshot and an injected clock, a window turns Stale as the clock crosses `resets_at` (D13).
- Freshness table, each row, with an injected clock, including `resets_at` passed and a future fetch time.
- Bounded reads: symlink, FIFO, oversize file refused.
- Shape check: a missing field or a wrong type makes the reading "Format not recognized" (D4).
- Dates: 0, 3 and 6 fraction digits, `Z` and numeric offsets parse; another format reads Unknown (D2). A seconds-valued timestamp where milliseconds are expected reads Unknown by the year check (D3).
- Stale exactly when now is past `resets_at` (D6).
- A truncated read followed by a valid one yields the valid reading; two truncated reads yield Unknown (D5).
- A file at the 8 MB cap plus one byte reads "File too large" (D7).
- Catalogue decode rejects an unsafe `accountState` path.
- The snapshot is not taken by `refresh()`.
- Presentation (eng re-run, approved design behavior): "*N*% (meaning not confirmed)" until gate 7 and "*N*% used" after (DR9); "*N*% · fetch time unknown" for a missing, unparsable or future fetch time (DR16); when the caches differ, exactly one orange warning line shows per tool, under the usage lines and in place of the "May be from another sign-in" caption, each usage line's VoiceOver label ends with the warning, and no percentage is presented as current (DR11, DR20); with no A2 text the `harness.accounts.refresh` capability is absent (D19); a missing `fetchedAtMs` keeps both windows and shows "fetch time unknown" rather than "Format not recognized", and each pair of coinciding states (reset passed with fetch unknown, each with differing caches) follows the D22 order (D22). The shared app tests for D17, D18, J1 and DR17 are in the routing spec.

## A3: live usage (not proposed)

Asking the vendor for current usage needs the user's login token. That means reading the keychain or a credential file, which the harness-integrity design lists as an anti-goal, and a network call to a host not in `OnlineVerifier.disclosure`. If it is ever wanted, the safer shape is to have the harness refresh its own cache (A2) and read the result, never to hold the credential in AI Switch.

## Decisions this changes

A DECISIONS.md amendment, dated when the owner accepts it, covering:
- Harness checks may read listed, non-secret account and usage fields from a harness state file, through the same bounded transient parse as routing; identifiers and personal data are used only for the account-match comparison and never retained.
- Quota reading moves from "later work" to A1, limited to cached values; live usage stays out.

## Owner gates

1. Accept A1 and A2 as post-preview work (and the amendment above).
2. Check Codex's non-credential files for a cached plan, by key name only, before deciding whether Codex stays Unknown.
3. Settled by the eng review: a shape check replaces the version gate (D4).
4. Which field values get display names, from which sources (for example, what each `seatTier` value means).
5. Whether a usage summary later appears in Overview or the menu bar.
6. The allowlist of displayed string values (D9) comes only from gate 4's sourced meanings.
7. Before implementation: an owner-run cache lifecycle check on Claude Code. Open its usage view and see whether `fetchedAtMs` changes; use it and see whether a utilization value rises; sign out and see which fields disappear; switch accounts and see whether the two identifiers diverge. Record only sanitized outcomes (changed or not, present or not) in `docs/VALIDATION.md` (D10).

## Evidence (21 Nov 2026, owner's Mac; key names and types only, no values read)

- `~/.claude.json`: mode 0600; already catalogued as a Claude Code extension source (`Harnesses.json:23`), from which the baseline keeps only MCP entries.
- `oauthAccount` keys: `accountCreatedAt`, `accountUuid`, `billingType`, `ccOnboardingFlags`, `claudeCodeTrialDurationDays`, `claudeCodeTrialEndsAt`, `displayName`, `emailAddress`, `fullName`, `hasExtraUsageEnabled`, `organizationName`, `organizationRateLimitTier`, `organizationRole`, `organizationType`, `organizationUuid`, `profileFetchedAt`, `seatTier`, `subscriptionCreatedAt`, `userRateLimitTier`, `workspaceRole`.
- `cachedUsageUtilization`: `fetchedAtMs` (int), `accountUuid` (string), `utilization.five_hour` and `utilization.seven_day` each with `utilization` (int) and `resets_at` (string), dollar fields null; `extra_usage` with booleans; `limits` (list); `spend` (object); and about 25 null codename keys.
- Other top-level keys: `hasAvailableSubscription` (bool), `cachedExtraUsageDisabledReason` (string), `subscriptionNoticeCount`.
- `~/.codex/` contains `auth.json` (credential, not opened) and `config.toml`; no Codex file was searched for plan fields.
- Claude Code 2.1.319 is the version recorded in `THIRD_PARTY_FACTS.md`; that the cache layout matches this exact version is an inference from the same day's install.

## Eng review, 21 Nov 2026 (/plan-eng-review)

Target: this spec, `docs/superpowers/specs/2026-11-21-harness-accounts-design.md` (uncommitted draft on `brand-app`). Decision numbers below (D1 onward) belong to this review, not to the routing review's D1 to D16.

### Scope record

Feature answers: no cuts proposed. Structure: D1 = B, smaller arrangement: `Harness/Accounts.swift` with one public `AccountSnapshot.read`, separate from routing; `Harness/BoundedFile.swift` shared by the route, Ollama model and account readers (answered 21 Nov 2026). Accepted scope: A1 and A2 as written, subject to the remedies below. Pending remedies: G1 to G6.

Scope Challenge result: scope accepted as-is.

### Evidence gathered during the review (formats and ranges as booleans; no values printed)

- `oauthAccount.profileFetchedAt` and `cachedUsageUtilization.fetchedAtMs` both have 13 digits: milliseconds.
- `subscriptionCreatedAt` (27 characters) and `resets_at` (32 characters) are ISO 8601 with fractional seconds; `resets_at` has a numeric offset.
- Live `swift -e`: a default `ISO8601DateFormatter` returns nil for `2026-11-21T10:00:00.123456+00:00`; with `.withFractionalSeconds` it parses 3 and 6 digits but returns nil for a value with no fraction.
- `~/.claude.json`: 258 KB, rewritten during the session; no top-level key records the writing Claude Code version (`lastOnboardingVersion`, `migrationVersion` exist).
- `cachedUsageUtilization.accountUuid` equals `oauthAccount.accountUuid`; usage values are within 0 to 100.
- `ExposureMap.verifiedVersions` gates on the macOS minor version (`ExposureMap.swift:479-484`), which the OS reports reliably; no equivalent writer version exists here.

## Decision ledger

### G1: timestamps with fractional seconds
Finding: 1, CRITICAL, confidence 9/10, spec "Freshness" and the field table (`resets_at`, `subscriptionCreatedAt`). Probe above: the default parser returns nil, so every freshness and reset reading would be Unknown.
Plan baseline: parse dates, unspecified.
Runtime evidence: live parser runs above.
Comparison grid: | G1 | Current: unspecified parser | A: parse with `.withFractionalSeconds`, fall back to without; unparsable reads Unknown; tests for 0, 3 and 6 fraction digits, `Z` and offsets | B: keep |
State: approved
Actual answer: A) Parse both forms (D2, 21 Nov 2026)
Accepted scope: Fractional-seconds parse with plain fallback; Unknown otherwise; tests for 0/3/6 digits, Z, offsets.
History: none

### G2: timestamp units
Finding: 2, INFORMATIONAL, confidence 9/10, spec field table ("`oauthAccount.profileFetchedAt` | int"). 13 digits: milliseconds, though the name doesn't say so.
Plan baseline: unit unstated.
Runtime evidence: digit count above.
Comparison grid: | G2 | Current: unstated | A: the catalogue entry states each timestamp's unit (ms); a value outside 2000-2100 after conversion reads Unknown; test for a seconds-valued input | B: keep |
State: approved
Actual answer: A) State units, check range (D3, 21 Nov 2026)
Accepted scope: Unit per timestamp in the catalogue; year outside 2000-2100 reads Unknown; seconds-input test.
History: none

### G3: no writer version for `verifiedVersions`
Finding: 3, INFORMATIONAL, confidence 8/10, spec "Constraints carried over" ("the reader is gated by `verifiedVersions` per harness"). The file doesn't record which Claude Code version wrote it, and several installed copies can differ.
Plan baseline: version gate.
Runtime evidence: key scan above; `ExposureMap.swift:479-484` gates on the OS version, which is reliable.
Comparison grid: | G3 | Current: per-version gate | A: shape check instead: every listed field present with its expected type, or the whole reading is "Format not recognized"; the observation record names the version seen; owner gate 3 becomes moot | B: keep version gate |
State: approved
Actual answer: A) Shape check (D4, 21 Nov 2026)
Accepted scope: Shape check replaces verifiedVersions (kept); its all-or-nothing scope superseded by H4 (D11).
History: D4 answered A as one whole-reading check; reopened by outside voice H4 because one missing field discarded unrelated readings.

### G4: reading while Claude Code rewrites the file
Finding: 4, INFORMATIONAL, confidence 6/10 (medium, verify), `~/.claude.json` rewritten during the session. Whether Claude Code writes it atomically is unverified; a torn read parses as malformed.
Plan baseline: malformed reads Unknown.
Runtime evidence: mtime changed during the session; write method unknown.
Comparison grid: | G4 | Current: one read | A: on a parse failure, read once more after 200 ms, then Unknown; test with an injected truncated-then-valid reader | B: keep |
State: approved
Actual answer: A) Retry once (D5, 21 Nov 2026)
Accepted scope: Re-read once after 200 ms on parse failure, then Unknown; injected-reader test.
History: none

### G5: the Stale rule
Finding: 5, INFORMATIONAL, confidence 7/10, spec freshness row "Stale | Fetch time older than the window it describes ... or past its `resets_at`". The window-length rule labels a six-day-old seven-day reading as fresh and adds a second, arbitrary threshold; `resets_at` alone is what makes the number wrong.
Plan baseline: two Stale conditions.
Runtime evidence: n/a (proposed behavior).
Comparison grid: | G5 | Current: window length or reset passed | A: Stale only after `resets_at`; otherwise the number shows with its fetch age; tests for both | B: keep |
State: approved
Actual answer: A) Stale only after reset (D6, 21 Nov 2026)
Accepted scope: Stale only past resets_at; fetch age always shown; tests.
History: none

### G6: no numeric read cap
Finding: 6, INFORMATIONAL, confidence 8/10, spec "Bounded reads ... the cap must leave headroom". No number is given; the file is 258 KB today and grows with projects.
Plan baseline: unspecified cap.
Runtime evidence: 258 KB measured.
Comparison grid: | G6 | Current: unspecified | A: 8 MB cap for `~/.claude.json`, past it "File too large" Unknown; test at cap+1 | B: keep |
State: approved
Actual answer: A) 8 MB cap (D7, 21 Nov 2026)
Accepted scope: 8 MB BoundedFile cap for ~/.claude.json; File too large past it; cap+1 test.
History: none

### H1: matching UUIDs don't prove the active account
Finding: outside voice 1, High, reviewer Codex (gpt-6-astra). Both identifiers sit in the same cached file; agreement can describe an obsolete login, and 'From a previous account' assumes an order the comparison can't prove. Plan: "Account match".
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H1 | Current: as amended | A: report 'Usage cache matches / differs from the cached profile', scoped to the file; the active account stays unverified and the caption says so | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D8, 21 Nov 2026)
Accepted scope: Matches/differs-from-cached-profile wording with Active sign-in not verified caption.
History: none

### H2: verbatim string values bypass non-disclosure
Finding: outside voice 2, High, reviewer Codex (gpt-6-astra). A token, email or identifier inside an accepted string field (e.g. `seatTier`) passes the shape check and reaches the UI. Plan: "Field values are shown as the harness wrote them".
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H2 | Current: as amended | A: string fields show only allowlisted, sourced values; anything else reads 'Unrecognized value' and the raw string is not retained; tests put sensitive content inside accepted fields | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D9, 21 Nov 2026)
Accepted scope: Allowlisted sourced string values only; Unrecognized value otherwise, raw string discarded; tests with sensitive content inside fields.
History: none

### H3: the cache lifecycle is unverified
Finding: outside voice 3, High, reviewer Codex (gpt-6-astra). Keys and types don't prove that opening usage in Claude Code refreshes this cache, what refreshes the profile, or that utilization means percent consumed. A2 depends on it. Plan: Evidence section.
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H3 | Current: as amended | A: owner-run lifecycle check before implementation (refresh via usage view, usage change, logout, account switch), recording only sanitized outcomes in VALIDATION.md; A2 text waits for it | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D10, 21 Nov 2026)
Accepted scope: Owner gate 7: cache lifecycle check before implementation, sanitized results in VALIDATION.md; A2 wording waits on it.
History: none

### H4: D4 makes one missing field discard everything
Finding: outside voice 4, Medium, reviewer Codex (gpt-6-astra). A missing subscription date drops valid usage; a missing usage cache drops plan data; conflicts with the account-match Unknown state. Supersedes D4's all-or-nothing rule if applied.
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H4 | Current: as amended | A: shape-check three groups independently (profile fields, identity comparison, each usage window); a failed group reads Format not recognized alone | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D11, 21 Nov 2026)
Accepted scope: Supersedes D4 all-or-nothing: three groups shape-checked independently; tests per group.
History: none

### H5: a FIFO can block open() before fstat
Finding: outside voice 5, Medium, reviewer Codex (gpt-6-astra). O_NOFOLLOW doesn't make opening a FIFO nonblocking; a read-only open waits for a writer before fstat runs. Affects routing's reader too (shared BoundedFile).
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H5 | Current: as amended | A: open with O_NONBLOCK, fstat to require a regular file, then clear O_NONBLOCK and read the capped bytes; test a FIFO with no writer under a deadline; routing spec gets the same note | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D12, 21 Nov 2026)
Accepted scope: BoundedFile opens O_NONBLOCK, fstat regular file, clears O_NONBLOCK, capped read; FIFO test with deadline; routing spec pointer.
History: none

### H6: Stale doesn't update while the view stays open
Finding: outside voice 6, Medium, reviewer Codex (gpt-6-astra). Freshness computed at capture leaves a window unmarked after resets_at passes until the next check.
Plan baseline: the spec as amended by D1 to D7.
Runtime evidence: static read; H5 per POSIX open() semantics for FIFOs (not probed here).
Comparison grid: | H6 | Current: as amended | A: compute Stale and relative ages from the current clock at render, from the same snapshot, without rereading disk; test crossing resets_at with one snapshot | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D13, 21 Nov 2026)
Accepted scope: Clock-derived Stale and ages at render from the stored snapshot; minute redraw while visible; reset-crossing test.
History: none

Approval readiness: PASS. Checked G1 (D2), G2 (D3), G3 (D4, refined by D11), G4 (D5), G5 (D6), G6 (D7), H1 (D8), H2 (D9), H3 (D10), H4 (D11), H5 (D12), H6 (D13); structure D1. Every accepted remedy cites its own answer.

### Design review, 21 Nov 2026 (/plan-design-review)

Outside voices: Codex (gpt-6-astra) and an independent Claude subagent; both flagged per-copy placement, hidden usage, overclaiming labels, missing states and competing times. Decisions shared with the routing spec carry the same numbers there.

| # | Decision | Answer |
| --- | --- | --- |
| DR3 | Placement | Per-tool summary under each tool heading, above copy rows |
| DR4 | Hierarchy | Endpoint, one visible usage line per window, then "Plan and account details" disclosure |
| DR5 | Local AI check scope | Routing spec only |
| DR6 | Endpoint label | Routing spec only ("Endpoint in settings") |
| DR7 | Model files placement | Routing spec only |
| DR8 | Times | One "Readings checked" caption per section; fetch ages only on usage; Check Now help text |
| DR9 | Usage wording | "N% used" after gate 7, absolute reset, plain reset wording, no VoiceOver chatter |
| DR10 | States | States table with set wording |
| DR11 | Account match | "May be from another sign-in" caption; orange warning only when caches differ; technical comparison in disclosure |
| DR12 | Local AI components | Routing spec only |
| DR13 | Accessibility | Combined VoiceOver labels, symbol plus words, wrapping, quiet redraw; VoiceOver and text-size owner pass |
| DR14 | Cross-section link | DESIGN.md focus target with Back link and VoiceOver heading focus (re-run, recommended option per owner instruction) |
| DR15 | In progress and done | "Checking…" disabled with ProgressView; readings stay; no success message (re-run) |
| DR16 | Unknown fetch time | "N% · fetch time unknown", never "used" or current (accounts; re-run) |
| DR17 | Command-R | User-initiated Refresh re-reads the snapshot when either view is on screen; periodic refresh never does (re-run) |
| DR18 | Narrow widths | Usage line wraps as one sentence; ViewThatFits on the Check Again row (re-run) |
| DR19 | Remote-host sentence | "Requests may leave this Mac.", refining D21 (routing spec; design re-check after the eng re-run) |
| DR20 | Differing-caches warning placement | One warning line per tool under the usage lines, replacing the caption; VoiceOver label on each usage line (design re-check) |

## Review body

### NOT in scope
- Live usage from vendor servers (A3): needs the user's credential.
- Codex and other harnesses: no non-credential cache sourced yet (owner gate 2).
- Spend and billing amounts: null today, and a separate privacy call.
- Overview or menu-bar summaries (owner gate 5).

### What already exists
- `HarnessCatalogue.decode` / `isSafePattern`: new `accountState` paths join it.
- Routing's approved bounded-read rules (its D15): turned into the shared `BoundedFile` (D1) and hardened against FIFOs (D12) for both features.
- `ExposureMap.verifiedVersions`: considered and not reused; there is no writer version to check (D4).
- `AppModel.checkHarnesses`: snapshot timing rides on it, as in routing D4.

### Failure modes
| Path | Realistic failure | Handling | Test | Visible? |
| --- | --- | --- | --- | --- |
| Date parsing | microsecond timestamps | two-format parse (D2) | yes | yes |
| Reader | torn read during rewrite | retry once (D5) | yes | Unknown after retry |
| Reader | FIFO planted at the path | nonblocking open refused (D12) | yes | Unknown |
| Shape | Claude Code changes a field | per-group Format not recognized (D11) | yes | yes |
| Values | unexpected text in a plan field | allowlist (D9) | yes | Unrecognized value |
| Identity | caches from different logins | differs-from-profile label (D8) | yes | yes |
| Freshness | reset passes with view open | clock-derived Stale (D13) | yes | yes |
| Premise | opening usage doesn't refresh the cache | owner gate 7 before build (D10) | owner check | n/a |
No critical gaps.

### Worktree parallelization
| Step | Modules touched | Depends on |
| --- | --- | --- |
| T1 lifecycle check | none (owner) | — |
| T2 sources and amendment | docs/ | — |
| T3 BoundedFile | Sources/AISwitchCore/Harness | — |
| T4 AccountSnapshot | Sources/AISwitchCore/Harness, Resources | T1, T2, T3 |
| T5 tests | Tests/AISwitchCoreTests | T4 interface |
| T6 app wiring | Sources/AISwitch | T4 interface |
Lane A: T3 → T4 → T5. Lane B: T1 + T2 (owner and docs, independent). After T4's interface: T6 beside T5. Conflict flag: T3 is shared with routing's implementation; whichever feature builds first owns it.

## Implementation Tasks
Synthesized from this review's findings. Each task derives from a specific finding above. Run with Claude Code or Codex; checkbox as you ship.

- [ ] **T1 (P1, human: ~15min owner)** — verification — Cache lifecycle check; sanitized outcomes in docs/VALIDATION.md
  - Surfaced by: outside voice H3 (D10)
  - Files: docs/VALIDATION.md
  - Verify: four outcomes recorded (refresh, usage change, sign-out, account switch)
- [x] **T2 (P1, human: ~2h / CC: ~15min)** — docs — Observation record and allowlist sources in THIRD_PARTY_FACTS.md; DECISIONS amendment draft
  - Surfaced by: H2 (D9); owner gates 1 and 4
  - Files: docs/THIRD_PARTY_FACTS.md, docs/DECISIONS.md
  - Verify: each displayed value cites a source
- [x] **T3 (P1, human: ~2h / CC: ~15min)** — core — Shared `BoundedFile` (O_NOFOLLOW|O_NONBLOCK, fstat, cap)
  - Surfaced by: D1, G6 (D7), H5 (D12)
  - Files: Sources/AISwitchCore/Harness/BoundedFile.swift
  - Verify: FIFO, symlink and cap+1 tests pass under a deadline
- [x] **T4 (P1, human: ~1d / CC: ~40min)** — core — `AccountSnapshot`: groups, dates, units, allowlist, identity comparison, retry
  - Surfaced by: G1 to G5, H1, H2, H4
  - Files: Sources/AISwitchCore/Harness/Accounts.swift, Sources/AISwitchCore/Resources/Harnesses.json, Sources/AISwitchCore/Harness/HarnessCatalogue.swift
  - Verify: `swift test --filter AccountTests`
- [x] **T5 (P1, human: ~1d / CC: ~30min)** — tests — Account tests per the test plan
  - Surfaced by: Test review
  - Files: Tests/AISwitchCoreTests
  - Verify: `swift test`
- [x] **T6 (P2, human: ~4h / CC: ~25min)** — app — Per-tool summary (usage lines, details disclosure), states table, clock-derived freshness, accessibility, export states, capabilities, DESIGN.md "Harnesses" paragraph
  - Surfaced by: H6 (D13), export assertion, design review DR3, DR4, DR8 to DR11, DR13 to DR18; eng re-run J1, D17, D18, D19, D22; design re-check DR20
  - Files: Sources/AISwitch/HarnessViews.swift, Sources/AISwitch/AppModel.swift, Sources/AISwitchCore/Capabilities.swift, docs/DESIGN.md, Tests/AISwitchTests
  - Verify: `swift test`; packaged-app check across a reset; VoiceOver and largest-text pass

### Unresolved decisions
None in this review.

### Completion summary
- Step 0: Scope Challenge — scope accepted as-is (smaller arrangement, D1)
- Reality rows: 7/7 applicable rows emitted, 2 unverified premises (labelled in the spec)
- Architecture Review: 2 issues found (G3, G4)
- Code Quality Review: 3 issues found (G1, G2, G5)
- Test Review: diagram produced, 0 gaps beyond the findings
- Performance Review: 1 issue found (G6)
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 items proposed (no TODOS.md; deferrals tracked in IMPLEMENTATION_PLAN.md)
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review
- Outside voice: Codex (gpt-6-astra), completed, 6 findings, all applied (D8 to D13)
- Parallelization: 2 lanes, 1 parallel / 1 sequential
- Lake Score: 3/5 (D2, D3, D7 picked a 10/10 option)

Suppressed findings: none.

## Eng review re-run, 21 Nov 2026 (/plan-eng-review)

Target: this spec and the routing spec as amended through DR18, plus their `docs/IMPLEMENTATION_PLAN.md` entries. The scope record, findings J1 to J8, reality rows and the shared records J2 (D17) and J3 (D18) are in [the routing spec's re-run section](2026-11-21-local-inference-routing-design.md#eng-review-re-run-21-nov-2026-plan-eng-review). Both shared answers apply here: the accounts snapshot reads off the main actor, one read at a time (D17), and Harnesses' caption shows the older of the two snapshot times (D18). The record below concerns this spec only.

## Decision ledger (re-run)

### J7: a Guidance capability with nothing behind it
Finding: 6, INFORMATIONAL, confidence 7/10, this spec "Capabilities" (`harness.accounts.refresh`, "Refresh a harness's usage", Guidance) against "Guidance (A2)" ("until it shows which action rewrites the cache, A2 says nothing about refreshing (D10)"); reviewer Claude.
Plan baseline: both capabilities listed unconditionally; A2 text waits on owner gate 7 (D10).
Runtime evidence: `Capabilities.swift` lists each capability with a destination, and `WorkspaceNavigation.swift:70` gives an unmapped one the action "Open \(destination)"; a listed Guidance capability with no guidance would open Harnesses on nothing.
Comparison grid:
| Choice | Current | A | B |
| --- | --- | --- | --- |
| J7 `harness.accounts.refresh` listing | always listed | listed only when A2 has sourced text for at least one harness; if gate 7 finds no refreshing action, the capability and A2 are left out; test | always listed |
| D10 A2 wording waits on gate 7 | approved | unchanged | unchanged |
| `harness.accounts` (Observation) | listed | unchanged | unchanged |
| J9 | pending | pending | pending |
Question D19:
D19 — Listing "Refresh a harness's usage" before there is anything to say
Project/branch/task: brand-app, eng re-run of the accounts spec after design decisions DR3 to DR18.
ELI10: AI Switch lists each thing it can do, and each listed item opens the place where it lives. The accounts spec lists "Refresh a harness's usage" as guidance, but also says that guidance stays empty until your lifecycle check (owner gate 7) shows what actually makes Claude Code refresh its cache. If the check finds nothing, the listing points at guidance that never exists.
Stakes if we pick wrong: the capability list promises refresh guidance and opens Harnesses on nothing.
Recommendation: A because a capability should exist only when its content does, and the condition costs one check plus a test.
Completeness: A=10/10, B=6/10
Pros / cons:
A) List only with guidance (recommended)
  ✅ Discover never offers guidance AI Switch can't give, whatever gate 7 finds
  ✅ If gate 7 finds a refreshing action, the capability appears with its text, unchanged otherwise
  ❌ One more condition to test in the capability list (human ~30min / CC ~5min)
B) Always list it
  ✅ The capability list stays static and simpler to read in code
  ❌ Before gate 7 or if it finds nothing, the item opens Harnesses on no guidance
  ❌ Contradicts the "claims need evidence" posture the rest of the spec keeps
Net: a tiny condition that keeps the capability list honest versus a static list that can promise nothing.
Header: Refresh listing
Options:
A) List only with guidance (recommended)
`harness.accounts.refresh` is listed only when A2 has sourced text for at least one harness; if owner gate 7 finds no action that refreshes the cache, the capability and A2 are both left out. Test: with no A2 text, the capability is absent. Human ~30min / CC ~5min. No new risk.
B) Always list it
Keep both capabilities listed unconditionally, as written. No effort. Risk: a listed Guidance item with no guidance behind it until gate 7, or forever if the check finds nothing.

State: approved
Actual answer: A) List only with guidance (D19, 21 Nov 2026)
Accepted scope: `harness.accounts.refresh` is listed only when A2 has sourced text for at least one harness; if owner gate 7 finds no action that refreshes the cache, the capability and A2 are both left out. Test: with no A2 text, the capability is absent.
History: none

### K4: fetch time inside the shape check, and which state wins
Finding: outside voice K4, Medium, confidence 9/10, this spec "Constraints carried over" ("A group with a missing field or a wrong type reads "Format not recognized" on its own") and DR16 ("When the fetch time is missing, unparsable or in the future, the usage line reads "*Window*: *N*% · fetch time unknown""); reviewer Codex (gpt-6-astra), verified by Claude. The shared routing re-run section lists Codex's other findings.
Plan baseline: D11 per-group shape checks; DR16 wording; DR9 reset wording; DR11 differing-caches warning. No rule says whether `cachedUsageUtilization.fetchedAtMs` belongs to a window's shape, or which text shows when states coincide.
Runtime evidence: static read; `fetchedAtMs` is one shared field for both windows (field table above).
Comparison grid:
| Choice | Current | A | B | C | D |
| --- | --- | --- | --- | --- | --- |
| K4 fetch time in window shape | undefined | not part of a window's shape: a window is valid with an int utilization and a parsable `resets_at`; a missing, unparsable or future `fetchedAtMs` gives DR16's line | undefined | undefined until a bounded check (30 min) of real cache files; then ask again | undefined; proposal left open |
| K4 precedence | undefined | reset passed ("Window reset since… (was *N*%)") over fetch time unknown over the normal line; DR11's differing-caches warning shows with any of them and the percentage is never presented as current; tests for each pair | undefined | undefined | undefined |
| D11, DR9, DR11, DR16 | approved | unchanged | unchanged | unchanged | unchanged |
Question D22:
D22 — When the fetch time is missing, does the usage line still show?
Project/branch/task: brand-app, eng re-run outside voice on the accounts spec's usage-line rules (D11 vs DR16).
ELI10: Two approved rules disagree. One says a usage window with any missing piece shows "Format not recognized" instead of a number. The other says a window whose fetch time is missing still shows its number, as "42% · fetch time unknown." The fetch time is one field shared by both windows, so a builder can follow either rule and both pass the listed tests. The spec also never says what to show when a reset has passed, the fetch time is unknown and the two caches disagree all at once.
Stakes if we pick wrong: two builders produce different screens for the same file, and one of them hides usage the design said to show.
Recommendation: A because it keeps both approved rules true by scoping them, and fixes one order for coinciding states, with a test per pair.
Note: options differ in kind, not coverage — no completeness score.
Pros / cons:
A) Apply this change (recommended)
  ✅ DR16's line shows exactly when the design said, and D11 still catches a broken window
  ✅ One stated order for coinciding states, with a test for each pair, so builds can't diverge
  ❌ Spec text and three or four more presentation tests (human ~1h / CC ~10min)
B) Keep this row's current value
  ✅ No spec change; both rules stay as written
  ❌ Builders can pick either reading and both pass the tests as listed
C) Investigate before choosing
  ✅ Checks real cache files for how often the fetch time is actually missing before choosing
  ❌ 30 minutes bounded, then asks again; approves no change meanwhile
D) Defer this proposed change only
  ✅ Leaves D11 and DR16 as written and the proposal open for the build
  ❌ The conflict reaches the builder unresolved
Net: a scoped rule with a fixed order and tests versus two rules a builder must choose between.
Header: Fetch time rule
Options:
A) Apply this change (recommended)
The fetch time is not part of a window's shape: a window is valid with an int utilization and a parsable `resets_at`, and a missing, unparsable or future `fetchedAtMs` gives "*N*% · fetch time unknown". Order: a passed reset shows "Window reset since… (was *N*%)" first, then fetch time unknown, then the normal line; the differing-caches warning shows with any of them and the percentage is never presented as current. Tests for each pair. Human ~1h / CC ~10min.
B) Keep this row's current value
Leave D11 and DR16 as written, with no rule for the shared fetch time or for coinciding states. No effort. Risk: divergent builds.
C) Investigate before choosing
Spend at most 30 minutes reading real cache files (key names and types only) for when the fetch time is absent; the rules stay unchanged until a second answer. Approves no change.
D) Defer this proposed change only
Leave the conflict open for the builder; no other choice changes.

State: approved
Actual answer: A) Apply this change (D22, 21 Nov 2026)
Accepted scope: The fetch time is not part of a window's shape: a window is valid with an int utilization and a parsable `resets_at`, and a missing, unparsable or future `fetchedAtMs` gives "*N*% · fetch time unknown". Order: a passed reset shows "Window reset since… (was *N*%)" first, then fetch time unknown, then the normal line; the differing-caches warning shows with any of them and the percentage is never presented as current. Tests for each pair.
History: none

Approval readiness (re-run, this spec): PASS. Checked J7 (D19) and K4 (D22); shared J2 (D17) and J3 (D18) are recorded in the routing spec. J1 and J5 are required work or factual corrections under DR10 and DR11.

### Review body (re-run)

The full re-run body (Sections 1 to 4, test diagram, outside voice, parallelization, completion summary) is in the routing spec's re-run section, since most findings are shared. For this spec: J5 corrected the account-match test caption; J7 (D19) conditions the refresh-guidance capability; K4 (D22) takes the shared fetch time out of a window's shape and sets the order for coinciding states; T6 is amended with J1, D17, D18, D19 and D22. Unresolved decisions: none. Suppressed findings: none.

## Design Review Completion Summary

Design re-check, 22 Nov 2026 (`/plan-design-review`), after the eng re-run's D21 and D22. Focus agreed with the owner: the endpoint wording and the coinciding usage states, with quick confirmation of the other passes. Mockups: none (the designer still has no OpenAI key; 0 of 3 saved). Outside voices: declined by the owner. One question per issue: DR19 and DR20.

```
  +====================================================================+
  |         DESIGN PLAN REVIEW — COMPLETION SUMMARY                    |
  +====================================================================+
  | System Audit         | DESIGN.md present (Operate surface); UI     |
  |                      | scope: Harnesses per-tool summary, Local AI |
  | Step 0               | 8/10; focus D21 wording, D22 coinciding     |
  |                      | states, missing state rows                  |
  | Pass 1  (Info Arch)  | 8/10 → 10/10 after fixes (DR19)             |
  | Pass 2  (States)     | 8/10 → 10/10 (DR16/D22 rows recorded)       |
  | Pass 3  (Journey)    | 9/10 → 9/10 (no mockups)                    |
  | Pass 4  (AI Slop)    | 9/10 → 9/10 (no hard rejections)            |
  | Pass 5  (Design Sys) | 10/10 → 10/10 (no new components)           |
  | Pass 6  (Responsive) | 8/10 → 9/10 after fixes (DR20; VoiceOver    |
  |                      | pass happens on the built app)              |
  | Pass 7  (Decisions)  | 2 resolved, 0 deferred                      |
  +--------------------------------------------------------------------+
  | NOT in scope         | written (3 items)                           |
  | What already exists  | written                                     |
  | TODOS.md updates     | 0 items proposed                            |
  | Approved Mockups     | 0 generated, 0 approved                     |
  | Decisions made       | 2 added to plan (DR19, DR20)                |
  | Decisions deferred   | 0                                           |
  | Overall design score | 8/10 → 9/10                                 |
  +====================================================================+
```

**NOT in scope (design):** a usage summary on Overview or in the menu bar (later, once readings prove stable); a Privacy row for "All interfaces" servers (routing D1); visual mockups (designer unavailable; the owner can run `design setup` and `/design-shotgun`).

**What already exists:** `EvidenceValue` rows, caption lines, semantic `.orange` with `exclamationmark.triangle`, combined VoiceOver labels (DR13), `DisclosureGroup`, `ViewThatFits` action rows (DESIGN.md).

**Implementation tasks:** routing T4 carries DR19; accounts T6 carries DR20. No new tasks.

**Earlier design runs:** first run 4/10 → 8/10 (DR3 to DR13); re-run 7/10 → 9/10 (DR14 to DR18).

### Unresolved Decisions
None.

## GSTACK REVIEW REPORT

| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` | Scope & strategy | 0 | — | — |
| Outside Review | Codex, default-on step of `/plan-eng-review` | Independent 2nd opinion | 2 | completed | re-run: 5 findings shared with the routing spec, K4 decided here (D22); first run: 6 findings, all applied |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 2 | issues_open | 9 issues, 0 critical gaps (eng re-run; all resolved, D17 to D22) |
| Design Review | `/plan-design-review` | UI/UX gaps | 3 | clean | score: 8/10 → 9/10, 2 decisions (re-check after the eng re-run; earlier runs 4 → 8 and 7 → 9) |
| DX Review | `/plan-devex-review` | Developer experience gaps | 0 | — | — |

- **OUTSIDE COVERAGE:** eng phase: codex (gpt-6-astra), completed on both eng runs. Design phase: this re-check skipped outside voices at the owner's choice; the first design run had Codex and a Claude subagent.
- **VERDICT:** Design Review CLEAR (PLAN). Eng Review ISSUES OPEN by its status rule (findings resolved, 0 unresolved, 0 critical gaps); eng review required.

NO UNRESOLVED DECISIONS

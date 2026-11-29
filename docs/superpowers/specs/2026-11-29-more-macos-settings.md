# More macOS settings on the exposure map (0.8)

Status: implemented on `feat/0.8-more-settings`; not yet integrated, released, or checked on the owner's Mac.
Scope: the owner's 2026-11-29 decision, item 3 ("new read-only readers with sourced evidence; a new writable control only for a documented preference with readback and the Siri recovery pattern"). Evidence and candidate list: `docs/EXPOSURE_MAP.md`, "Privacy restriction keys" and "Candidates not built".

## What was evaluated

The build ran offline (no network beyond SwiftPM resolution) and did not read the owner's preferences, so a candidate could become a reader only from evidence already in the repository or from macOS's own shipped files.

- **Twelve Apple Intelligence restriction keys** (Writing Tools, Image Playground, Genmoji, Mail and Safari summaries, Notes transcription, and others): already read since build 10, cited from apple/device-management commit `09f249a`. Nothing to add.
- **More `com.apple.applicationaccess` keys:** the macOS 27.2.1 restrictions handler (`ManagedClient.app/…/RestrictionsPlugin`) contains five more AI- or privacy-relevant keys. Built as one new reader (below).
- **Siri suggestions in search, Share Mac Analytics, Siri AI enabled, per-app App Access, Safari/Mail summaries as user settings:** no documented or observed source on macOS 27. Not built; listed as open gates.
- **Writable control:** no candidate is a documented preference with readback. Siri stays the only OS write. No new journaled mutation.
- **Pane links:** none could be verified; the new row uses the existing Device Management path text and opens System Settings at its default page.

## Behavior

One reader, `ExposureReaderID.privacyRestrictions`, row "Privacy restrictions set by a profile", in the Apple features section after the RemoveMacAI marker.

| Key | Counts when forced to | Label |
|---|---|---|
| `allowDictation` | `false` | Dictation |
| `forceOnDeviceOnlyDictation` | `true` | Dictation on this Mac only |
| `allowSiriServerLogging` | `false` | Siri server logging |
| `allowDiagnosticSubmission` | `false` | Diagnostics sharing |
| `allowSpotlightInternetResults` | `false` | Spotlight internet results |

- Value: "None" when nothing is forced in a restricting direction; the labels joined in table order; "Unknown" when any forced value is not a Boolean (fail closed, so a partial list never looks complete).
- Unforced values are never counted and never type-checked: a user's own value is not a profile restriction.
- Provenance: "Set by a profile" when a restriction is found, Observed for None, Unknown for Unknown. Overview shows the row only when something is found or Unknown; Privacy (Device Management group) always shows it.
- Not counted in the On/Off summary line (it is a list, like the twelve-key row).
- Effect is not claimed: the labels follow the key names, and the existing "Effect on macOS 27 isn't verified" caveat applies.

## Safety boundaries

- Read-only: `CFPreferencesAppSynchronize`, `CFPreferencesCopyAppValue`, `CFPreferencesAppValueIsForced` on `com.apple.applicationaccess`, the domain the app already reads. No write, no profile install, no elevation, no subprocess.
- No new file is read. No container, Full Disk Access, or TCC-protected store is touched.

## Data kept

- `ExposureState.privacyRestrictions: [String]?` in memory (default `[]`; a decoded state that lacks the key is `nil`, Unknown).
- The row's label and value enter the exposure baseline only on Mark as Reviewed, like every observed row; the reader ID `privacyRestrictions` enters the baseline's `readers` set. No other persisted data changes.
- Baseline compatibility: version 1 and earlier version 2 baselines lack the reader, so the row is uncompared (never reported as "added") until the next review. No label was renamed, so `renamedLabels` is unchanged.

## Evidence-gated (open)

1. Cite each key's entry in Apple's published schema (supported macOS versions, deprecation) and drop any key not listed for macOS.
2. Check on a Mac with a test profile that forcing each key reads as described, then record it in VALIDATION.md and decide whether `verifiedVersions` covers it.
3. Candidates in `docs/EXPOSURE_MAP.md` "Candidates not built": Siri AI enabled, Siri Suggestions in search, Share Mac Analytics, declarative Intelligence settings, more pane links, and any second writable control.

## Tests

`Tests/AISwitchCoreTests/PrivacyRestrictionsTests.swift` (8 tests): forced-false `allow…` keys only; forced-true `force…` key only; non-Boolean forced value → Unknown; key list disjoint from the twelve; None / list / Unknown row values and section; pane, source, no link, not summarized, not a v1 label; default and decode of an older state; an earlier review never reports the reader as a change, and after review it compares and reports Unknown as "could no longer be read". Updated: `ExposureMapTests.testV1BaselineLoadsAsV2WithNoBuildAndNoSuppression`, `PerspectiveTests` (provenance and the uncompared-label list after an upgrade).

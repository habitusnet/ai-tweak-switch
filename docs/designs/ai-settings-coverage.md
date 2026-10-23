# AI-settings coverage table (build 12 inventory spike)

Status: **approved by the owner on 2026-10-23 (OV7)**, with all three candidates (rows 4, 5 and 6) included in build 12.
Row 4 still ships only after the owner flips the Siri AI toggle and `isEnabled` follows it; until then it stays out.

Probed 2026-10-23 on macOS 27.0.1 (26A434), read-only, plain user preferences under
`~/Library/Preferences` only. App containers and group containers were deliberately not read: doing so can
trigger a TCC prompt, and the app must never read them either.

| # | Setting | Pane | Source | Readable? | Proposal |
|---|---------|------|--------|-----------|----------|
| 1 | Apple Intelligence | Apple Intelligence & Siri | `CloudSubscriptionFeatures.optIn` | Yes, undocumented; `nil` stays Unknown | Existing row |
| 2 | Siri | Apple Intelligence & Siri | `assistant.support` `Assistant Enabled` | Yes | Existing row (only writable setting) |
| 3 | Siri AI beta enrollment | Apple Intelligence & Siri | `CloudSubscriptionFeatures.waitlist` | Yes | Existing row |
| 4 | Siri AI enabled (candidate) | Apple Intelligence & Siri | `siri.generativeassistantsettings` `isEnabled` (only key; reads `true`) | Readable; **meaning unverified** | Add only after the owner flips the Siri AI toggle and the value follows it; otherwise leave out |
| 5 | Dictation | Keyboard | `assistant.support` `Dictation Enabled` | Yes | Candidate Observation row |
| 6 | Improve Siri & Dictation | Privacy & Security › Analytics & Improvements | `assistant.support` `Siri Data Sharing Opt-In Status` (integer, reads `2`) | Readable; code meanings undocumented | Candidate row showing the raw status as observed; no On/Off mapping until verified |
| 7 | Outside providers (ChatGPT, others) | Apple Intelligence & Siri › Extensions | `generativepartnerservicesettings` | Yes | Existing row |
| 8 | Apps hidden from Siri suggestions | Siri | `com.apple.suggestions` | Yes | Existing row |
| 9 | Siri data reach | — | Installed ExtensionKit extensions | Installation only, not permission | Existing row |
| 10 | 12 profile restrictions | Device management profile | `applicationaccess`, forced values only | Yes, forced-to-false only | Existing; declarative Intelligence settings not observable |
| 11 | Notification summaries | Notifications | Not in user preferences (`ncprefs` absent) | No | Needs checking (guided review) |
| 12 | Mail summaries, smart replies | Mail › Settings | Mail container | No (container) | Needs checking |
| 13 | Safari summaries | Safari › Settings | Safari container | No (container) | Needs checking |
| 14 | Writing Tools | — | Only `DidShowEducation` found | No setting found | Needs checking |
| 15 | Image Playground, Genmoji | — | `imageplaygroundd` holds scheduling state only | No setting found | Needs checking |
| 16 | Apple Intelligence Report | Privacy & Security | `appleintelligencereporting` holds timestamps only | No setting found | Needs checking |
| — | `generativesearch` `FeatureEnablementTracker.ready.mail` | — | Readiness tracker | Not a user setting | Leave out |
| — | `generativeexperiences.corefollowup`, `GenerativeFunctions.*`, `siri.ODDI.*`, analytics domains | — | Timestamps, counters, metrics | Not user settings | Leave out |

"Needs checking" rows are `needsUserCheck` readers (R15): excluded from observations and the baseline, answered
in the guided sheet, and promoted to a new reader ID if a readable source turns up later.

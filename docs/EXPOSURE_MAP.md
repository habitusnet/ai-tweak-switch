# Exposure Map and "What Changed" — Brief (0.4)

Confirmed by the owner on 2026-10-15 through an Impeccable shape session that followed the 0.3.2 workspace critique. This brief sets direction; it does not claim implementation or validation.

## Job and audience

Operate surface with two perspectives:

- **Standard** (default): everyday Mac users who want to know what AI on this Mac can reach and limit it.
- **Advanced**: technical users reclaiming the Mac for their work: performance, helper processes, and local AI.

## Outcome and proof

In Standard, Overview answers on one screen: what AI is active, what it can reach, and what changed since the last review. Every item is labelled observed, keeps Unknown as Unknown, and names the pane where it changes. Only verified links open a pane directly (on macOS 27.0.1, Apple Intelligence & Siri); any other opens System Settings and its path text names the pane, because opening an unknown pane fails silently (amended 2026-10-23 for build 12, plan decision 2A). Changes stay listed until the user chooses **Mark as Reviewed**.

## Direction

The native design system in `DESIGN.md` is unchanged. A segmented **Standard | Advanced** control sits at the top of the sidebar and in the View menu, and is remembered. Standard shows Overview (exposure map and What changed), Privacy, and History. Advanced adds Discover and Local AI, and shows process tables, memory details, and helper reclamation in Overview.

## Exposure map sources

| Item | Source | Status (2026-10-15, macOS 27.0.1) |
|---|---|---|
| Apple Intelligence opt-in | `com.apple.CloudSubscriptionFeatures.optIn` | Shipped |
| Siri enabled | `com.apple.assistant.support` | Shipped |
| Siri AI (Beta) enrollment | `com.apple.CloudSubscriptionFeatures.waitlist` → `waitlistResults`, feature `ai.enhanced-siri`, status `notYetQueued` | Observed on owner's Mac |
| Siri AI app present / running | `/System/Applications/Siri AI.app` (`com.apple.campo` 1.0); process observed | Observed |
| Outside AI providers (ChatGPT extension) | `com.apple.generativepartnerservicesettings` provider and selection keys | Keys observed; values to confirm |
| Apps hidden from Siri suggestions | `com.apple.suggestions` → `AppCanShowSiriSuggestionsBlacklist` | Readable (empty on owner's Mac) |
| Features blocked by a configuration profile | `com.apple.applicationaccess` restriction keys, counted only when forced to `false` | Shipped (documented keys; none forced on owner's Mac) |
| Per-app App Access and data categories | Unknown store | Research spike |
| Privacy restrictions set by a profile (0.8) | `com.apple.applicationaccess` → `allowDictation`, `forceOnDeviceOnlyDictation`, `allowDiagnosticSubmission`, `allowSpotlightInternetResults`, counted only when forced in their restricting direction | Implemented in 0.8; each key cited in Apple's schema (dictation keys deprecated in 26.4) and present in macOS 27.2.1's restrictions handler (see "Privacy restriction keys") |
| Siri data-sharing opt-in history | `com.apple.assistant.backedup` → `SiriDataSharingOpt-InStatusHistory` | Key observed; meaning to confirm |
| Deep links to Siri, App Access, Apple Intelligence panes | `x-apple.systempreferences` URLs | To verify on macOS 27 |

All of these sources are undocumented unless stated otherwise and may change with macOS updates.

## Research spike findings (2026-10-15, macOS 27.0.1, owner's Mac)

- **Siri AI (Beta):** `/System/Applications/Siri AI.app` (`com.apple.campo` 1.0) is installed and its process runs; it is already counted under Apple Intelligence helpers. Enrollment is a JSON array in the `waitlistResults` data value: feature `ai.enhanced-siri`, status `notYetQueued`. The record also contains account identifiers, so a reader must keep only feature IDs and status.
- **Outside providers:** `com.apple.generativepartnerservicesettings`:
  - `selectedLLMId` = `com.apple.openai.chatgpt`.
  - `externalProviders` (binary plist) lists ChatGPT (`com.openai.chat`) with features `writingTools`, `imagePlayground`, `visualIntelligence`, `systemAssistant`, and `shortcuts`.
  - `siriExtensionProvidersMetricsSnapshot` reports ChatGPT installed but not enabled. It is a metrics snapshot that may lag the live setting, so check it against System Settings before relying on it.
- **Data reach:** Apple's Siri App Intents extensions in `/System/Library/ExtensionKit/Extensions` cover Messages, Phone, Photos, Notifications, Notebook, Video, Geo, and playback. They are installed system capabilities, not per-user grants.
- **Per-app App Access:** with the owner, Chess → "Learn from this App" was turned off. Two fingerprints of 570 user preference files beforehand were identical. After the change, only background domains (BezelServices, knowledge-agent, Siri metrics, Spotlight pipeline, xpc activity) changed; Chess appears in no readable preference domain. `com.apple.suggestions` reports `spToLearnMigrationPerformed`, which suggests the setting moved out of preferences. Candidate stores all exist but return "Operation not permitted" without Full Disk Access: `~/Library/Suggestions`, `~/Library/IntelligencePlatform`, `~/Library/Biome`, `~/Library/DuetExpertCenter`, `~/Library/Application Support/Knowledge`, `~/Library/Trial`. **Conclusion:** per-app App Access state is not readable by an unprivileged app. Showing it would require Full Disk Access, and identifying the exact store is a further spike under that permission.
- **Deep link:** the Siri settings extension identifier is `com.apple.Siri-Settings.extension`. Pane-level links for App Access are unverified.

## Configuration profile restrictions (2026-10-15)

Prompted by [RemoveMacAI](https://github.com/omlahore/RemoveMacAI), which blocks Apple Intelligence features with a configuration profile and deletes models through the private UnifiedAssetFramework. AI Switch adopts only the read side.

- **Keys:** `allowAssistant`, `allowExternalIntelligenceIntegrations`, `allowExternalIntelligenceIntegrationsSignIn`, `allowWritingTools`, `allowGenmoji`, `allowImagePlayground`, `allowMailSummary`, `allowMailSmartReplies`, `allowSafariSummary`, `allowNotesTranscription`, `allowNotesTranscriptionSummary`, and `allowAppleIntelligenceReport` in `com.apple.applicationaccess`. All twelve appear in Apple's published schema ([apple/device-management](https://github.com/apple/device-management), commit `09f249a`, 2026-09-17) with macOS support, and all are **deprecated since macOS 26.4**, not removed.
- **Successor:** the declarative configuration `com.apple.configuration.intelligence.settings` (macOS 26.4+) needs supervised enrollment. Whether its state is readable through preferences is unknown, so the map says that device-management settings may not appear.
- **Reading:** a feature counts as blocked only when `CFPreferencesAppValueIsForced` is true and the value is `false`. Unmanaged or allowed values are not blocks.
- **Owner's Mac (macOS 27.0.1):** every key reads unset and unforced, and RemoveMacAI's marker domain `io.github.omlahore.removemacai` is absent. That the deprecated keys still take effect on macOS 27 is inferred from RemoveMacAI's documentation and was not tested here.
- **Not adopted:** model deletion through the private framework, writing the download-server override, and any profile installation.
- **Detection only (build 12):** a forced `DownloadServerBaseURLOverride-<asset type>` key in `com.apple.MobileAsset` reads as "Download server set by a profile", and a forced `installed = true` in RemoveMacAI's own `io.github.omlahore.removemacai` domain reads as "RemoveMacAI marker found". Both keys come from RemoveMacAI's `Profile.swift` (commit `a5cee3a`, read 2026-10-23). Override keys are derived from the asset folders on disk, and only whether a key is forced is read, never its value. The marker names the tool's profile; it doesn't prove who installed it. Neither was forced on the owner's Mac on 2026-10-23.

## Privacy restriction keys (0.8, 2026-11-29)

Scope: the owner's 2026-11-29 decision, item 3 (new read-only readers with sourced evidence). Spec: `docs/superpowers/specs/2026-11-29-more-macos-settings.md`.

- **Reader:** `privacyRestrictions` ("Privacy restrictions set by a profile"), in Apple features next to the twelve Apple Intelligence keys, pane Device Management, no direct link. It is kept apart from `profileRestrictions` so the two key lists and their evidence stay separate.
- **Keys and direction:** `allowDictation` → "Dictation", `allowDiagnosticSubmission` → "Diagnostics sharing", and `allowSpotlightInternetResults` → "Siri Suggestions in Spotlight" (Apple's title: "Allow Siri suggestions") count when forced to `false`; `forceOnDeviceOnlyDictation` → "Dictation on this Mac only" counts when forced to `true`. Labels follow Apple's titles; they claim no effect.
- **Reading:** same rule as the twelve keys. Only `CFPreferencesAppValueIsForced` values count; a forced value that isn't a Boolean makes the whole reading Unknown; nothing forced reads None.
- **Evidence:** each key string is present in `/System/Library/CoreServices/ManagedClient.app/Contents/PlugIns/RestrictionsPlugin.profileDomainPlugin` on macOS 27.2.1 (26B131), checked with `strings` on 2026-11-29; all twelve existing keys appear there too. That shows macOS's restrictions handler knows the keys. It does not show what each one does on macOS 27, Apple's published schema (github.com/apple/device-management, branch `release`, `mdm/profiles/com.apple.applicationaccess.yaml`, read 2026-11-29) lists each key for macOS: `allowDictation` (macOS 10.13, deprecated 26.4), `forceOnDeviceOnlyDictation` (14.0, deprecated 26.4; Apple points to the declarative `com.apple.configuration.intelligence.settings`), `allowDiagnosticSubmission` (10.13) and `allowSpotlightInternetResults` (10.11, titled "Allow Siri suggestions"). `allowSiriServerLogging`, in the first draft, is not in the schema and was dropped.
- **Not adopted from the same handler:** `allowApplePersonalizedAdvertising`, `allowDefinitionLookup`, `allowCallRecording`, `forceAssistantProfanityFilter`, `allowCloudPrivateRelay`, and the rest, as not AI exposure or not a reach limit.
- **Owner's Mac:** not probed for this change; no reading of these keys on a real Mac is recorded yet.

## Candidates not built (0.8 open gates)

Each needs a read on a Mac (with the owner) or a documentation source before it can become a reader; until then the map keeps its existing Needs checking rows and generic pane guidance.

| Candidate | Possible source | Why not built |
|---|---|---|
| Siri AI enabled | `com.apple.siri.generativeassistantsettings` `isEnabled` | Still waits for the owner to flip the toggle and see the value follow (coverage table row 4) |
| Siri Suggestions in Spotlight / search | `com.apple.Spotlight` or `com.apple.lookup.shared` keys | Undocumented, and Spotlight settings changed in macOS 26; never observed on macOS 27 |
| Share Mac Analytics | `/Library/Application Support/CrashReporter/DiagnosticMessagesHistory.plist` `AutoSubmit` | Known from third-party hardening guides, not Apple documentation; format and permissions on macOS 27 unverified |
| Writing Tools, Image Playground, Genmoji, Mail/Safari summaries as user settings | none found (coverage table rows 12–15) | Still Needs checking; only profile restrictions are readable |
| Declarative Intelligence settings | `com.apple.configuration.intelligence.settings` | Unknown whether its state is readable through preferences |
| A second writable control | — | No documented preference with readback found; Siri stays the only OS write |
| Pane links beyond Apple Intelligence & Siri | `x-apple.systempreferences` URLs | Unverified on macOS 27; rows keep path text and open System Settings |

## What changed

AI Switch keeps a local snapshot of the observed values above: setting values and app identifiers only, never app content. It is stored in Application Support next to the recovery journal and is visible in the diagnostic preview. Overview lists additions, removals, and changes since the last review, with timestamps and the macOS version. A row that first appears, or disappears, with the value "None" is not listed, so a newer app version that observes a new source does not report it as a change. **Mark as Reviewed** saves the current state as the new baseline. Notifications follow the existing warning preference.

## Boundaries

- No new OS writes. Per-app control is read and deep-link only until a research spike proves a store that can be read back and restored.
- **Per-app reach (owner decision, 2026-10-15):** v1 shows the readable layers and deep-links to Siri → App Access. Advanced adds an opt-in "Read per-app access" that asks for Full Disk Access at the point of need. It ships only after a second spike, run with Full Disk Access granted to a test harness rather than the app, identifies the exact store and format. The request must explain that Full Disk Access grants far broader read access than this feature uses.
- Existing safety behavior and caveat wording are unchanged.
- `DECISIONS.md` records the two perspectives and the snapshot storage.

## States

First launch records a baseline ("Baseline recorded"). Other states: no changes; changes after an OS update; a source that becomes unreadable (Unknown, never Off); beta not offered, offered, or joined; no outside provider; switching perspective while Advanced work is running (work continues, and Standard shows it in the status area).

## Build order

1. Research spike: App Access store, provider values, deep links. Findings are recorded before any reader is written.
2. Core readers with tests.
3. Snapshot and diff with tests.
4. Standard/Advanced shell.
5. Overview exposure map and What changed.
6. App icon, drafted for owner approval.
7. Polish and a new critique.

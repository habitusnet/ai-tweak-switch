# Admin quit and profile names (0.8.0)

Status: built on `feat/0.8-admin-quit`, not yet qualified. Scope source: `docs/DECISIONS.md`, 2026-11-29, item (2).

## Behavior

**Ask to Quit (needs admin).** In Advanced › Request helper reclamation, each running helper that is both
(a) in `Catalog.adminReclaimable` and (b) owned by a system account (UID below 500, not the person's UID)
gets its own row and an **Ask to Quit (needs admin)…** button. One button acts on one PID. A confirmation
says that macOS will ask for an administrator password, that the helper may start again, and that quitting
can't be undone. On confirm:

1. Availability guard (`canAct`: journal writable, no other work, not quitting).
2. `OperationRecord` (`helpers.adminQuit`) is begun through `JournalService` before anything else.
3. Fresh re-check of the PID: start time and UID (`ProcessIdentity`) and executable name must equal the
   sampled values, the name must still be in the admin allowlist, and the owner must still be a system account.
   Any difference ends with "Skipped: identity changed or unavailable"; nothing is run.
4. One call to `/usr/bin/osascript` (through `CommandRunner`, off the main actor, 60 s timeout) with the fixed
   AppleScript `do shell script "/bin/kill -TERM <pid>" with prompt "<fixed text>" with administrator privileges`.
   `<pid>` is printed from a validated positive `Int32`; there is no other variable part.
5. Outcomes, recorded with `finish`: requested (exit 0), cancelled ("Cancelled. Nothing changed.", AppleScript
   error -128), already exited (`No such process`), timed out, or failed. A successful signal is a request,
   not proof the helper exited or memory was freed.

**Show profile names.** In Privacy › Device management, a user-started **Show Profile Names…** button runs, under
the same one-shot authorization, the fixed read `/usr/bin/profiles show -type configuration -all -output stdout-xml`
(flags from `man profiles` on macOS 27.2.1: `-all` lists every installed configuration profile when run as root;
`stdout-xml` writes an XML plist to standard output). The parser keeps, per profile: display name, organization,
identifier, install date, whether it is device- or user-level (the user name is dropped), and the labels of
`ExposureReader.restrictionKeys` that a `com.apple.applicationaccess` payload sets to `false`. Those labels link the
profile to the "Restricted by a configuration profile" row. Every other key, payload content and the raw output
are discarded at once. **Hide Profile Names** clears them. Cancelling the password prompt shows "Cancelled. Nothing
was read." No operation record is created for the read (it changes nothing).

## Safety boundaries

- No helper tool, launch daemon, `SMJobBless`, `AuthorizationExecuteWithPrivileges` or saved right. Each action asks
  macOS once; nothing remains authorized afterwards. Nothing is installed.
- `AdminCommand` is a closed enum with two cases; its text is a fixed template. No arbitrary command, no shell
  composition from names, paths or user text. The prompt text is fixed per case.
- All execution goes through the `AdminAuthorizing` protocol. Test models (`automaticMonitoring: false`) get
  `RefusingAdminAuthorizer`, so tests and previews never prompt.
- `Catalog.adminReclaimable` must be a subset of `Catalog.reclaimable` (tested) and never contains state-owning
  daemons (`modelmanagerd`, `modelcatalogd`, `intelligenceflowd`, the Siri agent).
- Residual race: the re-check happens before the password prompt, and the signal is sent after the person
  types the password, so a PID reused during the prompt would receive SIGTERM. macOS hands out PIDs in order and
  wraps after 99,999, which makes reuse within seconds unlikely, not impossible. After the call the identity is
  read again; when it no longer matches a recorded "replaced" outcome, the record says so ("needs review").

## Data kept

| Data | Where | Lifetime |
|---|---|---|
| Admin quit record (helper name, outcome) | `operations.json` via `JournalService` | normal 30-day pruning |
| Profile names, organization, identifier, install date, linked restriction labels | `AdminActions` in memory | until Hide, a new read, or quit |

Profile data never enters the journal, the exposure baseline, confirmed answers, `harness-*` files, the diagnostic
export or notifications.

## Evidence-gated (open gates)

1. **Admin allowlist is empty.** Observed on macOS 27.2.1 (26B131), 2026-11-29, with `ps -axo user,comm`: owned by
   `_modelmanagerd`: `TGOnDeviceInferenceProviderService` (3 copies), `GenerativeExperiencesSafetyInferenceProvider`,
   `PCCAgentClientExtension`, `modelmanagerd`; owned by `root`: `modelcatalogd`. Candidates (already reviewed as
   inference helpers in `Catalog.reclaimable`, so same rationale): `TGOnDeviceInferenceProviderService`,
   `GenerativeExperiencesSafetyInferenceProvider`. Not enabled: no observation yet that SIGTERM to them is safe
   (relaunch on demand, no lost state, no user-visible failure). Owner step: quit each once on the owner's Mac
   with `sudo kill -TERM <pid>`, watch it relaunch and Writing Tools still work, record in `VALIDATION.md`, then
   add the name. `PCCAgentClientExtension` is not a candidate (an extension of Private Cloud Compute, not a local
   inference helper; no evidence).
2. **`profiles` XML keys** (`ProfileDisplayName`, `ProfileIdentifier`, `ProfileOrganization`, `ProfileInstallDate`,
   `ProfileItems`, `PayloadType`, `PayloadContent`, top-level `_computerLevel`) are not in the man page (only
   `_computerLevel` is). They come from widely used administrator scripts and are unverified on macOS 27. Owner
   step: run the read on a Mac with a test profile and check the parser against it. Until then an output the parser
   can't read shows "Profile names couldn't be read from this output." rather than an empty list.
3. **Prompt wording.** The password dialog is drawn by macOS for `osascript`; whether it shows AI Switch's fixed
   prompt text on macOS 27 is unverified.
5. **PID reuse during the prompt (must close before the allowlist lists any helper).** The identity is checked
   before the prompt and again after it, but if the checked helper exits while the dialog is open and macOS reuses
   its PID, the signal reaches the new process; if that one exits too, the result reads as a normal request. The
   60 s timeout narrows the window. Closing it needs an identity check inside the one privileged call (a new fixed
   template, a separate decision under AGENTS.md); until then admin quit stays off because the allowlist is empty.
4. **Cancellation detection** relies on AppleScript error -128 ("User canceled") in `osascript` stderr; unverified on
   macOS 27.

## Tests

`AdminQuitTests` (AISwitchCoreTests): fixed command text; rejects zero, negative PIDs; allowlist ⊆ reclaimable and
excludes state owners; system-account rule; stale identity/name/UID/allowlist runs nothing; cancel, gone, failure
and replaced mapping; osascript argument shape and result mapping. `ConfigurationProfilesTests`: parses fixture,
keeps only listed fields, drops user names and other payloads, links forced-false restriction keys, rejects
malformed output, caps counts and lengths. `AdminActionsTests` (AISwitchTests): journal begin/finish around a quit,
cancel records "Cancelled", refusing default never prompts, profile names stay out of the diagnostic export and
the journal, Hide clears them.

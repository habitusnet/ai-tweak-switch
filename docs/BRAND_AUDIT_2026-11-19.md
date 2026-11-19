# Brand and message audit, 2026-11-19

Scope: the words and identity across the app (`Sources/AISwitch`, `build.sh` Info.plist), the website (`site/`), and the project's own descriptions (`README.md`, `docs/PRODUCT.md`). Read-only. Not covered yet: a rendered visual and accessibility pass of the site and the app.

Plan agreed with the owner (option B): fix the site and documents before 0.7.0; visual and wording changes inside the app wait for the release after the preview, which re-qualifies anyway because of the built-in updater. Changes that touch the app are marked **app** and need the owner's call on timing.

## What is already unified

- **Look.** The site is deliberately drawn in the app's native Mac world: system font, Apple-style neutrals, and the same icon file (`site/icon.svg` is byte-identical to `Icon/AppIcon.svg`).
- **Core vocabulary.** Section names (Overview, Privacy, History, Discover, Local AI, Harnesses), Standard/Advanced, What changed, Mark as Reviewed, guided review, Unknown never Off, and Save Conversation are used the same way in both.
- **Honesty stance.** Both say what isn't known, avoid speed or battery claims, and keep the limits of restoring visible.

## Gaps

| # | Gap | Where | Fix | When |
|---|-----|-------|-----|------|
| 1 | **Three different one-line descriptions.** The site says "See which AI is switched on" and that it reads settings, not use. The README says it "shows what … AI tools are doing" and "records every change it makes so you can undo it". `PRODUCT.md` says "capability-based Mac control platform" with temporary optimization. | site, `README.md:3`, `docs/PRODUCT.md` | Choose one line in the brand brief. The site's line is the one backed by evidence. | before 0.7.0 |
| 2 | **The README overclaims.** "Doing" suggests watching activity, but the app reads configuration. And only Siri changes can be undone: stopping helpers can't be undone, and removing a model or the login setting isn't recorded. | `README.md:3` | Rewrite it from the brief. | before 0.7.0 |
| 3 | **The site never mentions helper reclamation.** The home page says "It changes only Siri". Advanced can also ask catalogued Apple AI helper processes to quit (SIGTERM), and that can't be undone. That's true of settings, but a reader would assume the app takes no other action. | `site/index.html` hero, Advanced list, "What it won't do" | Add one plain line to the Advanced list and "What it won't do", using wording that `VALIDATION.md` supports. | before 0.7.0 |
| 4 | **Two names for one thing.** The section is "Harnesses". Settings says "Coding agents", the status line says "Checking coding agents…", and the site uses both. | `AppSettingsView.swift:22`, `HarnessViews.swift:110`, site | The brief picks the public name. Until the app changes, the site always pairs them: "Harnesses (coding agents)". | site now, **app** later |
| 5 | **Out-of-date Standard/Advanced tooltip.** It says "Advanced adds Discover, Local AI, process detail, and helper reclamation". It leaves out Harnesses, which the site lists as an Advanced section. | `WorkspaceView.swift:35` | Change one string to match the sidebar. It doesn't change any screenshot. | **app**: 0.7.0 or later? |
| 6 | **The app never says who publishes it, or that it's a Technical Preview.** Finder's Get Info shows only the name and version (the app has no About panel). The site says "the name and icon identify official builds", but the app gives nothing else to check. | `build.sh` Info.plist (no `NSHumanReadableCopyright`) | Add `NSHumanReadableCopyright` (publisher line from the brief). Optionally add "Technical Preview" there too. It's a build-script value, and the layout doesn't change. | **app**: 0.7.0 or later? |
| 7 | **The brand line-up isn't stated anywhere.** The product is "AI Switch", the site footer says "A toolman tool", the domain and mail are toolman.ch, the publisher and bundle ID are Habitusnet, and the repository is `ai-tweak-switch`. Each is right on its own, but nothing says how they relate. | site footer, `PRODUCT.md` Brand Commitments | One line in the brief, used everywhere. Example: "AI Switch, a toolman tool, published by Habitusnet Consulting AG." | before 0.7.0 |
| 8 | **The app's voice changes in Standard.** The site is plain, and much of the app is too. But Standard screens still use engineering words: "Readback verifies the stored value" (Siri confirmation), "Check and Restore Original" and "Keep Current; Dismiss Recovery" (History). | `WorkspaceView.swift:110, 613, 615` | A brief rule: Standard reads at the site's level, and technical terms belong in Advanced. Meanwhile, the site should quote the real button names so people can find them. | site now, **app** later |
| 9 | **Features the site doesn't mention.** It doesn't mention the "Warn me when preferences read as On" warnings and notifications, or Launch at login (Support mentions it only for removing the app). | `AppSettingsView.swift:63`, site | Decide in the brief whether they belong in the story. Leaving them out is fine; it just has to be a choice. | before 0.7.0 |
| 10 | **No visual identity beyond the icon.** `PRODUCT.md` says no palette or type has been chosen. The site uses Apple's blue (#0071E3), and the app uses the system accent. | `PRODUCT.md`, `docs/website/DESIGN.md` | Recommend keeping it: the native look is the stance ("the real app is the proof"). Write that down as the decision, so the brand is the icon, the name and the voice. Also carry the pending hover-contrast fix. | brief; fix after first test cycle |

## Decisions (owner, 2026-11-19)

1. The line: "See which AI is switched on." (gap 1)
2. The line-up: "AI Switch, a toolman tool, published by Habitusnet Consulting AG." (gap 7)
3. The public name: "Harnesses (coding agents)". The section keeps its name. (gap 4)
4. Gaps 5 and 6 go into 0.7.0: the tooltip string and the `NSHumanReadableCopyright` value.
5. Claude's call: warnings and Launch at login stay on Support, not on the home page. (gap 9)

Recorded in `docs/BRAND.md`.

Spelling (owner, 2026-11-19): British in our own words, on the site, in the app and in documents.

## Done before 0.7.0

- Brief written (`docs/BRAND.md`); README, `PRODUCT.md` and both design documents point to it (#28).
- App: copyright line in Get Info, tooltip lists Harnesses (#28).
- Site (#27, goes live with the release): reclamation named, Harnesses paired with coding agents, History buttons quoted, and the rendered review's fixes — underlined text links, hover contrast, 404 page and `robots.txt`, clean links, one footer order, tap targets, focus ring, "Verify this release", British spelling.

Rendered site review: Lighthouse accessibility 95–96, best practices 100, no console errors, no horizontal scroll at 390 px; the only failed accessibility audit (colour-only links) is fixed.

## Next release: the app (screens are frozen for 0.7.0)

From a review of the published captures and the view code against the brief. Changing History's button names means changing the Support page's quote in the same release.

1. Standard Siri wording: the outcome line (`AppModel.swift:1103`, "readback verified") and the confirmation (`WorkspaceView.swift:110`) use the plain `siriExplanation` wording instead.
2. History: buttons "Restore Earlier Setting" and "Keep Current Setting" (`WorkspaceView.swift:607, 610`); outcome "You kept the current setting. Nothing was changed." (`AppModel.swift:1146`); record title "Siri set to On" (`:1096`); the "Applied" status under Needs your review becomes "Can be restored" (`OperationJournal.swift:11`); empty state "No changes recorded yet" (`WorkspaceView.swift:536`).
3. Overview's large title "Understand this Mac" (`WorkspaceView.swift:139`) becomes "Overview", matching the sidebar.
4. "Coding agents" where the section is Harnesses: "Review Coding Agents" (`WorkloadViews.swift:38`), the PATH message (`AppModel.swift:1492–1495`), the Settings section (`AppSettingsView.swift:22`), the capability category (`Capabilities.swift:45, 50`). Agent *files* become "agent definitions".
5. Helper reclamation, five names today (`WorkspaceView.swift:99–100, 239, 240, 245`, `WorkspaceNavigation.swift:30, 67`, `AppModel.swift:1155`, `WorkloadViews.swift:77`): "Ask Helpers to Quit…", "Ask these helpers to quit?", "Ask to Quit". The administrator note stops reading like a roadmap.
6. The warning preference has three names (`AppSettingsView.swift:13, 63`, `ExposureViews.swift:875, 1059`): section "Keep-off warnings", toggle "Warn me when an AI setting reads as On".
7. Standard jargon: "catalogued system extensions", "system metrics snapshot", "Profile blocks…", "Baseline recorded.", "Equal-value comparisons…", "writable recovery storage", "capability IDs" (`ExposureViews.swift:111, 699, 1084`, `ExposureMap.swift:99, 114`, `WorkspaceView.swift:122, 313, 576`, `AppSettingsView.swift:24`).
8. Title case for buttons (`WorkspaceView.swift:291, ~400`, `GuidedReviewView.swift:144`); one rule for link buttons.
9. "Model storage" in Settings shows in Standard although Local AI is Advanced only.
10. Visual: one date style in History and What changed (`WorkspaceView.swift:597` and `ExposureViews.swift:705`); one "Open Apple Intelligence & Siri Settings…" on Overview, not two; cap the width of label/value rows on wide windows; the Privacy warnings heading at `.title3` like its neighbours; the Local AI sidebar symbol aligned with the others.
11. British spelling in the app's own strings.
12. Not reviewed (no captures): the menu-bar panel, Settings window, guided review sheet, dialogs, Discover and Local AI, truncation at the minimum width, VoiceOver. Review these in a test account before the release.

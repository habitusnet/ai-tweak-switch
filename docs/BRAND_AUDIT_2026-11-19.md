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

## Next

1. The owner answers the five decisions above.
2. One-page brand brief (`docs/BRAND.md`): the line, the line-up, voice rules, and the vocabulary list. `docs/DESIGN.md`, `docs/website/DESIGN.md` and `PRODUCT.md` point to it.
3. One branch applies the site and document fixes (gaps 1–4, 7–9, site side) and is checked against `VALIDATION.md`.
4. Rendered pass: a design and accessibility review of the live site, and a look at the app's screens against the brief, which feeds the next release's app changes.

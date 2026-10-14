# Workload Design Review

This ordinary feature extension follows `WORKLOAD_JOURNEY.md` and inherits the accepted **Native Mac workbench** in `DESIGN.md`. It introduces workflow composition, not a replacement visual system. `DESIGN.md`, `.impeccable/design.json`, and `AGENTS.md` are preserved.

## Inherited system

The six-section `NavigationSplitView`, system appearance, semantic typography, native controls, SF Symbols, separators, and existing workspace/block spacing remain the foundation. New readings reuse `EvidenceValue` with selectable values and combined accessibility names; related actions reuse `AdaptiveActions` and `SplitActions`. Native disclosure contains personal-preset management and session history. New section and plan headings carry heading traits. No shipping raster assets, custom palette, shadows, or HTML/CSS component system were added.

## Workflow composition

- **Overview:** the next-step block follows resource conditions. It directs users to preparation, active work, continued inference, or release according to observed lifecycle state.
- **Tuning:** three visible steps review conditions, choose generation settings, and run/compare/release. Fresh-context and idle-sleep options explain their scope; the Local AI action is prominent. Helper reclamation remains a separate reviewed action.
- **Local AI:** model preparation remains first. Presets join generation settings; conversation retains prior output; measured runs follow conversation. Release feedback now sits beside model/session controls, before generation settings and historical results, and repeats at the start of measured results. It states sampling times and avoids promising recovered memory.
- **Navigation:** `.id(model.section)` resets the detail scroll view when sections change. The original native `List` sidebar and `TextEditor` remain. Experiments with disabled sidebar scrolling, a fixed sidebar, and a replacement prompt field failed to resolve the displacement finding and were removed. Correct section-entry presentation remains unqualified.

## State and data semantics

Typed phases govern preparation, loading, generation, stopping, context clearing, and unloading. Stop requests cancellation and waits for work to settle; Unload releases app-owned model references and MLX cache. Failed or cancelled preparation keeps the draft and conversation. Interrupted generation retains partial output and labels context reset. Same Conditions repeats recorded settings with fresh context and preserves an unrelated draft.

Three built-in presets disclose exact settings. Up to 12 validated personal presets persist locally, excluding prompts, context, and idle-sleep choice. Up to 20 run records stay in memory; they capture model-session identity, prompt fingerprint, actual parameters, context/sleep choices, outcomes, metrics, and timestamped resource observations. Durable generation history uses fixed outcome summaries and settings, excluding prompt identity, output, and echoed runtime errors; detailed errors remain ephemeral.

Comparison requires completed runs, the same loaded model session and prompt, matching parameters and idle-sleep option, fresh context, valid metrics, equal output token counts, and known matching starting memory pressure. It gives explicit inconclusive reasons or signed throughput/time deltas. Two samples remain observations, with answer quality and unrelated Mac activity explicitly outside the comparison.

## Conformity and verification limits

The new composition inherits the incumbent components and visual language, but the open navigation finding prevents an overall conformity or finish claim. Pre-existing documentation drift remains: the sidecar adds Settings/shared-row key characteristics and a cleanup/heading/announcement Do that are absent from the corresponding `DESIGN.md` lists. Neither authority was repaired during this extension.

The implementing agent reports **34 tests passed**, completed packaging of **0.3.0 / build 5**, successful strict code-signature verification, and a prepared smoke run on the current bundle completing **32 tokens at 460.9 tokens/s**. The throughput is one smoke observation, not a performance qualification. The reopened current bundle retained the original List/TextEditor and began with an empty draft/transcript; no source changed during final verification.

The finish reviewer accepts `overview.png` and `tuning.png` for their depicted preparation states. Current-package `comparison-current.png` and `comparison-visible-controls.png`, with matching AX files, record generation/repeat behavior, preserved draft, comparable conditions, and signed deltas from separate runs. `release-current.png` and `release-expanded-current.png`, with matching AX files, show the receipt beside Session, **245 MiB → 88 MiB**, sampling times, and the recovery caveat. The expanded-state AX records Session runs on and the receipt before historical results; the screenshot retains the receipt but does not display the expanded historical list itself. Old `comparison.png`, `release.png`, and `release-ax.txt` remain experimental evidence and do not certify the retained controls.

`WORKLOAD_FINISH_REVIEW.md` records **Fix and recapture for navigation**. Release feedback is resolved for its original content/ordering finding. Navigation displacement remains visibly reproducible in current-package comparison/release captures, with an unproved root cause: native accessibility reports scroll position zero while rendered content is displaced; zoom redraw presents correctly, and restoring the window reproduces displacement. The detail scroll reset does not establish that the within-section anomaly is fixed. Remaining follow-up is investigation of that original finding and stable comparison/release recapture; the milestone remains visually unfinished and unqualified for shipment. No broad visual redesign is warranted.

The owner explicitly approved discarding disposable verification content. Quit/reopen verification completed, followed by final clearing, unloading, and quitting; the implementing agent reports `pgrep` exit 1 with no AISwitch process. No approval remains pending. The documenter and finish reviewer did not independently execute these runtime checks.

This review does not certify shipment, all themes, high contrast, minimum-size behavior, full keyboard/VoiceOver traversal, performance gains, or public distribution. A web detector is inapplicable to this SwiftUI interface. Packaged native inspection and the prepared local-model lifecycle remain the relevant qualification evidence.

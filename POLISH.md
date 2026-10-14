# Native UI Polish

2026-10-14 · AI Switch owner alpha 0.2.2 · Impeccable polish.

## Refinements

- Shared `EvidenceValue` rows align observed permissions with other readings, keep values selectable, and provide a native text accessibility representation containing each label and value.
- Shared `SplitActions` rows retain leading/trailing action groups at wider widths and stack groups before compressing their labels. Model preparation, conversation, and History use the same pattern; storage and privacy actions reuse adaptive groups.
- Long History titles wrap while short operation states retain their width. History and discovery titles expose native heading semantics.
- Settings uses a compact 580 × 630-point content area with vertical scrolling, replacing the shallow, overly wide opening layout. Shared controls preserve consistent labels and permission explanations across Settings and Privacy.
- The editor has a visible Prompt label; Clear Conversation explicitly names the action's scope.

The system appearance, native controls, existing content claims, mutation/recovery boundaries, and complete inference workflow are preserved. No new runtime feature, custom palette, animation, or dependency was added.

## Validation

`swift test` passed **24 XCTest cases**, zero failures. The changes are view/layout refinements; existing core and app-model behavior tests were retained without adding implementation-mirroring tests. Packaging used `./build.sh --no-install` for version 0.2.2, build 4, with ad-hoc signing. Strict signature verification and `git diff --check` passed. The final accessibility-only correction was compiled in the release build; the behavior suite was not redundantly rerun.

The initial live inspection covered all six destinations, Settings, and the menu companion in light appearance. Confirmation covered compact Settings, permission alignment, long History identifiers and operation states, Prompt labeling, disabled prerequisites, and conversation actions. Accessibility confirmation exposed an unnamed role, then coalescing that lost adjacent reading labels. The final native text representation retains every label/value pair in the AX tree even when static text is coalesced; VoiceOver speech itself was not tested. Compact Settings scrolling reached all recovery information. Final reading and Settings AX evidence and a raw screenshot are saved under `.impeccable/review/polish/`.

The MLX runtime and model preparation code were unchanged. No additional model download or inference smoke run was necessary; 0.2.1 bundled lifecycle evidence remains in [VALIDATION.md](VALIDATION.md).

## Limits

Drag-based resizing did not produce a confirmed minimum-size viewport. Adaptive fallback branches remain structurally implemented rather than exhaustively visually qualified. Dark/high-contrast appearance, VoiceOver speech and full keyboard traversal, supported older macOS versions, long-session performance, and real permission transitions remain release qualification. Screenshots with extra white canvas represent only the pictured app area, without resizing or theme certification.

No system preference, notification authorization, login registration, helper termination, recovery-history deletion, installation, commit, push, or public release was performed. Existing `AGENTS.md` was preserved. See [design guidance](DESIGN.md), [hardening results](HARDENING.md), and [validation history](VALIDATION.md).

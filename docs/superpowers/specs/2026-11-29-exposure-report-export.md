# Exposure report export (Markdown and PDF)

Status: built on `feat/0.8-report-export` for 0.8.0, item (5) of the owner's 2026-11-29 decision in `docs/DECISIONS.md`. Origin: the 2026-10-18 CEO review deferral in `docs/IMPLEMENTATION_PLAN.md` ("Build it from `previewExport()` without process details. Every caveat and every Unknown must carry over.").

## Behavior

- **Entry points.** Privacy shows "Share a report of these settings" with an "Export Report…" button after the guided-review entry, and the File menu has "Export AI Settings Report…" (it opens the workspace). Both open the same preview sheet, attached to the workspace window. Both are disabled, with the reason, until the first reading exists. Privacy's "AI Switch data" list gains an "AI settings report → A file you choose" row.
- **Preview sheet.** It lists what the report includes and what it leaves out, shows the Markdown text that will be saved, and says: "The report is saved only to the file you choose. Nothing is uploaded." Cancel (Escape) closes it; "Save Report…" (Return) opens a save panel.
- **Save panel.** One `NSSavePanel` with a Format pop-up offering PDF (`.pdf`, the default, for a client or IT admin) and Markdown (`.md`); switching format changes the allowed type and the extension of the typed name. The default name is "AI Switch AI settings report". The previewed draft (input and text fixed when the sheet opened) is written atomically to the chosen location, so the file matches the preview even if a refresh lands in between; the result uses the shared status line ("Saved …" or "The report could not be saved. …").
- **One content model.** `ExposureReport` (AISwitchCore, pure) builds an `ExposureReport.Document` of blocks (title, heading, paragraph, bullet, notice) from an `ExposureReport.Input`. Markdown and PDF are two renderings of the same blocks, so they cannot drift.
- **PDF.** `ExposureReportPDF` (AISwitchCore) lays the same blocks out with Core Text into a PDF context: system font, bold labels, monospaced sources, hanging bullet indents, A4 or US Letter by region, 54 pt margins, a "Page N of M" footer, and as many pages as the text needs (`CTFramesetter` visible-range pagination). No WebKit, no AppKit printing, no main-actor work.

## Content

In this order:

1. Title, generated date and time (ISO 8601 with offset), macOS version and build ("build Unknown" when it can't be read), AI Switch version and build ("Unknown" outside a packaged app).
2. The not-rechecked notice when `ExposureReader.isVerified(osVersion:)` is false: "macOS X.Y hasn't been checked with AI Switch; some readings may be incomplete." It is the same sentence as Privacy.
3. The summary count line (`ExposureSummary.text`), when not empty.
4. Every map section in `ExposureState.sections` order. Each row gives label, value (Unknown stays the literal word Unknown), provenance (Observed, Unknown, Needs checking, Set by a profile, You confirmed), where to change it (`SettingsPane.path`), its source (`ExposureReaderID.source`) and its limitation (the app passes `SettingsMapView.limitation`, so new readers carry their caveat without a second copy), and "Changed since your last review" when it is in the change list. The section note follows as "Caveat:". Profile restrictions carry "Effect on macOS N isn't verified."; a found RemoveMacAI marker carries "The marker names RemoveMacAI's own profile; it doesn't show who installed it."
5. Confirmed answers, through `ConfirmedSettings.resolve` with the same observed-value rule as Privacy: an applying answer shows "You confirmed" with the answer date and macOS build; an expired answer, an unreadable current build and a conflict each say so, and the row keeps "Needs checking" or the observed value. An observed reading always stays primary.
6. What changed since the last review: the review date and its macOS version/build, each change as `ExposureChange.sentence`, the readings not compared until the next review, or "No reviewed baseline" / "The saved review could not be read, so changes are not listed." (never the detailed error).
7. "About this report": readings are observations of stored preferences and do not verify feature behavior or network privacy; created on this Mac and not uploaded; what is left out.

## Safety boundaries and data kept

- The report is built only from in-memory state AI Switch already shows in Privacy: `ExposureState`, the baseline's review date/version/build and change list, confirmed answers (value, date, build), the macOS version/build and the app's version. It reads no new source and makes no request.
- **Left out:** process lists, PIDs, memory figures, the asset folder list and sizes (the map row carries the count only), the storage UID, journal records, prompts, responses and transcripts, model names, harness, routing and account readings, the host name and user name, any path in the user's home, and detailed error text.
- Nothing is persisted by AI Switch: the report exists in memory until the user saves it; no operation record is created (it changes nothing on the Mac). Markdown text from system readings (provider names, app identifiers) is escaped so it can't add structure.
- Export is available in read-only states (it writes only the file the user picks), like Save Harness Report.

## Evidence-gated / open

- PDF typography, pagination and Markdown rendering were checked by tests and by extracting text with PDFKit, not by eye in the packaged app; a visual check of a saved PDF (light paper, long provider lists, Dynamic Type has no effect on PDF) is an open owner step.
- Region rule for paper size (US, Canada, Mexico, Philippines and a few others use Letter) is a conservative convention, not sourced from Apple documentation; `NSPrintInfo` was not used to keep the renderer off AppKit.
- VoiceOver and keyboard pass over the new sheet and the Format pop-up are not done.

## Tests

`ExposureReportTests` (AISwitchCoreTests): Unknown stays Unknown for every unreadable reader and never becomes Off; every section note, every reader source and every passed limitation appears; the not-rechecked notice appears only on an unverified version; confirmed, expired, unreadable-build and conflict answers render with their build/date wording; changes and the no-baseline and unreadable-baseline wording; excluded fields never appear (home path, UID, asset folder names, PIDs, process names, error text); Markdown escaping; PDF data is non-empty, begins `%PDF`, has more than one page for a long fixture, keeps the end of the report, numbers its pages, and its extracted text contains Unknown and a caveat; no page ends on a heading; page sizes. `ExposureReportExportTests` (AISwitchTests): export waits for a reading; the app's input carries `SettingsMapView.limitation` for each reader, a confirmed answer and its build, and the report text has no home path, journal path, asset folder name or UID; the PDF and Markdown are rendered from the previewed draft; format file names and extensions.

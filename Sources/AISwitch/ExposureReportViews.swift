import AISwitchCore
import SwiftUI

/// Privacy's entry to the exposure report, under the settings map.
struct ExposureReportEntry: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Share a report of these settings").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Save the AI settings above as Markdown or PDF for an IT admin or a client. Every caveat and every Unknown reading carries over.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Export Report…") { model.openExposureReport() }
                .disabled(because: model.exposureReportDisabledReason)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// The preview before saving: what is in the report, what is left out, and the text itself.
struct ExposureReportSheet: View {
    @ObservedObject var model: AppModel

    static let included = "Includes every AI setting reading in Privacy with where it comes from, its caveats and where to change it (an unreadable reading stays Unknown), your confirmed answers with the macOS build they were given on, what changed since your last review, and the macOS and AI Switch versions."
    static let uploadNote = "The report is saved only to the file you choose. Nothing is uploaded."

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export AI settings report").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(Self.included).fixedSize(horizontal: false, vertical: true)
            Text(ExposureReport.leftOutSentence).fixedSize(horizontal: false, vertical: true)
            Label(Self.uploadNote, systemImage: "lock")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(model.exposureReportDraft?.markdown ?? "")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityLabel("Report preview, Markdown")
            HStack {
                Button("Cancel") { model.closeExposureReport() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("Choose Markdown or PDF in the next step.").font(.callout).foregroundStyle(.secondary)
                Button("Save Report…") { model.saveExposureReport() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 680, height: 540)
        .accessibilityAction(.escape) { model.closeExposureReport() }
    }
}

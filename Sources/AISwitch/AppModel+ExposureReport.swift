import AISwitchCore
import AppKit
import UniformTypeIdentifiers

/// The two files an exposure report can be saved as.
enum ExposureReportFormat: Int, CaseIterable {
    case markdown, pdf

    static let baseName = "AI Switch AI settings report"

    var title: String {
        switch self {
        case .markdown: "Markdown (.md)"
        case .pdf: "PDF (.pdf)"
        }
    }

    var contentType: UTType {
        switch self {
        case .markdown: UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
        case .pdf: .pdf
        }
    }

    var fileExtension: String { self == .pdf ? "pdf" : "md" }
    var filename: String { "\(Self.baseName).\(fileExtension)" }

    /// The name the user typed, with the extension of the chosen format.
    static func renamed(_ name: String, to format: ExposureReportFormat) -> String {
        let stem = (name as NSString).deletingPathExtension
        return "\(stem.isEmpty ? baseName : stem).\(format.fileExtension)"
    }
}

/// One report, fixed when the preview opens, so the saved file is exactly what was previewed.
struct ExposureReportDraft {
    let input: ExposureReport.Input
    let markdown: String

    func data(for format: ExposureReportFormat) throws -> Data {
        switch format {
        case .markdown: Data(markdown.utf8)
        case .pdf: try ExposureReportPDF.render(ExposureReport.document(input))
        }
    }
}

extension AppModel {
    var exposureReportDisabledReason: String? {
        exposure == nil ? "No reading of this Mac's AI settings has been taken yet." : nil
    }

    /// The report input from what Privacy shows right now. No new source is read; the version and build
    /// come from the app bundle and read Unknown outside a packaged app.
    func exposureReportInput(now: Date = Date()) -> ExposureReport.Input? {
        guard let exposure else { return nil }
        let info = Bundle.main.infoDictionary
        let limitations = Dictionary(uniqueKeysWithValues: ExposureReaderID.allCases.compactMap { reader in
            SettingsMapView.limitation(reader).map { (reader, $0) }
        })
        return ExposureReport.Input(state: exposure, generated: now, timeZone: .current, osVersion: os,
                                    osBuild: exposureReportOSBuild,
                                    appVersion: info?["CFBundleShortVersionString"] as? String,
                                    appBuild: info?["CFBundleVersion"] as? String,
                                    // No answer applies before the startup load settles, as in Privacy.
                                    confirmed: confirmedSettingsLoaded ? confirmedSettings : nil,
                                    baseline: exposureBaselineProblem == nil ? exposureBaseline : nil,
                                    baselineUnreadable: exposureBaselineProblem != nil,
                                    limitations: limitations)
    }

    /// Opens the preview sheet in the workspace. Read-only: it changes nothing and needs no writable storage.
    func openExposureReport() {
        guard exposureReportDisabledReason == nil, let input = exposureReportInput() else { return }
        exposureReportDraft = ExposureReportDraft(input: input, markdown: ExposureReport.markdown(input))
        openWorkspace?()
    }

    func closeExposureReport() { exposureReportDraft = nil }

    /// Asks where to save, in Markdown or PDF, then writes the previewed report there and nowhere else.
    func saveExposureReport() {
        guard let draft = exposureReportDraft else { return }
        let panel = NSSavePanel()
        let chooser = ExposureReportFormatChooser(panel: panel, format: .pdf)
        panel.accessoryView = chooser.view
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        panel.message = "The report is saved only to the file you choose. Nothing is uploaded."
        let answer = withExtendedLifetime(chooser) { panel.runModal() }
        guard answer == .OK, let url = panel.url else { return }
        do {
            try draft.data(for: chooser.format).write(to: url, options: .atomic)
            exposureReportDraft = nil
            exposureReportStatus("Saved \(url.lastPathComponent).", succeeded: true)
        } catch {
            exposureReportStatus("The report could not be saved. \(error.localizedDescription)", succeeded: false)
        }
    }
}

/// The save panel's Format pop-up: choosing a format sets the allowed type and the name's extension.
@MainActor
final class ExposureReportFormatChooser: NSObject {
    private weak var panel: NSSavePanel?
    private(set) var format: ExposureReportFormat
    let view: NSView

    init(panel: NSSavePanel, format: ExposureReportFormat) {
        self.panel = panel; self.format = format
        let label = NSTextField(labelWithString: "Format:")
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: ExposureReportFormat.allCases.map(\.title))
        popup.selectItem(at: format.rawValue)
        popup.setAccessibilityLabel("Format")
        let stack = NSStackView(views: [label, popup])
        stack.orientation = .horizontal
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        view = stack
        super.init()
        popup.target = self
        popup.action = #selector(changed(_:))
        apply()
    }

    @objc private func changed(_ sender: NSPopUpButton) {
        format = ExposureReportFormat(rawValue: sender.indexOfSelectedItem) ?? .pdf
        apply()
    }

    private func apply() {
        guard let panel else { return }
        panel.allowedContentTypes = [format.contentType]
        panel.nameFieldStringValue = panel.nameFieldStringValue.isEmpty
            ? format.filename : ExposureReportFormat.renamed(panel.nameFieldStringValue, to: format)
    }
}

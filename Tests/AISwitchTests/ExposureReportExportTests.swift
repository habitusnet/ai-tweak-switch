@testable import AISwitch
@testable import AISwitchCore
import Foundation
import PDFKit
import XCTest

@MainActor
final class ExposureReportExportTests: XCTestCase {
    private static let answered = Date(timeIntervalSince1970: 1_800_000_000)
    private static let snapshot = SystemSnapshot(date: Date(), processes: [], siri: true, intelligence: false,
                                                 pressure: .normal, physicalMemory: 0, appFootprint: nil)

    nonisolated private static func state() -> ExposureState {
        ExposureState(appleIntelligence: nil, siri: true, siriAIBeta: "notYetQueued", siriAIAppInstalled: true,
                      providers: [.init(name: "ChatGPT", appBundleID: "com.openai.chat", features: nil, enabled: nil)],
                      siriDataReach: ["Messages"], hiddenFromSiriSuggestions: [],
                      assetFolders: ["com_apple_MobileAsset_UAF_FM_GenerativeModels"])
    }

    func testExportWaitsForAReading() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertNotNil(model.exposureReportDisabledReason)
        model.openExposureReport()
        XCTAssertNil(model.exposureReportDraft, "No reading, no report")
    }

    func testDraftCarriesPrivacyCaveatsAnswersAndNoExcludedData() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var settings = ConfirmedSettings()
        settings.set(.writingTools, value: true, answered: Self.answered, osBuild: "26A434")
        try settings.save(to: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state() }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertNil(model.exposureReportDisabledReason)

        model.openExposureReport()
        let draft = try XCTUnwrap(model.exposureReportDraft)
        // Every limitation Privacy shows after a provenance carries over, from the same function.
        for reader in ExposureReaderID.allCases {
            XCTAssertEqual(draft.input.limitations[reader], SettingsMapView.limitation(reader), "\(reader)")
        }
        let text = draft.markdown
        XCTAssertTrue(text.contains("**Apple Intelligence:** Unknown"))
        XCTAssertTrue(text.contains("Installed; enabled state Unknown"))
        XCTAssertTrue(text.contains(SettingsMapView.limitation(.appleIntelligence)!))
        XCTAssertTrue(text.contains("You confirmed on"))
        XCTAssertTrue(text.contains("macOS build 26A434"))
        XCTAssertTrue(text.contains("macOS \(model.os) (build 26A434)"))
        XCTAssertTrue(text.contains(ExposureReport.uploadSentence))
        XCTAssertFalse(text.contains(NSHomeDirectory()))
        XCTAssertFalse(text.contains(directory.path))
        XCTAssertFalse(text.contains("FM_GenerativeModels"))
        XCTAssertFalse(text.contains("\(getuid())"))

        // The saved PDF is rendered from the previewed draft.
        let pdf = try XCTUnwrap(PDFDocument(data: try draft.data(for: .pdf)))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 1)
        XCTAssertTrue(pdf.string?.contains("Apple Intelligence: Unknown") ?? false)
        XCTAssertEqual(try draft.data(for: .markdown), Data(text.utf8))

        model.closeExposureReport()
        XCTAssertNil(model.exposureReportDraft)
    }

    func testFormatsNameTheirFiles() {
        XCTAssertEqual(ExposureReportFormat.markdown.filename, "AI Switch AI settings report.md")
        XCTAssertEqual(ExposureReportFormat.pdf.filename, "AI Switch AI settings report.pdf")
        XCTAssertEqual(ExposureReportFormat.pdf.contentType, .pdf)
        XCTAssertEqual(ExposureReportFormat.markdown.contentType.preferredFilenameExtension, "md")
        XCTAssertEqual(ExposureReportFormat.renamed("Board report.pdf", to: .markdown), "Board report.md")
        XCTAssertEqual(ExposureReportFormat.renamed("Board report", to: .pdf), "Board report.pdf")
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }
}

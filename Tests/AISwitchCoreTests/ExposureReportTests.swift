@testable import AISwitchCore
import Foundation
import PDFKit
import XCTest

final class ExposureReportTests: XCTestCase {
    private let generated = Date(timeIntervalSince1970: 1_795_000_000)
    private let utc = TimeZone(identifier: "UTC")!

    private func unreadable() -> ExposureState {
        var state = ExposureState(appleIntelligence: nil, siri: nil, siriAIBeta: nil, siriAIAppInstalled: false, providers: nil,
                                  siriDataReach: [], hiddenFromSiriSuggestions: nil, blockedByProfile: nil, dictation: nil,
                                  siriDataSharing: nil, assetFolders: nil, downloadOverrides: nil, removeMacAIMarker: nil)
        // Every reader unreadable, including ones added after this fixture (their stored defaults read as None).
        state.privacyRestrictions = nil
        return state
    }

    private func observed() -> ExposureState {
        ExposureState(appleIntelligence: true, siri: false, siriAIBeta: "notYetQueued", siriAIAppInstalled: true,
                      providers: [.init(name: "ChatGPT", appBundleID: "com.openai.chat", features: ["writingTools"], enabled: true)],
                      siriDataReach: ["Messages", "Photos"], hiddenFromSiriSuggestions: ["com.example.notes"],
                      blockedByProfile: ["Writing Tools"], dictation: true, siriDataSharing: 2,
                      assetFolders: ["com_apple_MobileAsset_UAF_FM_GenerativeModels", "com_apple_MobileAsset_UAF_Siri_Understanding"],
                      downloadOverrides: [], removeMacAIMarker: true)
    }

    private func input(_ state: ExposureState, os: String = "27.0.1", build: String? = "27A123",
                       confirmed: ConfirmedSettings? = nil, baseline: ExposureBaseline? = nil, baselineUnreadable: Bool = false,
                       limitations: [ExposureReaderID: String] = [:]) -> ExposureReport.Input {
        ExposureReport.Input(state: state, generated: generated, timeZone: utc, osVersion: os, osBuild: build,
                             appVersion: "0.8.0", appBuild: "21", confirmed: confirmed, baseline: baseline,
                             baselineUnreadable: baselineUnreadable, limitations: limitations)
    }

    // MARK: - Markdown

    func testHeaderNamesVersionsAndDate() {
        let text = ExposureReport.markdown(input(observed()))
        XCTAssertTrue(text.hasPrefix("# AI settings on this Mac\n"))
        XCTAssertTrue(text.contains("2026-11-18T"), text)
        XCTAssertTrue(text.contains("macOS 27.0.1 (build 27A123)"))
        XCTAssertTrue(text.contains("AI Switch 0.8.0 (build 21)"))
        let missing = ExposureReport.markdown(ExposureReport.Input(state: observed(), generated: generated, timeZone: utc, osVersion: "27.0.1",
                                                                   osBuild: nil, appVersion: nil, appBuild: nil, confirmed: nil,
                                                                   baseline: nil, baselineUnreadable: false, limitations: [:]))
        XCTAssertTrue(missing.contains("macOS 27.0.1 (build Unknown)"))
        XCTAssertTrue(missing.contains("AI Switch version Unknown"))
    }

    /// R8 (eng review 2026-11-29): a reading with a line break can't add a line, list item or heading.
    func testLineBreaksInAReadingStayOnOneLine() {
        let value = "Provider\n- injected item\r\n# heading\u{2028}x\u{2029}y\tz"
        let text = ExposureReport.markdown([.bullet([.init("Name: "), .init(value, .bold), .init(" "), .init(value, .code)], level: 0)])
        XCTAssertEqual(text.split(separator: "\n", omittingEmptySubsequences: false).count, 2, text)  // one line, then the final newline
        XCTAssertFalse(text.contains("\u{2028}") || text.contains("\u{2029}") || text.contains("\t"))
        XCTAssertTrue(text.contains("Provider - injected item"))
        XCTAssertEqual(ExposureReport.flatten("a\nb\u{2028}c"), "a b c")
    }

    func testUnknownStaysUnknownAndNeverOff() {
        let state = unreadable()
        let text = ExposureReport.markdown(input(state))
        for row in state.rows where !row.readerID.needsUserCheck && row.readerID != .siriActions { // installed extensions are a list, never nil
            XCTAssertTrue(text.contains("**\(row.label):** Unknown"), "\(row.label) missing as Unknown in\n\(text)")
        }
        XCTAssertFalse(text.contains(": Off"), "an unreadable reading must never read as Off")
        XCTAssertFalse(text.contains(":** None"), "an unreadable list must never read as None")
        XCTAssertTrue(text.contains("Provenance: Unknown"))
        // Settings AI Switch can't read say so instead of guessing.
        for reader in ExposureReaderID.allCases where reader.needsUserCheck {
            XCTAssertTrue(text.contains(reader.reviewInstruction!), "\(reader) instruction missing")
        }
        XCTAssertTrue(text.contains(":** Needs checking"))
    }

    func testEveryCaveatSourceAndLimitationCarriesOver() {
        let limitations = Dictionary(uniqueKeysWithValues: ExposureReaderID.allCases.map { ($0, "Limitation for \($0.rawValue).") })
        for state in [observed(), unreadable()] {
            let text = ExposureReport.markdown(input(state, limitations: limitations))
            for section in state.sections {
                XCTAssertTrue(text.contains("## \(section.title)"), section.title)
                XCTAssertTrue(text.contains(section.note), "note missing for \(section.title)")
                for row in section.rows {
                    if let source = row.readerID.source { XCTAssertTrue(text.contains("`\(source)`"), source) }
                    if !row.nested { XCTAssertTrue(text.contains("Limitation for \(row.readerID.rawValue)."), row.label) }
                    if let pane = row.readerID.pane { XCTAssertTrue(text.contains(pane.path)) }
                }
            }
            XCTAssertTrue(text.contains("Stored preferences do not verify feature behavior or network privacy."))
            XCTAssertTrue(text.contains("Nothing in it was uploaded"))
        }
        let profiled = ExposureReport.markdown(input(observed(), os: "27.0.1"))
        XCTAssertTrue(profiled.contains("Effect on macOS 27 isn't verified."))
        XCTAssertTrue(profiled.contains("The marker names RemoveMacAI's own profile; it doesn't show who installed it."))
        XCTAssertTrue(profiled.contains("Provenance: Set by a profile"))
    }

    func testPrivacyRestrictionsFromAProfileAreLabelledAsSuch() {
        var state = observed()
        state.blockedByProfile = []
        state.downloadOverrides = []
        state.removeMacAIMarker = false
        state.privacyRestrictions = ["Dictation"]
        let text = ExposureReport.markdown(input(state))
        XCTAssertTrue(text.contains("Provenance: Set by a profile"), "A profile-forced privacy restriction must not read as Observed")
        XCTAssertTrue(ExposureReaderID.profileSourced.contains(.privacyRestrictions))
    }

    func testNotRecheckedNoticeOnlyOnUnverifiedVersions() {
        let notice = "hasn't been checked with AI Switch; some readings may be incomplete."
        XCTAssertFalse(ExposureReport.markdown(input(observed(), os: "27.0.1")).contains(notice))
        let later = ExposureReport.markdown(input(observed(), os: "27.2.1"))
        XCTAssertTrue(later.contains("macOS 27.2 \(notice)"))
        // The notice comes before any reading.
        XCTAssertLessThan(later.range(of: notice)!.lowerBound, later.range(of: "## Apple features")!.lowerBound)
    }

    func testConfirmedAnswersCarryTheirBuildAndStanding() {
        var answers = ConfirmedSettings()
        let day = Date(timeIntervalSince1970: 1_794_000_000)
        answers.set(.writingTools, value: false, answered: day, osBuild: "27A123")
        answers.set(.mailSummaries, value: true, answered: day, osBuild: "26Z999")
        let text = ExposureReport.markdown(input(observed(), confirmed: answers))
        XCTAssertTrue(text.contains("**Writing Tools:** Off"), text)
        XCTAssertTrue(text.contains("Provenance: You confirmed on 2026-11-06"), text)
        XCTAssertTrue(text.contains("macOS build 27A123"))
        // An expired answer leaves the row unchecked and says why.
        XCTAssertTrue(text.contains("**Mail summaries and smart replies:** Needs checking"))
        XCTAssertTrue(text.contains("Your answer from 2026-11-06 on macOS build 26Z999 no longer applies"), text)
        XCTAssertTrue(text.contains("1 you confirmed"))

        let unreadableBuild = ExposureReport.markdown(input(observed(), build: nil, confirmed: answers))
        XCTAssertTrue(unreadableBuild.contains("**Writing Tools:** Needs checking"))
        XCTAssertTrue(unreadableBuild.contains("the current macOS build could not be read"))
    }

    func testWhatChangedListsChangesAndUncomparedReadings() throws {
        var before = observed(); before.siri = true; before.providers = []
        let baseline = ExposureBaseline(reviewed: Date(timeIntervalSince1970: 1_793_000_000), osVersion: "27.0.1", osBuild: "27A100", state: before)
        let text = ExposureReport.markdown(input(observed(), baseline: baseline))
        XCTAssertTrue(text.contains("## What changed since your last review"))
        XCTAssertTrue(text.contains("Reviewed 2026-10-26"), text)
        XCTAssertTrue(text.contains("on macOS 27.0.1 (build 27A100)"))
        XCTAssertTrue(text.contains("Siri reads as Off"), text)
        XCTAssertTrue(text.contains("Changed since your last review"))

        XCTAssertTrue(ExposureReport.markdown(input(observed())).contains("No review has been saved"))
        let broken = ExposureReport.markdown(input(observed(), baselineUnreadable: true))
        XCTAssertTrue(broken.contains("The saved review could not be read, so changes are not listed."))
        XCTAssertFalse(broken.contains("Siri reads as"))
    }

    func testExcludedFieldsNeverAppear() {
        var state = observed()
        state.assetFolders = ["com_apple_MobileAsset_UAF_FM_GenerativeModels"]
        var answers = ConfirmedSettings(); answers.set(.writingTools, value: true, answered: generated, osBuild: "27A123")
        let baseline = ExposureBaseline(reviewed: generated, osVersion: "27.0.1", osBuild: "27A123", state: state)
        let text = ExposureReport.markdown(input(state, confirmed: answers, baseline: baseline))
        let document = ExposureReport.document(input(state, confirmed: answers, baseline: baseline))
        XCTAssertEqual(ExposureReport.markdown(document), text)
        XCTAssertFalse(text.contains(NSHomeDirectory()))
        XCTAssertFalse(text.contains("/Users/"))
        XCTAssertFalse(text.contains("FM_GenerativeModels"), "asset folder names stay out; the row carries the count")
        XCTAssertFalse(text.contains("uid"))
        XCTAssertFalse(containsNumber(text, getuid()), "the UID as a whole number")
        XCTAssertFalse(text.contains(ProcessInfo.processInfo.hostName))
        XCTAssertFalse(text.contains(NSUserName()))
        XCTAssertFalse(text.contains("PID"))
        // As a whole number: a short PID can occur inside the digits of a date or build (a flaky substring match).
        XCTAssertFalse(containsNumber(text, getpid()), "the PID as a whole number")
    }

    private func containsNumber<N: BinaryInteger>(_ text: String, _ number: N) -> Bool {
        text.range(of: "(?<![0-9])\(number)(?![0-9])", options: .regularExpression) != nil
    }

    func testSystemValuesAreEscaped() {
        var state = observed()
        state.providers = [.init(name: "*Evil* [link](x) # head", appBundleID: nil, features: nil, enabled: nil)]
        let text = ExposureReport.markdown(input(state))
        XCTAssertTrue(text.contains(##"\*Evil\* \[link\](x) \# head extension"##), text)
        XCTAssertFalse(text.contains("[link](x)"))
        XCTAssertTrue(text.contains("Installed; enabled state Unknown"))
    }

    // MARK: - PDF

    func testPDFHasPagesAndCarriesUnknownAndCaveats() throws {
        var state = unreadable()
        // A long fixture: many providers and hidden apps make the report run over several pages.
        state.providers = (1...40).map { .init(name: "Provider \($0)", appBundleID: nil, features: ["writingTools", "shortcuts"], enabled: $0 % 2 == 0) }
        state.hiddenFromSiriSuggestions = (1...60).map { "com.example.app\($0)" }
        let document = ExposureReport.document(input(state))
        let data = try ExposureReportPDF.render(document, page: .a4)
        XCTAssertGreaterThan(data.count, 1000)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "%PDF")
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 1)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Unknown"))
        XCTAssertTrue(text.contains("Provider 40"), "pagination must not drop the end of the report")
        XCTAssertTrue(text.contains("Page \(pdf.pageCount) of \(pdf.pageCount)"))
        XCTAssertTrue(text.contains("can lag System Settings"))
        XCTAssertTrue(text.contains("Nothing in it was uploaded"))
    }

    /// The bullet marker keeps its tab (for the hanging indent) while report text in the bullet is flattened.
    func testPDFBulletKeepsItsTabWhileFlatteningTheText() {
        let (text, _) = ExposureReportPDF.attributed([.bullet([.init("one\ttwo\nthree")], level: 0)])
        XCTAssertEqual(CFAttributedStringGetString(text) as String, "•\tone two three\n")
    }

    func testPDFNeverEndsAPageOnAHeading() throws {
        // Varying section lengths put headings at many positions relative to page ends.
        var blocks: [ExposureReport.Block] = [.title("Pagination")]
        for section in 1...30 {
            blocks.append(.heading("Heading \(section)"))
            for item in 0..<(section % 7 + 1) { blocks.append(.bullet([.init("Item \(section).\(item)")], level: 0)) }
        }
        let pdf = try XCTUnwrap(PDFDocument(data: try ExposureReportPDF.render(blocks, page: .letter)))
        XCTAssertGreaterThan(pdf.pageCount, 1)
        var all = ""
        for index in 0..<pdf.pageCount {
            let lines = (pdf.page(at: index)?.string ?? "").split(whereSeparator: \.isNewline).map(String.init)
                .filter { !$0.contains("Page ") }
            all += lines.joined(separator: "\n") + "\n"
            XCTAssertFalse(lines.last?.hasPrefix("Heading") ?? true, "page \(index + 1) ends on \(lines.last ?? "")")
        }
        XCTAssertTrue(all.contains("Item 30.2"), "nothing is dropped at page breaks")
        XCTAssertTrue(all.contains("Heading 1\n"))
    }

    func testShortPDFIsOnePageAndPageSizeFollowsChoice() throws {
        let state = ExposureState(appleIntelligence: false, siri: false, siriAIBeta: nil, siriAIAppInstalled: false,
                                  providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
        let blocks: [ExposureReport.Block] = [.title("Short"), .paragraph([.init("One line.")])]
        let letter = try XCTUnwrap(PDFDocument(data: try ExposureReportPDF.render(blocks, page: .letter)))
        XCTAssertEqual(letter.pageCount, 1)
        XCTAssertEqual(letter.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 612, height: 792))
        let a4 = try XCTUnwrap(PDFDocument(data: try ExposureReportPDF.render(ExposureReport.document(input(state)), page: .a4)))
        XCTAssertEqual(a4.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 595, height: 842))
        XCTAssertEqual(ExposureReportPDF.PageSize.forRegion("US"), .letter)
        XCTAssertEqual(ExposureReportPDF.PageSize.forRegion("CH"), .a4)
        XCTAssertEqual(ExposureReportPDF.PageSize.forRegion(nil), .a4)
    }
}

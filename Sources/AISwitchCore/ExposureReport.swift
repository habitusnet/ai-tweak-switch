import Foundation

/// A shareable report of the AI settings map, for an IT admin or a client: every reading with its
/// provenance, source and caveats, the user's confirmed answers with their macOS build, and what changed
/// since the last review. Built only from readings AI Switch already shows in Privacy; it reads no new
/// source and keeps nothing. Unknown stays Unknown, and every caveat carries over.
///
/// Left out on purpose: process details, PIDs, memory figures, the asset folder list and sizes, the
/// storage UID, journal records, prompts and responses, model, harness, routing and account readings,
/// the host and user name, paths in the user's home, and detailed error text.
///
/// Markdown and PDF are two renderings of the same `Block`s, so they cannot drift apart.
public enum ExposureReport {
    public struct Input: Sendable {
        public var state: ExposureState
        public var generated: Date
        /// Time zone for every date in the report; the app passes the current one.
        public var timeZone: TimeZone
        public var osVersion: String
        /// nil when the build can't be read; it then reads "build Unknown" and no answer can apply.
        public var osBuild: String?
        public var appVersion: String?
        public var appBuild: String?
        public var confirmed: ConfirmedSettings?
        /// The reviewed baseline; nil when none was saved or it can't be trusted.
        public var baseline: ExposureBaseline?
        /// A saved review exists but couldn't be read. Its error text never enters the report.
        public var baselineUnreadable: Bool
        /// A material limitation per reader, as Privacy shows it after the provenance.
        public var limitations: [ExposureReaderID: String]

        public init(state: ExposureState, generated: Date, timeZone: TimeZone, osVersion: String, osBuild: String?,
                    appVersion: String?, appBuild: String?, confirmed: ConfirmedSettings?, baseline: ExposureBaseline?,
                    baselineUnreadable: Bool, limitations: [ExposureReaderID: String]) {
            self.state = state; self.generated = generated; self.timeZone = timeZone
            self.osVersion = osVersion; self.osBuild = osBuild; self.appVersion = appVersion; self.appBuild = appBuild
            self.confirmed = confirmed; self.baseline = baseline; self.baselineUnreadable = baselineUnreadable
            self.limitations = limitations
        }
    }

    /// A run of text in one style.
    public struct Span: Equatable, Sendable {
        public enum Style: Sendable { case plain, bold, code }
        public let text: String
        public let style: Style
        public init(_ text: String, _ style: Style = .plain) { self.text = text; self.style = style }
    }

    public enum Block: Equatable, Sendable {
        case title(String)
        case heading(String)
        case paragraph([Span])
        /// A list item; level 0 is the outermost.
        case bullet([Span], level: Int)
        /// A notice read before the readings, such as the not-rechecked version notice.
        case notice([Span])
    }

    public static let title = "AI settings on this Mac"
    public static let uploadSentence = "AI Switch created this report on this Mac. Nothing in it was uploaded."
    public static let leftOutSentence = "Left out: process details, prompts and responses, models, coding-agent and account readings, the AI asset folder list and sizes, and paths in your home folder."

    // MARK: - Content

    public static func document(_ input: Input) -> [Block] {
        var blocks: [Block] = [.title(title)]
        let app = input.appVersion.map { "AI Switch \($0)\(input.appBuild.map { " (build \($0))" } ?? "")" } ?? "AI Switch version Unknown"
        blocks.append(.paragraph([.init("Generated \(timestamp(input.generated, input.timeZone)) · macOS \(input.osVersion) (build \(input.osBuild ?? "Unknown")) · \(app)")]))
        if !ExposureReader.isVerified(osVersion: input.osVersion) {
            blocks.append(.notice([.init("Note:", .bold),
                                   .init(" macOS \(ExposureReader.minorVersion(input.osVersion)) hasn't been checked with AI Switch; some readings may be incomplete.")]))
        }

        let state = input.state
        let changes = input.baseline.map { ExposureChange.between($0, current: state.rows) } ?? []
        let changed = Set(changes.map(\.label))
        let resolutions = Dictionary(uniqueKeysWithValues: state.rows.filter(\.readerID.needsUserCheck).map { row in
            (row.readerID, input.confirmed?.resolve(row.readerID, observed: observedValue(row), currentBuild: input.osBuild) ?? .none)
        })
        let confirmed = Set(resolutions.filter { $0.value.confirmedValue != nil }.keys)
        let summary = ExposureSummary.buckets(rows: state.rows, confirmed: confirmed).text
        if !summary.isEmpty { blocks.append(.paragraph([.init(summary)])) }

        for section in state.sections {
            blocks.append(.heading(section.title))
            for row in section.rows {
                blocks += rowBlocks(row, input: input, resolution: resolutions[row.readerID] ?? .none, changed: changed.contains(row.label))
            }
            blocks.append(.paragraph([.init("Caveat:", .bold), .init(" " + section.note)]))
        }

        blocks.append(.heading("What changed since your last review"))
        if input.baselineUnreadable {
            blocks.append(.paragraph([.init("The saved review could not be read, so changes are not listed.")]))
        } else if let baseline = input.baseline {
            let build = baseline.osBuild.map { " (build \($0))" } ?? ""
            blocks.append(.paragraph([.init("Reviewed \(day(baseline.reviewed, input.timeZone)) on macOS \(baseline.osVersion)\(build).")]))
            if changes.isEmpty {
                blocks.append(.paragraph([.init("No readings changed since that review.")]))
            } else {
                blocks += changes.map { .bullet([.init($0.sentence + ".")], level: 0) }
            }
            var seen = Set<ExposureReaderID>()
            let uncompared = ExposureChange.uncompared(baseline, current: state.rows)
            let labels = state.rows.filter { uncompared.contains($0.readerID) && seen.insert($0.readerID).inserted }.map(\.label)
            if !labels.isEmpty {
                blocks.append(.paragraph([.init("Not compared until the next review: \(labels.joined(separator: ", ")).")]))
            }
        } else {
            blocks.append(.paragraph([.init("No review has been saved, so changes are not listed.")]))
        }

        blocks.append(.heading("About this report"))
        blocks.append(.bullet([.init("Readings are observations of stored preferences and installed system files. Stored preferences do not verify feature behavior or network privacy.")], level: 0))
        blocks.append(.bullet([.init("Unknown means the source could not be read; it is never counted as Off. Needs checking means AI Switch can't read the setting.")], level: 0))
        blocks.append(.bullet([.init(uploadSentence)], level: 0))
        blocks.append(.bullet([.init(leftOutSentence)], level: 0))
        return blocks
    }

    private static func rowBlocks(_ row: ExposureState.Section.Row, input: Input, resolution: ConfirmedResolution, changed: Bool) -> [Block] {
        let reader = row.readerID
        let observed = observedValue(row)
        let directlyObservedManual = reader.needsUserCheck && observed != nil
        let level = row.nested ? 1 : 0
        var value = row.value
        var provenance: String
        if let answer = resolution.confirmedValue {
            value = answer ? reader.answerLabels.yes : reader.answerLabels.no
            provenance = "You confirmed"
        } else if directlyObservedManual {
            provenance = "Observed"
        } else if reader.needsUserCheck {
            provenance = "Needs checking"
        } else if row.isUnknown {
            provenance = "Unknown"
        } else {
            provenance = ExposureReaderID.profileSourced.contains(reader) && row.value != "None" ? "Set by a profile" : "Observed"
        }
        var details: [[Span]] = []
        let answer = input.confirmed?.answer(for: reader)
        switch resolution {
        case .confirmed(_, let answered):
            provenance += " on \(day(answered, input.timeZone)), macOS build \(answer?.osBuild ?? "Unknown")"
        case .expired(let answered):
            details.append([.init("Your answer from \(day(answered, input.timeZone)) on macOS build \(answer?.osBuild ?? "Unknown") no longer applies: macOS has changed since.")])
        case .unreadableBuild(let answered):
            details.append([.init("Your answer from \(day(answered, input.timeZone)) can't be applied: the current macOS build could not be read.")])
        case .conflict(let answered):
            details.append([.init("The observed reading differs from your answer saved on \(day(answered, input.timeZone)). The observed reading stays primary.")])
        case .none: break
        }
        var blocks: [Block] = [.bullet([.init("\(row.label):", .bold), .init(" \(value)")], level: level)]
        blocks.append(.bullet([.init("Provenance: \(provenance)")], level: level + 1))
        blocks += details.map { .bullet($0, level: level + 1) }
        if !row.nested {
            if let pane = reader.pane { blocks.append(.bullet([.init("Change it in: \(pane.path)")], level: level + 1)) }
            if let source = reader.source { blocks.append(.bullet([.init("Source: "), .init(source, .code)], level: level + 1)) }
            if !directlyObservedManual {
                if let limitation = input.limitations[reader] { blocks.append(.bullet([.init("Limitation: \(limitation)")], level: level + 1)) }
                if resolution.confirmedValue == nil, let how = reader.reviewInstruction {
                    blocks.append(.bullet([.init("How to check: \(how)")], level: level + 1))
                }
            }
            if reader == .profileRestrictions, input.state.blockedByProfile?.isEmpty == false {
                let major = input.osVersion.split(separator: ".").first.map(String.init) ?? input.osVersion
                blocks.append(.bullet([.init("Effect on macOS \(major) isn't verified.")], level: level + 1))
            }
            if reader == .removeMacAIMarker, input.state.removeMacAIMarker == true {
                blocks.append(.bullet([.init("The marker names RemoveMacAI's own profile; it doesn't show who installed it.")], level: level + 1))
            }
        }
        if changed { blocks.append(.bullet([.init("Changed since your last review", .bold)], level: level + 1)) }
        return blocks
    }

    /// The Boolean a manual-check row reads as, when it reads as one of its answers; as in Privacy.
    private static func observedValue(_ row: ExposureState.Section.Row) -> Bool? {
        switch row.value {
        case row.readerID.answerLabels.yes: true
        case row.readerID.answerLabels.no: false
        default: nil
        }
    }

    private static func timestamp(_ date: Date, _ zone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter(); formatter.timeZone = zone; formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func day(_ date: Date, _ zone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter(); formatter.timeZone = zone; formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }

    // MARK: - Markdown

    public static func markdown(_ input: Input) -> String { markdown(document(input)) }

    public static func markdown(_ blocks: [Block]) -> String {
        var out = ""
        var previous: Block?
        for block in blocks {
            if let previous {
                // List items stay one list; everything else is its own paragraph.
                if case .bullet = previous, case .bullet = block { out += "\n" } else { out += "\n\n" }
            }
            switch block {
            case .title(let text): out += "# " + escape(text)
            case .heading(let text): out += "## " + escape(text)
            case .paragraph(let spans): out += inline(spans)
            case .bullet(let spans, let level): out += String(repeating: "  ", count: level) + "- " + inline(spans)
            case .notice(let spans): out += "> " + inline(spans)
            }
            previous = block
        }
        return out + "\n"
    }

    private static func inline(_ spans: [Span]) -> String {
        spans.map { span in
            switch span.style {
            case .plain: escape(span.text)
            case .bold: "**" + escape(span.text) + "**"
            case .code: code(flatten(span.text))
            }
        }.joined()
    }

    private static func code(_ text: String) -> String {
        text.contains("`") ? "`` " + text + " ``" : "`" + text + "`"
    }

    /// Replaces control characters (line breaks, tabs) and the Unicode line and paragraph separators with a space, so a
    /// reading can't start a new line, block or list item in the report (eng review R8). Markdown and PDF both use it.
    public static func flatten(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) || scalar == "\u{2028}" || scalar == "\u{2029}" ? " " : scalar
        }))
    }

    /// Escapes the characters that would let a reading (a provider name, an app identifier) add Markdown
    /// structure: emphasis, links, headings, HTML, tables and code.
    public static func escape(_ text: String) -> String {
        var out = ""
        for character in flatten(text) {
            if "\\`*_[]#<>|".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }
}

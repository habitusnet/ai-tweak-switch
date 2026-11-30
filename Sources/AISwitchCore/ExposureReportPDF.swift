import CoreGraphics
import CoreText
import Foundation

/// Lays the report's blocks out as PDF pages with Core Text: no WebKit, no AppKit printing, and no
/// main-actor work, so it renders the same in tests and in the app.
public enum ExposureReportPDF {
    public enum PageSize: Equatable, Sendable {
        case a4, letter

        public var size: CGSize {
            switch self {
            case .a4: CGSize(width: 595, height: 842)
            case .letter: CGSize(width: 612, height: 792)
            }
        }

        /// US Letter where it is the customary paper size, A4 everywhere else. A convention, not read
        /// from the printer setup, so the renderer stays off AppKit.
        public static func forRegion(_ region: String?) -> PageSize {
            guard let region else { return .a4 }
            return ["US", "CA", "MX", "PH", "PR", "CL", "CO", "VE", "GT", "PA", "CR", "DO", "SV"].contains(region.uppercased()) ? .letter : .a4
        }

        public static var current: PageSize { forRegion(Locale.current.region?.identifier) }
    }

    public enum RenderError: Error, LocalizedError {
        case context
        public var errorDescription: String? { "The PDF could not be created." }
    }

    static let margin: CGFloat = 54
    static let footerHeight: CGFloat = 24

    public static func render(_ blocks: [ExposureReport.Block], page: PageSize = .current) throws -> Data {
        let (text, headings) = attributed(blocks)
        let pageRect = CGRect(origin: .zero, size: page.size)
        let body = CGRect(x: margin, y: margin + footerHeight, width: pageRect.width - 2 * margin,
                          height: pageRect.height - 2 * margin - footerHeight)
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let path = CGPath(rect: body, transform: nil)

        // First pass: the text range of every page, so each footer can say "of M".
        var frames: [CTFrame] = []
        var location = 0
        let length = CFAttributedStringGetLength(text)
        while location < length {
            var frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: 0), path, nil)
            var visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else { break }
            let end = location + visible.length
            // A heading is kept with what follows it: a page that would end on one ends before it instead.
            if end < length, let heading = headings.last(where: { $0.location > location && $0.location < end && NSMaxRange($0) == end }) {
                frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: heading.location - location), path, nil)
                visible = CTFrameGetVisibleStringRange(frame)
            }
            frames.append(frame)
            location += visible.length
        }
        if frames.isEmpty { frames.append(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)) }

        let data = NSMutableData()
        var mediaBox = pageRect
        let info: [CFString: Any] = [kCGPDFContextTitle: ExposureReport.title, kCGPDFContextCreator: "AI Switch"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else { throw RenderError.context }
        for (index, frame) in frames.enumerated() {
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            CTFrameDraw(frame, context)
            let footer = NSAttributedString(string: "\(ExposureReport.title) · Page \(index + 1) of \(frames.count)",
                                            attributes: attributes(font: font(.system, 8), gray: 0.4))
            let line = CTLineCreateWithAttributedString(footer)
            context.textPosition = CGPoint(x: margin, y: margin)
            CTLineDraw(line, context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    // MARK: - Layout

    /// The whole report as one attributed string, with the range of each heading for pagination.
    static func attributed(_ blocks: [ExposureReport.Block]) -> (CFAttributedString, [NSRange]) {
        let out = NSMutableAttributedString()
        var headings: [NSRange] = []
        for block in blocks {
            switch block {
            case .title(let raw):
                let text = ExposureReport.flatten(raw)
                out.append(NSAttributedString(string: text + "\n", attributes: attributes(font: font(.emphasizedSystem, 20), style: style(after: 6))))
            case .heading(let raw):
                let text = ExposureReport.flatten(raw)
                headings.append(NSRange(location: out.length, length: (text as NSString).length + 1))
                out.append(NSAttributedString(string: text + "\n", attributes: attributes(font: font(.emphasizedSystem, 14), style: style(before: 14, after: 4))))
            case .paragraph(let spans):
                append(spans, to: out, style: style(before: 4, after: 6))
            case .notice(let spans):
                append(spans, to: out, style: style(indent: 10, after: 6), gray: 0.15)
            case .bullet(let spans, let level):
                let indent = CGFloat(level) * 16
                let marker = level == 0 ? "•" : "–"
                // The marker and its tab are the renderer's own, so they skip the flattening applied to report text.
                append(spans, to: out, style: style(indent: indent, hanging: 12, after: 2), lead: marker + "\t")
            }
        }
        return (out as CFAttributedString, headings)
    }

    private static func append(_ spans: [ExposureReport.Span], to out: NSMutableAttributedString, style: CTParagraphStyle,
                               gray: CGFloat = 0, lead: String? = nil) {
        if let lead { out.append(NSAttributedString(string: lead, attributes: attributes(font: font(.system, 10.5), style: style, gray: gray))) }
        for span in spans {
            let font: CTFont = switch span.style {
            case .plain: font(.system, 10.5)
            case .bold: font(.emphasizedSystem, 10.5)
            case .code: font(.userFixedPitch, 9)
            }
            out.append(NSAttributedString(string: ExposureReport.flatten(span.text), attributes: attributes(font: font, style: style, gray: span.style == .code ? 0.3 : gray)))
        }
        out.append(NSAttributedString(string: "\n", attributes: attributes(font: font(.system, 10.5), style: style)))
    }

    private static func font(_ type: CTFontUIFontType, _ size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(type, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    private static func attributes(font: CTFont, style: CTParagraphStyle? = nil, gray: CGFloat = 0) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]
        if let style { out[NSAttributedString.Key(kCTParagraphStyleAttributeName as String)] = style }
        return out
    }

    /// A paragraph style; `hanging` indents wrapped lines past a tab stop, for list markers.
    private static func style(indent: CGFloat = 0, hanging: CGFloat = 0, before: CGFloat = 0, after: CGFloat = 0) -> CTParagraphStyle {
        var first = indent, head = indent + hanging, spaceBefore = before, spaceAfter = after
        let tab = CTTextTabCreate(.left, Double(indent + hanging), nil)
        let tabs = [tab] as CFArray
        var tabsRef: CFArray = tabs
        return withUnsafeBytes(of: &first) { firstPtr in
            withUnsafeBytes(of: &head) { headPtr in
                withUnsafeBytes(of: &spaceBefore) { beforePtr in
                    withUnsafeBytes(of: &spaceAfter) { afterPtr in
                        withUnsafeBytes(of: &tabsRef) { tabsPtr in
                            let settings = [
                                CTParagraphStyleSetting(spec: .firstLineHeadIndent, valueSize: MemoryLayout<CGFloat>.size, value: firstPtr.baseAddress!),
                                CTParagraphStyleSetting(spec: .headIndent, valueSize: MemoryLayout<CGFloat>.size, value: headPtr.baseAddress!),
                                CTParagraphStyleSetting(spec: .paragraphSpacingBefore, valueSize: MemoryLayout<CGFloat>.size, value: beforePtr.baseAddress!),
                                CTParagraphStyleSetting(spec: .paragraphSpacing, valueSize: MemoryLayout<CGFloat>.size, value: afterPtr.baseAddress!),
                                CTParagraphStyleSetting(spec: .tabStops, valueSize: MemoryLayout<CFArray>.size, value: tabsPtr.baseAddress!),
                            ]
                            return CTParagraphStyleCreate(settings, settings.count)
                        }
                    }
                }
            }
        }
    }
}

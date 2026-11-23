import AppKit

enum AboutPanel {
    static let summary = "AI Switch observes Siri and Apple Intelligence activity, records the Siri changes it makes so they can be restored, runs local models, and checks coding agents. It never edits, disables or removes a skill or agent, and never runs a program it finds."

    static var licencesURL: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("DependencyLicenses"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static func credits(licencesURL: URL?) -> NSAttributedString {
        let body = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let text = NSMutableAttributedString(string: summary, attributes: [.font: body, .foregroundColor: NSColor.labelColor])
        if let licencesURL {
            text.append(NSAttributedString(string: "\n\n", attributes: [.font: body]))
            text.append(NSAttributedString(string: "Licences", attributes: [.font: body, .link: licencesURL]))
        }
        return text
    }

    @MainActor static func show() {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits(licencesURL: licencesURL)])
        NSApp.activate()
    }
}

import AppKit
import SwiftUI
import UserNotifications

@main
struct AISwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    @StateObject private var updater: SoftwareUpdater

    init() {
        let model = AppModel(legacyDefaults: PreferenceMigration.legacyDefaults())
        _model = StateObject(wrappedValue: model)
        _updater = StateObject(wrappedValue: SoftwareUpdater(blocker: { [weak model] in model?.updateInstallBlocker }))
        // The delegate needs the model before any window appears, so a notification click that launches
        // the app, or arrives while the window is closed, still reaches it.
        AppDelegate.launchModel = model
    }
    var body: some Scene {
        Window("AI Switch", id: "workspace") {
            WorkspaceView(model: model).onAppear { delegate.model = model }
        }
        .defaultSize(width: 1060, height: 740)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit AI Switch") { model.requestQuit() }.keyboardShortcut("q")
            }
            CommandGroup(replacing: .appInfo) {
                Button("About AI Switch") { AboutPanel.show() }
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(because: updater.checkDisabledReason)
            }
            CommandGroup(replacing: .newItem) {
                Button("Save Harness Report…") { model.openWorkspace?(); model.saveHarnessReport() }
                    .disabled(because: model.saveHarnessReportDisabledReason)
                Button("Preview Diagnostic Export…") { model.openWorkspace?(); model.previewExport() }
                Button("Export AI Settings Report…") { model.openExposureReport() }
                    .disabled(because: model.exposureReportDisabledReason)
                Divider()
                Button("Save Conversation…") { model.openWorkspace?(); model.saveTranscript() }
                    .disabled(because: model.saveConversationDisabledReason)
                Button("Import Model Folder…") { model.openWorkspace?(); model.importModel() }
                    .disabled(because: model.modelSelectionDisabledReason)
            }
            CommandGroup(before: .sidebar) {
                Picker("Perspective", selection: $model.perspective) {
                    ForEach(Perspective.allCases) { Text($0.rawValue).tag($0) }
                }
                Divider()
                ForEach(Array(model.visibleSections.enumerated()), id: \.element) { index, section in
                    Button(section.rawValue) { model.show(section); model.openWorkspace?() }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
                Divider()
                // A menu item, not only the in-page link: link-style buttons don't take key equivalents, and menu
                // shortcuts follow macOS's per-layout remapping (Swiss German, for example).
                Button("Back") { model.goBack() }.keyboardShortcut("[")
                    .disabled(because: model.focusedTarget == nil ? "No focused task to return from." : nil)
                Button("Refresh Readings") { model.userRefresh() }.keyboardShortcut("r")
                Button("Stop Work") { model.stop() }.keyboardShortcut(".")
                    .disabled(because: model.stopDisabledReason)
                Divider()
            }
        }
        Settings {
            AppSettingsView(model: model, updater: updater)
                .onAppear { delegate.model = model }
        }
        MenuBarExtra {
            MenuSummary(model: model, updater: updater)
                .background(WindowReader { model.attachMenuWindow($0) })
                .onAppear { delegate.model = model }
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon is drawn at launch, before any window or the menu panel appears, so it is where
/// the model first learns how to open the workspace. Without this, a notification clicked while neither
/// had appeared this session would set its request and show nothing.
private struct MenuBarIcon: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.warning ? "exclamationmark.triangle.fill" : "brain")
            .accessibilityLabel(model.warning ? "AI Switch: warning" : "AI Switch")
            .onAppear {
                guard model.openWorkspace == nil else { return }
                let open = openWindow
                model.openWorkspace = { open(id: "workspace"); NSApp.activate() }
                if model.changesRequested { model.openWorkspace?() }
            }
    }
}

/// Reports the window hosting a SwiftUI view.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView { ReportingView(found: found) }
    func updateNSView(_ nsView: NSView, context: Context) {}
    private final class ReportingView: NSView {
        let found: (NSWindow?) -> Void
        init(found: @escaping (NSWindow?) -> Void) { self.found = found; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); found(window) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static var launchModel: AppModel?
    weak var model: AppModel?
    func applicationWillFinishLaunching(_ notification: Notification) {
        model = model ?? Self.launchModel
        UNUserNotificationCenter.current().delegate = self
    }
    /// Either notification opens Overview with What changed leading; nothing is marked reviewed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { model?.requestChangesOnOverview() }
    }
    func applicationDidBecomeActive(_ notification: Notification) { model?.applicationActivated() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !model.quitApproved else { return .terminateNow }
        model.requestQuit()
        return .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

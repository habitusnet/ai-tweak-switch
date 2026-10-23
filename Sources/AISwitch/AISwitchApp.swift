import AppKit
import SwiftUI
import UserNotifications

@main
struct AISwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        let model = AppModel(legacyDefaults: PreferenceMigration.legacyDefaults())
        _model = StateObject(wrappedValue: model)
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
                Button("Refresh Readings") { model.refresh() }.keyboardShortcut("r").disabled(model.refreshing)
                Button("Stop Work") { model.stop() }.keyboardShortcut(".")
                    .disabled(!model.busy || !model.inferencePhase.canStop)
                Divider()
            }
        }
        Settings {
            AppSettingsView(model: model)
                .onAppear { delegate.model = model; model.refreshPermissions() }
        }
        MenuBarExtra {
            MenuSummary(model: model)
                .background(WindowReader { model.attachMenuWindow($0) })
                .onAppear { delegate.model = model }
        } label: {
            Image(systemName: model.warning ? "exclamationmark.triangle.fill" : "brain")
                .accessibilityLabel(model.warning ? "AI Switch: warning" : "AI Switch")
        }
        .menuBarExtraStyle(.window)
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

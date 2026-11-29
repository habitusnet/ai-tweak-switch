import AISwitchCore
import SwiftUI

struct AppSettingsView: View {
    @ObservedObject var model: AppModel
    var updater: SoftwareUpdater?
    var body: some View {
        Form {
            // One line for what blocks every change here; each control's tooltip repeats it (design D10).
            if let reason = model.permissionDisabledReason {
                Section { Label(reason, systemImage: "exclamationmark.circle").fixedSize(horizontal: false, vertical: true) }
            }
            Section("Startup") { LoginPreferences(model: model) }
            Section("Apple Intelligence warnings") { WarningPreferences(model: model) }
            Section("Model storage") {
                Text(model.libraryRoot.path).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Choose Library…") { model.chooseLibrary() }
                    .disabled(because: model.libraryDisabledReason)
                Text("Changes apply to future downloads. Existing downloads and imported folders are not moved or deleted. Unload the current model before changing this location.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Coding agents") { HarnessOnlinePreferences(model: model) }
            if let updater { Section("Updates") { UpdatePreferencesView(updater: updater, model: model) } }
            Section("Data and recovery") {
                Text("Conversations stay in memory unless you explicitly save them. Older resolved history is removed on launch and checked hourly while the app runs with writable recovery storage. Unresolved recovery records are retained.")
                RecoveryStorageNotice(model: model)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !model.message.isEmpty {
                VStack(spacing: 0) {
                    Divider()
                    StatusMessageView(model: model)
                }
            }
        }
        .frame(width: 580, height: 630)
        .onAppear { model.refreshPermissionsOnAppearance() }
    }
}

struct LoginPreferences: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
                .disabled(because: model.loginDisabledReason)
            EvidenceValue(label: "Login-item status", value: model.loginItemState.label)
            Text(model.loginItemState.explanation).font(.callout).foregroundStyle(.secondary)
            if let reason = model.permissionDisabledReason { Text(reason).font(.callout) }
            AdaptiveActions {
                Button("Open Login Items…") { model.openLoginSettings() }
                Button("Refresh Status") { model.refreshPermissions() }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

struct WarningPreferences: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Warn me when preferences read as On", isOn: Binding(get: { model.keepOff }, set: model.enableWarnings))
                .disabled(because: model.permissionDisabledReason)
            EvidenceValue(label: "Notification delivery", value: model.notificationStatus)
            Text("In-app warnings follow this preference. Notification delivery also depends on macOS permission, alert settings, and Focus. Denial does not disable in-app warnings. What macOS reports to AI Switch can differ from System Settings; check there to be sure.")
                .font(.callout).foregroundStyle(.secondary)
            AdaptiveActions {
                Button("Open Notification Settings…") { model.openNotificationSettings() }
                Button("Refresh Status") { model.refreshPermissions() }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

/// Native controls keep their intrinsic labels; stack actions when text no longer fits.
struct AdaptiveActions<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { content }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

struct RecoveryStorageNotice: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(model.canWrite ? "Recovery history ready" : "Recovery storage status",
                  systemImage: model.canWrite ? "checkmark.circle" : "lock")
                .font(.headline)
            if !model.canWrite {
                Text(model.recoveryStatus).font(.callout).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .contain)
    }
}

import AISwitchCore
import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

@main
struct AISwitchApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: model.warning ? "exclamationmark.triangle.fill" : "brain")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var procs: [ProcInfo] = []
    @Published var siriOn: Bool?
    @Published var aiOptedIn: Bool?
    @Published var message = ""
    @Published var keepOff: Bool {
        didSet { UserDefaults.standard.set(keepOff, forKey: "keepIntelligenceOff"); check() }
    }
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var timer: Timer?
    let os = SystemSettings.osVersion()

    init() {
        keepOff = UserDefaults.standard.bool(forKey: "keepIntelligenceOff")
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var warning: Bool { Guard.shouldWarn(keepOff: keepOff, optedIn: aiOptedIn) }

    func total(_ g: Feature) -> UInt64 {
        procs.filter { $0.feature == g }.reduce(0) { $0 + ($1.footprint ?? 0) }
    }

    func refresh() {
        procs = ProcessProbe.snapshot()
        siriOn = SystemSettings.siriEnabled()
        aiOptedIn = SystemSettings.intelligenceOptedIn(SystemSettings.optInValues())
        check()
    }

    /// Notify once per OS version when "keep off" is set and Apple Intelligence is on again.
    func check() {
        let last = UserDefaults.standard.string(forKey: "notifiedOS")
        guard Guard.shouldNotify(keepOff: keepOff, optedIn: aiOptedIn, os: os, lastNotifiedOS: last) else { return }
        UserDefaults.standard.set(os, forKey: "notifiedOS")
        let os = os
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let n = UNMutableNotificationContent()
            n.title = "Apple Intelligence is on again"
            n.body = "macOS \(os) turned it back on. Open AI Switch to turn it off."
            UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "ai-on-\(os)", content: n, trigger: nil))
        }
    }

    func setSiri(_ on: Bool) {
        do {
            try SystemSettings.setSiri(on)
            message = on ? "Siri turned on." : "Siri turned off."
        } catch {
            message = "Could not change Siri: \(error.localizedDescription)"
        }
        refresh()
    }

    /// Helpers that refused SIGTERM (owned by a system user); offered to "Quit as admin…".
    @Published var lockedPids: [pid_t] = []

    func reclaim() {
        let before = total(.intelligence) + total(.siri)
        let res = ProcessProbe.reclaim(procs)
        if res.isEmpty { message = "No idle helpers running."; return }
        lockedPids = res.filter { !$0.2 }.map(\.1)
        let quit = res.count - lockedPids.count
        settle(before: before, prefix: "Quit \(quit) helper(s)",
               suffix: lockedPids.isEmpty ? "" : " \(lockedPids.count) system-owned helper(s) need admin.")
    }

    func reclaimAsAdmin() {
        let before = total(.intelligence) + total(.siri)
        let pids = lockedPids
        Task.detached {
            let ok = ProcessProbe.reclaimAsAdmin(pids)
            await MainActor.run {
                if ok { self.lockedPids = [] }
                self.settle(before: before, prefix: ok ? "Quit \(pids.count) system helper(s)" : "Cancelled",
                            suffix: "")
            }
        }
    }

    private func settle(before: UInt64, prefix: String, suffix: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.refresh()
            let after = self.total(.intelligence) + self.total(.siri)
            let freed = before > after ? (before - after).megabytes : "0 MB"
            self.message = "\(prefix), freed \(freed).\(suffix) macOS relaunches helpers when something asks."
        }
    }

    func openSettings() { NSWorkspace.shared.open(SystemSettings.settingsURL) }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @State private var showProcs = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("AI Switch").font(.headline)

            section(.intelligence) {
                HStack {
                    Text(aiStatus).foregroundStyle(model.warning ? .orange : .secondary)
                    Spacer()
                    Button("Open Settings…") { model.openSettings() }
                }
                Toggle("Keep off — warn me if an update turns it back on", isOn: $model.keepOff)
                    .toggleStyle(.checkbox).font(.callout)
            }

            section(.siri) {
                Toggle("Siri enabled", isOn: Binding(
                    get: { model.siriOn ?? false },
                    set: { model.setSiri($0) }))
                .toggleStyle(.switch)
                .disabled(model.siriOn == nil)
            }

            Divider()
            HStack {
                Button("Free memory now") { model.reclaim() }
                if !model.lockedPids.isEmpty {
                    Button("Quit as admin…") { model.reclaimAsAdmin() }
                        .help("Asks for your password: these helpers run as the _modelmanagerd system user")
                }
                Spacer()
                Button(showProcs ? "Hide processes" : "Show processes") { showProcs.toggle() }
                    .buttonStyle(.link)
            }
            if showProcs {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(model.procs) { p in
                            HStack {
                                Text(p.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(p.footprint?.megabytes ?? "—").monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }.font(.caption)
                        }
                    }
                }.frame(maxHeight: 180)
            }
            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Text("macOS \(model.os)").font(.caption).foregroundStyle(.secondary)
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { model.refresh() }
    }

    private var aiStatus: String {
        switch model.aiOptedIn {
        case .some(true): return "On"
        case .some(false): return "Off"
        case .none: return "Unknown"
        }
    }

    @ViewBuilder
    private func section<C: View>(_ g: Feature, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(g.rawValue).font(.subheadline.weight(.semibold))
                Spacer()
                let n = model.procs.filter { $0.feature == g }.count
                Text("\(n) proc · \(model.total(g).megabytes)").font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            content()
        }
    }
}

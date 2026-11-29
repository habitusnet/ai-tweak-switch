import AISwitchCore
import SwiftUI

/// Harnesses › Apps: the catalogued coding agents as cards, found ones first, each with an Oversee toggle and
/// catalogued commands to copy. AI Switch never runs an agent or a command
/// (docs/superpowers/specs/2026-11-29-apps-integrations-oversight.md).
struct AgentAppsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var oversight: OversightController

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)]

    var body: some View {
        let cards = AgentAppsPresentation.cards(model.harness, catalogue: HarnessPresentation.catalogue)
        // Redraws once a minute so ages and passed resets update without rereading (accounts D13).
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 20) {
                Text("Oversee an agent to keep its endpoint, cached usage and check status current while AI Switch is open. "
                     + "Commands are copied for you to run; AI Switch never runs an agent or a command.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                section("On this Mac") {
                    if cards.found.isEmpty {
                        Text("No catalogued coding agent was found in the places AI Switch looks.").foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(cards.found) { card in
                                FoundAgentCard(model: model, oversight: oversight, card: card, now: context.date)
                            }
                        }
                    }
                }
                if !cards.notFound.isEmpty {
                    section("Not found") {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(cards.notFound) { card in missingCard(card) }
                        }
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func missingCard(_ card: AgentAppsPresentation.Card) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "terminal").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.entry.label)
                if let note = card.note { Text(note).font(.caption) }
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One found agent: name, check status, Oversee, its readings while overseen, and its commands.
private struct FoundAgentCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var oversight: OversightController
    let card: AgentAppsPresentation.Card
    let now: Date
    @State private var copiedID: String?

    private var entry: HarnessEntry { card.entry }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                header
                if let integrity = card.integrity {
                    Label(integrity.text, systemImage: integrity.symbol)
                        .font(.callout)
                        .foregroundStyle(integrity.failed ? Color.red : Color.secondary)
                        .accessibilityLabel("Check status: \(integrity.text)")
                }
                Toggle("Oversee", isOn: Binding(get: { oversight.isOverseen(entry.id) },
                                                set: { oversight.set(entry.id, on: $0) }))
                    .toggleStyle(.switch)
                    .accessibilityHint("Keeps \(entry.label)'s readings current while AI Switch is open")
                if oversight.isOverseen(entry.id) {
                    overseen
                } else {
                    Text("Readings update at each check and when Harnesses opens.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                let commands = entry.sourcedCommands
                if !commands.isEmpty {
                    Divider()
                    ForEach(commands) { command in commandRow(command) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "terminal").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.label).font(.headline).accessibilityAddTraits(.isHeader)
                if let publisher = entry.publisher { Text(publisher).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    @ViewBuilder private var overseen: some View {
        ToolSummaryView(model: model, entry: entry, now: now)
        if !oversight.watchesFiles {
            Text("Not watching files in this session.").font(.caption).foregroundStyle(.secondary)
        } else if let caption = AgentAppsPresentation.watchCaption(oversight.watchStates(entry.id)) {
            Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if OversightWatchPlan.paths(for: entry, home: FileManager.default.homeDirectoryForCurrentUser).isEmpty {
            Text("No state file is catalogued for \(entry.label), so readings update at each check only.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let changed = oversight.lastChange[entry.id] {
            Text("Last change seen " + changed.formatted(date: .omitted, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func commandRow(_ command: AgentCommand) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(command.label).font(.callout.weight(.medium))
                Spacer(minLength: 8)
                Button(copiedID == command.id ? "Copied" : "Copy Command") {
                    if AgentAppsPresentation.copy(command) {
                        copiedID = command.id
                        model.announce("Copied \(command.command)")
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            if copiedID == command.id { copiedID = nil }
                        }
                    }
                }
                .accessibilityLabel("Copy command: \(command.label)")
            }
            Text(command.command).font(.callout.monospaced()).textSelection(.enabled)
            let notes = [AgentAppsPresentation.kindLabel(command), AgentAppsPresentation.serverNote(command, catalogue: HarnessPresentation.catalogue)]
                .compactMap { $0 }.joined(separator: " · ")
            Text(notes).font(.caption).foregroundStyle(.secondary)
            Text(command.purpose).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(AgentAppsPresentation.sourceCaption(command)).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

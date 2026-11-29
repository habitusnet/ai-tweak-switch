import Foundation

public struct Capability: Identifiable, Sendable {
    public enum Kind: String, Sendable { case observation = "Observation", control = "Control", guidance = "Guidance" }
    public let id: String
    public let name: String
    public let category: String
    public let kind: Kind
    public let purpose: String
    public let source: String
    public let tradeoff: String
    public let recovery: String
    public let destination: String
    public let sourceURL: URL?
}

public enum Capabilities {
    public static let all: [Capability] = [
        .init(id: "system.memory", name: "Memory pressure", category: "Understand this Mac", kind: .observation,
              purpose: "Check resource conditions before demanding work.", source: "Kernel pressure level; unavailable values remain Unknown.",
              tradeoff: "A pressure reading does not identify which app caused it.", recovery: "Read-only.", destination: "Overview", sourceURL: nil),
        .init(id: "ai.activity", name: "AI process activity", category: "Understand this Mac", kind: .observation,
              purpose: "Inspect known Siri and Apple Intelligence helpers and their measured memory.", source: "Darwin process APIs and top; process names catalogued on macOS 27.0.1 and 27.2.1.",
              tradeoff: "An incomplete catalog or missing readings cannot establish inactivity.", recovery: "Read-only.", destination: "Overview", sourceURL: nil),
        .init(id: "ai.preferences", name: "Apple Intelligence preferences", category: "Privacy", kind: .observation,
              purpose: "Inspect observed opt-in preferences and open Apple's controls.", source: "Undocumented numeric preference keys; interpretation may change with macOS.",
              tradeoff: "Stored preferences do not verify feature behavior or network privacy.", recovery: "Read-only; changes happen in System Settings.", destination: "Privacy", sourceURL: nil),
        .init(id: "siri.preference", name: "Siri preference", category: "Privacy", kind: .control,
              purpose: "Change the observed Siri preference with a recorded original and readback.", source: "com.apple.assistant.support / Assistant Enabled; experimental preference adapter.",
              tradeoff: "Restarts Siri. Readback verifies the preference only, not functional behavior.", recovery: "Restore recorded value only if the current value still matches our change.", destination: "Privacy", sourceURL: nil),
        .init(id: "helpers.reclaim", name: "Reclaim helper memory", category: "Prepare for work", kind: .control,
              purpose: "Ask explicitly allowlisted, same-user helpers to terminate.", source: "Fresh process identity and UID checks; SIGTERM only.",
              tradeoff: "May interrupt an active request. Helpers can restart. Idle state is not observable. Helpers owned by macOS need the administrator quit.", recovery: "Cannot restore the previous process state.", destination: "Overview", sourceURL: nil),
        .init(id: AdminQuitStep.capability, name: "Quit a macOS-owned helper (administrator)", category: "Prepare for work", kind: .control,
              purpose: "Ask macOS for the administrator password once to send one SIGTERM to an approved helper that macOS owns.",
              source: "A fixed /bin/kill command for one validated PID through osascript with administrator privileges; fresh identity and name checks.",
              tradeoff: "No helper is approved yet, so none is offered. Helpers can restart, and the PID could be reused while the password dialog is open.",
              recovery: "Cannot restore the previous process state. The request is recorded in History; nothing is installed or kept.", destination: "Overview", sourceURL: nil),
        .init(id: "plan.actions", name: "Plan several changes", category: "Prepare for work", kind: .control,
              purpose: "Review a Siri change, endpoint changes and helper termination together, then run them one at a time.",
              source: "The same checks and records as each single action, checked again right before each step runs.",
              tradeoff: "Stops at the first step that fails or changed since review. The order is a sequencing choice, not a claim of effect.",
              recovery: "Restore Completed Changes undoes restorable steps newest first; helper termination can't be undone.", destination: "History", sourceURL: nil),
        .init(id: "workload.awake", name: "Keep awake for a workload", category: "Prepare for work", kind: .control,
              purpose: "Optionally prevent idle system sleep during local generation.", source: "IOKit power-management assertion; released when the task ends.",
              tradeoff: "Can increase battery use. Does not prevent explicit sleep or lid-close sleep.", recovery: "Release the session's assertion; no persistent power settings are changed.", destination: "Local AI",
              sourceURL: URL(string: "https://developer.apple.com/documentation/iokit/1557134-iopmassertioncreatewithname")),
        .init(id: "privacy.profileNames", name: "Configuration profile names", category: "Privacy", kind: .observation,
              purpose: "See which installed configuration profiles exist and which AI restrictions each one sets.",
              source: "/usr/bin/profiles, read once with the administrator password; field names come from administrator scripts, not Apple documentation.",
              tradeoff: "Needs the administrator password for each read. Names stay in memory and are gone when AI Switch quits.",
              recovery: "Read-only; nothing is saved or exported.", destination: "Privacy", sourceURL: nil),
        .init(id: "privacy.report", name: "AI settings report", category: "Privacy", kind: .observation,
              purpose: "Save the AI settings map, with every caveat and Unknown reading, as a Markdown or PDF file to share.",
              source: "The same readings as Privacy, your confirmed answers, and what changed since your last review.",
              tradeoff: "A snapshot at the time it is saved. Process details, prompts, account data and home-folder paths are left out.",
              recovery: "Changes nothing on this Mac; the file is saved only where you choose.", destination: "Privacy", sourceURL: nil),
        .init(id: "privacy.settings", name: "Review Mac privacy permissions", category: "Privacy", kind: .guidance,
              purpose: "Review which apps can access protected data in System Settings.", source: "Apple's Privacy & Security interface.",
              tradeoff: "AI Switch does not inspect or change other apps' grants.", recovery: "Manage permissions in System Settings.", destination: "Privacy", sourceURL: nil),
        .init(id: "mlx.session", name: "Local text inference", category: "Run local AI", kind: .control,
              purpose: "Prepare a model, chat locally, compare bounded settings, and unload it.", source: "Pinned Swift MLX runtime; Apple silicon and packaged Metal resources required.",
              tradeoff: "Model download uses the network. Generation consumes shared memory, power, and CPU/GPU time.", recovery: "Cancel generation and unload. Imported model files stay user-owned.", destination: "Local AI",
              sourceURL: URL(string: "https://github.com/ml-explore/mlx-swift-lm")),
        .init(id: "harness.integrity", name: "Coding-agent integrity", category: "Coding agents", kind: .observation,
              purpose: "Find each coding agent on this Mac and check it against its publisher's own proof.",
              source: "File metadata, static manifests and Apple code signatures; publisher registries only when online checks are on.",
              tradeoff: "Checks run while AI Switch is open, so a one-off run between checks can go unseen. Some publishers offer no proof to check.",
              recovery: "Read-only; fixing is done by the person, from the steps shown.", destination: "Harnesses", sourceURL: nil),
        .init(id: "harness.baseline", name: "Skills and agents baseline", category: "Coding agents", kind: .observation,
              purpose: "Keep a redacted copy of coding agents' skills, agents, hooks and MCP entries to show what changed.",
              source: "Text files in each harness's own folders at user scope; settings files keep only hook and MCP entries.",
              tradeoff: "Risk flags are pattern matches worth reading, not verdicts. Project folders are not read yet.",
              recovery: "Read-only; AI Switch never edits, disables or removes a skill.", destination: "Harnesses", sourceURL: nil),
        .init(id: "harness.routing", name: "Harness request routing", category: "Coding agents", kind: .observation,
              purpose: "See which endpoint each coding agent's settings name: its publisher's service, a local server, or another host.",
              source: "One catalogued base-URL setting per settings file, keeping scheme, host and port only.",
              tradeoff: "A setting isn't the actual destination: shell profiles, launch variables and project settings aren't read.",
              recovery: "Read-only.", destination: "Harnesses", sourceURL: nil),
        .init(id: "harness.routing.guidance", name: "Point a harness at a local server", category: "Coding agents", kind: .guidance,
              purpose: "Copy the publisher-documented setting that points a coding agent at a local model server, and how to undo it.",
              source: "Publisher documentation, cited beside the text.",
              tradeoff: "A local model may lack the tool use and context length a coding agent expects.",
              recovery: "AI Switch changes nothing; remove the setting to go back.", destination: "Harnesses", sourceURL: nil),
        .init(id: RouteEditRecord.capability, name: "Use a local server for a harness", category: "Coding agents", kind: .control,
              purpose: "Point a coding agent's catalogued base-URL setting at a local model server AI Switch sees listening.",
              source: "One key in the harness's user settings file; the original value is recorded before the change and read back after it.",
              tradeoff: "Readback verifies the file, not the harness's behavior; a local model may lack the tool use and context length it expects. AI Switch never starts the harness or a server.",
              recovery: "Restore Original writes the recorded value back only while the setting still reads what AI Switch wrote.",
              destination: "Harnesses", sourceURL: nil),
        .init(id: "harness.oversight", name: "Oversee a coding agent", category: "Coding agents", kind: .observation,
              purpose: "Keep a chosen agent's endpoint, cached usage and check status current while AI Switch is open.",
              source: "Change notifications for the agent's catalogued settings and state files; their contents are read only by the existing readings.",
              tradeoff: "Off by default. Each change leads to a re-read, at most once every 15 seconds.",
              recovery: "Read-only; turn Oversee off to stop watching.", destination: "Harnesses", sourceURL: nil),
        .init(id: "local.servers", name: "Local model servers", category: "Run local AI", kind: .observation,
              purpose: "See which recognized local model servers listen, whether other devices can reach them, and which model files forward to the cloud.",
              source: "Kernel socket state for matched process names, and the server's own model files. No request is sent.",
              tradeoff: "Only recognized servers are listed; the model folder isn't proven to be the one the running server uses.",
              recovery: "Read-only.", destination: "Local AI", sourceURL: nil),
        .init(id: "harness.accounts", name: "Harness plans and usage", category: "Coding agents", kind: .observation,
              purpose: "See the plan and usage windows each coding agent cached, and how old they are.",
              source: "Listed non-secret fields of the harness's own state file; never a credential file. No network.",
              tradeoff: "Cached by the harness, so it may be old or from another sign-in; it is never shown as live.",
              recovery: "Read-only.", destination: "Harnesses", sourceURL: nil)
    ] + listedRefreshCapabilities

    /// How to make each harness refresh its own usage cache (accounts spec A2), by harness id. Empty until the
    /// owner's cache lifecycle check finds an action that rewrites the cache (owner gate 7, D10).
    public static let accountRefreshGuidance: [String: String] = [:]

    /// "Refresh a harness's usage" is listed only when A2 has text for at least one harness (D19).
    static func accountRefreshCapabilities(guidance: [String: String]) -> [Capability] {
        guidance.isEmpty ? [] : [
            .init(id: "harness.accounts.refresh", name: "Refresh a harness's usage", category: "Coding agents", kind: .guidance,
                  purpose: "Learn which action makes a coding agent refresh its own cached usage.", source: "The owner's cache lifecycle check.",
                  tradeoff: "AI Switch runs nothing; the harness refreshes its own cache.", recovery: "Read-only.",
                  destination: "Harnesses", sourceURL: nil)
        ]
    }

    private static var listedRefreshCapabilities: [Capability] { accountRefreshCapabilities(guidance: accountRefreshGuidance) }
}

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
              purpose: "Inspect known Siri and Apple Intelligence helpers and their measured memory.", source: "Darwin process APIs and top; process names catalogued on macOS 27.0.1.",
              tradeoff: "An incomplete catalog or missing readings cannot establish inactivity.", recovery: "Read-only.", destination: "Overview", sourceURL: nil),
        .init(id: "ai.preferences", name: "Apple Intelligence preferences", category: "Privacy", kind: .observation,
              purpose: "Inspect observed opt-in preferences and open Apple's controls.", source: "Undocumented numeric preference keys; interpretation may change with macOS.",
              tradeoff: "Stored preferences do not verify feature behavior or network privacy.", recovery: "Read-only; changes happen in System Settings.", destination: "Privacy", sourceURL: nil),
        .init(id: "siri.preference", name: "Siri preference", category: "Privacy", kind: .control,
              purpose: "Change the observed Siri preference with a recorded original and readback.", source: "com.apple.assistant.support / Assistant Enabled; experimental preference adapter.",
              tradeoff: "Restarts Siri. Readback verifies the preference only, not functional behavior.", recovery: "Restore recorded value only if the current value still matches our change.", destination: "Privacy", sourceURL: nil),
        .init(id: "helpers.reclaim", name: "Reclaim helper memory", category: "Prepare for work", kind: .control,
              purpose: "Ask explicitly allowlisted, same-user helpers to terminate.", source: "Fresh process identity and UID checks; SIGTERM only.",
              tradeoff: "May interrupt an active request. Helpers can restart. Idle state is not observable. Elevated termination is unavailable.", recovery: "Cannot restore the previous process state.", destination: "Overview", sourceURL: nil),
        .init(id: "workload.awake", name: "Keep awake for a workload", category: "Prepare for work", kind: .control,
              purpose: "Optionally prevent idle system sleep during local generation.", source: "IOKit power-management assertion; released when the task ends.",
              tradeoff: "Can increase battery use. Does not prevent explicit sleep or lid-close sleep.", recovery: "Release the session's assertion; no persistent power settings are changed.", destination: "Local AI",
              sourceURL: URL(string: "https://developer.apple.com/documentation/iokit/1557134-iopmassertioncreatewithname")),
        .init(id: "privacy.settings", name: "Review Mac privacy permissions", category: "Privacy", kind: .guidance,
              purpose: "Review which apps can access protected data in System Settings.", source: "Apple's Privacy & Security interface.",
              tradeoff: "AI Switch does not inspect or change other apps' grants.", recovery: "Manage permissions in System Settings.", destination: "Privacy", sourceURL: nil),
        .init(id: "mlx.session", name: "Local text inference", category: "Run local AI", kind: .control,
              purpose: "Prepare a model, chat locally, compare bounded settings, and unload it.", source: "Pinned Swift MLX runtime; Apple silicon and packaged Metal resources required.",
              tradeoff: "Model download uses the network. Generation consumes shared memory, power, and CPU/GPU time.", recovery: "Cancel generation and unload. Imported model files stay user-owned.", destination: "Local AI",
              sourceURL: URL(string: "https://github.com/ml-explore/mlx-swift-lm")),
    ]
}

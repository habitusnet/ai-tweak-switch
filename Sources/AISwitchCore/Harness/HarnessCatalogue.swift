import Foundation

/// How a harness copy seems to have been installed: an inference from where it lives, never a verified fact.
public enum InstallMethod: String, Codable, Sendable {
    case homebrew, npmGlobal, applications, nativeInstaller, versionManager, agentOrchestrator, pythonTool, oneOffRunner, unknown
}

public enum SourceKind: String, Codable, Sendable { case npm, homebrewCask, homebrewFormula, githubRelease, vendorDownload, pypi }

public enum ExtensionKind: String, Codable, Sendable { case skill, agent, command, plugin, settingsHooksAndMCP }

/// A place prefix: `~/…` (home-relative), `/…` (absolute), or `*/…` (a run of path components anywhere,
/// for prefixes such as npm's that vary with the Node installation).
public struct InstallPlace: Codable, Sendable, Hashable {
    public let method: InstallMethod
    public let pattern: String
}

/// Where a publisher releases a harness. `redirectHosts` are the only other hosts an online check may follow.
public struct OfficialSource: Codable, Sendable, Hashable {
    public let method: InstallMethod
    public let kind: SourceKind
    public let name: String
    public let redirectHosts: [String]
}

public struct ExtensionSource: Codable, Sendable, Hashable {
    public let kind: ExtensionKind
    public let path: String
}

public struct HarnessEntry: Codable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let executables: [String]
    public let installPlaces: [InstallPlace]
    public let officialSources: [OfficialSource]
    /// The Apple Developer team that signs the vendor's native build; nil when not established from evidence.
    public let teamID: String?
    public let extensionSources: [ExtensionSource]
}

/// The pinned list of coding-agent harnesses AI Switch knows. Facts and their sources: docs/THIRD_PARTY_FACTS.md.
public struct HarnessCatalogue: Codable, Sendable {
    public let version: Int
    public let oneOffRunnerRoots: [String]
    public let harnesses: [HarnessEntry]

    public init(version: Int, oneOffRunnerRoots: [String], harnesses: [HarnessEntry]) {
        self.version = version; self.oneOffRunnerRoots = oneOffRunnerRoots; self.harnesses = harnesses
    }

    public static func bundled() throws -> HarnessCatalogue {
        guard let url = Bundle.module.url(forResource: "Harnesses", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        return try decode(Data(contentsOf: url))
    }

    public static func decode(_ data: Data) throws -> HarnessCatalogue {
        let catalogue = try JSONDecoder().decode(HarnessCatalogue.self, from: data)
        let patterns = catalogue.oneOffRunnerRoots + catalogue.harnesses.flatMap { $0.installPlaces.map(\.pattern) + $0.extensionSources.map(\.path) }
        guard patterns.allSatisfy(isSafePattern) else { throw CocoaError(.fileReadCorruptFile) }
        return catalogue
    }

    public static func isSafePattern(_ pattern: String) -> Bool {
        let rest: Substring
        if pattern.hasPrefix("~/") || pattern.hasPrefix("*/") { rest = pattern.dropFirst(2) }
        else if pattern.hasPrefix("/") { rest = pattern.dropFirst() }
        else { return false }
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }
    }
}

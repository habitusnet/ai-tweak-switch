import Foundation

/// How a harness copy seems to have been installed: an inference from where it lives, never a verified fact.
public enum InstallMethod: String, Codable, Sendable {
    case homebrew, npmGlobal, applications, nativeInstaller, versionManager, agentOrchestrator, pythonTool, oneOffRunner, unknown
}

public enum SourceKind: String, Codable, Sendable { case npm, homebrewCask, homebrewFormula, githubRelease, vendorDownload, pypi }

public enum ExtensionKind: String, Codable, Sendable { case skill, agent, command, plugin, settingsHooksAndMCP, instructions }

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
    /// Whose service the harness uses when nothing redirects it (for "likely uses *publisher*'s service"); nil when not catalogued.
    public let publisher: String?
    /// Catalogued base-URL settings, read by `RoutingSnapshot` (routing spec R1). Nil or empty reads "Not catalogued".
    public let routeSettings: [RouteSetting]?
    /// The harness's non-credential account cache, read by `AccountSnapshot` (accounts spec A1). Nil reads "Not catalogued".
    public let accountState: AccountStateSpec?
    /// True when the harness is believed to keep its plan only in its credential file, which AI Switch never opens.
    public let planInCredentialFile: Bool?
    /// Commands the Apps screen copies for the person to run (never run by AI Switch); only sourced ones show.
    public let commands: [AgentCommand]?
}

/// Which settings level a route setting belongs to; managed readings are shown first and never merged with user ones.
public enum RouteSettingScope: String, Codable, Sendable { case managed, user }

/// One JSON settings file and the dotted key path of one base-URL setting in it (e.g. `env.ANTHROPIC_BASE_URL`).
public struct RouteSetting: Codable, Sendable, Hashable {
    public let scope: RouteSettingScope
    public let path: String
    public let keyPath: String
    /// The API the harness speaks through this setting (`anthropic`, `openai`); routing control (R3) offers only servers
    /// that document it. Nil: not offered.
    public let api: String?
}

/// A recognized local model server: process names matched exactly, its default port, and where its model files live.
public struct LocalServerSpec: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let processNames: [String]
    public let defaultPort: Int
    /// The model folder AI Switch reads for cloud-forwarded models; nil when the server has no supported model reader.
    public let modelFolder: String?
    /// APIs the server's documentation names (`anthropic`, `openai`), matched against a route setting's `api`.
    public let apis: [String]?
    /// True while the entry comes from published documentation only, not yet checked on this Mac (routing control spec).
    public let documentationOnly: Bool?
    /// Where the documentation says model files live; shown as text, never read.
    public let documentedModelFolder: String?
}

public enum TimestampUnit: String, Codable, Sendable { case milliseconds, seconds }

public enum AccountFieldType: String, Codable, Sendable { case string, bool, date }

/// One displayed profile field. String values show only when listed in `displayNames`; anything else reads
/// "Unrecognized value" and the raw string is dropped (accounts D9).
public struct AccountField: Codable, Sendable, Hashable {
    public let keyPath: String
    public let type: AccountFieldType
    public let label: String
    public let displayNames: [String: String]?
}

public struct AccountTimestamp: Codable, Sendable, Hashable {
    public let keyPath: String
    public let unit: TimestampUnit
}

public struct UsageWindowSpec: Codable, Sendable, Hashable {
    public let id: String
    public let label: String
    public let utilizationPath: String
    public let resetsAtPath: String
}

/// The account cache of one harness (accounts spec, field table). Identity paths are compared and never retained.
public struct AccountStateSpec: Codable, Sendable, Hashable {
    public let path: String
    public let profile: [AccountField]
    public let profileFetchedAt: AccountTimestamp
    public let usageFetchedAt: AccountTimestamp
    public let usageWindows: [UsageWindowSpec]
    public let profileIdentityPath: String
    public let usageIdentityPath: String
}

/// The pinned list of coding-agent harnesses AI Switch knows. Facts and their sources: docs/THIRD_PARTY_FACTS.md.
public struct HarnessCatalogue: Codable, Sendable {
    public let version: Int
    public let oneOffRunnerRoots: [String]
    public let harnesses: [HarnessEntry]
    /// Recognized local model servers (routing spec); nil when the catalogue lists none.
    public let localServers: [LocalServerSpec]?

    public init(version: Int, oneOffRunnerRoots: [String], harnesses: [HarnessEntry], localServers: [LocalServerSpec]? = nil) {
        self.version = version; self.oneOffRunnerRoots = oneOffRunnerRoots; self.harnesses = harnesses; self.localServers = localServers
    }

    public static func bundled() throws -> HarnessCatalogue {
        guard let url = Bundle.module.url(forResource: "Harnesses", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        return try decode(Data(contentsOf: url))
    }

    public static func decode(_ data: Data) throws -> HarnessCatalogue {
        let catalogue = try JSONDecoder().decode(HarnessCatalogue.self, from: data)
        let patterns = catalogue.oneOffRunnerRoots
            + catalogue.harnesses.flatMap { entry in
                entry.installPlaces.map(\.pattern) + entry.extensionSources.map(\.path)
                    + (entry.routeSettings ?? []).map(\.path) + [entry.accountState?.path].compactMap { $0 }
            }
            + (catalogue.localServers ?? []).compactMap(\.modelFolder)
        guard patterns.allSatisfy(isSafePattern), !patterns.contains(where: { $0.hasPrefix("*/") && isReadPath($0, in: catalogue) })
        else { throw CocoaError(.fileReadCorruptFile) }
        return catalogue
    }

    /// Files and folders that are read directly (route settings, account state, model folders) must name one place:
    /// `~/…` or `/…`, never the `*/…` wildcard that install places use.
    private static func isReadPath(_ path: String, in catalogue: HarnessCatalogue) -> Bool {
        catalogue.harnesses.contains { ($0.routeSettings ?? []).contains { $0.path == path } || $0.accountState?.path == path }
            || (catalogue.localServers ?? []).contains { $0.modelFolder == path }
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

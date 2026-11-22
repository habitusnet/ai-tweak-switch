import Foundation

/// The account state each catalogued harness has cached on disk, outside its credential files (accounts spec A1).
///
/// The state file is read once through `BoundedFile`, parsed in memory with `JSONSerialization`, and dropped: only the
/// catalogued fields survive, string values only as allowlisted display names (D9), and the two account identifiers
/// only as their comparison result (D8). Three groups are shape-checked independently (D11): the profile fields, the
/// identity comparison, and each usage window. Freshness is derived from the clock when the view draws (D13, D22).
public struct AccountSnapshot: Sendable, Equatable {
    /// One entry per catalogued harness id.
    public let harnesses: [String: HarnessAccount]
    public let takenAt: Date

    public init(harnesses: [String: HarnessAccount], takenAt: Date) {
        self.harnesses = harnesses; self.takenAt = takenAt
    }

    public static let empty = AccountSnapshot(harnesses: [:], takenAt: .distantPast)

    /// The cap for one account state file (D7): `~/.claude.json` measured 258 KB on 21 Nov 2026.
    public static let fileCap = 8 * 1024 * 1024

    /// Blocking file reads; call off the main actor.
    public static func read(catalogue: HarnessCatalogue, home: URL, now: Date = Date()) -> AccountSnapshot {
        read(catalogue: catalogue, home: home, now: now,
             readFile: { BoundedFile.read($0, cap: fileCap) },
             pause: { Thread.sleep(forTimeInterval: 0.2) })
    }

    /// Test seam: an injected file reader and the pause before the one retry after a parse failure (D5).
    static func read(catalogue: HarnessCatalogue, home: URL, now: Date,
                     readFile: (String) -> Result<Data, BoundedFile.Failure>, pause: () -> Void) -> AccountSnapshot {
        var result: [String: HarnessAccount] = [:]
        for entry in catalogue.harnesses {
            if let spec = entry.accountState {
                result[entry.id] = readAccount(spec, path: expand(spec.path, home: home), readFile: readFile, pause: pause)
            } else if entry.planInCredentialFile == true {
                result[entry.id] = .planInCredentialFile
            } else {
                result[entry.id] = .notCatalogued
            }
        }
        return AccountSnapshot(harnesses: result, takenAt: now)
    }

    static func expand(_ path: String, home: URL) -> String {
        path.hasPrefix("~/") ? home.appendingPathComponent(String(path.dropFirst(2))).path : path
    }

    private enum Attempt { case done(HarnessAccount), notJSON }

    private static func readAccount(_ spec: AccountStateSpec, path: String,
                                    readFile: (String) -> Result<Data, BoundedFile.Failure>, pause: () -> Void) -> HarnessAccount {
        func attempt() -> Attempt {
            switch readFile(path) {
            case .failure(.missing): return .done(.fileMissing)
            case .failure(let failure): return .done(.unreadable(reason: failure.reason))
            case .success(let data):
                guard let object = try? JSONSerialization.jsonObject(with: data) else { return .notJSON }
                return .done(.read(AccountReading(parsing: object as? [String: Any] ?? [:], spec: spec)))
            }
        }
        if case .done(let account) = attempt() { return account }
        // Claude Code may have been mid-rewrite: wait and read once more (D5).
        pause()
        if case .done(let account) = attempt() { return account }
        return .unreadable(reason: "Not valid JSON")
    }
}

public enum HarnessAccount: Sendable, Equatable {
    /// The harness has no sourced, non-credential account cache in the catalogue.
    case notCatalogued
    /// The plan is believed to sit only in the harness's credential file, which AI Switch never opens.
    case planInCredentialFile
    case fileMissing
    /// A `BoundedFile` reason ("File too large", …), or "Not valid JSON" after the retry. Never a path or content.
    case unreadable(reason: String)
    case read(AccountReading)
}

public struct AccountReading: Sendable, Equatable {
    public let profile: ProfileGroup
    /// Nil when missing, unparsable, or outside the years 2000 to 2100 (D3). A future date is kept; the app judges it.
    public let profileFetchedAt: Date?
    public let identity: CacheIdentity
    /// One per catalogued window, in catalogue order.
    public let usageWindows: [UsageWindowReading]
    /// Same rule as `profileFetchedAt`. Not part of any window's shape (D22).
    public let usageFetchedAt: Date?

    public init(profile: ProfileGroup, profileFetchedAt: Date?, identity: CacheIdentity,
                usageWindows: [UsageWindowReading], usageFetchedAt: Date?) {
        self.profile = profile; self.profileFetchedAt = profileFetchedAt; self.identity = identity
        self.usageWindows = usageWindows; self.usageFetchedAt = usageFetchedAt
    }

    /// Reads only the catalogued fields from a transiently parsed file; nothing else in `root` is retained.
    init(parsing root: [String: Any], spec: AccountStateSpec) {
        profile = Self.profileGroup(root, spec.profile)
        profileFetchedAt = AccountValues.timestamp(AccountValues.value(root, spec.profileFetchedAt.keyPath), unit: spec.profileFetchedAt.unit)
        usageFetchedAt = AccountValues.timestamp(AccountValues.value(root, spec.usageFetchedAt.keyPath), unit: spec.usageFetchedAt.unit)
        if let profileID = AccountValues.value(root, spec.profileIdentityPath) as? String, !profileID.isEmpty,
           let usageID = AccountValues.value(root, spec.usageIdentityPath) as? String, !usageID.isEmpty {
            identity = profileID == usageID ? .matches : .differs
        } else {
            identity = .unknown
        }
        usageWindows = spec.usageWindows.map { window in
            let state: UsageWindowState
            if let utilization = AccountValues.integer(AccountValues.value(root, window.utilizationPath)),
               let text = AccountValues.value(root, window.resetsAtPath) as? String,
               let resetsAt = AccountValues.date(text) {
                state = .value(utilization: utilization, resetsAt: resetsAt)
            } else {
                state = .formatNotRecognized
            }
            return UsageWindowReading(id: window.id, label: window.label, state: state)
        }
    }

    private static func profileGroup(_ root: [String: Any], _ fields: [AccountField]) -> ProfileGroup {
        var result: [ProfileField] = []
        for field in fields {
            let raw = AccountValues.value(root, field.keyPath)
            let value: ProfileValue
            switch field.type {
            case .string:
                guard let text = raw as? String else { return .formatNotRecognized }
                // Allowlist only (D9): an unlisted value is dropped here, never kept.
                if let name = field.displayNames?[text] { value = .text(name) } else { value = .unrecognizedValue }
            case .bool:
                guard let flag = AccountValues.bool(raw) else { return .formatNotRecognized }
                value = .flag(flag)
            case .date:
                guard let text = raw as? String, let date = AccountValues.date(text) else { return .formatNotRecognized }
                value = .date(date)
            }
            result.append(ProfileField(label: field.label, value: value))
        }
        return .fields(result)
    }
}

/// Every profile field present with its expected type, or "Format not recognized" for the whole profile group (D11).
public enum ProfileGroup: Sendable, Equatable {
    case formatNotRecognized
    case fields([ProfileField])
}

public struct ProfileField: Sendable, Equatable {
    public let label: String
    public let value: ProfileValue

    public init(label: String, value: ProfileValue) { self.label = label; self.value = value }
}

public enum ProfileValue: Sendable, Equatable {
    /// An allowlisted display name from the catalogue, never the raw value.
    case text(String)
    /// The raw string wasn't on the allowlist and was dropped (D9).
    case unrecognizedValue
    case flag(Bool)
    case date(Date)
}

/// Whether the usage cache and the cached profile name the same account. Proves only that the two caches agree,
/// not which account the harness is signed in to now (D8). The identifiers are compared and never retained.
public enum CacheIdentity: Sendable, Equatable { case matches, differs, unknown }

public struct UsageWindowReading: Sendable, Equatable {
    public let id: String
    public let label: String
    public let state: UsageWindowState

    public init(id: String, label: String, state: UsageWindowState) { self.id = id; self.label = label; self.state = state }
}

/// A window's shape is an integer utilization and a parsable reset time (D11, D22). Utilization is kept as cached;
/// no range is imposed (values were within 0 to 100 on 21 Nov 2026, and the meaning awaits owner gate 7).
public enum UsageWindowState: Sendable, Equatable {
    case formatNotRecognized
    case value(utilization: Int, resetsAt: Date)
}

public enum AccountFreshness: Sendable, Equatable {
    /// Fetch time present and not in the future.
    case fetched(Date)
    /// Now is past the window's reset time: the number describes a window that has since reset (D6).
    case resetSinceFetch
    /// Fetch time missing, unparsable, outside 2000 to 2100, or in the future (DR16).
    case fetchTimeUnknown
}

extension UsageWindowReading {
    /// Clock-derived when the view draws (D6, D13, D22): a passed reset outranks an unknown fetch time.
    /// Nil when the window's format isn't recognized.
    public func freshness(fetchedAt: Date?, now: Date) -> AccountFreshness? {
        guard case .value(_, let resetsAt) = state else { return nil }
        if now > resetsAt { return .resetSinceFetch }
        guard let fetchedAt, fetchedAt <= now else { return .fetchTimeUnknown }
        return .fetched(fetchedAt)
    }
}

extension HarnessAccount {
    /// Export-safe summary: presence and states only, never names, tiers, percentages, dates or reasons.
    public var exportState: String {
        switch self {
        case .notCatalogued: return "not catalogued"
        case .planInCredentialFile: return "plan in credential file"
        case .fileMissing: return "file missing"
        case .unreadable: return "unreadable"
        case .read(let reading):
            let profile = reading.profile == .formatNotRecognized ? "format not recognized" : "ok"
            let recognized = reading.usageWindows.filter { $0.state != .formatNotRecognized }.count
            let identity: String
            switch reading.identity {
            case .matches: identity = "matches"
            case .differs: identity = "differs"
            case .unknown: identity = "unknown"
            }
            return "read: profile \(profile); usage windows \(recognized)/\(reading.usageWindows.count); identity \(identity)"
        }
    }

    /// `exportState` plus each window's freshness state at `now`, still without values or dates.
    public func exportState(now: Date) -> String {
        guard case .read(let reading) = self, !reading.usageWindows.isEmpty else { return exportState }
        let states = reading.usageWindows.map { window -> String in
            switch window.freshness(fetchedAt: reading.usageFetchedAt, now: now) {
            case nil: return "format not recognized"
            case .fetched: return "fetched"
            case .resetSinceFetch: return "reset since fetch"
            case .fetchTimeUnknown: return "fetch time unknown"
            }
        }
        return exportState + "; freshness " + states.joined(separator: ", ")
    }
}

/// Typed lookups into a transiently parsed JSON object.
enum AccountValues {
    /// Follows a dotted key path through nested objects.
    static func value(_ root: [String: Any], _ keyPath: String) -> Any? {
        var current: Any? = root
        for key in keyPath.split(separator: ".", omittingEmptySubsequences: false) {
            guard let object = current as? [String: Any] else { return nil }
            current = object[String(key)]
        }
        return current
    }

    /// A JSON `true`/`false` only; a number is not a flag.
    static func bool(_ raw: Any?) -> Bool? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// A JSON integer only: booleans and numbers written with a fraction or exponent are refused.
    static func integer(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        switch String(cString: number.objCType) {
        case "c", "C", "s", "S", "i", "I", "l", "L", "q":
            return Int(number.int64Value)
        case "Q":
            return Int(exactly: number.uint64Value)
        default:
            return nil
        }
    }

    /// 2000-01-01T00:00:00Z and 2101-01-01T00:00:00Z.
    static let earliest = Date(timeIntervalSince1970: 946_684_800)
    static let latest = Date(timeIntervalSince1970: 4_133_980_800)

    /// An integer timestamp in the catalogue's unit; nil outside the years 2000 to 2100 (D3), so a seconds value
    /// read as milliseconds (1970) reads Unknown.
    static func timestamp(_ raw: Any?, unit: TimestampUnit) -> Date? {
        guard let value = integer(raw) else { return nil }
        let seconds = unit == .milliseconds ? Double(value) / 1000 : Double(value)
        let date = Date(timeIntervalSince1970: seconds)
        return date >= earliest && date < latest ? date : nil
    }

    /// ISO 8601 internet date-time, with fractional seconds first and without them second (D2); anything else nil.
    static func date(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }
}

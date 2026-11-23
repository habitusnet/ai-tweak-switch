import CryptoKit
import Foundation

/// One text file of a captured item. The text is local app data only: it never reaches the journal, logs,
/// the diagnostic export or a report file.
public struct BaselineFile: Codable, Sendable, Hashable {
    public let relativePath: String
    public let sha256: String
    public let text: String
}

/// A skill, agent, command, or a settings file's hook and MCP entries, as captured at one moment.
public struct BaselineItem: Codable, Sendable, Hashable {
    public let id: String
    public let harnessID: String
    public let kind: ExtensionKind
    public let name: String
    public let placeLabel: String
    public let linkTargetLabel: String?
    public let files: [BaselineFile]
    public let sha256: String
    /// The plugin an item came from; nil for items outside the plugin cache and for stored build 16 items.
    public let origin: ItemOrigin?

    /// Identifies the same plugin item across versions and places; nil without an origin.
    public var moveKey: String? { origin.map { "\(harnessID)|\(kind.rawValue)|\($0.key)|\(name)" } }

    init(harnessID: String, kind: ExtensionKind, name: String, placeLabel: String, linkTargetLabel: String?, files: [BaselineFile],
         origin: ItemOrigin? = nil) {
        self.origin = origin
        self.id = "\(harnessID)|\(kind.rawValue)|\(placeLabel)"
        self.harnessID = harnessID; self.kind = kind; self.name = name; self.placeLabel = placeLabel
        self.linkTargetLabel = linkTargetLabel
        self.files = files.sorted { $0.relativePath < $1.relativePath }
        self.sha256 = Self.digest(self.files.map { "\($0.relativePath):\($0.sha256)" }.joined(separator: "\n"))
    }

    static func digest(_ text: String) -> String { digest(Data(text.utf8)) }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

/// Something the capture saw but did not read: a link out of the home folder, a loop, a file too large.
public struct BaselineFlag: Codable, Sendable, Hashable {
    public let placeLabel: String
    public let reason: String
}

/// Reads each harness's extension sources at user scope. Text files only, bounded, following symlinks up to
/// `maxLinkDepth` with a loop guard; a link that leaves the home folder is flagged and not read.
public struct BaselineCapture {
    public static let maxFileBytes = 256 * 1024
    /// A settings file is read whole before its hook and MCP entries are extracted, so it gets a larger cap.
    public static let maxSettingsBytes = 8 * maxFileBytes
    public static let maxFilesPerItem = 200
    public static let maxLinkDepth = 4
    static let maxWalkDepth = 6
    static let textExtensions: Set<String> = ["md", "json", "toml", "yaml", "yml", "txt", "sh", "bash", "zsh", "py", "js", "mjs", "cjs", "ts"]

    let catalogue: HarnessCatalogue
    let home: URL
    let fileManager = FileManager.default

    public init(catalogue: HarnessCatalogue, home: URL) { self.catalogue = catalogue; self.home = home }

    public func capture() -> (items: [BaselineItem], flags: [BaselineFlag], unreadable: [String]) {
        var context = Context()
        for entry in catalogue.harnesses {
            for source in entry.extensionSources {
                guard source.path.hasPrefix("~/") else { continue }
                let path = home.appendingPathComponent(String(source.path.dropFirst(2))).path
                switch source.kind {
                case .skill: folders(in: path, harness: entry.id, kind: .skill, prefix: nil, &context)
                case .agent, .command: markdownFiles(in: path, harness: entry.id, kind: source.kind, prefix: nil, &context)
                case .plugin: plugins(in: path, harness: entry.id, &context)
                case .settingsHooksAndMCP: settings(at: path, harness: entry.id, &context)
                case .instructions: instructionFile(at: path, harness: entry.id, &context)
                }
            }
        }
        return (context.items, context.flags, context.unreadable)
    }

    struct Context {
        var items: [BaselineItem] = []; var flags: [BaselineFlag] = []; var unreadable: [String] = []
        var installed: InstalledPlugins??
    }

    private func label(_ path: String) -> String { HarnessCopyFinder.placeLabel(path, home: home) }

    private var canonicalHome: String {
        guard let resolved = realpath(home.path, nil) else { return home.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private func isInsideHome(_ path: String) -> Bool {
        let base = canonicalHome
        return path == base || path.hasPrefix(base + "/")
    }

    /// A source root is read only when it, with every link along its path resolved, stays in the home folder.
    /// A root that doesn't exist reads as nothing, silently.
    private func readableRoot(_ path: String, _ context: inout Context) -> Bool {
        guard kindOf(path) != nil, let resolved = realpath(path, nil) else { return false }
        defer { free(resolved) }
        guard isInsideHome(String(cString: resolved)) else {
            context.flags.append(BaselineFlag(placeLabel: label(path), reason: "A link to a place outside your home folder; not read."))
            return false
        }
        return true
    }

    /// Resolves a link for reading: nil (with a flag) when it loops or leaves the home folder.
    private func follow(_ path: String, _ context: inout Context) -> String? {
        guard let resolved = realpath(path, nil) else {
            context.flags.append(BaselineFlag(placeLabel: label(path), reason: "A link that loops or points nowhere; not read."))
            return nil
        }
        defer { free(resolved) }
        let target = String(cString: resolved)
        guard isInsideHome(target) else {
            context.flags.append(BaselineFlag(placeLabel: label(path), reason: "A link to a place outside your home folder; not read."))
            return nil
        }
        return target
    }

    private func kindOf(_ path: String) -> mode_t? {
        var info = stat()
        return lstat(path, &info) == 0 ? info.st_mode & S_IFMT : nil
    }

    /// A folder that exists but can't be listed is recorded as unreadable, never treated as empty.
    private func children(_ path: String, _ context: inout Context) -> [String] {
        do { return try fileManager.contentsOfDirectory(atPath: path).sorted() } catch {
            var info = stat()
            if stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR {
                context.flags.append(BaselineFlag(placeLabel: label(path), reason: "Could not be read; its earlier copy is kept."))
                context.unreadable.append(label(path))
            }
            return []
        }
    }

    /// Each folder (or link to one) under `path` is one item holding every text file inside it.
    private func folders(in path: String, harness: String, kind: ExtensionKind, prefix: String?, origin: ItemOrigin? = nil, _ context: inout Context) {
        guard readableRoot(path, &context) else { return }
        for child in children(path, &context) {
            let full = (path as NSString).appendingPathComponent(child)
            var root = full
            var targetLabel: String?
            switch kindOf(full) {
            case S_IFLNK:
                guard let target = follow(full, &context) else { continue }
                guard kindOf(target) == S_IFDIR else { continue }
                root = target; targetLabel = label(target)
            case S_IFDIR: break
            default: continue
            }
            let files = textFiles(under: root, &context)
            context.items.append(BaselineItem(harnessID: harness, kind: kind, name: prefix.map { "\($0)/\(child)" } ?? child,
                                              placeLabel: label(full), linkTargetLabel: targetLabel, files: files, origin: origin))
        }
    }

    /// Every text file under `root`, following links within bounds; each directory is visited once.
    private func textFiles(under root: String, _ context: inout Context) -> [BaselineFile] {
        var files: [BaselineFile] = []
        var visited = Set<String>()
        if let canonical = realpath(root, nil) { visited.insert(String(cString: canonical)); free(canonical) }
        var queue: [(path: String, relative: String, depth: Int, links: Int)] = [(root, "", 0, 0)]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for child in children(current.path, &context) {
                let full = (current.path as NSString).appendingPathComponent(child)
                let relative = current.relative.isEmpty ? child : "\(current.relative)/\(child)"
                var target = full
                var links = current.links
                if kindOf(full) == S_IFLNK {
                    guard links < Self.maxLinkDepth else {
                        context.flags.append(BaselineFlag(placeLabel: label(full), reason: "Too many links in a row; not read.")); continue
                    }
                    guard let resolved = follow(full, &context) else { continue }
                    target = resolved; links += 1
                }
                switch kindOf(target) {
                case S_IFDIR:
                    guard current.depth + 1 < Self.maxWalkDepth else { continue }
                    guard visited.insert(target).inserted else {
                        context.flags.append(BaselineFlag(placeLabel: label(full), reason: "A link back to a folder already read; not read again.")); continue
                    }
                    queue.append((target, relative, current.depth + 1, links))
                case S_IFREG:
                    guard Self.textExtensions.contains((child as NSString).pathExtension.lowercased()) else { continue }
                    guard files.count < Self.maxFilesPerItem else {
                        context.flags.append(BaselineFlag(placeLabel: label(full), reason: "More than \(Self.maxFilesPerItem) files; the rest were not read.")); return files
                    }
                    if let file = readText(target, relative: relative, flagAs: full, &context) { files.append(file) }
                default: continue
                }
            }
        }
        return files
    }

    /// `path` is already resolved, so the bounded read's `O_NOFOLLOW` refuses a link swapped in after the walk
    /// checked it, and its `fstat` refuses a FIFO or device, instead of a stat followed by a separate read.
    private func readText(_ path: String, relative: String, flagAs: String, _ context: inout Context) -> BaselineFile? {
        let data: Data
        switch BoundedFile.read(path, cap: Self.maxFileBytes) {
        case .success(let read): data = read
        case .failure(.missing): return nil
        case .failure(.tooLarge):
            context.flags.append(BaselineFlag(placeLabel: label(flagAs), reason: "Larger than \(Self.maxFileBytes / 1024) KiB; not copied.")); return nil
        case .failure:
            context.flags.append(BaselineFlag(placeLabel: label(flagAs), reason: "Not readable as text; not copied.")); return nil
        }
        guard let text = String(data: data, encoding: .utf8) else {
            context.flags.append(BaselineFlag(placeLabel: label(flagAs), reason: "Not readable as text; not copied.")); return nil
        }
        return BaselineFile(relativePath: relative, sha256: BaselineItem.digest(data), text: text)
    }

    /// Each Markdown file at any depth (up to the walk limit) is one item named by its path without `.md`.
    private func markdownFiles(in path: String, harness: String, kind: ExtensionKind, prefix: String?, origin: ItemOrigin? = nil, _ context: inout Context) {
        guard readableRoot(path, &context) else { return }
        var queue: [(String, String, Int)] = [(path, "", 0)]
        var visited = Set<String>()
        while !queue.isEmpty {
            let (directory, relative, depth) = queue.removeFirst()
            for child in children(directory, &context) {
                let full = (directory as NSString).appendingPathComponent(child)
                var target = full
                var targetLabel: String?
                if kindOf(full) == S_IFLNK {
                    guard let resolved = follow(full, &context) else { continue }
                    target = resolved; targetLabel = label(resolved)
                }
                let name = relative.isEmpty ? child : "\(relative)/\(child)"
                switch kindOf(target) {
                case S_IFDIR where depth + 1 < Self.maxWalkDepth:
                    if visited.insert(target).inserted { queue.append((target, name, depth + 1)) }
                case S_IFREG where (child as NSString).pathExtension.lowercased() == "md":
                    guard let file = readText(target, relative: child, flagAs: full, &context) else { continue }
                    let itemName = (name as NSString).deletingPathExtension
                    context.items.append(BaselineItem(harnessID: harness, kind: kind, name: prefix.map { "\($0)/\(itemName)" } ?? itemName,
                                                      placeLabel: label(full), linkTargetLabel: targetLabel, files: [file], origin: origin))
                default: continue
                }
            }
        }
    }

    /// Claude Code's plugin cache: `<root>/<marketplace>/<plugin>/<version>/`. One version of each plugin is read,
    /// so older cached versions don't read as conflicting copies: the one the installed-plugin list names when its
    /// install path is exactly one of that plugin's version folders, otherwise the most recently changed one with
    /// an unknown version.
    private func plugins(in root: String, harness: String, _ context: inout Context) {
        guard readableRoot(root, &context) else { return }
        if context.installed == nil { context.installed = .some(InstalledPlugins.read(home: home)) }
        let installed = context.installed.flatMap { $0 }
        for marketplace in children(root, &context) {
            let marketplacePath = (root as NSString).appendingPathComponent(marketplace)
            guard kindOf(marketplacePath) == S_IFDIR else { continue }
            for plugin in children(marketplacePath, &context) {
                let pluginPath = (marketplacePath as NSString).appendingPathComponent(plugin)
                guard kindOf(pluginPath) == S_IFDIR else { continue }
                let versions = children(pluginPath, &context).map { (pluginPath as NSString).appendingPathComponent($0) }.filter { kindOf($0) == S_IFDIR }
                var chosen: String?
                var version: String?
                if let entry = installed?.entries["\(plugin)@\(marketplace)"], let target = Self.resolved(entry.installPath),
                   let match = versions.first(where: { Self.resolved($0) == target }) {
                    chosen = match; version = entry.version
                }
                guard let latest = chosen ?? versions.max(by: { modified($0) < modified($1) }) else { continue }
                let origin = ItemOrigin(marketplace: marketplace, plugin: plugin, version: version)
                let prefix = plugin
                folders(in: (latest as NSString).appendingPathComponent("skills"), harness: harness, kind: .skill, prefix: prefix, origin: origin, &context)
                markdownFiles(in: (latest as NSString).appendingPathComponent("agents"), harness: harness, kind: .agent, prefix: prefix, origin: origin, &context)
                markdownFiles(in: (latest as NSString).appendingPathComponent("commands"), harness: harness, kind: .command, prefix: prefix, origin: origin, &context)
                settings(at: (latest as NSString).appendingPathComponent("hooks/hooks.json"), harness: harness, origin: origin, &context)
                settings(at: (latest as NSString).appendingPathComponent(".mcp.json"), harness: harness, origin: origin, &context)
            }
        }
    }

    private static func resolved(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    private func modified(_ path: String) -> Date {
        ((try? fileManager.attributesOfItem(atPath: path))?[.modificationDate] as? Date) ?? .distantPast
    }

    /// A coding agent's instruction file (CLAUDE.md, AGENTS.md) is one item holding its one text file.
    private func instructionFile(at path: String, harness: String, _ context: inout Context) {
        guard let fileKind = kindOf(path) else { return }
        guard readableRoot((path as NSString).deletingLastPathComponent, &context) else { return }
        var target = path
        if fileKind == S_IFLNK { guard let resolved = follow(path, &context) else { return }; target = resolved }
        guard kindOf(target) == S_IFREG else { return }
        let name = (path as NSString).lastPathComponent
        guard let file = readText(target, relative: name, flagAs: path, &context) else { return }
        context.items.append(BaselineItem(harnessID: harness, kind: .instructions, name: name, placeLabel: label(path),
                                          linkTargetLabel: target == path ? nil : label(target), files: [file]))
    }

    /// A settings file is never copied whole: only its hook and MCP entries, redacted.
    private func settings(at path: String, harness: String, origin: ItemOrigin? = nil, _ context: inout Context) {
        var target = path
        guard let fileKind = kindOf(path) else { return }
        // A linked parent folder must not lead outside home; a link at the file itself is flagged by `follow`.
        guard readableRoot((path as NSString).deletingLastPathComponent, &context) else { return }
        if fileKind == S_IFLNK { guard let resolved = follow(path, &context) else { return }; target = resolved }
        guard kindOf(target) == S_IFREG else { return }
        guard case .success(let data) = BoundedFile.read(target, cap: Self.maxSettingsBytes) else {
            context.flags.append(BaselineFlag(placeLabel: label(path), reason: "Too large or unreadable; not copied.")); return
        }
        let name = (path as NSString).lastPathComponent
        let extracted = name.hasSuffix(".toml")
            ? SettingsExtractor.extractTOML(String(decoding: data, as: UTF8.self))
            : SettingsExtractor.extractJSON(data, wholeFile: name == "hooks.json")
        guard let extracted else { return }
        let file = BaselineFile(relativePath: name, sha256: BaselineItem.digest(extracted), text: extracted)
        context.items.append(BaselineItem(harnessID: harness, kind: .settingsHooksAndMCP, name: name,
                                          placeLabel: label(path), linkTargetLabel: target == path ? nil : label(target), files: [file], origin: origin))
    }
}

public struct StoredItem: Codable, Sendable {
    public var current: BaselineItem
    public var firstSeen: Date
    public var lastChanged: Date
    /// Earlier copies, newest first, at most `BaselineStore.historyLimit`.
    public var history: [BaselineItem]
}

public struct StoredBaseline: Codable, Sendable {
    public var version: Int
    public var uid: UInt32
    public var items: [String: StoredItem]
}

/// What a baselined item looked like when the person last marked the baseline as reviewed.
public struct ReviewedEntry: Codable, Sendable, Equatable {
    public let sha256: String
    public let name: String
    /// The plugin the item came from when reviewed; nil outside the plugin cache and in build 16 files.
    public let origin: ItemOrigin?
    public init(sha256: String, name: String, origin: ItemOrigin? = nil) { self.sha256 = sha256; self.name = name; self.origin = origin }

    /// The reviewed item's `BaselineItem.moveKey`, with harness and kind taken from its id; nil without an origin.
    public func moveKey(id: String) -> String? {
        guard let origin else { return nil }
        let parts = id.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        return "\(parts[0])|\(parts[1])|\(origin.key)|\(name)"
    }
}

/// The reviewed baseline (`harness-reviewed.json`, owner-only `AppDataFile`): new and changed items are listed
/// against it, so a change stays listed until the person marks it reviewed. Written on the first check, like
/// the exposure baseline, and never overwritten while unreadable.
public struct ReviewedBaseline: Codable, Sendable {
    public static let fileName = "harness-reviewed.json"
    public var version: Int = 1
    public var uid: UInt32 = getuid()
    public var reviewedAt: Date
    public var items: [String: ReviewedEntry]

    public init(reviewedAt: Date, items: [String: ReviewedEntry]) { self.reviewedAt = reviewedAt; self.items = items }
    public init(reviewedAt: Date, of items: [BaselineItem]) {
        self.init(reviewedAt: reviewedAt, items: Dictionary(items.map { ($0.id, ReviewedEntry(sha256: $0.sha256, name: $0.name, origin: $0.origin)) },
                                                            uniquingKeysWith: { a, _ in a }))
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    public static func load(from directory: URL) throws -> ReviewedBaseline? {
        try AppDataFile.load(ReviewedBaseline.self, from: directory.appendingPathComponent(fileName), versions: [1], decoder: decoder)
    }
    public func save(to directory: URL) throws {
        try AppDataFile.save(try Self.encoder.encode(self), to: directory.appendingPathComponent(Self.fileName))
    }
}

/// The baseline folder next to the journal (0700), one owner-only `AppDataFile` per harness.
public struct BaselineStore {
    public static let historyLimit = 5
    public static let folderName = "harness-baseline"
    let directory: URL

    public init(directory: URL) { self.directory = directory }

    private static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    private static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    /// nil when nothing was ever saved; throws (fail-closed) when a file can't be trusted.
    public func load() throws -> StoredBaseline? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".json") }
        guard !names.isEmpty else { return nil }
        var merged = StoredBaseline(version: 1, uid: getuid(), items: [:])
        for name in names {
            if let part = try AppDataFile.load(StoredBaseline.self, from: directory.appendingPathComponent(name), versions: [1], decoder: Self.decoder) {
                merged.items.merge(part.items) { $1 }
            }
        }
        return merged
    }

    /// New id -> old id for current items absent from `previous` whose plugin item moved (same move key) from a stored
    /// item that is itself absent from `current`. Claimed one to one, both sides in sorted id order. The one pairing
    /// rule shared by `save`, `HarnessService.changedFrom` and `HarnessService.itemDates`.
    static func pairMoves(previous: [String: StoredItem], current items: [BaselineItem]) -> [String: String] {
        let currentIDs = Set(items.map(\.id))
        var candidates: [String: [String]] = [:]
        for (id, stored) in previous.sorted(by: { $0.key < $1.key }) where !currentIDs.contains(id) {
            if let key = stored.current.moveKey { candidates[key, default: []].append(id) }
        }
        var moves: [String: String] = [:]
        for item in items.sorted(by: { $0.id < $1.id }) where previous[item.id] == nil {
            guard let key = item.moveKey, let oldID = candidates[key]?.first else { continue }
            candidates[key]?.removeFirst()
            moves[item.id] = oldID
        }
        return moves
    }

    public func save(_ items: [BaselineItem], at date: Date) throws {
        let previous = try load()?.items ?? [:]
        // A plugin item that moved to a new version folder keeps its stored copy: first-seen date and history.
        let moves = Self.pairMoves(previous: previous, current: items)
        var byHarness: [String: [String: StoredItem]] = [:]
        for item in items.sorted(by: { $0.id < $1.id }) {
            var stored: StoredItem
            if let existing = previous[item.id] {
                stored = existing
            } else if let oldID = moves[item.id], let existing = previous[oldID] {
                stored = existing
            } else {
                stored = StoredItem(current: item, firstSeen: date, lastChanged: date, history: [])
            }
            if stored.current.sha256 != item.sha256 {
                stored.history.insert(stored.current, at: 0)
                stored.history = Array(stored.history.prefix(Self.historyLimit))
                stored.lastChanged = date
            }
            // Same content: take the new id and origin (an item stored by build 16 has none) without counting a change.
            stored.current = item
            byHarness[item.harnessID, default: [:]][item.id] = stored
        }
        let existing = Set(((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasSuffix(".json") })
        for (harness, stored) in byHarness {
            let data = try Self.encoder.encode(StoredBaseline(version: 1, uid: getuid(), items: stored))
            try AppDataFile.save(data, to: directory.appendingPathComponent("\(harness).json"))
        }
        // Nothing captured at all is far likelier a read problem than every extension uninstalled: keep history.
        guard !items.isEmpty else { return }
        for stale in existing.subtracting(byHarness.keys.map { "\($0).json" }) {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(stale))
        }
    }
}

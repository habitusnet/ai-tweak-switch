import Foundation

/// One copy of a harness program found on disk. Nothing about it was learned by running it.
public struct HarnessCopy: Codable, Sendable, Hashable {
    public let harnessID: String
    public let originalPath: String
    public let resolvedPath: String
    public let placeLabel: String
    public let method: InstallMethod
    public let version: String?
    /// Position on AI Switch's PATH (0 = found first); nil when found only in a known install place.
    public let pathRank: Int?
    /// A package left in a one-off runner's cache (npx, bunx): evidence of a past one-off run.
    public let oneOffTrace: Bool
}

/// Finds harness copies from file metadata and static manifests only. It never executes what it finds,
/// follows at most `maxHops` links per entry, reads at most `maxPathEntries` PATH entries, and skips
/// relative PATH entries and directories on network volumes.
public struct HarnessCopyFinder {
    public static let maxPathEntries = 64
    public static let maxHops = 8
    static let maxPlaceDepth = 5
    static let maxPlaceEntries = 4_000
    static let maxRunnerEntries = 500
    static let maxManifestBytes = 1_048_576

    let catalogue: HarnessCatalogue
    let home: URL
    let path: String
    /// Where absolute install places (`/opt/homebrew/…`) are looked up; tests point it at a fixture tree.
    let systemRoot: String
    let fileManager: FileManager

    public init(catalogue: HarnessCatalogue, home: URL, path: String, systemRoot: String = "/", fileManager: FileManager = .default) {
        self.catalogue = catalogue
        self.home = home
        self.path = path
        self.systemRoot = systemRoot
        self.fileManager = fileManager
    }

    public func find() -> [HarnessCopy] {
        var copies: [HarnessCopy] = []
        var seen = Set<String>()
        func add(_ copy: HarnessCopy) {
            guard seen.insert(copy.resolvedPath).inserted || copy.pathRank != nil else { return }
            copies.append(copy)
        }
        let entries = path.split(separator: ":", omittingEmptySubsequences: false).prefix(Self.maxPathEntries).map(String.init)
        for (rank, directory) in entries.enumerated() where directory.hasPrefix("/") && isLocalDirectory(directory) {
            for entry in catalogue.harnesses {
                for name in entry.executables {
                    let original = (directory as NSString).appendingPathComponent(name)
                    if let resolved = resolve(original) {
                        seen.insert(resolved)
                        copies.append(copy(entry, original: original, resolved: resolved, rank: rank))
                    }
                }
            }
        }
        for entry in catalogue.harnesses {
            for place in entry.installPlaces {
                guard let root = expand(place.pattern) else { continue }
                for original in candidates(in: root, names: Set(entry.executables)) {
                    if let resolved = resolve(original), !seen.contains(resolved) { add(copy(entry, original: original, resolved: resolved, rank: nil)) }
                }
            }
        }
        for trace in oneOffTraces() where !seen.contains(trace.resolvedPath) { add(trace) }
        return copies
    }

    public static func placeLabel(_ path: String, home: URL) -> String {
        let homePath = home.path
        if path == homePath { return "~" }
        if path.hasPrefix(homePath + "/") { return "~" + path.dropFirst(homePath.count) }
        for prefix in ["/opt/homebrew/", "/usr/local/", "/Applications/", "/usr/bin/", "/bin/"] where path.hasPrefix(prefix) { return path }
        return "elsewhere"
    }

    // MARK: - Resolution

    /// Follows the final component's links (at most `maxHops`), then canonicalizes; nil unless an executable regular file.
    func resolve(_ path: String) -> String? {
        var current = path
        for _ in 0...Self.maxHops {
            var info = stat()
            guard lstat(current, &info) == 0 else { return nil }
            if info.st_mode & S_IFMT == S_IFLNK {
                guard let target = try? fileManager.destinationOfSymbolicLink(atPath: current) else { return nil }
                current = target.hasPrefix("/") ? target : ((current as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
                continue
            }
            // A program has an execute bit; shell completions and docs named like the program do not.
            guard info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o111 != 0, let canonical = realpath(current, nil) else { return nil }
            defer { free(canonical) }
            return String(cString: canonical)
        }
        return nil
    }

    private func isLocalDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) ?? true
    }

    func expand(_ pattern: String) -> String? {
        if pattern.hasPrefix("~/") { return home.appendingPathComponent(String(pattern.dropFirst(2))).path }
        if pattern.hasPrefix("/") { return systemRoot == "/" ? pattern : (systemRoot as NSString).appendingPathComponent(pattern) }
        return nil
    }

    /// Files named like an executable under `root` (or `root` itself), without following directory links.
    private func candidates(in root: String, names: Set<String>) -> [String] {
        var info = stat()
        guard lstat(root, &info) == 0 else { return [] }
        if info.st_mode & S_IFMT != S_IFDIR { return names.contains((root as NSString).lastPathComponent) ? [root] : [] }
        guard isLocalDirectory(root) else { return [] }
        var found: [String] = []
        var visited = 0
        var queue: [(String, Int)] = [(root, 0)]
        while !queue.isEmpty, visited < Self.maxPlaceEntries {
            let (directory, depth) = queue.removeFirst()
            guard let children = try? fileManager.contentsOfDirectory(atPath: directory) else { continue }
            for child in children.sorted() {
                visited += 1
                if visited > Self.maxPlaceEntries { break }
                let full = (directory as NSString).appendingPathComponent(child)
                guard lstat(full, &info) == 0 else { continue }
                switch info.st_mode & S_IFMT {
                case S_IFDIR where depth + 1 < Self.maxPlaceDepth: queue.append((full, depth + 1))
                case S_IFREG where names.contains(child), S_IFLNK where names.contains(child): found.append(full)
                default: break
                }
            }
        }
        return found
    }

    // MARK: - Facts about one copy

    private func copy(_ entry: HarnessEntry, original: String, resolved: String, rank: Int?) -> HarnessCopy {
        let (method, place) = methodAndPlace(entry, paths: [resolved, original])
        let version = packageVersion(entry, from: resolved) ?? bundleVersion(resolved) ?? pathVersion(resolved, place: place)
        return HarnessCopy(harnessID: entry.id, originalPath: original, resolvedPath: resolved,
                           placeLabel: Self.placeLabel(original, home: home), method: method, version: version,
                           pathRank: rank, oneOffTrace: false)
    }

    /// The longest matching install place for the resolved path, then the original; other recognizable places last.
    func methodAndPlace(_ entry: HarnessEntry, paths: [String]) -> (InstallMethod, String?) {
        for path in paths {
            let matches = entry.installPlaces.compactMap { place -> (InstallPlace, Int)? in
                Self.matches(path, pattern: place.pattern, home: home).map { (place, $0) }
            }
            if let best = matches.max(by: { $0.1 < $1.1 }) { return (best.0.method, expand(best.0.pattern)) }
        }
        let path = paths[0]
        if path.hasPrefix("/Applications/") || path.hasPrefix(home.appendingPathComponent("Applications").path + "/") { return (.applications, nil) }
        if ["/.nvm/", "/fnm/", "/.volta/", "/.asdf/", "/mise/"].contains(where: path.contains) { return (.versionManager, nil) }
        return (.unknown, nil)
    }

    /// The matched length when `path` lies at or under `pattern`, else nil.
    static func matches(_ path: String, pattern: String, home: URL) -> Int? {
        if pattern.hasPrefix("*/") {
            let run = "/" + pattern.dropFirst(2)
            return path.contains(run + "/") || path.hasSuffix(run) ? run.count : nil
        }
        let prefix = pattern.hasPrefix("~/") ? home.appendingPathComponent(String(pattern.dropFirst(2))).path : pattern
        return path == prefix || path.hasPrefix(prefix + "/") ? prefix.count : nil
    }

    private func readSmall(_ path: String) -> Data? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= Self.maxManifestBytes else { return nil }
        return fileManager.contents(atPath: path)
    }

    private func npmNames(_ entry: HarnessEntry) -> Set<String> { Set(entry.officialSources.filter { $0.kind == .npm }.map(\.name)) }

    /// The version in a `package.json` within four folders above the program, when its name is one of the harness's npm packages.
    private func packageVersion(_ entry: HarnessEntry, from path: String) -> String? {
        let names = npmNames(entry)
        guard !names.isEmpty else { return nil }
        var directory = (path as NSString).deletingLastPathComponent
        for _ in 0..<4 {
            if let manifest = manifest(at: (directory as NSString).appendingPathComponent("package.json")), names.contains(manifest.name) {
                return manifest.version
            }
            directory = (directory as NSString).deletingLastPathComponent
        }
        return nil
    }

    private struct Manifest: Decodable { let name: String; let version: String? }
    private func manifest(at path: String) -> Manifest? { readSmall(path).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) } }

    private func bundleVersion(_ path: String) -> String? {
        guard let range = path.range(of: ".app/Contents/") else { return nil }
        let plist = String(path[..<range.upperBound]) + "Info.plist"
        guard let data = readSmall(plist),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return values["CFBundleShortVersionString"] as? String
    }

    /// The folder right below an install place, when it names a version (Homebrew's `Caskroom/codex/0.167.0`,
    /// the native installer's `versions/2.1.319`).
    private func pathVersion(_ path: String, place: String?) -> String? {
        guard let place, path.hasPrefix(place + "/") else { return nil }
        let next = path.dropFirst(place.count + 1).split(separator: "/").first.map(String.init)
        guard let next, next.first?.isNumber == true else { return nil }
        return next
    }

    // MARK: - One-off runner caches

    private func oneOffTraces() -> [HarnessCopy] {
        var traces: [HarnessCopy] = []
        for rootPattern in catalogue.oneOffRunnerRoots {
            guard let root = expand(rootPattern), isLocalDirectory(root),
                  let children = try? fileManager.contentsOfDirectory(atPath: root) else { continue }
            for child in children.sorted().prefix(Self.maxRunnerEntries) {
                for entry in catalogue.harnesses {
                    for name in npmNames(entry) {
                        // npx: <root>/<hash>/node_modules/<package>; bun: <root>/<package>@<version>…
                        let npx = [root, child, "node_modules", name].joined(separator: "/")
                        let bun = child.hasPrefix((name as NSString).lastPathComponent + "@") && !name.hasPrefix("@")
                            ? (root as NSString).appendingPathComponent(child) : nil
                        for directory in [npx, bun].compactMap({ $0 }) {
                            guard let found = manifest(at: directory + "/package.json"), found.name == name else { continue }
                            traces.append(HarnessCopy(harnessID: entry.id, originalPath: directory, resolvedPath: directory,
                                                      placeLabel: Self.placeLabel(directory, home: home), method: .oneOffRunner,
                                                      version: found.version, pathRank: nil, oneOffTrace: true))
                        }
                    }
                }
            }
        }
        return traces
    }
}

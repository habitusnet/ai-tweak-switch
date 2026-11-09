import Foundation

/// What AI Switch recorded the first time it saw a copy at a version. App data next to the journal, never
/// an operation record. A match means "unchanged since first seen", never "made by the publisher".
public struct CopyRecord: Codable, Sendable, Equatable {
    public var version: String?
    public var sha256: String
    public var firstSeen: Date
    /// The install method's own record (a receipt or manifest) when this was recorded: path and modification time.
    public var methodMarker: String?

    public init(version: String?, sha256: String, firstSeen: Date, methodMarker: String?) {
        self.version = version; self.sha256 = sha256; self.firstSeen = firstSeen; self.methodMarker = methodMarker
    }
}

public struct HarnessRecords: Codable, Sendable, Equatable {
    public static let fileName = "harness-records.json"
    public static let currentVersion = 1

    public var version: Int
    public var uid: UInt32
    /// Keyed by resolved path.
    public var copies: [String: CopyRecord]

    public init(copies: [String: CopyRecord] = [:]) {
        version = Self.currentVersion; uid = getuid(); self.copies = copies
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    public static func load(from directory: URL) throws -> HarnessRecords? {
        try AppDataFile.load(HarnessRecords.self, from: directory.appendingPathComponent(fileName), versions: [currentVersion], decoder: decoder)
    }

    public func save(to directory: URL) throws {
        try AppDataFile.save(try Self.encoder.encode(self), to: directory.appendingPathComponent(Self.fileName))
    }
}

import Foundation

/// The user's own answers for the settings AI Switch can't read (the `needsUserCheck` readers), stored
/// locally next to the recovery journal. An answer records the value, when it was given, and on which
/// macOS build; an observed reading always stays primary over an answer. Answers are app data, not
/// operation records, so confirming or withdrawing one never enters the journal.
public struct ConfirmedSettings: Codable, Equatable, Sendable {
    public struct Answer: Codable, Equatable, Sendable {
        public let value: Bool
        public let answered: Date
        public let osBuild: String
        public init(value: Bool, answered: Date, osBuild: String) {
            self.value = value; self.answered = answered; self.osBuild = osBuild
        }
    }

    public static let version = 1
    public static let acceptedVersions: Set<Int> = [1]
    public let version: Int
    public let uid: UInt32?
    public private(set) var answers: [ExposureReaderID: Answer]

    public init() {
        version = Self.version; uid = getuid(); answers = [:]
    }

    public mutating func set(_ reader: ExposureReaderID, value: Bool, answered: Date, osBuild: String) {
        answers[reader] = Answer(value: value, answered: answered, osBuild: osBuild)
    }

    public mutating func withdraw(_ reader: ExposureReaderID) {
        answers.removeValue(forKey: reader)
    }

    public func answer(for reader: ExposureReaderID) -> Answer? { answers[reader] }

    public static func fileURL(in directory: URL) -> URL { directory.appendingPathComponent("confirmed-settings.json") }

    private enum CodingKeys: String, CodingKey { case version, uid, answers }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        uid = try container.decodeIfPresent(UInt32.self, forKey: .uid)
        // Answers are keyed by raw reader ID; a reader this build doesn't know is ignored rather than
        // failing the load, like `ExposureBaseline.readers`.
        var known: [ExposureReaderID: Answer] = [:]
        for (raw, answer) in try container.decode([String: Answer].self, forKey: .answers) {
            if let reader = ExposureReaderID(rawValue: raw) { known[reader] = answer }
        }
        answers = known
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(uid, forKey: .uid)
        try container.encode(Dictionary(uniqueKeysWithValues: answers.map { ($0.key.rawValue, $0.value) }), forKey: .answers)
    }

    /// nil when no answers exist; throws when a file exists but cannot be trusted, so callers never
    /// treat a corrupt file as "no answers".
    public static func load(from directory: URL) throws -> ConfirmedSettings? {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try AppDataFile.load(ConfirmedSettings.self, from: fileURL(in: directory), versions: acceptedVersions, decoder: decoder)
    }

    public func save(to directory: URL) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AppDataFile.save(try encoder.encode(self), to: Self.fileURL(in: directory))
    }
}

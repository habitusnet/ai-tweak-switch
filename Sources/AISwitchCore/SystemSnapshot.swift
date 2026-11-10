import Darwin
import Foundation

public enum MemoryPressure: String, Sendable {
    case normal = "Normal", warning = "Elevated", critical = "Critical", unknown = "Unknown"
}

public struct SystemSnapshot: Sendable {
    public let date: Date
    public var processes: [ProcInfo]
    public let siri: Bool?
    public let intelligence: Bool?
    public let pressure: MemoryPressure
    public let physicalMemory: UInt64
    public let appFootprint: UInt64?
    /// False when system-owned helpers were deliberately not measured; their footprints are then
    /// unmeasured rather than unavailable.
    public var systemFootprints = true
    /// Memory in use across the Mac (see `MemoryComposition.inUse`); nil when unreadable.
    public var memoryInUse: UInt64? = nil
    /// When the helper footprints this snapshot shows were sampled with top(1); nil when none were.
    public var helperFootprintsDate: Date? = nil

    /// A snapshot taken without top(1) keeps the previous helper sample for the same process (same PID and
    /// identity), with that sample's time. A fresh reading always wins; a reused PID never inherits.
    public func carryingHelperFootprints(from previous: SystemSnapshot?) -> SystemSnapshot {
        guard !systemFootprints, let previous, previous.systemFootprints, let sampled = previous.helperFootprintsDate else { return self }
        let earlier = Dictionary(previous.processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var merged = self
        merged.processes = processes.map { process in
            guard process.footprint == nil, let before = earlier[process.pid], before.identity == process.identity,
                  let footprint = before.footprint else { return process }
            return ProcInfo(pid: process.pid, name: process.name, feature: process.feature, footprint: footprint, identity: process.identity)
        }.sorted { ($0.footprint ?? 0) > ($1.footprint ?? 0) }
        merged.systemFootprints = true
        merged.helperFootprintsDate = sampled
        return merged
    }

    public static func capture(systemFootprints: Bool = true) -> SystemSnapshot {
        let pressure = MemoryPressure.read()
        let date = Date()
        var snapshot = SystemSnapshot(date: date, processes: ProcessProbe.snapshot(systemFootprints: systemFootprints),
                              siri: SystemSettings.siriEnabled(),
                              intelligence: SystemSettings.intelligenceOptedIn(SystemSettings.optInValues()),
                              pressure: pressure, physicalMemory: ProcessInfo.processInfo.physicalMemory,
                              appFootprint: ProcessProbe.footprint(getpid()), systemFootprints: systemFootprints,
                              memoryInUse: MemoryComposition.inUse())
        snapshot.helperFootprintsDate = systemFootprints ? date : nil
        return snapshot
    }
}

public struct MemoryReading: Equatable, Sendable {
    public let bytes: UInt64
    public let unavailable: Int
    public let count: Int

    public init(_ processes: [ProcInfo]) {
        bytes = processes.compactMap(\.footprint).reduce(0, +)
        unavailable = processes.filter { $0.footprint == nil }.count
        count = processes.count
    }

    public var summary: String {
        if count == 0 { return "No catalogued processes" }
        if unavailable == count { return "Unavailable" }
        return bytes.megabytes + (unavailable == 0 ? "" : " measured · \(unavailable) unavailable")
    }
}

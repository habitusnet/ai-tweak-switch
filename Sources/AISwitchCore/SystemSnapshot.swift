import Darwin
import Foundation

public enum MemoryPressure: String, Sendable {
    case normal = "Normal", warning = "Elevated", critical = "Critical", unknown = "Unknown"
}

public struct SystemSnapshot: Sendable {
    public let date: Date
    public let processes: [ProcInfo]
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

    public static func capture(systemFootprints: Bool = true) -> SystemSnapshot {
        let pressure = MemoryPressure.read()
        return SystemSnapshot(date: Date(), processes: ProcessProbe.snapshot(systemFootprints: systemFootprints),
                              siri: SystemSettings.siriEnabled(),
                              intelligence: SystemSettings.intelligenceOptedIn(SystemSettings.optInValues()),
                              pressure: pressure, physicalMemory: ProcessInfo.processInfo.physicalMemory,
                              appFootprint: ProcessProbe.footprint(getpid()), systemFootprints: systemFootprints,
                              memoryInUse: MemoryComposition.inUse())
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

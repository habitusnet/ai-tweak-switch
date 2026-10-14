import Darwin
import Foundation

/// Lightweight, timestamped readings around app-owned work, not a causation estimate.
public struct ResourceObservation: Equatable, Sendable {
    public let date: Date
    public let pressure: MemoryPressure
    public let appFootprint: UInt64?

    public init(date: Date = Date(), pressure: MemoryPressure, appFootprint: UInt64?) {
        self.date = date; self.pressure = pressure; self.appFootprint = appFootprint
    }

    public static func capture() -> ResourceObservation {
        ResourceObservation(pressure: MemoryPressure.read(), appFootprint: ProcessProbe.footprint(getpid()))
    }
}

extension MemoryPressure {
    static func read() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .unknown }
        return [1: .normal, 2: .warning, 4: .critical][level] ?? .unknown
    }
}

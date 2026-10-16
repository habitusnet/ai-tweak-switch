import Darwin
import Foundation

/// Catalogued helpers that share an executable name, merged so repeated copies show their combined size.
public struct HelperGroup: Equatable, Sendable, Identifiable {
    public let name: String
    public let feature: Feature
    public let count: Int
    /// Sum of the measured footprints; unmeasured copies are counted separately, never as zero.
    public let bytes: UInt64
    public let unmeasured: Int
    public let reclaimable: Bool
    public var id: String { name }
}

public enum MemoryComposition {
    /// Groups by executable name, largest measured total first.
    public static func groups(_ processes: [ProcInfo]) -> [HelperGroup] {
        Dictionary(grouping: processes, by: \.name).map { name, copies in
            HelperGroup(name: name, feature: copies[0].feature, count: copies.count,
                        bytes: copies.compactMap(\.footprint).reduce(0, +),
                        unmeasured: copies.filter { $0.footprint == nil }.count,
                        reclaimable: Catalog.reclaimable.contains(name))
        }
        .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
    }

    /// Memory in use across the Mac: app memory (internal minus purgeable pages), wired, and compressed,
    /// from the public `host_statistics64` call. This approximates Activity Monitor's Memory Used; it is
    /// an inference from that formula, not Activity Monitor's own number. nil when the call fails.
    public static func inUse() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let anonymous = UInt64(stats.internal_page_count), purgeable = UInt64(stats.purgeable_count)
        let app = anonymous > purgeable ? anonymous - purgeable : 0
        return (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    }
}

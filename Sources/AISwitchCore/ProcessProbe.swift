import Darwin
import Foundation

public struct ProcInfo: Identifiable, Sendable, Equatable {
    public let pid: pid_t
    public let name: String
    public let feature: Feature
    /// Physical footprint in bytes (what Activity Monitor calls Memory: resident + compressed).
    /// nil when the process belongs to another user and the kernel will not say.
    public let footprint: UInt64?
    public var id: pid_t { pid }
}

public enum ProcessProbe {
    /// Every running process in the catalog.
    /// Processes owned by system users (e.g. _modelmanagerd) refuse proc_pid_rusage; their footprint
    /// is read from top(1), which is allowed to see it.
    public static func snapshot() -> [ProcInfo] {
        let found: [(pid_t, String, Feature, UInt64?)] = allPids().compactMap { pid in
            guard let name = executableName(pid), let feature = Catalog.feature(of: name) else { return nil }
            return (pid, name, feature, footprint(pid))
        }
        let viaTop = footprintsViaTop(found.filter { $0.3 == nil }.map(\.0))
        return found.map { ProcInfo(pid: $0.0, name: $0.1, feature: $0.2, footprint: $0.3 ?? viaTop[$0.0]) }
            .sorted { ($0.footprint ?? 0) > ($1.footprint ?? 0) }
    }

    public static func footprintsViaTop(_ pids: [pid_t]) -> [pid_t: UInt64] {
        guard !pids.isEmpty else { return [:] }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        p.arguments = ["-l", "1", "-stats", "pid,mem"] + pids.flatMap { ["-pid", String($0)] }
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [:] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parseTop(String(decoding: data, as: UTF8.self))
    }

    /// "7670   290M" rows → [7670: 290 MiB]. Header and summary lines are ignored.
    public static func parseTop(_ text: String) -> [pid_t: UInt64] {
        var res: [pid_t: UInt64] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", omittingEmptySubsequences: true)
            guard f.count >= 2, let pid = pid_t(f[0]), let bytes = parseSize(String(f[1])) else { continue }
            res[pid] = bytes
        }
        return res
    }

    /// top's MEM column: "9808K", "137M", "1.2G", "512B", optionally suffixed with + or -.
    public static func parseSize(_ s: String) -> UInt64? {
        var t = s.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
        guard let unit = t.last else { return nil }
        let mult: Double
        switch unit {
        case "B": mult = 1
        case "K": mult = 1024
        case "M": mult = 1_048_576
        case "G": mult = 1_073_741_824
        default: return nil
        }
        t.removeLast()
        guard let v = Double(t) else { return nil }
        return UInt64(v * mult)
    }

    public static func allPids() -> [pid_t] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
        }
        return Array(pids.prefix(Int(max(got, 0)))).filter { $0 > 0 }
    }

    /// Full executable name; proc_name truncates at 32 characters, the path does not.
    public static func executableName(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return (String(cString: buf) as NSString).lastPathComponent
    }

    public static func footprint(_ pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let r = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return r == 0 ? info.ri_phys_footprint : nil
    }

    /// Ask the reclaimable helpers to quit (SIGTERM). Returns (name, pid, ok) per attempt; a helper
    /// owned by a system user fails with EPERM and needs `reclaimAsAdmin`.
    @discardableResult
    public static func reclaim(_ procs: [ProcInfo]) -> [(String, pid_t, Bool)] {
        procs.filter { Catalog.reclaimable.contains($0.name) }
            .map { ($0.name, $0.pid, kill($0.pid, SIGTERM) == 0) }
    }

    /// The shell line run with administrator privileges: pids only, so nothing can be injected.
    public static func adminKillCommand(_ pids: [pid_t]) -> String {
        "/bin/kill -TERM " + pids.map(String.init).joined(separator: " ")
    }

    /// SIGTERM the given pids as root via the standard macOS password prompt. false if cancelled.
    public static func reclaimAsAdmin(_ pids: [pid_t]) -> Bool {
        guard !pids.isEmpty else { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "do shell script \"\(adminKillCommand(pids))\" with administrator privileges"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}

public extension UInt64 {
    var megabytes: String { String(format: "%.0f MB", Double(self) / 1_048_576) }
}

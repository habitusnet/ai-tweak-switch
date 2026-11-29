import Darwin
import Foundation

public struct ProcInfo: Identifiable, Sendable, Equatable {
    public let pid: pid_t
    public let name: String
    public let feature: Feature
    /// Physical footprint in bytes (what Activity Monitor calls Memory: resident + compressed).
    /// nil when the process belongs to another user and the kernel will not say.
    public let footprint: UInt64?
    public let identity: ProcessIdentity?
    public var id: pid_t { pid }
    public init(pid: pid_t, name: String, feature: Feature, footprint: UInt64?, identity: ProcessIdentity? = nil) {
        self.pid = pid; self.name = name; self.feature = feature
        self.footprint = footprint; self.identity = identity
    }
}

public enum ProcessProbe {
    /// Every running process in the catalog.
    /// Processes owned by system users (e.g. _modelmanagerd) refuse proc_pid_rusage; their footprint
    /// is read from top(1), which is allowed to see it. One top sample costs about 0.8 s of CPU on
    /// macOS 27, so callers that show no helper memory pass `systemFootprints: false`.
    public static func snapshot(systemFootprints: Bool = true) -> [ProcInfo] {
        let found: [(pid_t, String, Feature, UInt64?, ProcessIdentity?)] = allPids().compactMap { pid in
            guard let name = executableName(pid), let feature = Catalog.feature(of: name) else { return nil }
            return (pid, name, feature, footprint(pid), identity(pid))
        }
        let viaTop = systemFootprints ? footprintsViaTop(found.filter { $0.3 == nil }.map(\.0)) : [:]
        return found.map { ProcInfo(pid: $0.0, name: $0.1, feature: $0.2, footprint: $0.3 ?? viaTop[$0.0], identity: $0.4) }
            .sorted { ($0.footprint ?? 0) > ($1.footprint ?? 0) }
    }

    public static func footprintsViaTop(_ pids: [pid_t]) -> [pid_t: UInt64] {
        guard !pids.isEmpty else { return [:] }
        guard let result = try? CommandRunner.run("/usr/bin/top",
            ["-l", "1", "-stats", "pid,mem"] + pids.filter { $0 > 0 }.flatMap { ["-pid", String($0)] }),
              result.status == 0 else { return [:] }
        return parseTop(result.output)
    }

    /// "7670   290M" rows → [7670: 290 MiB]. Header and summary lines are ignored.
    public static func parseTop(_ text: String) -> [pid_t: UInt64] {
        var res: [pid_t: UInt64] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(whereSeparator: \.isWhitespace)
            guard f.count >= 2, let pid = pid_t(f[0]), pid > 0, let bytes = parseSize(String(f[1])) else { continue }
            res[pid] = bytes
        }
        return res
    }

    /// top's MEM column: "9808K", "137M", "1.2G", "512B", optionally suffixed with + or -.
    public static func parseSize(_ s: String) -> UInt64? {
        var t = s
        guard t.first != "+", t.first != "-" else { return nil }
        if t.last == "+" || t.last == "-" { t.removeLast() }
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
        guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
        let bytes = v * mult
        guard bytes.isFinite, bytes < Double(UInt64.max) else { return nil }
        return UInt64(bytes)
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

    public static func identity(_ pid: pid_t) -> ProcessIdentity? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
                == MemoryLayout<proc_bsdinfo>.size else { return nil }
        return ProcessIdentity(uid: info.pbi_uid, startedSeconds: info.pbi_start_tvsec,
                               startedMicroseconds: info.pbi_start_tvusec)
    }

    /// A successful signal is a request, not proof the process exited or memory was freed.
    public static func reclaim(_ procs: [ProcInfo]) -> [ReclaimResult] {
        procs.filter { Catalog.reclaimable.contains($0.name) }.map { target in
            guard target.pid > 0, let saved = target.identity,
                  identity(target.pid) == saved, executableName(target.pid) == target.name else {
                return ReclaimResult(target: target, outcome: .stale)
            }
            guard saved.uid == getuid() else { return ReclaimResult(target: target, outcome: .permissionDenied) }
            let code = kill(target.pid, SIGTERM)
            let failure = errno
            return ReclaimResult(target: target, outcome: code == 0 ? .requested
                : failure == ESRCH ? .gone : failure == EPERM ? .permissionDenied : .failed(failure))
        }
    }

    /// Retained for validation tests only. No elevated executor accepts these bare PIDs.
    public static func adminKillCommand(_ pids: [pid_t]) -> String? {
        guard !pids.isEmpty, pids.allSatisfy({ $0 > 0 }) else { return nil }
        return "/bin/kill -TERM " + pids.map(String.init).joined(separator: " ")
    }
}

public struct ProcessIdentity: Sendable, Equatable, Codable {
    public let uid: uid_t
    public let startedSeconds: UInt64
    public let startedMicroseconds: UInt64
    public init(uid: uid_t, startedSeconds: UInt64, startedMicroseconds: UInt64) {
        self.uid = uid; self.startedSeconds = startedSeconds; self.startedMicroseconds = startedMicroseconds
    }
}

public struct ReclaimResult: Sendable {
    public enum Outcome: Equatable, Sendable {
        case requested, stale, gone, permissionDenied, failed(Int32)
        public var description: String {
            switch self {
            case .requested: return "Termination requested"
            case .stale: return "Skipped: identity changed or unavailable"
            case .gone: return "Already exited"
            case .permissionDenied: return "Skipped: owned by another account. Ask to Quit (needs admin) is offered only for approved helpers."
            case .failed(let code): return "Signal failed (errno \(code))"
            }
        }
    }
    public let target: ProcInfo
    public let outcome: Outcome
}

public extension UInt64 {
    var megabytes: String { (Double(self) / 1_048_576).formatted(.number.precision(.fractionLength(0))) + " MiB" }
}

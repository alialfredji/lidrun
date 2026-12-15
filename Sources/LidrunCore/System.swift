import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Darwin

// MARK: - Sensors

public enum Sensors {
    public static func snapshot() -> SystemSnapshot {
        let (onBattery, percent) = power()
        return SystemSnapshot(onBattery: onBattery, batteryPercent: percent,
                              thermal: ThermalLevel(ProcessInfo.processInfo.thermalState),
                              lidClosed: lidClosed())
    }

    /// (on battery, battery %). Desktops report (false, nil).
    public static func power() -> (Bool, Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (false, nil) }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        let onBattery = providing == kIOPMBatteryPowerKey
        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (onBattery, nil) }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
            if (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
               let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
                return (onBattery, Int((Double(cur) / Double(max) * 100).rounded()))
            }
        }
        return (onBattery, nil)
    }

    public static func lidClosed() -> Bool {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard svc != 0 else { return false }
        defer { IOObjectRelease(svc) }
        let v = IORegistryEntryCreateCFProperty(svc, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (v as? Bool) ?? false
    }
}

// MARK: - Idle sleep assertion

/// Holds PreventUserIdleSystemSleep: the Mac stays awake, the screen may still turn off.
/// With `type: "PreventUserIdleDisplaySleep"` it keeps the screen on instead.
public final class IdleSleepAssertion {
    private var id: IOPMAssertionID = 0
    private let type: String
    public private(set) var isHeld = false

    public init(type: String = "PreventUserIdleSystemSleep") { self.type = type }

    public func set(_ hold: Bool, reason: String) {
        if hold == isHeld { return }
        if hold {
            let rc = IOPMAssertionCreateWithName(type as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 reason as CFString, &id)
            isHeld = rc == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(id)
            id = 0
            isHeld = false
        }
    }

    deinit { if isHeld { IOPMAssertionRelease(id) } }
}

// MARK: - Processes

public enum ProcessTree {
    public static func info(_ pid: Int32) -> (ppid: Int32, name: String)? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        let name = withUnsafeBytes(of: bsd.pbi_comm) { raw -> String in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return (Int32(bsd.pbi_ppid), name)
    }

    /// The terminal device a process runs on, e.g. /dev/ttys004. Nil for background processes.
    /// The app an agent runs inside ("Warp", "Ghostty"), from the first ".app" up its process tree.
    public static func hostAppName(_ pid: Int32) -> String? {
        var cur = pid
        for _ in 0..<24 {
            if let p = path(cur), let r = p.range(of: ".app/") {
                let name = (String(p[..<r.lowerBound]) as NSString).lastPathComponent
                if !name.isEmpty { return name }
            }
            guard let i = info(cur), i.ppid > 1, i.ppid != cur else { return nil }
            cur = i.ppid
        }
        return nil
    }

    public static func tty(_ pid: Int32) -> String? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        let dev = dev_t(bitPattern: bsd.e_tdev)
        guard dev != dev_t(bitPattern: UInt32.max), let name = devname(dev, S_IFCHR) else { return nil }
        let s = String(cString: name)
        return s.hasPrefix("tty") ? "/dev/" + s : nil
    }

    public static func path(_ pid: Int32) -> String? {
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(cString: buf)
    }

    /// Walks up from `pid` to the first ancestor that is the agent.
    public static func findAgent(from pid: Int32, agent: AgentKind, maxDepth: Int = 12) -> Int32? {
        var cur = pid
        for _ in 0..<maxDepth {
            guard cur > 1, let i = info(cur) else { return nil }
            if agent.matches(name: i.name, path: agent.processNames.contains(i.name) ? nil : path(cur)) { return cur }
            cur = i.ppid
        }
        return nil
    }

    public static func isAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}

// MARK: - Shell

public struct ShellResult { public let status: Int32; public let out: String }

public enum Shell {
    @discardableResult
    public static func run(_ path: String, _ args: [String]) -> ShellResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return ShellResult(status: -1, out: "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return ShellResult(status: p.terminationStatus, out: String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Log

public final class Log {
    private let url: URL
    private let lock = NSLock()
    private let echo: Bool
    public init(_ url: URL, echo: Bool = false) {
        self.url = url; self.echo = echo
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    public func write(_ msg: String) {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
        let line = "\(f.string(from: Date())) \(msg)\n"
        lock.lock(); defer { lock.unlock() }
        if echo { FileHandle.standardError.write(Data(line.utf8)) }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
        rotate()
    }
    private func rotate() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 else { return }
        let old = url.appendingPathExtension("1")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: url, to: old)
    }
}

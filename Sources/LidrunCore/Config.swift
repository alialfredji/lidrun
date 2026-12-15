import Foundation

public struct LidrunConfig: Codable, Equatable, Sendable {
    /// Master switch. Off = lidrun holds nothing.
    public var enabled: Bool = true
    /// Keep the Mac awake with the lid closed (needs the helper).
    public var lidClosedMode: Bool = true
    /// Let the Mac sleep when on battery at or below this level.
    public var batteryFloorPercent: Int = 20
    /// Let the Mac sleep when this hot for `hotMinutes`. Critical always lets go at once.
    public var maxThermal: ThermalLevel = .serious
    public var hotMinutes: Int = 5
    /// A working run with no hook event for this long is treated as gone.
    public var staleMinutes: Int = 10
    /// Same, while a tool call is running (long builds, test suites).
    public var staleInFlightMinutes: Int = 45
    /// Keep awake this long after an agent starts waiting for you.
    public var waitingGraceMinutes: Int = 5
    /// While Stay awake is on, keep the screen on too (like caffeinate -d).
    public var keepScreenOn: Bool = false

    public init() {}

    public func sanitized() -> LidrunConfig {
        var c = self
        c.batteryFloorPercent = min(max(c.batteryFloorPercent, 5), 95)
        c.hotMinutes = min(max(c.hotMinutes, 0), 120)
        c.staleMinutes = min(max(c.staleMinutes, 1), 240)
        c.staleInFlightMinutes = min(max(c.staleInFlightMinutes, c.staleMinutes), 600)
        c.waitingGraceMinutes = min(max(c.waitingGraceMinutes, 0), 120)
        return c
    }

    // Decode with defaults for missing keys, so old config files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LidrunConfig.init()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        lidClosedMode = try c.decodeIfPresent(Bool.self, forKey: .lidClosedMode) ?? d.lidClosedMode
        batteryFloorPercent = try c.decodeIfPresent(Int.self, forKey: .batteryFloorPercent) ?? d.batteryFloorPercent
        maxThermal = try c.decodeIfPresent(ThermalLevel.self, forKey: .maxThermal) ?? d.maxThermal
        hotMinutes = try c.decodeIfPresent(Int.self, forKey: .hotMinutes) ?? d.hotMinutes
        staleMinutes = try c.decodeIfPresent(Int.self, forKey: .staleMinutes) ?? d.staleMinutes
        staleInFlightMinutes = try c.decodeIfPresent(Int.self, forKey: .staleInFlightMinutes) ?? d.staleInFlightMinutes
        waitingGraceMinutes = try c.decodeIfPresent(Int.self, forKey: .waitingGraceMinutes) ?? d.waitingGraceMinutes
        keepScreenOn = try c.decodeIfPresent(Bool.self, forKey: .keepScreenOn) ?? d.keepScreenOn
    }

    /// Set one key from the CLI. Returns an error message or nil.
    public mutating func set(_ key: String, _ value: String) -> String? {
        func int() -> Int? { Int(value) }
        func bool() -> Bool? { ["1", "true", "on", "yes"].contains(value.lowercased()) ? true : (["0", "false", "off", "no"].contains(value.lowercased()) ? false : nil) }
        switch key {
        case "enabled": guard let b = bool() else { return "use on or off" }; enabled = b
        case "lidClosedMode": guard let b = bool() else { return "use on or off" }; lidClosedMode = b
        case "batteryFloorPercent": guard let i = int() else { return "use a number" }; batteryFloorPercent = i
        case "maxThermal":
            guard let l = ThermalLevel.allCases.first(where: { $0.label == value }) else { return "use fair, serious or critical" }
            maxThermal = l
        case "hotMinutes": guard let i = int() else { return "use a number" }; hotMinutes = i
        case "staleMinutes": guard let i = int() else { return "use a number" }; staleMinutes = i
        case "staleInFlightMinutes": guard let i = int() else { return "use a number" }; staleInFlightMinutes = i
        case "waitingGraceMinutes": guard let i = int() else { return "use a number" }; waitingGraceMinutes = i
        case "keepScreenOn": guard let b = bool() else { return "use on or off" }; keepScreenOn = b
        default: return "unknown key \(key)"
        }
        self = sanitized()
        return nil
    }
}

public enum Paths {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Overridable for tests with LIDRUN_HOME.
    public static var supportDir: URL {
        if let o = ProcessInfo.processInfo.environment["LIDRUN_HOME"], !o.isEmpty { return URL(fileURLWithPath: o) }
        return home.appendingPathComponent("Library/Application Support/lidrun")
    }
    public static var daemonSocket: String { supportDir.appendingPathComponent("daemon.sock").path }
    public static var configFile: URL { supportDir.appendingPathComponent("config.json") }
    public static var stateFile: URL { supportDir.appendingPathComponent("state.json") }
    public static var backupsDir: URL { supportDir.appendingPathComponent("backups") }
    public static var logDir: URL {
        if ProcessInfo.processInfo.environment["LIDRUN_HOME"] != nil { return supportDir.appendingPathComponent("logs") }
        return home.appendingPathComponent("Library/Logs/lidrun")
    }

    public static let daemonLabel = "com.lidrun.daemon"
    public static let menuLabel = "com.lidrun.menu"
    public static var launchAgentsDir: URL { home.appendingPathComponent("Library/LaunchAgents") }

    public static let helperLabel = "com.lidrun.helper"
    public static let helperBinary = "/Library/PrivilegedHelperTools/com.lidrun.helper"
    public static let helperPlist = "/Library/LaunchDaemons/com.lidrun.helper.plist"
    public static let helperLog = "/var/log/lidrun-helper.log"
    public static var helperSocket: String {
        ProcessInfo.processInfo.environment["LIDRUN_HELPER_SOCKET"] ?? "/var/run/com.lidrun.helper.sock"
    }

    public static let appPath = "/Applications/Lidrun.app"
    public static var installedCLI: String { appPath + "/Contents/Resources/bin/lidrun" }

    public static func ensureSupportDirs() {
        for d in [supportDir, backupsDir, logDir] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
    }
}

public enum ConfigStore {
    public static func load() -> LidrunConfig {
        guard let data = try? Data(contentsOf: Paths.configFile),
              let c = try? LidrunJSON.decoder.decode(LidrunConfig.self, from: data) else { return LidrunConfig() }
        return c.sanitized()
    }
    public static func save(_ c: LidrunConfig) throws {
        Paths.ensureSupportDirs()
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(c.sanitized()).write(to: Paths.configFile, options: .atomic)
    }
}

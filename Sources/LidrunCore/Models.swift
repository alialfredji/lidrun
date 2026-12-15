import Foundation

public enum AgentKind: String, Codable, CaseIterable, Sendable {
    case claude, codex

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    /// Process names (p_comm) of the agent itself.
    public var processNames: Set<String> {
        switch self {
        case .claude: return ["claude"]
        case .codex: return ["codex", "codex-aarch64-apple-darwin", "codex-x86_64-apple-darwin"]
        }
    }

    /// Is this process the agent? The native Claude Code binary is named after its version
    /// (~/.local/share/claude/versions/2.1.347, process name "2.1.347"), so the path counts too.
    public func matches(name: String, path: String?) -> Bool {
        if processNames.contains(name) { return true }
        guard let path, !path.isEmpty else { return false }
        let last = (path as NSString).lastPathComponent
        switch self {
        case .claude: return last == "claude" || path.contains("/claude/versions/")
        case .codex: return last == "codex" || last.hasPrefix("codex-")
        }
    }
}

/// What a hook event means for a run.
public enum EventKind: String, Codable, Sendable {
    case sessionStarted     // agent opened, nothing to do yet
    case working            // prompt sent, tool finished, subagent activity
    case toolStarted        // a tool call is running
    case toolFinished       // a tool call finished
    case waiting            // agent is blocked on the user
    case turnFinished       // agent finished its turn, waits for a new prompt
    case sessionEnded       // agent closed
    case ignored
}

public struct HookEvent: Codable, Equatable, Sendable {
    public var agent: AgentKind
    public var sessionID: String
    public var name: String
    public var kind: EventKind
    public var cwd: String?
    public var pid: Int32?
    public var tool: String?
    public var timestamp: Date

    public init(agent: AgentKind, sessionID: String, name: String, kind: EventKind,
                cwd: String? = nil, pid: Int32? = nil, tool: String? = nil, timestamp: Date = Date()) {
        self.agent = agent; self.sessionID = sessionID; self.name = name; self.kind = kind
        self.cwd = cwd; self.pid = pid; self.tool = tool; self.timestamp = timestamp
    }
}

public enum RunStatus: String, Codable, Sendable {
    case idle      // session open, no turn running
    case working
    case waiting   // blocked on the user
}

public struct Run: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(agent.rawValue):\(sessionID)" }
    public var agent: AgentKind
    public var sessionID: String
    public var status: RunStatus
    public var cwd: String?
    public var pid: Int32?
    public var startedAt: Date
    public var lastEventAt: Date
    public var statusSince: Date
    public var toolInFlight: String?
    public var toolCount: Int
    public var lastEventName: String

    public init(agent: AgentKind, sessionID: String, now: Date) {
        self.agent = agent; self.sessionID = sessionID; self.status = .idle
        self.startedAt = now; self.lastEventAt = now; self.statusSince = now
        self.toolCount = 0; self.lastEventName = ""
    }

    public var project: String {
        guard let cwd, !cwd.isEmpty else { return "unknown folder" }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }
}

public enum ThermalLevel: Int, Codable, Comparable, Sendable, CaseIterable {
    case nominal = 0, fair, serious, critical
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var label: String { String(describing: self) }
    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        self = ThermalLevel.allCases.first { $0.label == s } ?? .serious
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(label)
    }
    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .serious
        }
    }
}

public struct SystemSnapshot: Codable, Equatable, Sendable {
    public var onBattery: Bool
    public var batteryPercent: Int?
    public var thermal: ThermalLevel
    public var lidClosed: Bool

    public init(onBattery: Bool = false, batteryPercent: Int? = nil, thermal: ThermalLevel = .nominal, lidClosed: Bool = false) {
        self.onBattery = onBattery; self.batteryPercent = batteryPercent; self.thermal = thermal; self.lidClosed = lidClosed
    }
}

/// What the Mac should do right now.
public struct PowerPlan: Codable, Equatable, Sendable {
    public var preventIdleSleep: Bool
    public var disableLidSleep: Bool
    /// Why we hold (or why we let go). Plain words, shown to the user.
    public var reasons: [String]
    public var blockedBy: String?
    /// Also keep the screen on (Stay awake with "keep the screen on"). Optional so older status JSON still decodes.
    public var keepScreenOn: Bool?

    public init(preventIdleSleep: Bool, disableLidSleep: Bool, reasons: [String], blockedBy: String?, keepScreenOn: Bool? = nil) {
        self.preventIdleSleep = preventIdleSleep; self.disableLidSleep = disableLidSleep; self.reasons = reasons; self.blockedBy = blockedBy
        self.keepScreenOn = keepScreenOn
    }

    public static let released = PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: [], blockedBy: nil)
}

public struct HelperStatus: Codable, Equatable, Sendable {
    public var installed: Bool
    public var reachable: Bool
    public var sleepDisabled: Bool
    public var lastError: String?
    /// Version the helper reports. nil = an older helper that predates version reporting.
    public var version: String?
    public init(installed: Bool, reachable: Bool, sleepDisabled: Bool, lastError: String? = nil, version: String? = nil) {
        self.installed = installed; self.reachable = reachable; self.sleepDisabled = sleepDisabled; self.lastError = lastError
        self.version = version
    }
    /// Installed but built from an older lidrun: needs a reinstall to pick up fixes.
    public var outdated: Bool { installed && reachable && version != lidrunVersion }
}

public struct DaemonStatus: Codable, Equatable, Sendable {
    public var version: String
    public var config: LidrunConfig
    public var plan: PowerPlan
    public var runs: [Run]
    public var snapshot: SystemSnapshot
    public var helper: HelperStatus
    public var stayAwakeUntil: Date?
    public var assertionHeld: Bool

    /// Stay awake with no end time (the caffeinate-style mode).
    public var stayAwakeAlways: Bool { stayAwakeUntil.map { $0 >= Engine.always } ?? false }

    public init(version: String, config: LidrunConfig, plan: PowerPlan, runs: [Run], snapshot: SystemSnapshot,
                helper: HelperStatus, stayAwakeUntil: Date?, assertionHeld: Bool) {
        self.version = version; self.config = config; self.plan = plan; self.runs = runs; self.snapshot = snapshot
        self.helper = helper; self.stayAwakeUntil = stayAwakeUntil; self.assertionHeld = assertionHeld
    }
}

// MARK: - IPC

public struct DaemonRequest: Codable, Sendable {
    public var op: String                 // hook, status, setConfig, stayAwake (minutes 0 = always), cancelStayAwake, sleepNow, forget
    public var event: HookEvent?
    public var config: LidrunConfig?
    public var minutes: Int?
    public var runID: String?
    public init(op: String, event: HookEvent? = nil, config: LidrunConfig? = nil, minutes: Int? = nil, runID: String? = nil) {
        self.op = op; self.event = event; self.config = config; self.minutes = minutes; self.runID = runID
    }
}

public struct DaemonResponse: Codable, Sendable {
    public var ok: Bool
    public var error: String?
    public var status: DaemonStatus?
    public init(ok: Bool, error: String? = nil, status: DaemonStatus? = nil) {
        self.ok = ok; self.error = error; self.status = status
    }
}

public struct HelperRequest: Codable, Sendable {
    public var op: String                 // apply, status, restore, sleepNow
    public var disableLidSleep: Bool?
    public var sleepIfLidClosed: Bool?
    public init(op: String, disableLidSleep: Bool? = nil, sleepIfLidClosed: Bool? = nil) {
        self.op = op; self.disableLidSleep = disableLidSleep; self.sleepIfLidClosed = sleepIfLidClosed
    }
}

public struct HelperResponse: Codable, Sendable {
    public var ok: Bool
    public var error: String?
    public var sleepDisabled: Bool?
    public var version: String?
    public init(ok: Bool, error: String? = nil, sleepDisabled: Bool? = nil, version: String? = lidrunVersion) {
        self.ok = ok; self.error = error; self.sleepDisabled = sleepDisabled; self.version = version
    }
}

public let lidrunVersion = "0.4.1"

public enum LidrunJSON {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e
    }()
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()
}

import Foundation

/// Tracks agent runs and decides whether the Mac should stay awake.
/// Pure logic: time, the system snapshot and process liveness are passed in, so it is easy to test.
public final class Engine {
    public private(set) var runs: [String: Run] = [:]
    public var stayAwakeUntil: Date?
    public private(set) var hotSince: Date?
    /// Runs older than this with no events are forgotten.
    public var forgetAfter: TimeInterval = 24 * 3600

    public init(runs: [Run] = []) {
        for r in runs { self.runs[r.id] = r }
    }

    public var sortedRuns: [Run] {
        // Needs you first, then working, then finished. Newest first in each group.
        func rank(_ r: Run) -> Int { r.status == .waiting ? 0 : r.status == .working ? 1 : 2 }
        return runs.values.sorted { (rank($0), $1.lastEventAt) < (rank($1), $0.lastEventAt) }
    }

    // MARK: events

    public func apply(_ e: HookEvent) {
        if e.kind == .ignored { touch(e); return }
        let id = "\(e.agent.rawValue):\(e.sessionID)"
        if e.kind == .sessionEnded { runs[id] = nil; return }

        var run = runs[id] ?? Run(agent: e.agent, sessionID: e.sessionID, now: e.timestamp)
        run.lastEventAt = max(run.lastEventAt, e.timestamp)
        run.lastEventName = e.name
        if let cwd = e.cwd, !cwd.isEmpty { run.cwd = cwd }
        if let pid = e.pid { run.pid = pid }

        func set(_ s: RunStatus) {
            if run.status != s { run.status = s; run.statusSince = e.timestamp }
        }
        switch e.kind {
        case .sessionStarted: break
        case .working: set(.working)
        case .toolStarted:
            set(.working); run.toolInFlight = e.tool ?? "tool"; run.toolCount += 1
        case .toolFinished:
            set(.working); run.toolInFlight = nil
        case .waiting:
            // Remember the question tool, so the menu can say "asking you something" vs "needs your OK".
            set(.waiting); run.toolInFlight = e.tool.flatMap { HookParser.askTools.contains($0) ? $0 : nil }
        case .turnFinished:
            set(.idle); run.toolInFlight = nil
        case .sessionEnded, .ignored: break
        }
        runs[id] = run
    }

    private func touch(_ e: HookEvent) {
        let id = "\(e.agent.rawValue):\(e.sessionID)"
        guard var run = runs[id] else { return }
        run.lastEventAt = max(run.lastEventAt, e.timestamp)
        runs[id] = run
    }

    public func forget(_ id: String) { runs[id] = nil }

    // MARK: housekeeping

    /// Ends runs whose process exited, and marks silent runs as idle.
    /// Returns plain-words notes about what changed, for the log.
    @discardableResult
    public func prune(now: Date, config: LidrunConfig, isAlive: (Int32) -> Bool) -> [String] {
        var notes: [String] = []
        for (id, run) in runs {
            if let pid = run.pid, !isAlive(pid) {
                runs[id] = nil
                notes.append("\(run.agent.displayName) in \(run.project) exited")
                continue
            }
            if now.timeIntervalSince(run.lastEventAt) > forgetAfter {
                runs[id] = nil
                continue
            }
            if run.status == .working {
                let limit = TimeInterval((run.toolInFlight != nil ? config.staleInFlightMinutes : config.staleMinutes) * 60)
                if now.timeIntervalSince(run.lastEventAt) > limit {
                    var r = run
                    r.status = .idle; r.statusSince = now; r.toolInFlight = nil
                    runs[id] = r
                    notes.append("\(run.agent.displayName) in \(run.project) went quiet, stopped holding")
                }
            }
        }
        return notes
    }

    // MARK: decision

    public func plan(now: Date, snapshot: SystemSnapshot, config: LidrunConfig, helperAvailable: Bool) -> PowerPlan {
        // Track how long the Mac has been hot, even when nothing runs.
        if snapshot.thermal >= config.maxThermal {
            if hotSince == nil { hotSince = now }
        } else {
            hotSince = nil
        }

        guard config.enabled else { return PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: [], blockedBy: "lidrun is off") }

        var reasons: [String] = []
        var stayingAwake = false
        let working = runs.values.filter { $0.status == .working }
        let grace = TimeInterval(config.waitingGraceMinutes * 60)
        let waiting = runs.values.filter { $0.status == .waiting && now.timeIntervalSince($0.statusSince) < grace }
        for r in working.sorted(by: { $0.startedAt < $1.startedAt }) {
            reasons.append("\(r.agent.displayName) working in \(r.project)")
        }
        for r in waiting {
            let left = max(1, Int((grace - now.timeIntervalSince(r.statusSince)) / 60.0 + 0.999))
            reasons.append("\(r.agent.displayName) waiting for you in \(r.project) (\(left) min left)")
        }
        if let until = stayAwakeUntil {
            if until >= Self.always {
                reasons.append("kept awake until you turn it off"); stayingAwake = true
            } else if until > now {
                reasons.append("stay awake until \(Self.clock(until))"); stayingAwake = true
            } else {
                stayAwakeUntil = nil
            }
        }
        guard !reasons.isEmpty else { return .released }

        if let blocker = blocker(now: now, snapshot: snapshot, config: config) {
            return PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: reasons, blockedBy: blocker)
        }
        return PowerPlan(preventIdleSleep: true,
                         disableLidSleep: config.lidClosedMode && helperAvailable,
                         reasons: reasons, blockedBy: nil,
                         keepScreenOn: stayingAwake && config.keepScreenOn ? true : nil)
    }

    func blocker(now: Date, snapshot: SystemSnapshot, config: LidrunConfig) -> String? {
        if snapshot.onBattery, let p = snapshot.batteryPercent, p <= config.batteryFloorPercent {
            return "battery at \(p)%, at or below your \(config.batteryFloorPercent)% floor"
        }
        if snapshot.thermal == .critical { return "the Mac is critically hot" }
        if let since = hotSince, now.timeIntervalSince(since) >= TimeInterval(config.hotMinutes * 60) {
            return "the Mac has been \(snapshot.thermal.label) hot for \(config.hotMinutes)+ min"
        }
        return nil
    }

    /// stayAwakeUntil at or past this means "always" (no end time).
    public static let always = Date(timeIntervalSince1970: 32_503_680_000) // year 3000

    static func clock(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }
}

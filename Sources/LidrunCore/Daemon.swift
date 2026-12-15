import Foundation

/// The per-user background service. Hooks report agent events here; it decides and applies the power plan.
public final class Daemon {
    public let engine: Engine
    public private(set) var config: LidrunConfig
    public private(set) var plan: PowerPlan = .released
    public private(set) var snapshot = SystemSnapshot()
    public private(set) var helper = HelperStatus(installed: false, reachable: false, sleepDisabled: false)

    private let assertion = IdleSleepAssertion()
    private let screenAssertion = IdleSleepAssertion(type: "PreventUserIdleDisplaySleep")
    private let queue = DispatchQueue(label: "lidrun.daemon")
    private var server: UnixSocketServer?
    private var timer: DispatchSourceTimer?
    private let log: Log
    private let tickSeconds: Double
    private var heldLidLastTick = false

    public init(tickSeconds: Double = 5) {
        Paths.ensureSupportDirs()
        self.tickSeconds = tickSeconds
        self.log = Log(Paths.logDir.appendingPathComponent("daemon.log"),
                       echo: ProcessInfo.processInfo.environment["LIDRUN_ECHO_LOG"] != nil)
        self.config = ConfigStore.load()
        var runs: [Run] = []
        var stay: Date?
        if let data = try? Data(contentsOf: Paths.stateFile),
           let s = try? LidrunJSON.decoder.decode(SavedState.self, from: data) {
            runs = s.runs; stay = s.stayAwakeUntil
        }
        self.engine = Engine(runs: runs)
        self.engine.stayAwakeUntil = stay
    }

    struct SavedState: Codable { var runs: [Run]; var stayAwakeUntil: Date? }

    public func start() throws {
        let srv = UnixSocketServer(path: Paths.daemonSocket, mode: 0o600) { [weak self] line, uid in
            guard let self else { return Data() }
            return self.queue.sync { self.handleLine(line, uid: uid) }
        }
        try srv.start()
        server = srv
        log.write("daemon \(lidrunVersion) started, socket \(Paths.daemonSocket)")
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: tickSeconds)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    public func shutdown() {
        queue.sync {
            log.write("shutting down: releasing holds")
            assertion.set(false, reason: "")
            screenAssertion.set(false, reason: "")
            if helper.reachable {
                _ = try? UnixSocketClient.send(HelperRequest(op: "apply", disableLidSleep: false), to: Paths.helperSocket, as: HelperResponse.self)
            }
            server?.stop()
        }
    }

    // MARK: requests

    private func handleLine(_ line: Data, uid: uid_t) -> Data {
        guard uid == getuid() || uid == 0 else { return encode(DaemonResponse(ok: false, error: "not allowed")) }
        guard let req = try? LidrunJSON.decoder.decode(DaemonRequest.self, from: line) else {
            return encode(DaemonResponse(ok: false, error: "bad request"))
        }
        return encode(handle(req))
    }

    func handle(_ req: DaemonRequest) -> DaemonResponse {
        switch req.op {
        case "hook":
            guard let e = req.event else { return DaemonResponse(ok: false, error: "no event") }
            let before = engine.runs["\(e.agent.rawValue):\(e.sessionID)"]?.status
            engine.apply(e)
            let after = engine.runs["\(e.agent.rawValue):\(e.sessionID)"]?.status
            if before != after {
                let project = e.cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "?"
                log.write("\(e.agent.displayName) \(e.sessionID.prefix(8)) in \(project): \(before?.rawValue ?? "new") -> \(after?.rawValue ?? "ended") (\(e.name))")
            }
            reevaluate()
            return DaemonResponse(ok: true)
        case "status":
            return DaemonResponse(ok: true, status: status())
        case "setConfig":
            guard let c = req.config else { return DaemonResponse(ok: false, error: "no config") }
            config = c.sanitized()
            try? ConfigStore.save(config)
            log.write("config changed: enabled=\(config.enabled) lidClosedMode=\(config.lidClosedMode) batteryFloor=\(config.batteryFloorPercent)%")
            reevaluate()
            return DaemonResponse(ok: true, status: status())
        case "stayAwake":
            if req.minutes == 0 {
                engine.stayAwakeUntil = Engine.always
                log.write("stay awake requested until turned off")
            } else {
                let m = max(1, min(req.minutes ?? 60, 24 * 60))
                engine.stayAwakeUntil = Date().addingTimeInterval(TimeInterval(m * 60))
                log.write("stay awake for \(m) min requested")
            }
            reevaluate()
            return DaemonResponse(ok: true, status: status())
        case "cancelStayAwake":
            engine.stayAwakeUntil = nil
            reevaluate()
            return DaemonResponse(ok: true, status: status())
        case "forget":
            if let id = req.runID { engine.forget(id) }
            reevaluate()
            return DaemonResponse(ok: true, status: status())
        case "sleepNow":
            log.write("sleep now requested")
            engine.stayAwakeUntil = nil
            assertion.set(false, reason: "")
            screenAssertion.set(false, reason: "")
            if helper.reachable {
                _ = try? UnixSocketClient.send(HelperRequest(op: "sleepNow"), to: Paths.helperSocket, as: HelperResponse.self)
            } else {
                Shell.run("/usr/bin/pmset", ["sleepnow"])
            }
            return DaemonResponse(ok: true)
        default:
            return DaemonResponse(ok: false, error: "unknown op \(req.op)")
        }
    }

    public func status() -> DaemonStatus {
        DaemonStatus(version: lidrunVersion, config: config, plan: plan, runs: engine.sortedRuns, snapshot: snapshot,
                     helper: helper, stayAwakeUntil: engine.stayAwakeUntil, assertionHeld: assertion.isHeld)
    }

    // MARK: loop

    private func tick() {
        snapshot = Sensors.snapshot()
        for note in engine.prune(now: Date(), config: config, isAlive: ProcessTree.isAlive) { log.write(note) }
        reevaluate()
    }

    private func reevaluate() {
        let now = Date()
        let newPlan = engine.plan(now: now, snapshot: snapshot, config: config, helperAvailable: helper.reachable || helperInstalled())
        if newPlan.preventIdleSleep != plan.preventIdleSleep || newPlan.disableLidSleep != plan.disableLidSleep || newPlan.blockedBy != plan.blockedBy {
            if newPlan.preventIdleSleep {
                log.write("HOLD awake\(newPlan.disableLidSleep ? " (lid closed too)" : ""): \(newPlan.reasons.joined(separator: "; "))")
            } else if let b = newPlan.blockedBy {
                log.write("RELEASE: \(b)")
            } else {
                log.write("RELEASE: nothing running")
            }
        }
        plan = newPlan
        assertion.set(plan.preventIdleSleep, reason: "lidrun: " + (plan.reasons.first ?? "agents working"))
        screenAssertion.set(plan.preventIdleSleep && plan.keepScreenOn == true, reason: "lidrun: stay awake, screen on")
        syncHelper()
        persist()
    }

    private func helperInstalled() -> Bool {
        FileManager.default.fileExists(atPath: Paths.helperSocket)
    }

    /// Sends the wanted lid state to the root helper. Every call is also its heartbeat.
    private func syncHelper() {
        let installed = helperInstalled()
        guard installed else {
            helper = HelperStatus(installed: false, reachable: false, sleepDisabled: false)
            heldLidLastTick = false
            return
        }
        let releasing = heldLidLastTick && !plan.disableLidSleep
        let req = HelperRequest(op: "apply", disableLidSleep: plan.disableLidSleep, sleepIfLidClosed: releasing)
        do {
            let r = try UnixSocketClient.send(req, to: Paths.helperSocket, timeout: 2, as: HelperResponse.self)
            if !r.ok, helper.lastError != r.error { log.write("helper: \(r.error ?? "error")") }
            helper = HelperStatus(installed: true, reachable: true, sleepDisabled: r.sleepDisabled ?? false, lastError: r.ok ? nil : r.error, version: r.version)
            heldLidLastTick = r.sleepDisabled ?? false
        } catch {
            if helper.reachable { log.write("helper not reachable: \(error)") }
            helper = HelperStatus(installed: true, reachable: false, sleepDisabled: false, lastError: "\(error)")
        }
    }

    private var lastPersisted: Data?
    private func persist() {
        let s = SavedState(runs: Array(engine.runs.values), stayAwakeUntil: engine.stayAwakeUntil)
        guard let data = try? LidrunJSON.encoder.encode(s), data != lastPersisted else { return }
        try? data.write(to: Paths.stateFile, options: .atomic)
        lastPersisted = data
    }

    private func encode<T: Encodable>(_ v: T) -> Data { (try? LidrunJSON.encoder.encode(v)) ?? Data("{}".utf8) }
}

public enum DaemonClient {
    public static func send(_ req: DaemonRequest, timeout: Double = 2) throws -> DaemonResponse {
        try UnixSocketClient.send(req, to: Paths.daemonSocket, timeout: timeout, as: DaemonResponse.self)
    }
}

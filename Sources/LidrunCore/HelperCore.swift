import Foundation

/// The root helper's logic. It owns `pmset disablesleep`, which keeps the Mac awake with the lid closed.
/// Safety: it only holds while the daemon keeps checking in. No check-in for `watchdogSeconds`,
/// critical heat or a nearly empty battery -> normal sleep comes back, and a closed Mac goes to sleep.
public final class HelperCore {
    public static let watchdogSeconds: TimeInterval = 30
    public static let hardBatteryFloor = 7

    public private(set) var sleepDisabled = false
    public private(set) var lastHeartbeat: Date = .distantPast
    public private(set) var lastRestoreReason: String?

    /// Runs pmset with the given arguments. Injected so tests and dry runs don't touch the Mac.
    private let pmset: ([String]) -> Bool
    private let snapshot: () -> SystemSnapshot
    private let log: (String) -> Void
    private let lock = NSLock()

    public init(pmset: @escaping ([String]) -> Bool, snapshot: @escaping () -> SystemSnapshot, log: @escaping (String) -> Void) {
        self.pmset = pmset; self.snapshot = snapshot; self.log = log
    }

    /// Called once at start: whatever happened before (crash, reboot), begin from normal sleep.
    public func start() {
        lock.lock(); defer { lock.unlock() }
        _ = pmset(["-a", "disablesleep", "0"])
        sleepDisabled = false
        log("started; normal sleep restored")
    }

    public func handle(_ req: HelperRequest, now: Date = Date()) -> HelperResponse {
        lock.lock(); defer { lock.unlock() }
        switch req.op {
        case "apply":
            lastHeartbeat = now
            let want = req.disableLidSleep ?? false
            if want {
                if let refuse = safetyProblem(snapshot()) {
                    if sleepDisabled { restoreLocked(reason: refuse, sleepIfLidClosed: true) }
                    return HelperResponse(ok: false, error: "refusing to disable sleep: \(refuse)", sleepDisabled: sleepDisabled)
                }
                if !sleepDisabled {
                    if pmset(["-a", "disablesleep", "1"]) {
                        sleepDisabled = true
                        log("lid sleep disabled")
                    } else {
                        return HelperResponse(ok: false, error: "pmset failed", sleepDisabled: false)
                    }
                }
            } else if sleepDisabled {
                restoreLocked(reason: "daemon released", sleepIfLidClosed: req.sleepIfLidClosed ?? false)
            }
            return HelperResponse(ok: true, sleepDisabled: sleepDisabled)
        case "status":
            return HelperResponse(ok: true, sleepDisabled: sleepDisabled)
        case "restore":
            restoreLocked(reason: "asked to restore", sleepIfLidClosed: req.sleepIfLidClosed ?? false)
            return HelperResponse(ok: true, sleepDisabled: sleepDisabled)
        case "sleepNow":
            restoreLocked(reason: "sleep now", sleepIfLidClosed: false)
            _ = pmset(["sleepnow"])
            return HelperResponse(ok: true, sleepDisabled: sleepDisabled)
        default:
            return HelperResponse(ok: false, error: "unknown op \(req.op)")
        }
    }

    /// Called every few seconds by the helper's own timer.
    public func tick(now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        guard sleepDisabled else { return }
        if now.timeIntervalSince(lastHeartbeat) > Self.watchdogSeconds {
            restoreLocked(reason: "watchdog: no check-in for \(Int(now.timeIntervalSince(lastHeartbeat)))s", sleepIfLidClosed: true)
            return
        }
        if let problem = safetyProblem(snapshot()) {
            restoreLocked(reason: problem, sleepIfLidClosed: true)
        }
    }

    func safetyProblem(_ s: SystemSnapshot) -> String? {
        if s.thermal == .critical { return "thermal critical" }
        if s.onBattery, let p = s.batteryPercent, p <= Self.hardBatteryFloor { return "battery at \(p)%" }
        return nil
    }

    private func restoreLocked(reason: String, sleepIfLidClosed: Bool) {
        _ = pmset(["-a", "disablesleep", "0"])
        let was = sleepDisabled
        sleepDisabled = false
        lastRestoreReason = reason
        if was { log("normal sleep restored: \(reason)") }
        if sleepIfLidClosed && snapshot().lidClosed {
            log("lid is closed, sleeping now")
            _ = pmset(["sleepnow"])
        }
    }
}

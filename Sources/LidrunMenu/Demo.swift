import SwiftUI
import AppKit
import LidrunCore

/// Real views with made-up data, for README screenshots: LidrunMenu --demo-window <scene>.
/// Prints the window number so scripts/screenshots.sh can run `screencapture -l`.
@MainActor
enum Demo {
    static func status(_ scene: String) -> DaemonStatus {
        let now = Date()
        func run(_ agent: AgentKind, _ project: String, _ st: RunStatus, _ mins: Double, tool: String? = nil) -> Run {
            var r = Run(agent: agent, sessionID: "\(project)-\(agent.rawValue)", now: now.addingTimeInterval(-mins * 60 - 300))
            r.status = st; r.cwd = "/Users/me/dev/\(project)"; r.statusSince = now.addingTimeInterval(-mins * 60)
            r.toolInFlight = tool; r.toolCount = Int(mins) * 3; return r
        }
        var cfg = LidrunConfig()
        var snap = SystemSnapshot(onBattery: true, batteryPercent: 74, thermal: .nominal, lidClosed: false)
        var runs = [run(.claude, "web-app", .working, 42, tool: "Bash"), run(.codex, "api", .working, 17), run(.claude, "docs", .idle, 120)]
        var plan = PowerPlan(preventIdleSleep: true, disableLidSleep: true, reasons: ["x"], blockedBy: nil)
        var stay: Date?
        switch scene {
        case "idle":
            runs = [run(.claude, "web-app", .idle, 8)]; plan = .released
        case "waiting":
            runs = [run(.claude, "web-app", .waiting, 2), run(.codex, "api", .idle, 30)]
        case "battery":
            snap.batteryPercent = 19
            plan = PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: ["x"], blockedBy: "battery at 19%, at or below your 20% floor")
        case "always":
            runs = [run(.claude, "web-app", .idle, 25)]
            snap.onBattery = false; snap.batteryPercent = 100
            stay = Engine.always
        case "off":
            cfg.enabled = false; plan = PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: [], blockedBy: "lidrun is off")
        default: break
        }
        return DaemonStatus(version: lidrunVersion, config: cfg, plan: plan, runs: runs, snapshot: snap,
                            helper: HelperStatus(installed: true, reachable: true, sleepDisabled: plan.disableLidSleep, version: lidrunVersion),
                            stayAwakeUntil: stay, assertionHeld: plan.preventIdleSleep)
    }

    static func model(_ scene: String) -> Model {
        let setups: [AgentKind: AgentSetup] = [.claude: AgentSetup(present: true, hooks: 13), .codex: AgentSetup(present: true, hooks: 11)]
        let s = status(scene)
        var hosts: [String: String] = [:]
        for r in s.runs { hosts[r.id] = r.agent == .claude ? "Ghostty" : "Terminal" }
        let m = Model(demo: s, setups: setups, hosts: hosts)
        if scene == "welcome" {
            m.setups = [.claude: AgentSetup(present: true, hooks: 13), .codex: AgentSetup(present: true, hooks: 0)]
            m.loginItem = false
            m.status?.helper = HelperStatus(installed: false, reachable: false, sleepDisabled: false)
        }
        return m
    }

    static var window: NSWindow?

    static func show(scene: String) {
        let app = NSApplication.shared
        let w: NSWindow
        if scene.hasPrefix("settings-") {
            app.setActivationPolicy(.regular)
            let page = SettingsPage(rawValue: String(scene.dropFirst("settings-".count))) ?? .general
            w = Windows.makeSettingsWindow(model: model("working"), page: page)
        } else if scene == "welcome" {
            app.setActivationPolicy(.regular)
            w = Windows.makeWelcomeWindow(model: model("welcome")) {}
        } else {
            app.setActivationPolicy(.accessory)
            let host = NSHostingView(rootView: Panel(model: model(scene)).background(.regularMaterial))
            host.frame.size = host.fittingSize
            w = KeyWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: host.fittingSize),
                          styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.backgroundColor = .windowBackgroundColor
            w.isOpaque = true
        }
        if let a = ProcessInfo.processInfo.environment["LIDRUN_DEMO_APPEARANCE"] {
            w.appearance = NSAppearance(named: a == "dark" ? .darkAqua : .aqua)
        }
        w.level = .floating
        app.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { print(w.windowNumber); fflush(stdout) }
        app.run()
    }
}

final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

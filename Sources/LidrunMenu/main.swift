import SwiftUI
import AppKit
import LidrunCore

@MainActor
final class Model: ObservableObject {
    @Published var status: DaemonStatus?
    @Published var error: String?
    @Published var busy = false
    private var timer: Timer?

    init(demo: DaemonStatus) { status = demo }

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        Task.detached {
            let r = try? DaemonClient.send(DaemonRequest(op: "status"), timeout: 1.5)
            await MainActor.run {
                self.status = r?.status
                self.error = r == nil ? "The lidrun background service isn't running." : nil
            }
        }
    }

    func send(_ req: DaemonRequest) {
        Task.detached {
            let r = try? DaemonClient.send(req, timeout: 3)
            await MainActor.run { if let s = r?.status { self.status = s } else { self.refresh() } }
        }
    }

    func setConfig(_ change: (inout LidrunConfig) -> Void) {
        guard var c = status?.config else { return }
        change(&c)
        send(DaemonRequest(op: "setConfig", config: c))
    }

    var cliPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/lidrun").path
    }

    /// Runs `lidrun <args>` from the bundle (helper install shows the admin prompt).
    func runCLI(_ args: [String]) {
        busy = true
        let path = cliPath
        Task.detached {
            let r = Shell.run(path, args)
            await MainActor.run {
                self.busy = false
                if r.status != 0 { self.error = r.out.trimmingCharacters(in: .whitespacesAndNewlines) }
                self.refresh()
            }
        }
    }

    var holding: Bool { status?.plan.preventIdleSleep ?? false }
}

struct Row: View {
    let run: Run
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(run.project).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(since).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    var color: Color {
        switch run.status { case .working: return .green; case .waiting: return .orange; case .idle: return .secondary.opacity(0.5) }
    }
    var detail: String {
        let s: String
        switch run.status {
        case .working: s = run.toolInFlight.map { "Working, running \($0)" } ?? "Working"
        case .waiting: s = "Waiting for you"
        case .idle: s = "Idle"
        }
        return "\(run.agent.displayName), \(s.prefix(1).lowercased() + s.dropFirst())"
    }
    var since: String {
        let m = Int(Date().timeIntervalSince(run.statusSince) / 60)
        return m < 1 ? "now" : m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
    }
}

struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let s = model.status {
                Divider()
                agents(s)
                Divider()
                machine(s)
                Divider()
                controls(s)
            } else {
                Text(model.error ?? "Connecting…").font(.system(size: 12)).foregroundStyle(.secondary)
                Button("Start background service") { model.runCLI(["daemon", "install"]) }
            }
            if let e = model.error, model.status != nil {
                Text(e).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button("Open log") { NSWorkspace.shared.open(Paths.logDir.appendingPathComponent("daemon.log")) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless).font(.system(size: 12))
        }
        .padding(14)
        .frame(width: 320)
    }

    var header: some View {
        let s = model.status
        let title: String
        let sub: String
        if s == nil { title = "lidrun"; sub = "Not connected" }
        else if s!.config.enabled == false { title = "Off"; sub = "The Mac sleeps normally." }
        else if s!.plan.preventIdleSleep { title = "Keeping the Mac awake"; sub = s!.plan.disableLidSleep ? "Even with the lid closed." : "Lid open only. Install the helper for lid closed." }
        else if let b = s!.plan.blockedBy, !s!.plan.reasons.isEmpty { title = "Letting the Mac sleep"; sub = "Because \(b)." }
        else { title = "Idle"; sub = "Nothing running. The Mac sleeps normally." }
        return VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(sub).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    func agents(_ s: DaemonStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Agents").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            if s.runs.isEmpty {
                Text("No Claude Code or Codex sessions yet.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(s.runs.prefix(6)) { Row(run: $0) }
        }
    }

    func machine(_ s: DaemonStatus) -> some View {
        let snap = s.snapshot
        return VStack(alignment: .leading, spacing: 4) {
            line("Power", snap.onBattery ? "Battery \(snap.batteryPercent.map { "\($0)%" } ?? "")" : "Charger\(snap.batteryPercent.map { ", \($0)%" } ?? "")")
            line("Heat", snap.thermal.label.capitalized)
            line("Lid", snap.lidClosed ? "Closed" : "Open")
            line("Sleeps at", "\(s.config.batteryFloorPercent)% battery")
            if let until = s.stayAwakeUntil {
                line("Stay awake", "until \(until.formatted(date: .omitted, time: .shortened))")
            }
        }
    }

    func line(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v) }.font(.system(size: 12))
    }

    func controls(_ s: DaemonStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("lidrun on", isOn: Binding(get: { s.config.enabled }, set: { v in model.setConfig { $0.enabled = v } }))
            if s.helper.installed {
                Toggle("Keep running with the lid closed", isOn: Binding(get: { s.config.lidClosedMode }, set: { v in model.setConfig { $0.lidClosedMode = v } }))
            } else {
                Button(model.busy ? "Installing…" : "Install lid-closed helper…") { model.runCLI(["helper", "install"]) }
                    .disabled(model.busy)
                Text("One admin prompt. Lets agents keep running with the lid shut.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack {
                if s.stayAwakeUntil != nil {
                    Button("End stay awake") { model.send(DaemonRequest(op: "cancelStayAwake")) }
                } else {
                    Button("Stay awake 1 hour") { model.send(DaemonRequest(op: "stayAwake", minutes: 60)) }
                }
                Button("Sleep now") { model.send(DaemonRequest(op: "sleepNow")) }
            }
        }
        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
    }
}

@main
enum Entry {
    static func main() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--demo-window"), a.count > i + 1 {
            MainActor.assumeIsolated { Demo.showWindow(scene: a[i + 1]) }
            return
        }
        LidrunMenuApp.main()
    }
}

/// Renders the panel with demo data to a PNG, for the README.
@MainActor
enum Demo {
    static func status(_ scene: String) -> DaemonStatus {
        let now = Date()
        func run(_ agent: AgentKind, _ project: String, _ st: RunStatus, _ mins: Double, tool: String? = nil) -> Run {
            var r = Run(agent: agent, sessionID: UUID().uuidString, now: now.addingTimeInterval(-mins * 60 - 300))
            r.status = st; r.cwd = "/Users/me/dev/\(project)"; r.statusSince = now.addingTimeInterval(-mins * 60)
            r.toolInFlight = tool; return r
        }
        var cfg = LidrunConfig()
        var snap = SystemSnapshot(onBattery: true, batteryPercent: 74, thermal: .nominal, lidClosed: false)
        var runs = [run(.claude, "web-app", .working, 42, tool: "Bash"), run(.codex, "api", .working, 17), run(.claude, "docs", .idle, 120)]
        var plan = PowerPlan(preventIdleSleep: true, disableLidSleep: true, reasons: ["x"], blockedBy: nil)
        switch scene {
        case "idle":
            runs = [run(.claude, "web-app", .idle, 8)]; plan = .released
        case "waiting":
            runs = [run(.claude, "web-app", .waiting, 2), run(.codex, "api", .idle, 30)]
        case "battery":
            snap.batteryPercent = 19
            plan = PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: ["x"], blockedBy: "battery at 19%, at or below your 20% floor")
        case "off":
            cfg.enabled = false; plan = PowerPlan(preventIdleSleep: false, disableLidSleep: false, reasons: [], blockedBy: "lidrun is off")
        default: break
        }
        return DaemonStatus(version: lidrunVersion, config: cfg, plan: plan, runs: runs, snapshot: snap,
                            helper: HelperStatus(installed: true, reachable: true, sleepDisabled: plan.disableLidSleep),
                            stayAwakeUntil: nil, assertionHeld: plan.preventIdleSleep)
    }

    static var window: NSWindow?

    /// Shows the real panel with demo data in a plain window and prints its window id (for screencapture -l).
    static func showWindow(scene: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: Panel(model: Model(demo: status(scene))).environment(\.colorScheme, .light))
        host.frame.size = host.fittingSize
        let w = KeyWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: host.fittingSize),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.contentView = host
        w.appearance = NSAppearance(named: .aqua)
        w.backgroundColor = .windowBackgroundColor
        w.isOpaque = true
        w.level = .floating
        app.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        print(w.windowNumber); fflush(stdout)
        app.run()
    }
}

final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct LidrunMenuApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: icon)
        }
        .menuBarExtraStyle(.window)
    }

    var icon: String {
        guard let s = model.status, s.config.enabled else { return "laptopcomputer" }
        if s.plan.preventIdleSleep { return "laptopcomputer.and.arrow.down" }
        return "laptopcomputer"
    }
}

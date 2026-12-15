import SwiftUI
import AppKit
import LidrunCore

/// The window that drops down from the menu bar icon. Laid out like Control Center on
/// macOS 26: a header, then rounded modules, then menu-style rows with icons.
struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header.padding(.horizontal, 6).padding(.top, 4)

            if let s = model.status {
                agents(s)
                tiles(s)
                power(s)
            } else {
                Module { notRunning }
            }

            if let e = model.error, model.status != nil {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }

            footer
        }
        .padding(10)
        .frame(width: 360)
    }

    // MARK: header

    var header: some View {
        HStack(spacing: 11) {
            Badge(symbol: model.mood.symbol, tint: model.mood.tint, size: 36)
                .symbolEffect(.pulse, options: .repeating, isActive: model.mood == .holding)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let s = model.status {
                Toggle("", isOn: Binding(get: { s.config.enabled }, set: { v in model.setConfig { $0.enabled = v } }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .help(s.config.enabled ? "Turn lidrun off" : "Turn lidrun on")
            }
        }
    }

    var title: String {
        switch model.mood {
        case .disconnected: return "lidrun"
        case .off: return "lidrun is off"
        case .holding: return "Keeping your Mac awake"
        case .blocked: return "Letting your Mac sleep"
        case .idle: return "Nothing running"
        }
    }

    var subtitle: String {
        guard let s = model.status else { return "Background service not running" }
        switch model.mood {
        case .off: return "Your Mac sleeps as usual."
        case .holding:
            let working = s.runs.filter { $0.status == .working }.count
            let what = working == 0 ? (s.stayAwakeUntil != nil ? "Stay awake is on" : "An agent needs you")
                : working == 1 ? "1 agent working" : "\(working) agents working"
            return s.plan.disableLidSleep ? "\(what). You can close the lid." : "\(what). Keep the lid open."
        case .blocked: return (s.plan.blockedBy ?? "").prefix(1).uppercased() + (s.plan.blockedBy ?? "").dropFirst() + "."
        case .idle: return "Your Mac sleeps as usual."
        case .disconnected: return ""
        }
    }

    // MARK: agents

    func agents(_ s: DaemonStatus) -> some View {
        Module(padding: 4) {
            HStack {
                Text("Agents").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if !s.runs.isEmpty {
                    Text(agentCount(s)).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 2)

            if s.runs.isEmpty {
                Text("No sessions yet. Start Claude Code or Codex in any terminal.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8).padding(.bottom, 8)
            }
            ForEach(s.runs.prefix(5)) { run in
                Button { AgentJump.show(run) } label: {
                    AgentRow(run: run, title: model.titles[run.id], host: model.hosts[run.id])
                }
                .buttonStyle(HoverRowStyle(radius: 10, vertical: 6))
                .help(model.hosts[run.id].map { "Go to this session in \($0)" } ?? "Show the folder in Finder")
                .contextMenu {
                    Button("Go to Session") { AgentJump.show(run) }
                    Button("Show Folder in Finder") { AgentJump.openFolder(run) }
                    if let cwd = run.cwd {
                        Button("Copy Folder Path") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(cwd, forType: .string)
                        }
                    }
                    Divider()
                    Button("Forget This Session") { model.forget(run) }
                }
            }
            if !model.canControlWindows, model.hosts.values.contains(where: { $0.hasPrefix("Warp") }) {
                Button { AgentJump.askForAccessibility() } label: {
                    Label("Allow lidrun to open the right Warp tab…", systemImage: "lock.open")
                        .font(.system(size: 12)).foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(HoverRowStyle(radius: 10))
                .help("Turn on Lidrun in Privacy and Security, Accessibility. Warp has no other way to switch tabs.")
            }
            if s.runs.count > 5 {
                Button { Windows.shared.showSettings(.agents) } label: {
                    Text("Show all \(s.runs.count) sessions…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(HoverRowStyle(radius: 10))
            }
        }
    }

    func agentCount(_ s: DaemonStatus) -> String {
        let working = s.runs.filter { $0.status == .working }.count
        let needsYou = s.runs.filter { $0.status == .waiting }.count
        let done = s.runs.filter { $0.status == .idle }.count
        var parts: [String] = []
        if needsYou > 0 { parts.append("\(needsYou) need\(needsYou == 1 ? "s" : "") you") }
        if working > 0 { parts.append("\(working) working") }
        if done > 0 { parts.append("\(done) your turn") }
        return parts.joined(separator: ", ")
    }

    // MARK: tiles

    func tiles(_ s: DaemonStatus) -> some View {
        HStack(spacing: 10) {
            Tile(symbol: s.helper.installed && s.config.lidClosedMode ? "laptopcomputer" : "laptopcomputer.slash",
                 title: "Lid closed",
                 detail: !s.helper.installed ? "Set up…" : s.config.lidClosedMode ? "Keeps running" : "Mac sleeps",
                 on: s.helper.installed && s.config.lidClosedMode) {
                if s.helper.installed { model.setConfig { $0.lidClosedMode.toggle() } } else { Windows.shared.showWelcome() }
            }
            .help("Keep agents running when you close the lid")
            Tile(symbol: s.stayAwakeUntil != nil ? "sun.max.fill" : "sun.max",
                 title: "Stay awake",
                 detail: stayDetail(s),
                 on: s.stayAwakeUntil != nil) {
                model.stayAwake(minutes: s.stayAwakeUntil == nil ? 0 : nil)
            } accessory: {
                Menu {
                    Button("For 1 Hour") { model.stayAwake(minutes: 60) }
                    Button("For 3 Hours") { model.stayAwake(minutes: 180) }
                    Button("For 8 Hours") { model.stayAwake(minutes: 480) }
                    Button("Until I Turn It Off") { model.stayAwake(minutes: 0) }
                    if s.stayAwakeUntil != nil {
                        Divider()
                        Button("Turn Off") { model.stayAwake(minutes: nil) }
                    }
                    Divider()
                    Toggle("Keep the Screen On", isOn: Binding(get: { s.config.keepScreenOn },
                                                               set: { v in model.setConfig { $0.keepScreenOn = v } }))
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Stay awake for a set time")
            }
            .help("Keep the Mac awake without agents, like caffeinate")
        }
    }

    func stayDetail(_ s: DaemonStatus) -> String {
        guard let until = s.stayAwakeUntil else { return "Agents only" }
        if s.stayAwakeAlways { return s.config.keepScreenOn ? "On, screen too" : "Always on" }
        return "Until \(until.formatted(date: .omitted, time: .shortened))"
    }

    // MARK: power

    func power(_ s: DaemonStatus) -> some View {
        let snap = s.snapshot
        return Module(padding: 12) {
            VStack(spacing: 8) {
                InfoRow(label: "Battery") {
                    HStack(spacing: 8) {
                        if let p = snap.batteryPercent {
                            BatteryBar(percent: p, floor: s.config.batteryFloorPercent, charging: !snap.onBattery)
                        }
                        Text(batteryText(snap)).monospacedDigit()
                    }
                }
                InfoRow(label: "Heat") {
                    HStack(spacing: 6) {
                        Circle().fill(heatTint(snap.thermal)).frame(width: 7, height: 7)
                        Text(heatText(snap.thermal))
                    }
                }
                InfoRow(label: "Sleeps at") {
                    Text(snap.onBattery ? "\(s.config.batteryFloorPercent)% battery" : "\(s.config.batteryFloorPercent)% on battery")
                }
            }
        }
        .help("lidrun lets the Mac sleep on battery at \(s.config.batteryFloorPercent)%, or when it gets too hot. Change it in Settings.")
    }

    func batteryText(_ snap: SystemSnapshot) -> String {
        guard let p = snap.batteryPercent else { return snap.onBattery ? "On battery" : "Plugged in" }
        return snap.onBattery ? "\(p)%" : "\(p)%, plugged in"
    }

    func heatText(_ t: ThermalLevel) -> String {
        switch t {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Too hot"
        }
    }

    func heatTint(_ t: ThermalLevel) -> Color {
        switch t {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }

    // MARK: not running / footer

    var notRunning: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("lidrun's background service isn't running, so agents won't keep the Mac awake.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(model.busy.contains("daemon") ? "Starting…" : "Start It") { model.startService() }
                .disabled(model.busy.contains("daemon"))
                .prominentGlass()
        }
        .padding(4)
    }

    var footer: some View {
        VStack(spacing: 0) {
            Divider().padding(.horizontal, 8).padding(.bottom, 4)
            MenuRow(symbol: "gearshape", title: "Settings…", shortcut: "⌘,") { Windows.shared.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
            MenuRow(symbol: "moon", title: "Sleep Now") { model.sleepNow() }
                .disabled(model.status == nil)
                .help("Lets the Mac sleep right away, even while agents work")
            MenuRow(symbol: "power", title: "Quit lidrun", shortcut: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
    }
}

struct AgentRow: View {
    let run: Run
    var title: String?
    var host: String?
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(status: run.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(title ?? run.project).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if hover {
                Image(systemName: "arrow.up.forward.app").font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                Text(run.sinceText).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .onHover { hover = $0 }
    }

    var detail: String {
        var parts: [String] = []
        if title != nil { parts.append(run.project) }
        parts.append(run.agent.displayName)
        parts.append(run.stateText)
        if let host { parts.append("in \(host)") }
        return parts.joined(separator: ", ")
    }
}

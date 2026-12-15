import SwiftUI
import AppKit
import LidrunCore

/// The window that drops down from the menu bar icon.
struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)

            if let s = model.status {
                Divider().padding(.horizontal, 14)
                agents(s).padding(.horizontal, 6).padding(.vertical, 8)
                Divider().padding(.horizontal, 14)
                tiles(s).padding(.horizontal, 14).padding(.vertical, 12)
                stats(s).padding(.horizontal, 14).padding(.bottom, 10)
            } else {
                notRunning.padding(.horizontal, 14).padding(.bottom, 12)
            }

            if let e = model.error, model.status != nil {
                Text(e).font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }

            Divider().padding(.horizontal, 14)
            footer.padding(6)
        }
        .frame(width: 340)
    }

    // MARK: header

    var header: some View {
        HStack(spacing: 11) {
            Badge(symbol: model.mood.symbol, tint: model.mood.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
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
            let what = working == 0 ? (s.stayAwakeUntil != nil ? "Stay awake is on" : "An agent is waiting for you")
                : working == 1 ? "1 agent working" : "\(working) agents working"
            return s.plan.disableLidSleep ? "\(what). You can close the lid." : "\(what). Keep the lid open."
        case .blocked: return (s.plan.blockedBy ?? "").prefix(1).uppercased() + (s.plan.blockedBy ?? "").dropFirst() + "."
        case .idle: return "Your Mac sleeps as usual."
        case .disconnected: return ""
        }
    }

    // MARK: agents

    func agents(_ s: DaemonStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Agents").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.bottom, 4)
            if s.runs.isEmpty {
                Text("No sessions yet. Start Claude Code or Codex.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
            }
            ForEach(s.runs.prefix(5)) { run in
                Button { AgentJump.show(run) } label: { AgentRow(run: run, host: model.hosts[run.id]) }
                    .buttonStyle(HoverRowStyle())
                    .help(model.hosts[run.id].map { "Show in \($0)" } ?? "Show the folder in Finder")
                    .contextMenu {
                        Button("Show in Finder") { AgentJump.openFolder(run) }
                        Button("Forget this session") { model.forget(run) }
                    }
            }
            if s.runs.count > 5 {
                Button { Windows.shared.showSettings(.agents) } label: {
                    Text("\(s.runs.count - 5) more…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(HoverRowStyle())
            }
        }
    }

    // MARK: tiles

    func tiles(_ s: DaemonStatus) -> some View {
        HStack(spacing: 8) {
            Tile(symbol: "laptopcomputer",
                 title: "Lid closed",
                 detail: !s.helper.installed ? "Set up…" : s.config.lidClosedMode ? "Keeps running" : "Off",
                 on: s.helper.installed && s.config.lidClosedMode) {
                if s.helper.installed { model.setConfig { $0.lidClosedMode.toggle() } } else { Windows.shared.showWelcome() }
            }
            Tile(symbol: "sun.max.fill",
                 title: "Stay awake",
                 detail: stayDetail(s),
                 on: s.stayAwakeUntil != nil) {
                model.stayAwake(minutes: s.stayAwakeUntil == nil ? 0 : nil)
            }
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("For 1 hour") { model.stayAwake(minutes: 60) }
                    Button("For 3 hours") { model.stayAwake(minutes: 180) }
                    Button("For 8 hours") { model.stayAwake(minutes: 480) }
                    Button("Until I turn it off") { model.stayAwake(minutes: 0) }
                    if s.stayAwakeUntil != nil {
                        Divider()
                        Button("Turn off") { model.stayAwake(minutes: nil) }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.top, 8).padding(.trailing, 8)
                .help("Stay awake for a set time")
            }
        }
    }

    func stayDetail(_ s: DaemonStatus) -> String {
        guard let until = s.stayAwakeUntil else { return "Only for agents" }
        if s.stayAwakeAlways { return "Always on" }
        return "Until \(until.formatted(date: .omitted, time: .shortened))"
    }

    // MARK: stats

    func stats(_ s: DaemonStatus) -> some View {
        let snap = s.snapshot
        let pct = snap.batteryPercent
        let battery = snap.onBattery ? (pct.map { "\($0)%" } ?? "Battery") : (pct.map { "Plugged in, \($0)%" } ?? "Plugged in")
        return HStack(spacing: 14) {
            stat(batterySymbol(snap), battery)
            stat("thermometer.medium", heatText(snap.thermal))
            stat(snap.lidClosed ? "laptopcomputer.slash" : "laptopcomputer", snap.lidClosed ? "Lid closed" : "Lid open")
            Spacer(minLength: 0)
        }
        .help("Sleeps on battery at \(s.config.batteryFloorPercent)%, or when too hot")
    }

    func stat(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    func batterySymbol(_ snap: SystemSnapshot) -> String {
        if !snap.onBattery { return "battery.100.bolt" }
        let p = snap.batteryPercent ?? 100
        return p > 85 ? "battery.100" : p > 60 ? "battery.75" : p > 35 ? "battery.50" : p > 12 ? "battery.25" : "battery.0"
    }

    func heatText(_ t: ThermalLevel) -> String {
        switch t {
        case .nominal: return "Cool"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Too hot"
        }
    }

    // MARK: not running / footer

    var notRunning: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("lidrun's background service isn't running, so agents won't keep the Mac awake.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(model.busy.contains("daemon") ? "Starting…" : "Start it") { model.startService() }
                .disabled(model.busy.contains("daemon"))
        }
    }

    var footer: some View {
        VStack(spacing: 0) {
            Button { Windows.shared.showSettings() } label: {
                HStack { Text("Settings…"); Spacer(); Text("⌘,").foregroundStyle(.secondary) }
            }
            .keyboardShortcut(",", modifiers: .command)
            Button { model.sleepNow() } label: { Text("Sleep now") }
                .disabled(model.status == nil)
            Button { NSApp.terminate(nil) } label: {
                HStack { Text("Quit lidrun"); Spacer(); Text("⌘Q").foregroundStyle(.secondary) }
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .buttonStyle(HoverRowStyle())
        .font(.system(size: 13))
    }
}

struct AgentRow: View {
    let run: Run
    var host: String?

    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(run.status.tint).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(run.project).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(run.sinceText).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    var detail: String {
        var s = "\(run.agent.displayName), \(run.stateText)"
        if let host { s += ", in \(host)" }
        return s
    }
}

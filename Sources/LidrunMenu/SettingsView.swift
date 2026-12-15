import SwiftUI
import AppKit
import LidrunCore

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, agents, safety, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return "General"
        case .agents: return "Agents"
        case .safety: return "Battery and heat"
        case .about: return "About"
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .agents: return "terminal.fill"
        case .safety: return "battery.75"
        case .about: return "info"
        }
    }
    var tint: Color {
        switch self {
        case .general: return .gray
        case .agents: return .blue
        case .safety: return .green
        case .about: return .indigo
        }
    }
}

/// System Settings style window: sidebar on the left, grouped form on the right.
struct SettingsView: View {
    @ObservedObject var model: Model
    @State var page: SettingsPage

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $page) { p in
                Label { Text(p.title) } icon: { SquareIcon(symbol: p.symbol, tint: p.tint, size: 20) }
                    .tag(p)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            Group {
                switch page {
                case .general: GeneralPage(model: model)
                case .agents: AgentsPage(model: model)
                case .safety: SafetyPage(model: model)
                case .about: AboutPage(model: model)
                }
            }
            .navigationTitle(page.title)
        }
        .frame(minWidth: 700, minHeight: 500)
    }
}

// MARK: - helpers

private extension Model {
    func bind<T>(_ kp: WritableKeyPath<LidrunConfig, T>) -> Binding<T> {
        Binding(get: { (self.status?.config ?? LidrunConfig())[keyPath: kp] },
                set: { v in self.setConfig { $0[keyPath: kp] = v } })
    }
}

struct ServiceMissing: View {
    @ObservedObject var model: Model
    var body: some View {
        Section {
            HStack {
                Label("The background service isn't running.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Spacer()
                Button(model.busy.contains("daemon") ? "Starting…" : "Start") { model.startService() }
                    .disabled(model.busy.contains("daemon"))
            }
        }
    }
}

struct ErrorFooter: View {
    @ObservedObject var model: Model
    var body: some View {
        if let e = model.error, model.status != nil {
            Section { Text(e).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
    }
}

// MARK: - General

struct GeneralPage: View {
    @ObservedObject var model: Model
    @AppStorage("showAgentCount") private var showCount = true

    var body: some View {
        Form {
            if model.status == nil { ServiceMissing(model: model) }

            Section {
                Toggle(isOn: model.bind(\.enabled)) {
                    Text("Keep the Mac awake while agents work")
                    Text("When off, lidrun holds nothing and your Mac sleeps as usual.")
                }
            }

            Section("Lid closed") {
                LabeledContent {
                    if model.helperInstalled {
                        HStack {
                            if model.status?.helper.outdated == true {
                                Button(model.busy.contains("helper") ? "Updating…" : "Update…") { model.installHelper() }
                                    .disabled(model.busy.contains("helper"))
                            }
                            Button("Remove…") { model.removeHelper() }.disabled(model.busy.contains("helper"))
                        }
                    } else {
                        Button(model.busy.contains("helper") ? "Installing…" : "Install…") { model.installHelper() }
                            .disabled(model.busy.contains("helper"))
                    }
                } label: {
                    Text("Lid-closed helper")
                    Text(helperText)
                }
                Toggle(isOn: model.bind(\.lidClosedMode)) {
                    Text("Keep running with the lid closed")
                    Text("While an agent works, closing the lid won't put the Mac to sleep. When it's done, the Mac sleeps.")
                }
                .disabled(!model.helperInstalled)
            }

            Section {
                Picker(selection: stayBinding) {
                    Text("Only while agents work").tag(StayChoice.agents)
                    Text("For 1 hour").tag(StayChoice.minutes(60))
                    Text("For 3 hours").tag(StayChoice.minutes(180))
                    Text("For 8 hours").tag(StayChoice.minutes(480))
                    Text("Until I turn it off").tag(StayChoice.always)
                    if case .until(let d) = currentStay {
                        Text("Until \(d.formatted(date: .omitted, time: .shortened))").tag(currentStay)
                    }
                } label: {
                    Text("Keep the Mac awake")
                    Text("\"Until I turn it off\" works like caffeinate, also with the lid closed. Battery and heat limits still apply.")
                }
                Toggle(isOn: model.bind(\.keepScreenOn)) {
                    Text("Keep the screen on too")
                    Text("Like caffeinate -d. Only while Stay awake is on. Agents alone never keep the screen on.")
                }
            } header: {
                Text("Stay awake")
            }

            Section("Menu bar") {
                Toggle(isOn: $showCount) {
                    Text("Show how many agents are working")
                    Text("A small number next to the lidrun icon.")
                }
            }

            Section("Startup") {
                Toggle("Open lidrun at login", isOn: Binding(get: { model.loginItem }, set: { model.setLogin($0) }))
                LabeledContent {
                    if model.cliLinked {
                        Text("Installed").foregroundStyle(.secondary)
                    } else {
                        Button(model.busy.contains("cli") ? "Installing…" : "Install") { model.linkCLI() }
                            .disabled(model.busy.contains("cli"))
                    }
                } label: {
                    Text("Command line tool")
                    Text("Adds `lidrun` to ~/.local/bin, for `lidrun status` in the terminal.")
                }
            }
            ErrorFooter(model: model)
        }
        .formStyle(.grouped)
    }

    var helperText: String {
        guard let h = model.status?.helper else {
            return model.helperInstalled ? "Installed." : "Not installed. Needs your password once."
        }
        if !h.installed { return "Not installed. Needs your password once." }
        if !h.reachable { return "Installed, but not answering." }
        if h.outdated { return "Installed. An update is ready." }
        return h.sleepDisabled ? "Installed. Keeping the Mac awake with the lid closed right now." : "Installed and ready."
    }

    enum StayChoice: Hashable { case agents, always, minutes(Int), until(Date) }

    var currentStay: StayChoice {
        guard let s = model.status, let until = s.stayAwakeUntil else { return .agents }
        return s.stayAwakeAlways ? .always : .until(until)
    }

    var stayBinding: Binding<StayChoice> {
        Binding(get: { currentStay }, set: { c in
            switch c {
            case .agents: model.stayAwake(minutes: nil)
            case .always: model.stayAwake(minutes: 0)
            case .minutes(let m): model.stayAwake(minutes: m)
            case .until: break
            }
        })
    }
}

// MARK: - Agents

struct AgentsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        Form {
            if model.status == nil { ServiceMissing(model: model) }

            Section {
                ForEach(AgentKind.allCases, id: \.self) { k in
                    AgentConnectionRow(model: model, agent: k)
                }
            } header: {
                Text("Connected agents")
            } footer: {
                if model.setups[.codex]?.connected == true {
                    Text("Codex asks before it runs new hooks. Open Codex once, type /hooks and approve the lidrun entries.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                let runs = model.status?.runs ?? []
                if runs.isEmpty {
                    Text("No sessions yet. They show up here as soon as you start Claude Code or Codex.")
                        .foregroundStyle(.secondary)
                }
                ForEach(runs) { run in
                    HStack(spacing: 10) {
                        AgentRow(run: run, title: model.titles[run.id], host: model.hosts[run.id])
                        Button("Go") { AgentJump.show(run) }
                            .help(model.hosts[run.id].map { "Go to this session in \($0)" } ?? "Show the folder in Finder")
                        Button { AgentJump.openFolder(run) } label: { Image(systemName: "folder") }
                            .help("Show the folder in Finder")
                    }
                    .contextMenu { Button("Forget This Session") { model.forget(run) } }
                }
            } header: {
                Text("Sessions")
            } footer: {
                Text("Click a session in the menu to go to it. Sessions in tmux or over ssh open their folder instead.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                LabeledContent {
                    if model.canControlWindows {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Allow…") { AgentJump.askForAccessibility() }
                    }
                } label: {
                    Text("Go straight to the right tab")
                    Text("Terminal, iTerm2, Ghostty and cmux open the exact tab on their own (macOS asks once per app). Warp and other apps need Accessibility, so lidrun can find the window and switch tabs.")
                }
            } header: {
                Text("Going to a session")
            } footer: {
                Text("lidrun only reads window titles and presses the next-tab shortcut. If you update lidrun and it stops working, turn lidrun off and on again in Privacy & Security > Accessibility.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ErrorFooter(model: model)
        }
        .formStyle(.grouped)
    }
}

struct AgentConnectionRow: View {
    @ObservedObject var model: Model
    let agent: AgentKind

    var body: some View {
        let setup = model.setups[agent] ?? AgentSetup(present: false, hooks: 0)
        let busy = model.busy.contains("agent-\(agent.rawValue)")
        LabeledContent {
            if !setup.present && !setup.connected {
                Text("Not on this Mac").foregroundStyle(.secondary)
            } else if setup.connected {
                Button(busy ? "Working…" : "Disconnect") { model.disconnect(agent) }.disabled(busy)
            } else {
                Button(busy ? "Working…" : "Connect") { model.connect(agent) }.disabled(busy)
            }
        } label: {
            HStack(spacing: 10) {
                SquareIcon(symbol: agent == .claude ? "sparkle" : "chevron.left.forwardslash.chevron.right",
                           tint: agent == .claude ? .orange : .teal, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.displayName)
                    Text(statusText(setup)).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    func statusText(_ s: AgentSetup) -> String {
        if s.connected { return "Connected, \(s.hooks) hooks in \(agent == .claude ? "~/.claude/settings.json" : "~/.codex/hooks.json")" }
        return s.present ? "Not connected" : "Install \(agent.displayName) first"
    }
}

// MARK: - Safety

struct SafetyPage: View {
    @ObservedObject var model: Model
    @State private var floor: Double?

    var body: some View {
        let cfg = model.status?.config ?? LidrunConfig()
        Form {
            if model.status == nil { ServiceMissing(model: model) }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Let the Mac sleep at", value: "\(Int(floor ?? Double(cfg.batteryFloorPercent)))% battery")
                    Slider(value: Binding(get: { floor ?? Double(cfg.batteryFloorPercent) }, set: { floor = $0 }),
                           in: 5...95, step: 5) {
                        EmptyView()
                    } minimumValueLabel: { Text("5%").font(.caption) } maximumValueLabel: { Text("95%").font(.caption) } onEditingChanged: { editing in
                        if !editing, let f = floor { model.setConfig { $0.batteryFloorPercent = Int(f) }; floor = nil }
                    }
                }
            } header: {
                Text("Battery")
            } footer: {
                Text("Only on battery. On the charger lidrun keeps going.").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Picker(selection: model.bind(\.maxThermal)) {
                    Text("Warm").tag(ThermalLevel.fair)
                    Text("Hot").tag(ThermalLevel.serious)
                    Text("Only when too hot").tag(ThermalLevel.critical)
                } label: {
                    Text("Let the Mac sleep when it gets")
                }
                StepperRow(title: "For at least", detail: nil, value: model.bind(\.hotMinutes), range: 0...120, text: minutes)
                    .disabled(cfg.maxThermal == .critical)
            } header: {
                Text("Heat")
            } footer: {
                Text("Useful when the Mac is in a bag. Too hot always lets go at once.").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                StepperRow(title: "When an agent waits for you, stay awake", detail: "Gives you time to answer a permission question.",
                           value: model.bind(\.waitingGraceMinutes), range: 0...120, text: minutes)
                StepperRow(title: "Treat a silent agent as stopped after", detail: "In case an agent crashes without saying goodbye.",
                           value: model.bind(\.staleMinutes), range: 1...240, text: minutes)
                StepperRow(title: "Or, while a command runs, after", detail: "Long builds and test runs are quiet. Give them room.",
                           value: model.bind(\.staleInFlightMinutes), range: cfg.staleMinutes...600, step: 5, text: minutes)
            } header: {
                Text("Agents")
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restore defaults") { model.setConfig { c in
                        let keep = (c.enabled, c.lidClosedMode)
                        c = LidrunConfig(); c.enabled = keep.0; c.lidClosedMode = keep.1
                    } }
                }
            }
            ErrorFooter(model: model)
        }
        .formStyle(.grouped)
    }

    func minutes(_ m: Int) -> String { m == 1 ? "1 minute" : "\(m) minutes" }
}

// MARK: - About

struct AboutPage: View {
    @ObservedObject var model: Model
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    Text("lidrun").font(.title.weight(.semibold))
                    Text("Version \(lidrunVersion)").foregroundStyle(.secondary)
                    Text("Keeps Claude Code and Codex running when you close your MacBook. Lets it sleep when they're done.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            Section {
                LabeledContent("Source code") {
                    Link("github.com/alialfredji/lidrun", destination: URL(string: "https://github.com/alialfredji/lidrun")!)
                }
                LabeledContent("Activity log") {
                    Button("Open") { NSWorkspace.shared.open(Paths.logDir.appendingPathComponent("daemon.log")) }
                }
                LabeledContent("Settings file") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Paths.configFile]) }
                }
                LabeledContent("Show the welcome window") {
                    Button("Open") { Windows.shared.showWelcome() }
                }
            }
            Section {
                LabeledContent {
                    Button("Uninstall…", role: .destructive) { confirmUninstall = true }
                } label: {
                    Text("Uninstall lidrun")
                    Text("Removes the hooks, the background service, the helper and the login item. Your agent settings are kept.")
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Uninstall lidrun?", isPresented: $confirmUninstall) {
            Button("Uninstall", role: .destructive) {
                model.runCLI("uninstall", ["uninstall", "everything"]) { _ in NSApp.terminate(nil) }
            }
        } message: {
            Text("Your Mac goes back to sleeping as usual. You can delete Lidrun from Applications afterwards.")
        }
    }
}

/// Label and note on the left, value and stepper on the right.
struct StepperRow: View {
    let title: String
    let detail: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    let text: (Int) -> String

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 12)
            Text(text(value)).monospacedDigit().foregroundStyle(.secondary)
            Stepper("", value: $value, in: range, step: step).labelsHidden()
        }
    }
}

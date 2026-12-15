import SwiftUI
import AppKit
import LidrunCore

/// Is an agent on this Mac, and are our hooks in its config?
struct AgentSetup: Equatable {
    var present: Bool
    var hooks: Int
    var connected: Bool { hooks > 0 }
}

/// What the panel header and menu bar icon show.
enum Mood: Equatable {
    case disconnected, off, idle, holding, blocked
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    @Published var status: DaemonStatus?
    @Published var error: String?
    @Published var busy: Set<String> = []
    @Published var setups: [AgentKind: AgentSetup] = [:]
    @Published var loginItem = false
    @Published var cliLinked = false
    @Published var daemonInstalled = false
    /// Run id -> name of the app it runs in (Terminal, Ghostty, Cursor…).
    @Published var hosts: [String: String] = [:]
    /// Run id -> the session's name ("Fix the login bug"), from the agent's own files.
    @Published var titles: [String: String] = [:]
    /// lidrun may read window titles and switch tabs (Accessibility).
    @Published var canControlWindows = AXIsProcessTrusted()
    /// A session runs in an app (Warp and the like) where switching tabs needs Accessibility, and it isn't allowed yet.
    @Published var needsTabPermission = false

    let demo: Bool
    private var timer: Timer?

    /// Live model: polls the background service every 2 seconds.
    private init() {
        demo = false
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Demo model for screenshots: fixed data, no polling, no side effects.
    init(demo status: DaemonStatus, setups: [AgentKind: AgentSetup], hosts: [String: String] = [:], titles: [String: String] = [:]) {
        self.demo = true
        self.titles = titles
        self.canControlWindows = true
        self.status = status
        self.setups = setups
        self.hosts = hosts
        self.loginItem = true
        self.cliLinked = true
        self.daemonInstalled = true
    }

    // MARK: derived

    var cliPath: String { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/lidrun").path }
    var inApplications: Bool { demo || Bundle.main.bundlePath == Paths.appPath }

    var mood: Mood {
        guard let s = status else { return .disconnected }
        if !s.config.enabled { return .off }
        if s.plan.preventIdleSleep { return .holding }
        if s.plan.blockedBy != nil, !s.plan.reasons.isEmpty { return .blocked }
        return .idle
    }

    var helperInstalled: Bool { status?.helper.installed ?? FileManager.default.fileExists(atPath: Paths.helperPlist) }

    /// Everything the welcome window asks for is in place.
    var setupComplete: Bool {
        daemonInstalled && status != nil && helperInstalled && loginItem
            && AgentKind.allCases.allSatisfy { k in setups[k].map { !$0.present || $0.connected } ?? true }
    }

    // MARK: polling

    func refresh() {
        guard !demo else { return }
        refreshLocal()
        Task.detached {
            let r = try? DaemonClient.send(DaemonRequest(op: "status"), timeout: 1.5)
            await MainActor.run {
                if self.status != r?.status { self.status = r?.status }
                let e: String? = r == nil ? "The lidrun background service isn't running." : nil
                if self.error != e, self.busy.isEmpty { self.error = e }
                self.refreshHosts()
            }
        }
    }

    private func refreshLocal() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var s: [AgentKind: AgentSetup] = [:]
        for k in AgentKind.allCases {
            let i = HookIntegration(agent: k, home: home, cliPath: cliPath, backupsDir: Paths.backupsDir)
            s[k] = AgentSetup(present: i.agentPresent, hooks: i.installedCount())
        }
        update(\.setups, s)
        update(\.loginItem, fm.fileExists(atPath: Paths.launchAgentsDir.appendingPathComponent("\(Paths.menuLabel).plist").path))
        update(\.daemonInstalled, fm.fileExists(atPath: Paths.launchAgentsDir.appendingPathComponent("\(Paths.daemonLabel).plist").path))
        let link = home.appendingPathComponent(".local/bin/lidrun").path
        update(\.cliLinked, (try? fm.destinationOfSymbolicLink(atPath: link)) != nil)
    }

    private func refreshHosts() {
        var h: [String: String] = [:]
        var needsAX = false
        for r in status?.runs ?? [] {
            guard let app = AgentJump.hostApp(for: r) else { continue }
            if let name = app.localizedName { h[r.id] = name }
            if Jumper.needsAccessibility(app.bundleIdentifier ?? "") { needsAX = true }
        }
        update(\.hosts, h)
        let trusted = AXIsProcessTrusted()
        update(\.canControlWindows, trusted)
        update(\.needsTabPermission, needsAX && !trusted)
        let runs = status?.runs ?? []
        Task.detached(priority: .utility) {
            var t: [String: String] = [:]
            for r in runs { if let title = SessionTitles.shared.title(for: r) { t[r.id] = title } }
            let found = t
            await MainActor.run { self.update(\.titles, found) }
        }
    }

    private func update<T: Equatable>(_ kp: ReferenceWritableKeyPath<Model, T>, _ v: T) {
        if self[keyPath: kp] != v { self[keyPath: kp] = v }
    }

    // MARK: actions

    func send(_ req: DaemonRequest) {
        guard !demo else { return }
        Task.detached {
            let r = try? DaemonClient.send(req, timeout: 3)
            await MainActor.run { if let s = r?.status { self.status = s } else { self.refresh() } }
        }
    }

    func setConfig(_ change: (inout LidrunConfig) -> Void) {
        guard var c = status?.config else { return }
        change(&c)
        c = c.sanitized()
        status?.config = c // show it at once; the service confirms on the next poll
        send(DaemonRequest(op: "setConfig", config: c))
    }

    /// nil ends it, 0 means until turned off.
    func stayAwake(minutes: Int?) {
        if let m = minutes { send(DaemonRequest(op: "stayAwake", minutes: m)) } else { send(DaemonRequest(op: "cancelStayAwake")) }
    }

    func sleepNow() { send(DaemonRequest(op: "sleepNow")) }
    func forget(_ run: Run) { send(DaemonRequest(op: "forget", runID: run.id)) }

    /// Runs the bundled `lidrun <args>`. `key` marks the action as busy in the UI.
    func runCLI(_ key: String, _ args: [String], then: ((Bool) -> Void)? = nil) {
        guard !demo else { return }
        busy.insert(key)
        let path = cliPath
        Task.detached {
            let r = Shell.run(path, args)
            await MainActor.run {
                self.busy.remove(key)
                if r.status != 0 {
                    let msg = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.error = msg.isEmpty ? "lidrun \(args.joined(separator: " ")) failed" : msg
                } else {
                    self.error = nil
                }
                self.refresh()
                then?(r.status == 0)
            }
        }
    }

    func connect(_ k: AgentKind) { runCLI("agent-\(k.rawValue)", ["install", k.rawValue]) }
    func disconnect(_ k: AgentKind) { runCLI("agent-\(k.rawValue)", ["uninstall", k.rawValue]) }
    func installHelper() { runCLI("helper", ["helper", "install"]) }
    func removeHelper() { runCLI("helper", ["helper", "uninstall"]) }
    func startService() { runCLI("daemon", ["daemon", "install"]) }
    func linkCLI() { runCLI("cli", ["link"]) }
    func setLogin(_ on: Bool) {
        runCLI("login", on ? ["menu", "install", "--no-start"] : ["menu", "uninstall", "--keep-running"])
    }

    /// Service, hooks, CLI link and login item in one go, then the helper (admin prompt).
    func setupEverything() {
        runCLI("all", ["setup", "--no-start-menu"]) { [weak self] ok in
            guard let self, ok else { return }
            if !self.helperInstalled { self.installHelper() }
        }
    }

    /// Copies the app into /Applications and relaunches it from there.
    func moveToApplications() {
        let src = Bundle.main.bundleURL
        let dst = URL(fileURLWithPath: Paths.appPath)
        do {
            if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
            try FileManager.default.copyItem(at: src, to: dst)
        } catch {
            self.error = "Couldn't copy lidrun to Applications: \(error.localizedDescription)"
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open '\(dst.path)'"]
        try? p.run()
        NSApp.terminate(nil)
    }
}

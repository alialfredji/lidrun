import Foundation
import LidrunCore
import Darwin

// lidrun: keeps coding agents running when you close your MacBook.
// One binary: the CLI, the hook the agents call, the per-user daemon and the root helper.

let args = Array(CommandLine.arguments.dropFirst())
let selfPath: String = {
    let p = Bundle.main.executablePath ?? CommandLine.arguments[0]
    return URL(fileURLWithPath: p).resolvingSymlinksInPath().path
}()

func out(_ s: String) { print(s) }
func fail(_ s: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("lidrun: \(s)\n".utf8)); exit(code)
}

func usage() -> Never {
    out("""
    lidrun \(lidrunVersion): keeps Claude Code and Codex running when you close your MacBook.

    Usage:
      lidrun status [--json]              what's running and what the Mac will do
      lidrun agents [--json]              agents with their session names and the app they run in
      lidrun forget <id>                  drop an agent from the list
      lidrun on | off                     turn lidrun on or off
      lidrun lid on | off                 keep running with the lid closed (needs the helper)
      lidrun stay-awake <minutes>|always|off
                                          hold the Mac awake, agents or not ("always" replaces caffeinate)
      lidrun sleep                        let go of everything and sleep now
      lidrun config [get | set <key> <value>]

    Setup:
      lidrun setup                        everything except the helper: service, hooks, CLI link, open at login
      lidrun install [claude|codex|all]   add agent hooks (backs up the config first)
      lidrun uninstall [claude|codex|all|everything]
      lidrun daemon install|uninstall|restart|run
      lidrun helper install|uninstall|status   lid-closed helper (asks for your admin password once)
      lidrun menu install|uninstall       start the menu bar app at login
      lidrun link                         put `lidrun` in ~/.local/bin

    Agents call `lidrun hook <claude|codex>`; you don't run that yourself.
    """)
    exit(0)
}

// MARK: - hook

/// Called by the agent on every hook event. Must be fast, silent and never fail the agent.
func runHook(_ agentName: String?) -> Never {
    guard let name = agentName, let agent = AgentKind(rawValue: name) else { exit(0) }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if ProcessInfo.processInfo.environment["LIDRUN_HOOK_DEBUG"] != nil {
        Paths.ensureSupportDirs()
        Log(Paths.logDir.appendingPathComponent("hook-debug.log")).write("\(agent.rawValue) \(String(decoding: data.prefix(4000), as: UTF8.self))")
    }
    let pid = ProcessTree.findAgent(from: getppid(), agent: agent)
    guard let event = try? HookParser.parse(data, agent: agent, pid: pid) else { exit(0) }
    _ = try? DaemonClient.send(DaemonRequest(op: "hook", event: event), timeout: 1.5)
    exit(0)
}

// MARK: - status

func ago(_ d: Date) -> String {
    let s = Int(Date().timeIntervalSince(d))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    return "\(s / 3600)h \(s % 3600 / 60)m"
}

func printStatus(_ s: DaemonStatus) {
    let p = s.plan
    if !s.config.enabled {
        out("lidrun is OFF. The Mac sleeps normally.")
    } else if p.preventIdleSleep {
        out("HOLDING AWAKE\(p.disableLidSleep ? ", lid closed too" : ", lid open only")")
        for r in p.reasons { out("  - \(r)") }
    } else if let b = p.blockedBy, !p.reasons.isEmpty {
        out("LETTING THE MAC SLEEP: \(b)")
        for r in p.reasons { out("  - \(r)") }
    } else {
        out("Idle. Nothing running, the Mac sleeps normally.")
    }
    out("")
    out("Agents:")
    if s.runs.isEmpty { out("  none") }
    for r in s.runs {
        let tool = r.toolInFlight.map { ", running \($0)" } ?? ""
        out("  \(r.agent.displayName.padding(toLength: 12, withPad: " ", startingAt: 0)) \(r.status.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)) \(r.project)  (\(ago(r.statusSince)) in state, \(r.toolCount) tools\(tool))")
    }
    out("")
    let snap = s.snapshot
    let battery = snap.batteryPercent.map { "\($0)%" } ?? "n/a"
    out("Mac:     \(snap.onBattery ? "on battery" : "on power"), battery \(battery), heat \(snap.thermal.label), lid \(snap.lidClosed ? "closed" : "open")")
    let h = s.helper
    let helperLine = !h.installed ? "not installed (lid-closed mode off). Run: lidrun helper install"
        : !h.reachable ? "installed but not answering: \(h.lastError ?? "")"
        : h.outdated ? "installed, older version (\(h.version ?? "0.1")). Update: lidrun helper install"
        : h.sleepDisabled ? "holding lid sleep off" : "ready"
    out("Helper:  \(helperLine)")
    out("Rules:   battery floor \(s.config.batteryFloorPercent)%, heat limit \(s.config.maxThermal.label) for \(s.config.hotMinutes) min, lid-closed mode \(s.config.lidClosedMode ? "on" : "off")")
    out("Power assertion held: \(s.assertionHeld ? "yes" : "no")")
}

func daemonOrFail(_ req: DaemonRequest) -> DaemonResponse {
    do {
        let r = try DaemonClient.send(req)
        if !r.ok { fail(r.error ?? "daemon error") }
        return r
    } catch {
        fail("the lidrun daemon isn't running (\(error)). Start it: lidrun daemon install")
    }
}

func currentConfig() -> LidrunConfig {
    (try? DaemonClient.send(DaemonRequest(op: "status")).status?.config) ?? ConfigStore.load()
}

func setConfig(_ c: LidrunConfig) {
    try? ConfigStore.save(c)
    if let r = try? DaemonClient.send(DaemonRequest(op: "setConfig", config: c)), let s = r.status { printStatus(s) }
}

// MARK: - launchd

func plist(label: String, program: [String], keepAlive: Bool, log: String) -> Data {
    let dict: [String: Any] = [
        "Label": label,
        "ProgramArguments": program,
        "RunAtLoad": true,
        "KeepAlive": keepAlive,
        "StandardErrorPath": log,
        "StandardOutPath": log,
        "ProcessType": "Interactive",
    ]
    return try! PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
}

func launchAgentInstall(label: String, program: [String], keepAlive: Bool) {
    Paths.ensureSupportDirs()
    let url = Paths.launchAgentsDir.appendingPathComponent("\(label).plist")
    try? FileManager.default.createDirectory(at: Paths.launchAgentsDir, withIntermediateDirectories: true)
    let log = Paths.logDir.appendingPathComponent("\(label).out.log").path
    do { try plist(label: label, program: program, keepAlive: keepAlive, log: log).write(to: url) } catch { fail("can't write \(url.path): \(error)") }
    let domain = "gui/\(getuid())"
    Shell.run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])
    let r = Shell.run("/bin/launchctl", ["bootstrap", domain, url.path])
    if r.status != 0 { fail("launchctl bootstrap failed: \(r.out)") }
    out("installed \(url.path) and started \(label)")
}

func launchAgentUninstall(label: String) {
    let url = Paths.launchAgentsDir.appendingPathComponent("\(label).plist")
    Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
    try? FileManager.default.removeItem(at: url)
    out("stopped \(label) and removed \(url.path)")
}

// MARK: - helper install

func shQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

func runAsAdmin(_ script: String) -> ShellResult {
    if getuid() == 0 { return Shell.run("/bin/sh", ["-c", script]) }
    let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return Shell.run("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges with prompt \"lidrun needs to install a small helper so agents keep running with the lid closed.\""])
}

func helperInstall() {
    let uid = ProcessInfo.processInfo.environment["SUDO_UID"].flatMap { UInt32($0) } ?? getuid()
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("com.lidrun.helper.\(getpid()).plist")
    let data = plist(label: Paths.helperLabel, program: [Paths.helperBinary, "helper", "run", "--uid", "\(uid)"],
                     keepAlive: true, log: Paths.helperLog)
    do { try data.write(to: tmp) } catch { fail("can't write \(tmp.path)") }
    defer { try? FileManager.default.removeItem(at: tmp) }
    let script = [
        "set -e",
        "/bin/launchctl bootout system/\(Paths.helperLabel) 2>/dev/null || true",
        "/bin/mkdir -p /Library/PrivilegedHelperTools",
        "/usr/bin/install -o root -g wheel -m 755 \(shQuote(selfPath)) \(Paths.helperBinary)",
        "/usr/bin/install -o root -g wheel -m 644 \(shQuote(tmp.path)) \(Paths.helperPlist)",
        "/bin/launchctl bootstrap system \(Paths.helperPlist)",
    ].joined(separator: "; ")
    let r = runAsAdmin(script)
    if r.status != 0 { fail("helper install failed or was cancelled: \(r.out.trimmingCharacters(in: .whitespacesAndNewlines))") }
    for _ in 0..<20 {
        if (try? UnixSocketClient.send(HelperRequest(op: "status"), to: Paths.helperSocket, timeout: 1, as: HelperResponse.self)) != nil {
            out("helper installed and answering at \(Paths.helperSocket)")
            return
        }
        usleep(250_000)
    }
    fail("helper installed but not answering yet; check \(Paths.helperLog)")
}

func helperUninstall() {
    let script = [
        "/bin/launchctl bootout system/\(Paths.helperLabel) 2>/dev/null || true",
        "/bin/rm -f \(Paths.helperBinary) \(Paths.helperPlist) \(Paths.helperSocket)",
        "/usr/bin/pmset -a disablesleep 0",
    ].joined(separator: "; ")
    let r = runAsAdmin(script)
    if r.status != 0 { fail("helper uninstall failed or was cancelled: \(r.out)") }
    out("helper removed, normal sleep restored")
}

/// The root helper process (started by launchd).
func helperRun(_ rest: [String]) -> Never {
    var allowedUID: uid_t? = nil
    var dryRun = false
    var i = 0
    while i < rest.count {
        switch rest[i] {
        case "--uid": i += 1; allowedUID = rest.indices.contains(i) ? UInt32(rest[i]) : nil
        case "--dry-run": dryRun = true
        default: break
        }
        i += 1
    }
    if !dryRun && getuid() != 0 { fail("the helper must run as root (or pass --dry-run)") }
    let logURL = dryRun ? Paths.logDir.appendingPathComponent("helper-dry-run.log") : URL(fileURLWithPath: Paths.helperLog)
    let log = Log(logURL, echo: dryRun)
    let core = HelperCore(
        pmset: { a in
            if dryRun { log.write("[dry-run] pmset \(a.joined(separator: " "))"); return true }
            return Shell.run("/usr/bin/pmset", a).status == 0
        },
        snapshot: { Sensors.snapshot() },
        log: { log.write($0) })
    core.start()
    let server = UnixSocketServer(path: Paths.helperSocket, mode: 0o666) { line, uid in
        let allowed = uid == 0 || uid == (allowedUID ?? getuid())
        let res: HelperResponse
        if !allowed {
            res = HelperResponse(ok: false, error: "uid \(uid) not allowed")
        } else if let req = try? LidrunJSON.decoder.decode(HelperRequest.self, from: line) {
            res = core.handle(req)
        } else {
            res = HelperResponse(ok: false, error: "bad request")
        }
        return (try? LidrunJSON.encoder.encode(res)) ?? Data()
    }
    do { try server.start() } catch { fail("helper socket: \(error)") }
    log.write("helper \(lidrunVersion) listening on \(Paths.helperSocket), allowed uid \(allowedUID.map(String.init) ?? "self")\(dryRun ? " (dry run)" : "")")
    let timer = DispatchSource.makeTimerSource(queue: .global())
    timer.schedule(deadline: .now() + 5, repeating: 5)
    timer.setEventHandler { core.tick() }
    timer.resume()
    let stop: () -> Void = {
        _ = core.handle(HelperRequest(op: "restore"))
        server.stop()
        log.write("helper stopped, normal sleep restored")
        exit(0)
    }
    signal(SIGTERM, SIG_IGN); signal(SIGINT, SIG_IGN)
    let s1 = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); s1.setEventHandler(handler: stop); s1.resume()
    let s2 = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main); s2.setEventHandler(handler: stop); s2.resume()
    withExtendedLifetime([s1, s2, timer] as [AnyObject]) { dispatchMain() }
}

func daemonRun() -> Never {
    let d = Daemon()
    do { try d.start() } catch { fail("daemon failed to start: \(error)") }
    let stop: () -> Void = { d.shutdown(); exit(0) }
    signal(SIGTERM, SIG_IGN); signal(SIGINT, SIG_IGN)
    let s1 = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); s1.setEventHandler(handler: stop); s1.resume()
    let s2 = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main); s2.setEventHandler(handler: stop); s2.resume()
    withExtendedLifetime([s1, s2] as [AnyObject]) { dispatchMain() }
}

// MARK: - setup

var cliLink: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/lidrun") }

func linkCLI() {
    let fm = FileManager.default
    try? fm.createDirectory(at: cliLink.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.removeItem(at: cliLink)
    do { try fm.createSymbolicLink(atPath: cliLink.path, withDestinationPath: selfPath) } catch { fail("can't link \(cliLink.path): \(error)") }
    out("linked \(cliLink.path) -> \(selfPath)")
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    if !path.split(separator: ":").contains(Substring(cliLink.deletingLastPathComponent().path)) {
        out("note: ~/.local/bin is not on your PATH; add it to use `lidrun` in the terminal")
    }
}

var menuBinary: String {
    URL(fileURLWithPath: selfPath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("MacOS/LidrunMenu").path
}

/// Writes the login item without starting a second copy of the running app.
func registerMenuAtLogin() {
    Paths.ensureSupportDirs()
    let url = Paths.launchAgentsDir.appendingPathComponent("\(Paths.menuLabel).plist")
    try? FileManager.default.createDirectory(at: Paths.launchAgentsDir, withIntermediateDirectories: true)
    let log = Paths.logDir.appendingPathComponent("\(Paths.menuLabel).out.log").path
    do { try plist(label: Paths.menuLabel, program: [menuBinary], keepAlive: false, log: log).write(to: url) } catch { fail("can't write \(url.path)") }
    out("lidrun will open at login (\(url.path))")
}

// MARK: - agents

func integrations(_ which: String?) -> [HookIntegration] {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let kinds: [AgentKind]
    switch which ?? "all" {
    case "all": kinds = AgentKind.allCases
    case let s: guard let k = AgentKind(rawValue: s) else { fail("unknown agent \(s); use claude, codex or all") }; kinds = [k]
    }
    return kinds.map { HookIntegration(agent: $0, home: home, cliPath: selfPath, backupsDir: Paths.backupsDir) }
}

// MARK: - dispatch

guard let cmd = args.first else { usage() }
let rest = Array(args.dropFirst())

switch cmd {
case "hook":
    runHook(rest.first)

case "status":
    do {
        let r = try DaemonClient.send(DaemonRequest(op: "status"))
        guard let s = r.status else { fail("no status") }
        if rest.contains("--json") {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601
            out(String(decoding: try e.encode(s), as: UTF8.self))
        } else { printStatus(s) }
    } catch {
        fail("the lidrun daemon isn't running (\(error)). Start it: lidrun daemon install")
    }

case "agents":
    // Agents with their session names and the app they run in. Used by the Raycast extension.
    guard let s = daemonOrFail(DaemonRequest(op: "status")).status else { fail("no status") }
    struct Agent: Encodable {
        let id, agent, agentName, sessionID, status, project: String
        let title, cwd, host, tool: String?
        let pid: Int32?
        let statusSince, lastEventAt: Date
    }
    let list = s.runs.map { r in
        Agent(id: r.id, agent: r.agent.rawValue, agentName: r.agent.displayName, sessionID: r.sessionID,
              status: r.status.rawValue, project: r.project, title: SessionTitles.shared.title(for: r), cwd: r.cwd,
              host: r.pid.flatMap(ProcessTree.hostAppName), tool: r.toolInFlight, pid: r.pid,
              statusSince: r.statusSince, lastEventAt: r.lastEventAt)
    }
    if rest.contains("--json") {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601
        out(String(decoding: try! e.encode(list), as: UTF8.self))
    } else if list.isEmpty {
        out("no agents")
    } else {
        for a in list {
            out("\(a.status.padding(toLength: 8, withPad: " ", startingAt: 0)) \(a.agentName): \(a.title ?? a.project) (\(a.project)\(a.host.map { ", in \($0)" } ?? ""))")
        }
    }

case "forget":
    guard let id = rest.first else { fail("usage: lidrun forget <agent id from `lidrun agents --json`>") }
    _ = daemonOrFail(DaemonRequest(op: "forget", runID: id))
    out("forgot \(id)")

case "on", "off":
    var c = currentConfig(); c.enabled = cmd == "on"; setConfig(c)

case "lid":
    guard let v = rest.first, ["on", "off"].contains(v) else { fail("usage: lidrun lid on|off") }
    var c = currentConfig(); c.lidClosedMode = v == "on"; setConfig(c)

case "stay-awake":
    guard let v = rest.first else { fail("usage: lidrun stay-awake <minutes>|always|off") }
    if v == "off" {
        if let s = daemonOrFail(DaemonRequest(op: "cancelStayAwake")).status { printStatus(s) }
    } else if ["always", "forever", "on"].contains(v) {
        if let s = daemonOrFail(DaemonRequest(op: "stayAwake", minutes: 0)).status { printStatus(s) }
    } else {
        guard let m = Int(v), m > 0 else { fail("usage: lidrun stay-awake <minutes>|always|off") }
        if let s = daemonOrFail(DaemonRequest(op: "stayAwake", minutes: m)).status { printStatus(s) }
    }

case "sleep":
    _ = daemonOrFail(DaemonRequest(op: "sleepNow"))
    out("letting go and putting the Mac to sleep")

case "config":
    if rest.first == "set" {
        guard rest.count == 3 else { fail("usage: lidrun config set <key> <value>") }
        var c = currentConfig()
        if let err = c.set(rest[1], rest[2]) { fail(err) }
        setConfig(c)
    } else {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        out(String(decoding: try! e.encode(currentConfig()), as: UTF8.self))
        out("file: \(Paths.configFile.path)")
    }

case "install":
    for integ in integrations(rest.first) {
        if rest.first == nil && !integ.agentPresent { out("\(integ.agent.displayName): not found, skipped"); continue }
        do { for n in try integ.install() { out(n) } } catch { fail("\(error)") }
    }

case "uninstall":
    let which = rest.first ?? "all"
    let agents = which == "everything" ? "all" : which
    for integ in integrations(agents) {
        do { for n in try integ.uninstall() { out(n) } } catch { out("\(integ.agent.displayName): \(error)") }
    }
    if which == "everything" {
        launchAgentUninstall(label: Paths.daemonLabel)
        if FileManager.default.fileExists(atPath: Paths.helperPlist) { helperUninstall() }
        try? FileManager.default.removeItem(at: cliLink)
        // Last: when the menu app runs this, stopping the login item also stops the app.
        launchAgentUninstall(label: Paths.menuLabel)
        out("lidrun removed. Delete \(Paths.appPath) and \(Paths.supportDir.path) if you want it fully gone.")
    }

case "daemon":
    switch rest.first {
    case "run": daemonRun()
    case "install", "restart": launchAgentInstall(label: Paths.daemonLabel, program: [selfPath, "daemon", "run"], keepAlive: true)
    case "uninstall": launchAgentUninstall(label: Paths.daemonLabel)
    default: fail("usage: lidrun daemon install|uninstall|restart|run")
    }

case "helper":
    switch rest.first {
    case "run": helperRun(Array(rest.dropFirst()))
    case "install": helperInstall()
    case "uninstall": helperUninstall()
    case "status":
        if let r = try? UnixSocketClient.send(HelperRequest(op: "status"), to: Paths.helperSocket, timeout: 1, as: HelperResponse.self) {
            out("helper answering; lid sleep \(r.sleepDisabled == true ? "disabled (holding)" : "normal")")
        } else {
            out(FileManager.default.fileExists(atPath: Paths.helperPlist) ? "helper installed but not answering; see \(Paths.helperLog)" : "helper not installed. Run: lidrun helper install")
        }
    default: fail("usage: lidrun helper install|uninstall|status")
    }

case "menu":
    switch rest.first {
    case "install":
        guard FileManager.default.isExecutableFile(atPath: menuBinary) else { fail("menu app not found at \(menuBinary); run lidrun from inside Lidrun.app") }
        if rest.contains("--no-start") {
            registerMenuAtLogin() // the app is already running; only take effect at next login
        } else {
            launchAgentInstall(label: Paths.menuLabel, program: [menuBinary], keepAlive: false)
        }
    case "uninstall":
        if rest.contains("--keep-running") {
            // Remove the login item without stopping the running app.
            try? FileManager.default.removeItem(at: Paths.launchAgentsDir.appendingPathComponent("\(Paths.menuLabel).plist"))
            out("lidrun won't open at login any more")
        } else {
            launchAgentUninstall(label: Paths.menuLabel)
        }
    default: fail("usage: lidrun menu install|uninstall")
    }

case "link":
    linkCLI()

case "setup":
    out("1. Background service")
    launchAgentInstall(label: Paths.daemonLabel, program: [selfPath, "daemon", "run"], keepAlive: true)
    out("2. Agent hooks")
    for integ in integrations(nil) {
        if !integ.agentPresent { out("\(integ.agent.displayName): not found on this Mac, skipped"); continue }
        do { for n in try integ.install() { out(n) } } catch { out("\(integ.agent.displayName): \(error)") }
    }
    out("3. Command line tool")
    linkCLI()
    out("4. Open at login")
    if FileManager.default.isExecutableFile(atPath: menuBinary) {
        if rest.contains("--no-start-menu") {
            registerMenuAtLogin()
        } else {
            launchAgentInstall(label: Paths.menuLabel, program: [menuBinary], keepAlive: false)
        }
    } else {
        out("menu app not found next to this CLI, skipped")
    }
    out("")
    out("Done. For lid-closed mode run: lidrun helper install (one admin prompt)")
    if integrations("codex").first?.agentPresent == true {
        out("Codex: open Codex once and type /hooks to approve the lidrun hooks.")
    }

case "version", "--version", "-v":
    out("lidrun \(lidrunVersion)")

default:
    usage()
}

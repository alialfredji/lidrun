import XCTest
@testable import LidrunCore

final class EngineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let power = SystemSnapshot(onBattery: false, batteryPercent: 80, thermal: .nominal, lidClosed: false)
    var cfg = LidrunConfig()

    func ev(_ name: String, _ s: String = "s1", agent: AgentKind = .claude, at: TimeInterval = 0, tool: String? = nil, pid: Int32? = nil, type: String? = nil) -> HookEvent {
        HookEvent(agent: agent, sessionID: s, name: name, kind: HookParser.classify(name, notificationType: type),
                  cwd: "/Users/x/dev/shop", pid: pid, tool: tool, timestamp: t0.addingTimeInterval(at))
    }

    func testIdleByDefault() {
        let e = Engine()
        XCTAssertEqual(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true), .released)
    }

    func testSessionStartAloneDoesNotHold() {
        let e = Engine(); e.apply(ev("SessionStart"))
        XCTAssertFalse(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
    }

    func testPromptHoldsAndStopReleases() {
        let e = Engine()
        e.apply(ev("UserPromptSubmit"))
        let p = e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true)
        XCTAssertTrue(p.preventIdleSleep); XCTAssertTrue(p.disableLidSleep)
        XCTAssertEqual(p.reasons, ["Claude Code working in shop"])
        e.apply(ev("Stop", at: 30))
        XCTAssertEqual(e.plan(now: t0.addingTimeInterval(30), snapshot: power, config: cfg, helperAvailable: true), .released)
    }

    func testNoHelperMeansLidOpenOnly() {
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        let p = e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: false)
        XCTAssertTrue(p.preventIdleSleep); XCTAssertFalse(p.disableLidSleep)
    }

    func testLidModeOffMeansLidOpenOnly() {
        cfg.lidClosedMode = false
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        XCTAssertFalse(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true).disableLidSleep)
    }

    func testDisabledHoldsNothing() {
        cfg.enabled = false
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        let p = e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true)
        XCTAssertFalse(p.preventIdleSleep); XCTAssertEqual(p.blockedBy, "lidrun is off")
    }

    func testWaitingHoldsOnlyDuringGrace() {
        let e = Engine()
        e.apply(ev("UserPromptSubmit"))
        e.apply(ev("PermissionRequest", at: 10))
        XCTAssertEqual(e.runs.values.first?.status, .waiting)
        XCTAssertTrue(e.plan(now: t0.addingTimeInterval(10 + 4 * 60), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        XCTAssertFalse(e.plan(now: t0.addingTimeInterval(10 + 5 * 60 + 1), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        // user answers: tool runs, holding again
        e.apply(ev("PostToolUse", at: 400))
        XCTAssertTrue(e.plan(now: t0.addingTimeInterval(400), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
    }

    func testNotificationTypes() {
        XCTAssertEqual(HookParser.classify("Notification", notificationType: "permission_prompt"), .waiting)
        XCTAssertEqual(HookParser.classify("Notification", notificationType: "idle_prompt"), .turnFinished)
        XCTAssertEqual(HookParser.classify("Notification", notificationType: "auth_success"), .ignored)
    }

    func testBatteryFloorBlocksOnBatteryOnly() {
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        let low = SystemSnapshot(onBattery: true, batteryPercent: 20, thermal: .nominal, lidClosed: true)
        let p = e.plan(now: t0, snapshot: low, config: cfg, helperAvailable: true)
        XCTAssertFalse(p.preventIdleSleep)
        XCTAssertEqual(p.blockedBy, "battery at 20%, at or below your 20% floor")
        let ok = SystemSnapshot(onBattery: true, batteryPercent: 21, thermal: .nominal, lidClosed: true)
        XCTAssertTrue(e.plan(now: t0, snapshot: ok, config: cfg, helperAvailable: true).preventIdleSleep)
        let charging = SystemSnapshot(onBattery: false, batteryPercent: 5, thermal: .nominal, lidClosed: true)
        XCTAssertTrue(e.plan(now: t0, snapshot: charging, config: cfg, helperAvailable: true).preventIdleSleep)
    }

    func testHeatBlocksAfterHotMinutesAndCriticalAtOnce() {
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        let hot = SystemSnapshot(onBattery: false, batteryPercent: 80, thermal: .serious, lidClosed: true)
        XCTAssertTrue(e.plan(now: t0, snapshot: hot, config: cfg, helperAvailable: true).preventIdleSleep)
        XCTAssertTrue(e.plan(now: t0.addingTimeInterval(4 * 60), snapshot: hot, config: cfg, helperAvailable: true).preventIdleSleep)
        XCTAssertFalse(e.plan(now: t0.addingTimeInterval(5 * 60), snapshot: hot, config: cfg, helperAvailable: true).preventIdleSleep)
        // cools down: holds again
        XCTAssertTrue(e.plan(now: t0.addingTimeInterval(6 * 60), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        let critical = SystemSnapshot(onBattery: false, batteryPercent: 80, thermal: .critical, lidClosed: true)
        XCTAssertEqual(e.plan(now: t0.addingTimeInterval(7 * 60), snapshot: critical, config: cfg, helperAvailable: true).blockedBy, "the Mac is critically hot")
    }

    func testStaleRunStopsHolding() {
        let e = Engine(); e.apply(ev("UserPromptSubmit"))
        e.prune(now: t0.addingTimeInterval(9 * 60), config: cfg, isAlive: { _ in true })
        XCTAssertEqual(e.runs.values.first?.status, .working)
        let notes = e.prune(now: t0.addingTimeInterval(11 * 60), config: cfg, isAlive: { _ in true })
        XCTAssertEqual(e.runs.values.first?.status, .idle)
        XCTAssertEqual(notes.count, 1)
    }

    func testToolInFlightGetsLongerStaleWindow() {
        let e = Engine(); e.apply(ev("PreToolUse", tool: "Bash"))
        e.prune(now: t0.addingTimeInterval(30 * 60), config: cfg, isAlive: { _ in true })
        XCTAssertEqual(e.runs.values.first?.status, .working)
        e.prune(now: t0.addingTimeInterval(46 * 60), config: cfg, isAlive: { _ in true })
        XCTAssertEqual(e.runs.values.first?.status, .idle)
    }

    func testDeadProcessEndsRun() {
        let e = Engine(); e.apply(ev("UserPromptSubmit", pid: 4242))
        e.prune(now: t0.addingTimeInterval(5), config: cfg, isAlive: { $0 != 4242 })
        XCTAssertTrue(e.runs.isEmpty)
        XCTAssertEqual(e.plan(now: t0.addingTimeInterval(5), snapshot: power, config: cfg, helperAvailable: true), .released)
    }

    func testSessionEndRemoves() {
        let e = Engine(); e.apply(ev("UserPromptSubmit")); e.apply(ev("SessionEnd", at: 1))
        XCTAssertTrue(e.runs.isEmpty)
    }

    func testTwoAgentsHoldUntilBothFinish() {
        let e = Engine()
        e.apply(ev("UserPromptSubmit", "a"))
        e.apply(ev("UserPromptSubmit", "b", agent: .codex))
        XCTAssertEqual(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true).reasons.count, 2)
        e.apply(ev("Stop", "a", at: 5))
        XCTAssertTrue(e.plan(now: t0.addingTimeInterval(5), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        e.apply(ev("Stop", "b", agent: .codex, at: 6))
        XCTAssertFalse(e.plan(now: t0.addingTimeInterval(6), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
    }

    func testStayAwakeHoldsAndExpires() {
        let e = Engine(); e.stayAwakeUntil = t0.addingTimeInterval(60)
        XCTAssertTrue(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        XCTAssertFalse(e.plan(now: t0.addingTimeInterval(61), snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
        XCTAssertNil(e.stayAwakeUntil)
    }

    func testStayAwakeAlwaysHoldsUntilCancelledButKeepsBatteryFloor() {
        let e = Engine(); e.stayAwakeUntil = Engine.always
        let weekLater = t0.addingTimeInterval(7 * 24 * 3600)
        let p = e.plan(now: weekLater, snapshot: power, config: cfg, helperAvailable: true)
        XCTAssertTrue(p.preventIdleSleep)
        XCTAssertTrue(p.disableLidSleep)
        XCTAssertEqual(p.reasons, ["kept awake until you turn it off"])
        XCTAssertEqual(e.stayAwakeUntil, Engine.always)
        // The battery floor still wins, like for agents.
        let low = SystemSnapshot(onBattery: true, batteryPercent: 10, thermal: .nominal, lidClosed: true)
        let q = e.plan(now: weekLater, snapshot: low, config: cfg, helperAvailable: true)
        XCTAssertFalse(q.preventIdleSleep)
        XCTAssertNotNil(q.blockedBy)
        e.stayAwakeUntil = nil
        XCTAssertFalse(e.plan(now: weekLater, snapshot: power, config: cfg, helperAvailable: true).preventIdleSleep)
    }

    func testKeepScreenOnOnlyForStayAwake() throws {
        var c = cfg; c.keepScreenOn = true
        // An agent alone never keeps the screen on.
        let e = Engine()
        e.apply(HookEvent(agent: .claude, sessionID: "s", name: "UserPromptSubmit", kind: .working, cwd: "/x", pid: nil, tool: nil, timestamp: t0))
        let a = e.plan(now: t0, snapshot: power, config: c, helperAvailable: true)
        XCTAssertTrue(a.preventIdleSleep)
        XCTAssertNil(a.keepScreenOn)
        // Stay awake with the setting on does.
        e.stayAwakeUntil = Engine.always
        XCTAssertEqual(e.plan(now: t0, snapshot: power, config: c, helperAvailable: true).keepScreenOn, true)
        // Setting off: no.
        XCTAssertNil(e.plan(now: t0, snapshot: power, config: cfg, helperAvailable: true).keepScreenOn)
        // Old config files without the key decode to off; the CLI can set it.
        let old = try JSONDecoder().decode(LidrunConfig.self, from: Data("{\"enabled\": true}".utf8))
        XCTAssertFalse(old.keepScreenOn)
        var d = LidrunConfig(); XCTAssertNil(d.set("keepScreenOn", "on")); XCTAssertTrue(d.keepScreenOn)
    }

    func testStatusKnowsAlwaysAndOutdatedHelper() throws {
        var s = DaemonStatus(version: lidrunVersion, config: cfg, plan: .released, runs: [], snapshot: power,
                             helper: HelperStatus(installed: true, reachable: true, sleepDisabled: false, version: nil),
                             stayAwakeUntil: Engine.always, assertionHeld: true)
        XCTAssertTrue(s.stayAwakeAlways)
        XCTAssertTrue(s.helper.outdated, "a helper that reports no version is from 0.1")
        s.helper.version = lidrunVersion
        XCTAssertFalse(s.helper.outdated)
        s.stayAwakeUntil = t0
        XCTAssertFalse(s.stayAwakeAlways)
        // "always" survives the JSON round trip the daemon uses for state.json and the socket.
        let back = try LidrunJSON.decoder.decode(DaemonStatus.self, from: LidrunJSON.encoder.encode(
            DaemonStatus(version: "x", config: cfg, plan: .released, runs: [], snapshot: power,
                         helper: s.helper, stayAwakeUntil: Engine.always, assertionHeld: false)))
        XCTAssertTrue(back.stayAwakeAlways)
        // Old helpers send no version field at all.
        let old = try LidrunJSON.decoder.decode(HelperResponse.self, from: Data(#"{"ok":true,"sleepDisabled":false}"#.utf8))
        XCTAssertNil(old.version)
        XCTAssertEqual(HelperResponse(ok: true).version, lidrunVersion)
    }

    func testAgentProcessMatching() {
        XCTAssertTrue(AgentKind.claude.matches(name: "claude", path: nil))
        // Native installer: process name is the version, path is the versions folder.
        XCTAssertTrue(AgentKind.claude.matches(name: "2.1.347", path: "/Users/me/.local/share/claude/versions/2.1.347"))
        XCTAssertTrue(AgentKind.claude.matches(name: "node", path: "/opt/homebrew/bin/claude"))
        XCTAssertFalse(AgentKind.claude.matches(name: "zsh", path: "/bin/zsh"))
        XCTAssertFalse(AgentKind.claude.matches(name: "2.1.347", path: nil))
        XCTAssertTrue(AgentKind.codex.matches(name: "codex", path: nil))
        XCTAssertTrue(AgentKind.codex.matches(name: "x", path: "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex-aarch64-apple-darwin"))
        XCTAssertFalse(AgentKind.codex.matches(name: "claude", path: "/usr/local/bin/claude"))
    }

    func testFindAgentWalksUpFromThisProcess() {
        // The test runner is not an agent: the walk must end with nil, not loop or crash.
        XCTAssertNil(ProcessTree.findAgent(from: getpid(), agent: .codex))
        XCTAssertNotNil(ProcessTree.path(getpid()))
    }

    func testLateSubagentStopKeepsTurnFinished() {
        let e = Engine()
        e.apply(ev("UserPromptSubmit")); e.apply(ev("SubagentStart", at: 5)); e.apply(ev("Stop", at: 10))
        e.apply(ev("SubagentStop", at: 60)) // a background helper finishes after the turn
        XCTAssertEqual(e.runs.values.first?.status, .idle)
        XCTAssertEqual(e.plan(now: t0.addingTimeInterval(60), snapshot: power, config: cfg, helperAvailable: true), .released)
    }

    func testQuestionToolIsWaitingNotWorking() throws {
        let json = #"{"session_id":"q","hook_event_name":"PreToolUse","cwd":"/tmp/proj","tool_name":"AskUserQuestion"}"#
        let q = try HookParser.parse(Data(json.utf8), agent: .claude, pid: nil, now: t0)
        XCTAssertEqual(q.kind, .waiting)
        let e = Engine(); e.apply(ev("UserPromptSubmit", "q")); e.apply(q)
        XCTAssertEqual(e.runs.values.first?.status, .waiting)
        XCTAssertEqual(e.runs.values.first?.toolInFlight, "AskUserQuestion")
        e.apply(ev("PostToolUse", "q", at: 20, tool: "AskUserQuestion"))
        XCTAssertEqual(e.runs.values.first?.status, .working)
    }

    func testNeedsYouSortsFirst() {
        let e = Engine()
        e.apply(ev("UserPromptSubmit", "a", at: 0)); e.apply(ev("Stop", "a", at: 5))
        e.apply(ev("UserPromptSubmit", "b", at: 1))
        e.apply(ev("PermissionRequest", "c", at: 2, tool: "Bash"))
        XCTAssertEqual(e.sortedRuns.map(\.sessionID), ["c", "b", "a"])
        XCTAssertNil(e.runs["claude:c"]?.toolInFlight) // permission, not a question
    }

    func testParserReadsClaudePayload() throws {
        let json = #"{"session_id":"abc","hook_event_name":"PreToolUse","cwd":"/tmp/proj","tool_name":"Bash","transcript_path":"/x"}"#
        let e = try HookParser.parse(Data(json.utf8), agent: .claude, pid: 99, now: t0)
        XCTAssertEqual(e.sessionID, "abc"); XCTAssertEqual(e.kind, .toolStarted); XCTAssertEqual(e.tool, "Bash"); XCTAssertEqual(e.pid, 99)
        XCTAssertThrowsError(try HookParser.parse(Data("nope".utf8), agent: .claude, pid: nil))
        XCTAssertThrowsError(try HookParser.parse(Data("{}".utf8), agent: .claude, pid: nil))
    }

    func testConfigSetAndSanitize() {
        var c = LidrunConfig()
        XCTAssertNil(c.set("batteryFloorPercent", "2")); XCTAssertEqual(c.batteryFloorPercent, 5)
        XCTAssertNil(c.set("maxThermal", "fair")); XCTAssertEqual(c.maxThermal, .fair)
        XCTAssertNotNil(c.set("nope", "1"))
        let data = Data(#"{"batteryFloorPercent":30}"#.utf8)
        let d = try! LidrunJSON.decoder.decode(LidrunConfig.self, from: data)
        XCTAssertEqual(d.batteryFloorPercent, 30); XCTAssertTrue(d.lidClosedMode)
    }
}

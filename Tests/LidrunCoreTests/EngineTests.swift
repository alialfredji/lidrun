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

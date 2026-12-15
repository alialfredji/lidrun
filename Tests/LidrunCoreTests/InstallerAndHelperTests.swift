import XCTest
@testable import LidrunCore

final class InstallerTests: XCTestCase {
    var home: URL!
    var backups: URL!

    override func setUp() {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("lidrun-test-\(UUID().uuidString)")
        backups = home.appendingPathComponent("backups")
        try! FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    func json(_ url: URL) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    func testClaudeInstallKeepsOtherHooksAndIsIdempotent() throws {
        let settings = home.appendingPathComponent(".claude/settings.json")
        let existing = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"other-tool notify"}]}]}}"#
        try existing.write(to: settings, atomically: true, encoding: .utf8)
        let integ = HookIntegration(agent: .claude, home: home, cliPath: "/Applications/Lidrun.app/Contents/Resources/bin/lidrun", backupsDir: backups)
        try integ.install()
        try integ.install()   // twice: still one entry per event
        let obj = json(settings)
        XCTAssertEqual(obj["model"] as? String, "opus")
        let hooks = obj["hooks"] as! [String: Any]
        XCTAssertEqual(Set(hooks.keys), Set(HookIntegration.claudeEvents))
        let stop = hooks["Stop"] as! [[String: Any]]
        XCTAssertEqual(stop.count, 2, "other tool's Stop hook kept, ours added once")
        XCTAssertEqual(integ.installedCount(), HookIntegration.claudeEvents.count)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: backups.path).isEmpty, "backup written")

        try integ.uninstall()
        let after = json(settings)["hooks"] as! [String: Any]
        XCTAssertEqual(Array(after.keys), ["Stop"])
        let cmd = ((after["Stop"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]["command"] as! String
        XCTAssertEqual(cmd, "other-tool notify")
        XCTAssertEqual(integ.installedCount(), 0)
    }

    func testInstallIntoMissingFile() throws {
        let integ = HookIntegration(agent: .codex, home: home, cliPath: "/x/lidrun", backupsDir: backups)
        try integ.install()
        XCTAssertEqual(integ.installedCount(), HookIntegration.codexEvents.count)
        let toml = try String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8)
        XCTAssertTrue(toml.contains("[features]\nhooks = true"))
    }

    func testRefusesBrokenJSON() throws {
        let settings = home.appendingPathComponent(".claude/settings.json")
        try "{ not json".write(to: settings, atomically: true, encoding: .utf8)
        let integ = HookIntegration(agent: .claude, home: home, cliPath: "/x/lidrun", backupsDir: backups)
        XCTAssertThrowsError(try integ.install())
        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), "{ not json", "file untouched")
    }

    func testCodexTomlFeatureFlag() {
        XCTAssertEqual(HookIntegration.codexConfigWithHooks(""), "[features]\nhooks = true\n")
        XCTAssertEqual(HookIntegration.codexConfigWithHooks("model = \"x\"\n"), "model = \"x\"\n\n[features]\nhooks = true\n")
        let has = "a = 1\n[features]\njs_repl = false\nhooks = true\n\n[other]\nx = 1\n"
        XCTAssertEqual(HookIntegration.codexConfigWithHooks(has), has)
        let off = "[features]\nhooks = false\n[other]\nhooks = false\n"
        XCTAssertEqual(HookIntegration.codexConfigWithHooks(off), "[features]\nhooks = true\n[other]\nhooks = false\n")
        let missing = "[features]\nmemories = true\n[x]\n"
        XCTAssertEqual(HookIntegration.codexConfigWithHooks(missing), "[features]\nhooks = true\nmemories = true\n[x]\n")
        let legacy = "[features]\ncodex_hooks = true\n"
        XCTAssertEqual(HookIntegration.codexConfigWithHooks(legacy), legacy)
    }
}

final class HelperCoreTests: XCTestCase {
    var calls: [String] = []
    var snap = SystemSnapshot(onBattery: false, batteryPercent: 80, thermal: .nominal, lidClosed: false)

    func make() -> HelperCore {
        HelperCore(pmset: { [unowned self] in self.calls.append($0.joined(separator: " ")); return true },
                   snapshot: { [unowned self] in self.snap }, log: { _ in })
    }

    func testStartRestoresNormalSleep() {
        let h = make(); h.start()
        XCTAssertEqual(calls, ["-a disablesleep 0"])
    }

    func testApplyDisablesOnceAndReleases() {
        let h = make(); h.start(); calls = []
        let t = Date()
        XCTAssertTrue(h.handle(HelperRequest(op: "apply", disableLidSleep: true), now: t).ok)
        XCTAssertTrue(h.handle(HelperRequest(op: "apply", disableLidSleep: true), now: t + 5).ok)
        XCTAssertEqual(calls, ["-a disablesleep 1"], "pmset runs only on change")
        XCTAssertTrue(h.sleepDisabled)
        _ = h.handle(HelperRequest(op: "apply", disableLidSleep: false, sleepIfLidClosed: true), now: t + 10)
        XCTAssertEqual(calls, ["-a disablesleep 1", "-a disablesleep 0"], "lid open: no forced sleep")
        XCTAssertFalse(h.sleepDisabled)
    }

    func testWatchdogRestoresAndSleepsClosedMac() {
        let h = make(); h.start(); calls = []
        let t = Date()
        _ = h.handle(HelperRequest(op: "apply", disableLidSleep: true), now: t)
        snap.lidClosed = true
        h.tick(now: t + 29)
        XCTAssertTrue(h.sleepDisabled, "still within 30 s")
        h.tick(now: t + 31)
        XCTAssertFalse(h.sleepDisabled)
        XCTAssertEqual(calls, ["-a disablesleep 1", "-a disablesleep 0", "sleepnow"])
        XCTAssertTrue(h.lastRestoreReason?.hasPrefix("watchdog") ?? false)
    }

    func testRefusesAtCriticalHeatAndLowBattery() {
        let h = make(); h.start()
        snap.thermal = .critical
        XCTAssertFalse(h.handle(HelperRequest(op: "apply", disableLidSleep: true)).ok)
        snap.thermal = .nominal; snap.onBattery = true; snap.batteryPercent = 7
        XCTAssertFalse(h.handle(HelperRequest(op: "apply", disableLidSleep: true)).ok)
        snap.batteryPercent = 8
        XCTAssertTrue(h.handle(HelperRequest(op: "apply", disableLidSleep: true)).ok)
        // battery drops while holding: tick lets go
        snap.batteryPercent = 6
        h.tick()
        XCTAssertFalse(h.sleepDisabled)
    }
}

import Foundation

public enum HookInstallError: Error, CustomStringConvertible {
    case unreadable(String), notAnObject(String)
    public var description: String {
        switch self {
        case .unreadable(let p): return "can't read \(p) as JSON; left it alone"
        case .notAnObject(let p): return "\(p) is not a JSON object; left it alone"
        }
    }
}

/// Adds and removes lidrun's entries in an agent's hooks file, leaving every other hook alone.
/// Claude Code: ~/.claude/settings.json. Codex: ~/.codex/hooks.json (+ [features] hooks = true).
public struct HookIntegration {
    public let agent: AgentKind
    public let file: URL
    public let events: [String]
    public let command: String
    public let codexConfig: URL?
    public let backupsDir: URL

    public static let claudeEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                                      "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "StopFailure",
                                      "SubagentStart", "SubagentStop", "PreCompact"]
    public static let codexEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                                     "PermissionRequest", "Stop", "SubagentStart", "SubagentStop", "Interrupt", "PreCompact"]

    public init(agent: AgentKind, home: URL, cliPath: String, backupsDir: URL) {
        self.agent = agent
        self.command = "'\(cliPath)' hook \(agent.rawValue)"
        self.backupsDir = backupsDir
        switch agent {
        case .claude:
            file = home.appendingPathComponent(".claude/settings.json")
            events = Self.claudeEvents
            codexConfig = nil
        case .codex:
            file = home.appendingPathComponent(".codex/hooks.json")
            events = Self.codexEvents
            codexConfig = home.appendingPathComponent(".codex/config.toml")
        }
    }

    public static func isOurs(_ command: String) -> Bool {
        command.contains("lidrun") && command.contains(" hook ")
    }

    /// Is the agent installed at all (its config folder exists)?
    public var agentPresent: Bool {
        FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path)
    }

    // MARK: read/write

    func load() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        let data = try Data(contentsOf: file)
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x09 || $0 == 0x0D }) { return [:] }
        guard let any = try? JSONSerialization.jsonObject(with: data) else { throw HookInstallError.unreadable(file.path) }
        guard let obj = any as? [String: Any] else { throw HookInstallError.notAnObject(file.path) }
        return obj
    }

    func save(_ obj: [String: Any]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        try data.write(to: file, options: .atomic)
    }

    @discardableResult
    func backup(_ url: URL) -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        try? FileManager.default.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        let dest = backupsDir.appendingPathComponent("\(agent.rawValue)-\(url.lastPathComponent).\(f.string(from: Date()))")
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    /// Removes our entries from a hooks dictionary. Drops groups and events that end up empty.
    static func strip(_ hooks: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { out[event] = value; continue }
            var kept: [[String: Any]] = []
            for var g in groups {
                if let list = g["hooks"] as? [[String: Any]] {
                    let filtered = list.filter { !isOurs(($0["command"] as? String) ?? "") }
                    if filtered.isEmpty && !list.isEmpty { continue }
                    g["hooks"] = filtered
                }
                kept.append(g)
            }
            if !kept.isEmpty { out[event] = kept }
        }
        return out
    }

    // MARK: public API

    /// Returns notes for the user.
    @discardableResult
    public func install() throws -> [String] {
        var notes: [String] = []
        var obj = try load()
        if let b = backup(file) { notes.append("backed up \(file.path) to \(b.path)") }
        var hooks = Self.strip((obj["hooks"] as? [String: Any]) ?? [:])
        for e in events {
            var groups = (hooks[e] as? [[String: Any]]) ?? []
            groups.append(["hooks": [["type": "command", "command": command, "timeout": 5]]])
            hooks[e] = groups
        }
        obj["hooks"] = hooks
        try save(obj)
        notes.append("added \(events.count) \(agent.displayName) hooks to \(file.path)")
        if let cfg = codexConfig, let n = try Self.ensureCodexHooksFeature(cfg, backup: { self.backup($0) }) { notes.append(n) }
        return notes
    }

    @discardableResult
    public func uninstall() throws -> [String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return ["\(file.path) not found, nothing to remove"] }
        var obj = try load()
        guard let hooks = obj["hooks"] as? [String: Any] else { return ["no hooks in \(file.path)"] }
        let before = Self.count(hooks)
        guard before > 0 else { return ["no lidrun hooks in \(file.path)"] }
        backup(file)
        let stripped = Self.strip(hooks)
        if stripped.isEmpty { obj["hooks"] = nil } else { obj["hooks"] = stripped }
        try save(obj)
        return ["removed \(before) \(agent.displayName) hooks from \(file.path)"]
    }

    /// Number of events that carry our hook.
    public func installedCount() -> Int {
        guard let obj = try? load(), let hooks = obj["hooks"] as? [String: Any] else { return 0 }
        return Self.count(hooks)
    }

    static func count(_ hooks: [String: Any]) -> Int {
        hooks.values.reduce(0) { acc, v in
            let groups = (v as? [[String: Any]]) ?? []
            let has = groups.contains { (($0["hooks"] as? [[String: Any]]) ?? []).contains { isOurs(($0["command"] as? String) ?? "") } }
            return acc + (has ? 1 : 0)
        }
    }

    /// Codex only runs hooks.json when `[features] hooks = true`. Adds or flips that line.
    static func ensureCodexHooksFeature(_ url: URL, backup: (URL) -> URL?) throws -> String? {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let new = codexConfigWithHooks(text)
        guard new != text else { return nil }
        _ = backup(url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try new.write(to: url, atomically: true, encoding: .utf8)
        return "turned on [features] hooks = true in \(url.path)"
    }

    public static func codexConfigWithHooks(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[features]" }) else {
            var t = text
            if !t.isEmpty && !t.hasSuffix("\n") { t += "\n" }
            return t + (t.isEmpty ? "" : "\n") + "[features]\nhooks = true\n"
        }
        var end = lines.count
        for i in (start + 1)..<lines.count where lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("[") { end = i; break }
        for i in (start + 1)..<end {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            let key = t.split(separator: "=", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) }
            if key == "hooks" || key == "codex_hooks" {
                if t.replacingOccurrences(of: " ", with: "").hasSuffix("=true") { return text }
                lines[i] = "\(key!) = true"
                return lines.joined(separator: "\n")
            }
        }
        lines.insert("hooks = true", at: start + 1)
        return lines.joined(separator: "\n")
    }
}

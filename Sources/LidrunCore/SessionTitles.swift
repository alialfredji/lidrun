import Foundation


/// The name each agent gives a session, e.g. "Fix the login bug".
/// Claude Code keeps it in the session transcript ("aiTitle", or "customTitle" after /rename)
/// and also shows it as the terminal tab title. Codex keeps it in ~/.codex/session_index.jsonl.
public final class SessionTitles: @unchecked Sendable {
    public static let shared = SessionTitles()

    private let lock = NSLock()
    private var cache: [String: (title: String?, checked: Date)] = [:]
    private var transcriptPaths: [String: URL] = [:]
    private let home = FileManager.default.homeDirectoryForCurrentUser

    /// Cached title. Looks again at most every 15 seconds per session.
    public func title(for run: Run) -> String? {
        lock.lock()
        if let c = cache[run.id], Date().timeIntervalSince(c.checked) < 15 { lock.unlock(); return c.title }
        lock.unlock()
        let t: String?
        switch run.agent {
        case .claude: t = claudeTitle(run.sessionID)
        case .codex: t = codexTitle(run.sessionID)
        }
        lock.lock(); cache[run.id] = (t, Date()); lock.unlock()
        return t
    }

    // MARK: Claude Code

    private func claudeTitle(_ session: String) -> String? {
        guard let url = transcript(session) else { return nil }
        // Titles are short lines that repeat through the file; the last one wins.
        for chunk in [tail(url, 1 << 20), head(url, 1 << 20)] {
            if let t = lastMatch(#""customTitle":"((?:[^"\\]|\\.)*)""#, in: chunk)
                ?? lastMatch(#""aiTitle":"((?:[^"\\]|\\.)*)""#, in: chunk) { return t }
        }
        return nil
    }

    private func transcript(_ session: String) -> URL? {
        lock.lock(); let known = transcriptPaths[session]; lock.unlock()
        if let known, FileManager.default.fileExists(atPath: known.path) { return known }
        var roots = [home.appendingPathComponent(".claude/projects")]
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            roots.insert(URL(fileURLWithPath: dir).appendingPathComponent("projects"), at: 0)
        }
        for root in roots {
            let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for d in dirs {
                let f = d.appendingPathComponent("\(session).jsonl")
                if FileManager.default.fileExists(atPath: f.path) {
                    lock.lock(); transcriptPaths[session] = f; lock.unlock()
                    return f
                }
            }
        }
        return nil
    }

    // MARK: Codex

    private func codexTitle(_ session: String) -> String? {
        let url = home.appendingPathComponent(".codex/session_index.jsonl")
        let text = tail(url, 2 << 20)
        var found: String?
        for line in text.split(separator: "\n") where line.contains(session) {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["id"] as? String == session,
                  let name = obj["thread_name"] as? String, !name.isEmpty else { continue }
            found = name
        }
        return found
    }

    // MARK: file helpers

    private func tail(_ url: URL, _ bytes: Int) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: end > UInt64(bytes) ? end - UInt64(bytes) : 0)
        return String(decoding: h.readDataToEndOfFile(), as: UTF8.self)
    }

    private func head(_ url: URL, _ bytes: Int) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        return String(decoding: (try? h.read(upToCount: bytes)) ?? Data(), as: UTF8.self)
    }

    private func lastMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        let raw = ns.substring(with: m.range(at: 1))
        // Undo JSON escapes (\" \\ ’…).
        if let data = "\"\(raw)\"".data(using: .utf8), let s = try? JSONDecoder().decode(String.self, from: data) {
            return s.trimmingCharacters(in: .whitespaces).isEmpty ? nil : s
        }
        return raw
    }
}

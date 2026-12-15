import AppKit
import ApplicationServices
import LidrunCore

/// Takes you to the exact window and tab an agent runs in.
///
/// - Terminal and iTerm2: asks the app for the tab on the agent's tty (exact).
/// - Ghostty and cmux: asks the app for the terminal with the session's title, then its folder.
/// - VS Code, Cursor, Windsurf: opens the window for the agent's folder.
/// - Warp and anything else: finds the window by its title, and in Warp steps through the
///   tabs until the session's title shows. This part needs Accessibility permission.
@MainActor
enum AgentJump {
    /// Walks up from the agent's process to the first regular app.
    static func hostApp(for run: Run) -> NSRunningApplication? {
        guard let start = run.pid, ProcessTree.isAlive(start) else { return nil }
        var pid = start
        for _ in 0..<24 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
            guard let info = ProcessTree.info(pid), info.ppid > 1, info.ppid != pid else { return nil }
            pid = info.ppid
        }
        return nil
    }

    /// Accessibility lets lidrun read window titles and switch Warp tabs.
    static var canControlWindows: Bool { AXIsProcessTrusted() }

    static func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Brings the agent's tab forward. Falls back to its folder in Finder (tmux over ssh, closed app…).
    static func show(_ run: Run) {
        guard let app = hostApp(for: run) else { openFolder(run); return }
        let title = SessionTitles.shared.title(for: run)
        let tty = run.pid.flatMap(ProcessTree.tty)
        let target = Target(pid: app.processIdentifier, bundleID: app.bundleIdentifier ?? "",
                            appURL: app.bundleURL, tty: tty, title: title, cwd: run.cwd, project: run.project)
        NSApp.yieldActivation(to: app)
        app.activate()
        // Warp and other apps without a scripting API need Accessibility to switch tabs.
        // Without it, ask once instead of silently stopping at the app.
        if Jumper.needsAccessibility(target.bundleID) && !canControlWindows {
            askForAccessibility()
            return
        }
        Task.detached(priority: .userInitiated) { Jumper.focus(target) }
    }

    static func openFolder(_ run: Run) {
        guard let cwd = run.cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: cwd)])
    }
}

struct Target: Sendable {
    let pid: pid_t
    let bundleID: String
    let appURL: URL?
    let tty: String?
    let title: String?
    let cwd: String?
    let project: String
}

/// The slow part, off the main thread: AppleScript and Accessibility calls can take a moment.
enum Jumper {
    static let editors: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
                                       "com.exafunction.windsurf", "com.vscodium", "dev.zed.Zed"]

    static let scriptable: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2"]

    static func needsAccessibility(_ bundleID: String) -> Bool {
        !scriptable.contains(bundleID) && !editors.contains(bundleID)
            && !["com.mitchellh.ghostty", "com.cmuxterm.app"].contains(bundleID)
    }

    static func focus(_ t: Target) {
        switch t.bundleID {
        case "com.apple.Terminal":
            if let tty = t.tty { _ = osascript(terminalScript(tty)) }
        case "com.googlecode.iterm2":
            if let tty = t.tty { _ = osascript(itermScript(tty)) }
        case "com.mitchellh.ghostty", "com.cmuxterm.app":
            if osascript(ghosttyScript(app: t.bundleID, title: t.title, cwd: t.cwd)) != "ok" { _ = WindowFinder.focus(t) }
        case let id where editors.contains(id):
            if let cwd = t.cwd, let app = t.appURL { openFolder(cwd, in: app) }
        default:
            _ = WindowFinder.focus(t)
        }
    }

    // MARK: AppleScript

    private static func q(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func terminalScript(_ tty: String) -> String {
        """
        tell application id "com.apple.Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is \(q(tty)) then
                set selected of t to true
                set index of w to 1
                activate
                return "ok"
              end if
            end repeat
          end repeat
        end tell
        return "none"
        """
    }

    static func itermScript(_ tty: String) -> String {
        """
        tell application id "com.googlecode.iterm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if tty of s is \(q(tty)) then
                  select w
                  tell t to select
                  tell s to select
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
          end repeat
        end tell
        return "none"
        """
    }

    static func ghosttyScript(app: String, title: String?, cwd: String?) -> String {
        var checks: [String] = []
        if let title, !title.isEmpty { checks.append("if (name of term) contains \(q(title)) then\n focus term\n activate\n return \"ok\"\n end if") }
        let byTitle = checks.joined(separator: "\n")
        let byFolder = cwd.map { "if (working directory of term) is \(q($0)) then\n focus term\n activate\n return \"ok\"\n end if" } ?? ""
        return """
        tell application id \(q(app))
          repeat with term in terminals
            \(byTitle)
          end repeat
          repeat with term in terminals
            \(byFolder)
          end repeat
        end tell
        return "none"
        """
    }

    @discardableResult
    static func osascript(_ script: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func openFolder(_ cwd: String, in app: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([URL(fileURLWithPath: cwd)], withApplicationAt: app, configuration: config)
    }
}

/// Accessibility based: raise the window whose title names the session, and in Warp,
/// step through the tabs until the window title shows it.
enum WindowFinder {
    static let warp: Set<String> = ["dev.warp.Warp-Stable", "dev.warp.Warp", "dev.warp.Warp-Preview"]

    static func focus(_ t: Target) -> Bool {
        guard AXIsProcessTrusted(), let title = t.title, !title.isEmpty else { return false }
        usleep(150_000) // let the app come to the front first
        let app = AXUIElementCreateApplication(t.pid)
        let wins = windows(app)
        if let w = wins.first(where: { matches(titleOf($0), title) }) {
            raise(w, app: app)
            return true
        }
        guard warp.contains(t.bundleID) else { return false }
        // Warp shows the active tab's title as the window title, but has no API for tabs.
        // Step through the tabs with Cmd-1 to Cmd-9 (same keys on every keyboard layout)
        // until the session's title shows. If it isn't there, put the old tab back.
        for w in wins {
            raise(w, app: app)
            usleep(150_000)
            let start = titleOf(w)
            var startIndex: Int?
            var previous: String?
            for (i, key) in digitKeys.enumerated() {
                press(key, pid: t.pid)
                usleep(120_000)
                let now = titleOf(w)
                if matches(now, title) { return true }
                if startIndex == nil, now == start { startIndex = i }
                if i > 0, now == previous { break } // past the last tab
                previous = now
            }
            if let i = startIndex { press(digitKeys[i], pid: t.pid) }
        }
        return false
    }

    /// Claude Code puts a status glyph in front of the title ("✳ Fix the login bug").
    static func matches(_ windowTitle: String?, _ title: String) -> Bool {
        guard let w = windowTitle?.lowercased() else { return false }
        return w.contains(title.lowercased())
    }

    private static func windows(_ app: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success,
              let list = v as? [AXUIElement] else { return [] }
        return list
    }

    private static func titleOf(_ w: AXUIElement) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &v) == .success else { return nil }
        return v as? String
    }

    private static func raise(_ w: AXUIElement, app: AXUIElement) {
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
    }

    /// Key codes for 1 to 9 on the number row.
    static let digitKeys: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    /// Cmd-<digit> is "go to tab N" in Warp.
    private static func press(_ key: CGKeyCode, pid: pid_t) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            e.flags = .maskCommand
            e.postToPid(pid)
        }
    }
}

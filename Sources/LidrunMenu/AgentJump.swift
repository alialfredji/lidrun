import AppKit
import LidrunCore

/// Finds the app an agent runs in (Terminal, iTerm, Ghostty, VS Code, Cursor…) and brings it forward.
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

    /// Brings the agent's app forward. Falls back to its folder in Finder (tmux, ssh…).
    @discardableResult
    static func show(_ run: Run) -> Bool {
        if let app = hostApp(for: run) {
            NSApp.yieldActivation(to: app)
            app.activate(options: [.activateAllWindows])
            return true
        }
        openFolder(run)
        return false
    }

    static func openFolder(_ run: Run) {
        guard let cwd = run.cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: cwd)])
    }
}

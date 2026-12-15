import Foundation

public enum HookParseError: Error, Equatable {
    case notJSON, noEventName
}

/// Turns the JSON an agent pipes into a hook into a HookEvent.
/// Claude Code and Codex use the same shape: hook_event_name, session_id, cwd, tool_name, ...
public enum HookParser {
    public static func parse(_ data: Data, agent: AgentKind, pid: Int32?, now: Date = Date()) throws -> HookEvent {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw HookParseError.notJSON }
        guard let name = (obj["hook_event_name"] as? String) ?? (obj["event"] as? String), !name.isEmpty else {
            throw HookParseError.noEventName
        }
        let session = (obj["session_id"] as? String)
            ?? (obj["conversation_id"] as? String)
            ?? (obj["thread_id"] as? String)
            ?? pid.map { "pid-\($0)" }
            ?? "unknown"
        let cwd = (obj["cwd"] as? String) ?? (obj["workspace_root"] as? String)
        let tool = obj["tool_name"] as? String
        var kind = classify(name, notificationType: obj["notification_type"] as? String)
        // A question or a plan to approve is the agent waiting for you, not working.
        if kind == .toolStarted, let tool, askTools.contains(tool) { kind = .waiting }
        return HookEvent(agent: agent, sessionID: session, name: name, kind: kind, cwd: cwd, pid: pid, tool: tool, timestamp: now)
    }

    /// Tools that stop and ask you something.
    public static let askTools: Set<String> = ["AskUserQuestion", "ExitPlanMode", "request_user_input"]

    public static func classify(_ name: String, notificationType: String? = nil) -> EventKind {
        switch name.lowercased() {
        case "sessionstart": return .sessionStarted
        case "userpromptsubmit", "beforesubmitprompt", "subagentstart",
             "precompact", "postcompact", "posttoolbatch":
            return .working
        // A background helper can finish after the main turn ended. That must not
        // mark a finished session as working again.
        case "subagentstop": return .ignored
        case "pretooluse": return .toolStarted
        case "posttooluse", "posttoolusefailure": return .toolFinished
        case "permissionrequest", "elicitation": return .waiting
        case "notification":
            switch notificationType {
            case "permission_prompt", "elicitation_dialog": return .waiting
            case "idle_prompt": return .turnFinished
            default: return .ignored
            }
        case "stop", "stopfailure", "agentturncomplete", "interrupt": return .turnFinished
        case "sessionend": return .sessionEnded
        default: return .ignored
        }
    }
}

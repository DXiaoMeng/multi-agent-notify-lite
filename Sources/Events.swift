// Adapted from Agents Island by Mustafa Halabi and Mohammad Hammoud.
// https://github.com/mustafahalabi/agents-island · MIT, see Resources/AgentsIsland-LICENSE.txt.
import Foundation

// CodexSessions.record and the event switch are adapted for desktop and CLI.
// Only status fields and tool categories leave this parser. Never retain text,
// executable arguments, file paths from messages, or generated output.
struct Events {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain = ISO8601DateFormatter()

    private static func record(_ obj: [String: Any]) -> (String, [String: Any])? {
        guard let type = obj["type"] as? String else { return nil }
        if let payload = obj["payload"] as? [String: Any] { return (type, payload) }
        return (type, obj)
    }

    static func consume(_ line: Data, session s: inout Session, fallback: Date) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String:Any],
              let (type, payload) = record(object) else { return }
        let date = (object["timestamp"] as? String).flatMap {
            iso.date(from: $0) ?? plain.date(from: $0)
        } ?? fallback
        if s.agent == .codex { codex(type, payload, date, &s) }
        else if s.agent == .claude { claude(type, object, date, &s) }
    }

    private static func codex(_ type: String, _ data: [String:Any], _ date: Date, _ s: inout Session) {
        let name = data["type"] as? String ?? ""
        if type == "session_meta" {
            s.terminal = (data["source"] as? String) == "cli"
            if let id = data["id"] as? String { s.threadID = UUID(uuidString: id) }
            return
        }
        let callID = data["call_id"] as? String ?? data["id"] as? String
        let item = type == "response_item" ? name : type
        if s.asyncQuestion || (s.status == .waiting && s.requestKind == .question && s.agent == .codex) {
            // An async call's immediate {"accepted":true} is delivery, not a
            // user response. The agent can run other tools while waiting.
            if item == "message", data["role"] as? String == "user" {
                s.update(.working, at: date, "思考中")
                return
            }
            if item == "function_call_output" && !s.asyncQuestion && (callID == nil || callID == s.requestID) {
                s.update(.working, at: date, "思考中")
                return
            }
            if item == "function_call_output", callID == s.requestID,
               let output = data["output"] as? String,
               let result = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String:Any],
               result["accepted"] as? Bool == false {
                s.update(.working, at: date, "思考中")
                return
            }
            let finished = type == "event_msg" && [
                "task_started", "turn_started", "task_complete", "turn_complete", "error", "turn_failed",
                "turn_aborted", "shutdown_complete", "user_message", "request_user_input_response"
            ].contains(name)
            let final = item == "message" && data["phase"] as? String == "final_answer"
            let replacement = item == "function_call" && ["request_user_input", "request_user_input_async"].contains(data["name"] as? String ?? "")
            if !finished && !final && !replacement { return }
        }
        if type == "event_msg" {
            switch name {
            case "task_started", "turn_started":
                s.update(.working, at: date, "思考中", start: date)
            case "task_complete", "turn_complete":
                let start = (data["started_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                s.update(.done, at: date, start: start)
            case "turn_aborted", "shutdown_complete": s.update(.stopped, at: date)
            case "error", "turn_failed": s.update(.failed, at: date)
            case "exec_approval_request": s.request(.command, at: date, id: callID)
            case "apply_patch_approval_request": s.request(.edit, at: date, id: callID)
            case "request_user_input", "elicitation_request": s.request(.question, at: date, id: callID)
            case "request_permissions": s.request(.permission, at: date, id: callID)
            case "request_user_input_response", "exec_approval_response", "apply_patch_approval_response",
                 "request_permissions_response", "elicitation_response":
                s.update(.working, at: date, "思考中")
            case "exec_command_begin": s.update(.working, at: date, "执行命令")
            case "patch_apply_begin": s.update(.working, at: date, "修改文件")
            case "user_message": s.update(.working, at: date, "思考中")
            case "item_completed":
                let item = (data["item"] as? [String:Any])?["type"] as? String
                if item == "UserMessage" || item == "Reasoning" || item == "CommandExecution" ||
                    item == "FileChange" || item == "McpToolCall" {
                    s.update(.working, at: date, "思考中")
                }
            default: break
            }
            return
        }
        switch item {
        case "function_call", "custom_tool_call", "local_shell_call":
            let call = data["name"] as? String ?? ""
            switch call {
            case "request_user_input", "request_user_input_async":
                s.request(.question, at: date, id: callID, async: call == "request_user_input_async")
            case "request_permissions": s.request(.permission, at: date, id: callID)
            case "apply_patch": s.update(.working, at: date, "修改文件")
            case "exec_command", "shell", "shell_command": s.update(.working, at: date, "执行命令")
            case "web_search": s.update(.working, at: date, "搜索资料")
            default: s.update(.working, at: date, "调用工具")
            }
        case "reasoning": s.update(.working, at: date, "思考中")
        case "web_search_call": s.update(.working, at: date, "搜索资料")
        case "message" where data["role"] as? String == "assistant":
            if data["phase"] as? String == "final_answer" {
                s.update(.done, at: date)
            } else { s.update(.working, at: date, "生成回复") }
        default:
            if item.hasSuffix("_call_output") { s.update(.working, at: date, "思考中") }
        }
    }

    private static func claude(_ type: String, _ obj: [String:Any], _ date: Date, _ s: inout Session) {
        guard obj["isSidechain"] as? Bool != true else { return }
        let msg = obj["message"] as? [String:Any]
        let blocks = msg?["content"] as? [[String:Any]] ?? []
        switch type {
        case "user":
            if obj["isMeta"] as? Bool == true { return }
            let result = blocks.contains { $0["type"] as? String == "tool_result" }
            s.update(.working, at: date, "思考中", start: result ? nil : date)
        case "assistant":
            if obj["isApiErrorMessage"] as? Bool == true {
                s.update(.failed, at: date)
            } else if ["end_turn","stop_sequence"].contains(msg?["stop_reason"] as? String ?? "") {
                s.update(.done, at: date)
            } else if let block = blocks.last(where: { $0["type"] as? String == "tool_use" }),
                      let tool = block["name"] as? String {
                switch tool {
                case "AskUserQuestion": s.request(.question, at: date, id: block["id"] as? String)
                case "ExitPlanMode": s.request(.plan, at: date, id: block["id"] as? String)
                case "Edit", "Write", "MultiEdit": s.update(.working, at: date, "修改文件")
                case "Bash": s.update(.working, at: date, "执行命令")
                case "Read", "Glob", "Grep": s.update(.working, at: date, "查看文件")
                default: s.update(.working, at: date, "调用工具")
                }
            } else { s.update(.working, at: date, "生成回复") }
        case "system" where obj["subtype"] as? String == "turn_duration":
            if s.status != .failed { s.update(.done, at: date) }
        default: break
        }
    }
}

// Serial queue only. Parse each newline-terminated record once, retaining just
// the offset and state. Skip oversized lines and tolerate a partial last write.
final class Journal {
    private struct Cursor {
        var inode: UInt64
        var offset: UInt64
        var size: UInt64
        var modified: Date
        var entry: Session
    }
    private var cursors: [URL:Cursor] = [:]

    func trim(to files: Set<URL>) {
        cursors = cursors.filter { files.contains($0.key) }
    }

    func read(_ file: URL, agent: Agent, now: Date) throws -> Session? {
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let modified = attrs[.modificationDate] as? Date, now.timeIntervalSince(modified) < 7200,
              let size = attrs[.size] as? UInt64, size > 0,
              let inode = attrs[.systemFileNumber] as? UInt64, attrs[.type] as? FileAttributeType == .typeRegular
        else { return nil }
        let old = cursors[file]
        if let old, old.inode == inode, old.modified == modified, old.size == size { return old.entry }
        let fresh = Session(agent: agent, id: file.deletingPathExtension().lastPathComponent,
                            status: .idle, date: .distantPast, terminal: agent == .claude)
        var cursor: Cursor
        if let old, old.inode == inode, old.size < size { cursor = old }
        else { cursor = Cursor(inode: inode, offset: 0, size: size, modified: modified, entry: fresh) }

        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        // In Codex a pending asynchronous question may precede several
        // megabytes of tool output. Reconstruct it on relaunch as well.
        let limit: UInt64 = (agent == .codex ? 8 : 1) * 1024 * 1024
        let truncated = size - cursor.offset > limit
        if truncated && cursor.offset == 0 && agent == .codex {
            let prefix = try handle.read(upToCount: 64 * 1024) ?? Data()
            if let end = prefix.firstIndex(of: 10) {
                Events.consume(prefix.subdata(in: 0..<end), session: &cursor.entry, fallback: modified)
            }
        }
        if truncated { cursor.offset = size - limit }
        try handle.seek(toOffset: cursor.offset)
        let bytes = try handle.read(upToCount: Int(size - cursor.offset)) ?? Data()
        var start = bytes.startIndex
        for end in bytes.indices where bytes[end] == 10 {
            if end > start && end - start <= 1024 * 1024 && !(truncated && start == bytes.startIndex) {
                autoreleasepool {
                    Events.consume(bytes.subdata(in: start..<end), session: &cursor.entry, fallback: modified)
                }
            }
            start = end + 1
        }
        cursor.offset += UInt64(start - bytes.startIndex)
        cursor.modified = modified
        cursor.size = size
        cursors[file] = cursor
        return cursor.entry
    }
}

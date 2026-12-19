import Foundation
import SQLite3

@main
struct Checks {
    private static var total = 0
    private static func check(_ condition: Bool, _ label: String) {
        guard condition else { fatalError("FAIL: \(label)") }
        total += 1
        print("✓", label)
    }

    static func main() throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let agy = home.appendingPathComponent(".gemini/antigravity-cli")
        let claude = home.appendingPathComponent(".claude/projects/-tmp-test")
        let codex = home.appendingPathComponent(".codex/sessions/2024/02/01")
        let steps = agy.appendingPathComponent("conversations")
        for dir in [steps, claude, codex] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let now = Date()
        let start = Int(now.timeIntervalSince1970)
        let id = UUID().uuidString
        let summary = agy.appendingPathComponent("conversation_summaries.db")
        let conversation = steps.appendingPathComponent(id + ".db")
        func sql(_ url: URL, _ text: String) {
            var db: OpaquePointer?
            precondition(sqlite3_open(url.path, &db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            precondition(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK)
        }
        sql(summary, """
            CREATE TABLE conversation_summaries(conversation_id TEXT, status TEXT, not_fully_idle INT, killed INT,
            last_modified_time TEXT, last_user_input_time TEXT, step_count INT, nesting_depth INT);
            INSERT INTO conversation_summaries VALUES('\(id)','CASCADE_RUN_STATUS_RUNNING',1,0,
                datetime(\(start),'unixepoch'),datetime(\(start - 2),'unixepoch'),1,0);
            """)
        sql(conversation, "CREATE TABLE steps(idx INT, status INT); INSERT INTO steps VALUES(0,2);")
        let cf = claude.appendingPathComponent(UUID().uuidString + ".jsonl")
        let cx = codex.appendingPathComponent("rollout-one.jsonl")
        let cx2 = codex.appendingPathComponent("rollout-two.jsonl")
        let reader = Scanner(home: home)
        func write(_ file: URL, _ string: String, _ offset: Double, complete: Bool = true) throws {
            let data = Data((string + (complete ? "\n" : "")).utf8)
            if !fm.fileExists(atPath: file.path) { try data.write(to: file) }
            else {
                let handle = try FileHandle(forWritingTo: file)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            }
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(offset)], ofItemAtPath: file.path)
        }
        func scan(_ offset: Double) -> Snapshot { reader.scan(now: now.addingTimeInterval(offset)) }
        let begin = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
        let done = #"{"type":"event_msg","payload":{"type":"task_complete"}}"#
        try write(cf, #"{"type":"assistant","message":{"stop_reason":"end_turn"}}"#, -1)
        try write(cx, begin, -1)
        try write(cx2, begin, -1)
        var result = scan(0)
        check(result.rows.map(\.status) == [.working, .done, .working], "三个数据源可独立读取")
        check(result.alerts.isEmpty, "启动不重放历史通知")
        check(result.rows[2].working == 2, "旧日期文件夹中的两个活跃 Codex 会话")
        try write(cx, done, 1)
        try write(cf, #"{"type":"user","message":{"content":"demo"}}"#, 1)
        result = scan(1)
        check(result.rows[2].working == 1 && result.alerts == [Alert(agent: .codex,status: .done)], "多会话中仅完成一项")
        check(result.rows[1].status == .working, "Claude 开始工作")
        try write(cf, #"{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"AskUserQuestion"}]}}"#, 2)
        try write(cx2, #"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input"}}"#, 2)
        sql(conversation, "UPDATE steps SET status=9;")
        sql(summary, "UPDATE conversation_summaries SET last_modified_time=datetime(\(start+2),'unixepoch');")
        result = scan(2)
        check(result.alerts.count == 3 && result.rows.allSatisfy { $0.status == .waiting }, "待确认事件")
        check(Set(result.decisions.map(\.agent)) == Set(Agent.allCases), "三个客户端待确认项独立排队")
        check(result.decisions.first(where: { $0.agent == .claude })?.kind == .question, "Claude 问题分类")
        check(scan(2.5).decisions == result.decisions, "多次读取保持同一请求")
        check(scan(3).alerts.isEmpty, "等待不重复提醒")
        sql(summary, "UPDATE conversation_summaries SET last_modified_time=datetime(\(start+4),'unixepoch'), status='CASCADE_RUN_STATUS_IDLE', not_fully_idle=0;")
        sql(conversation, "UPDATE steps SET status=3;")
        try write(cf, #"{"type":"assistant","message":{"stop_reason":"end_turn"}}"#, 4, complete: false)
        try write(cx2, #"{"type":"event_msg","payload":{"type":"turn_aborted"}}"#, 4)
        result = scan(4)
        check(result.rows.map(\.status) == [.done, .waiting, .stopped], "agy 完成、半行暂缓、Codex 中断")
        try write(cf, "", 5)
        result = scan(5)
        check(result.alerts == [Alert(agent: .claude, status: .done)], "完整行到达后只提醒一次")
        try write(cf, #"{"type":"system","subtype":"turn_duration"}"#, 6)
        try write(cx, "bad json", 6)
        check(scan(6).alerts.isEmpty, "忽略破损记录、重复完成标识")
        try write(cx, begin, 7)
        try write(cx2, begin, 7)
        _ = scan(7)
        try write(cx, done, 8)
        try write(cx2, done, 8)
        check(scan(8).alerts == [Alert(agent: .codex,status: .done,count: 2)], "同批完成合并通知")
        try write(cf, #"{"type":"assistant","isApiErrorMessage":true}"#, 9)
        check(scan(9).alerts.first?.status == .failed, "错误状态")
        try write(codex.appendingPathComponent("rollout-fast.jsonl"), done, 10)
        check(scan(12).alerts.first?.status == .done, "两次扫描间完成的短任务")
        try write(cx, begin, 13)
        _ = scan(13)
        result = scan(1900)
        check(result.rows.allSatisfy { $0.status == .idle } && result.alerts.isEmpty, "无新事件自动回到空闲")
        let empty = Scanner(home: home.appendingPathComponent("empty")).scan()
        check(empty.rows.allSatisfy { $0.status == .offline }, "未接入的工具单独显示")
        check(ClaudeSessions.projectDirName(for: "/tmp/测试🧑") == "-tmp-----", "含中文和非 BMP 字符的会话路径")
        var example = Session(agent: .codex, id: "thread", status: .idle, date: now)
        func event(_ text: String) {
            Events.consume(Data(text.utf8), session: &example, fallback: now)
        }
        event(#"{"type":"session_meta","payload":{"id":"a0b1c2d3-0000-4000-8000-100000000001","source":"vscode"}}"#)
        event(#"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"q1"}}"#)
        event(#"{"type":"response_item","payload":{"type":"function_call_output","call_id":"q1","output":"{\"accepted\":true}"}}"#)
        event(#"{"type":"response_item","payload":{"type":"custom_tool_call","name":"exec"}}"#)
        event(#"{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"Reasoning"}}}"#)
        let async = example.pending(at: now)
        check(async?.kind == .question, "异步问题不会因投递成功、推理或工具执行而消失")
        check(async?.url?.absoluteString == "codex://threads/a0b1c2d3-0000-4000-8000-100000000001", "只为有效的桌面会话生成定位链接")
        event(#"{"type":"response_item","payload":{"type":"message","role":"user","content":[]}}"#)
        check(example.pending(at: now) == nil && example.status == .working, "用户回复后自动撤销")
        event(#"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"q2"}}"#)
        event(#"{"type":"response_item","payload":{"type":"function_call_output","call_id":"q2","output":"{\"accepted\":false}"}}"#)
        check(example.pending(at: now) == nil, "投递失败不提醒")
        event(#"{"type":"event_msg","payload":{"type":"exec_approval_request","call_id":"cmd"}}"#)
        check(example.pending(at: now)?.kind == .command, "命令审批分类")
        event(#"{"type":"event_msg","payload":{"type":"exec_approval_response","call_id":"cmd"}}"#)
        check(example.pending(at: now) == nil, "审批结束后自动撤销")
        event(#"{"type":"event_msg","payload":{"type":"apply_patch_approval_request","call_id":"edit"}}"#)
        example.terminal = true
        check(example.pending(at: now)?.kind == .edit && example.pending(at: now)?.url == nil, "终端审批不用桌面会话链接")
        check(example.pending(at: now.addingTimeInterval(1800)) == nil, "过期待确认不弹窗")
        let big = codex.appendingPathComponent("rollout-large.jsonl")
        try write(big, #"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"large"}}"#, 0)
        try write(big, String(repeating: "x", count: 1_100_000), 1)
        try write(big, #"{"type":"response_item","payload":{"type":"reasoning"}}"#, 2)
        let restored = Scanner(home: home).scan(now: now.addingTimeInterval(2))
        check(restored.decisions.contains { $0.id.hasSuffix("/large") }, "重启后找回大段输出前的待答问题")
        print("通过 \(total) 项测试")
    }
}

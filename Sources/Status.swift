import Foundation

enum Agent: String, CaseIterable, Identifiable {
    case agy, claude, codex
    var id: String { rawValue }
    var name: String {
        switch self {
        case .agy: return "agy"
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }
    var source: String {
        switch self {
        case .agy: return "Antigravity CLI"
        case .claude: return "Claude Code CLI"
        case .codex: return "桌面版与 CLI"
        }
    }
}

enum AgentStatus: String {
    case working = "工作中", waiting = "待确认", idle = "空闲", done = "已完成"
    case failed = "出错", stopped = "已停止", offline = "未接入", unavailable = "读取失败"

    var isActive: Bool { self == .waiting || self == .working }
    var alerts: Bool { self == .done || self == .failed || self == .waiting || self == .stopped }
    var priority: Int {
        switch self {
        case .waiting: return 4
        case .working: return 3
        case .failed, .done, .stopped: return 2
        default: return 1
        }
    }
}

struct Decision: Identifiable, Equatable {
    enum Kind: String {
        case input = "需要你在原会话中确认下一步"
        case question = "有问题等你回答"
        case plan = "请确认是否执行计划"
        case command = "请确认是否允许执行命令"
        case edit = "请确认是否允许修改文件"
        case permission = "有一项权限请求需要确认"
    }
    let id: String
    let agent: Agent
    let kind: Kind
    let date: Date
    var terminal = false
    var threadID: UUID?
    var demo = false
    var destination: String {
        if demo { return "仅供预览" }
        if agent == .codex && !terminal { return threadID == nil ? "Codex" : "Codex 会话" }
        return "终端"
    }
    var url: URL? {
        guard agent == .codex, !terminal, !demo, let threadID else { return nil }
        return URL(string: "codex://threads/" + threadID.uuidString.lowercased())
    }
}

struct Session: Equatable {
    let agent: Agent
    let id: String
    var status: AgentStatus
    var date: Date
    var started: Date?
    var activity = ""
    var terminal = false
    var threadID: UUID?
    var requestID = ""
    var requestKind: Decision.Kind = .input
    var asyncQuestion = false

    mutating func request(_ kind: Decision.Kind, at time: Date, id: String? = nil, async: Bool = false) {
        update(.waiting, at: time)
        requestKind = kind
        requestID = id ?? String(time.timeIntervalSince1970)
        asyncQuestion = async
    }

    func pending(at now: Date) -> Decision? {
        guard status == .waiting, (-60..<1800).contains(now.timeIntervalSince(date)) else { return nil }
        return Decision(id: key + "/" + requestID, agent: agent, kind: requestKind,
                        date: date, terminal: terminal, threadID: threadID)
    }

    mutating func update(_ phase: AgentStatus, at time: Date, _ action: String = "", start: Date? = nil) {
        if phase != .waiting {
            requestID = ""
            requestKind = .input
            asyncQuestion = false
        }
        if let start { started = start }
        else if phase.isActive && !status.isActive { started = nil }
        status = phase
        date = time
        activity = action
    }

    var key: String { agent.rawValue + "/" + id }
}

struct Row: Equatable, Identifiable {
    let agent: Agent
    var status: AgentStatus = .idle
    var date: Date?
    var started: Date?
    var activity = ""
    var working = 0
    var waiting = 0
    var terminal = false
    var id: Agent { agent }
    // A waiting session can share an agent with another session still running.
    var hasRunningSession: Bool { working > 0 || status == .working }

    static func aggregate(_ agent: Agent, sessions: [Session], fallback: AgentStatus, now: Date) -> Row {
        let recent = sessions.filter { entry in
            let age = now.timeIntervalSince(entry.date)
            return entry.agent == agent && age >= -60 && age < (entry.status.isActive ? 1800 : 600)
        }
        guard let first = recent.max(by: {
            ($0.status.priority, $0.date) < ($1.status.priority, $1.date)
        }) else { return Row(agent: agent, status: fallback) }
        return Row(agent: agent, status: first.status, date: first.date, started: first.started,
                   activity: first.activity, working: recent.filter { $0.status == .working }.count,
                   waiting: recent.filter { $0.status == .waiting }.count, terminal: first.terminal)
    }
}

struct Alert: Equatable {
    let agent: Agent
    let status: AgentStatus
    var count = 1
    var demo = false
    var text: String {
        let title: String
        switch status {
        case .waiting: title = "等你确认"
        case .done: title = "任务完成"
        case .failed: title = "任务出错"
        case .stopped: title = "任务停止"
        default: title = status.rawValue
        }
        return (demo ? "演示 · " : "") + title + (count > 1 ? " ×\(count)" : "")
    }
}

struct Snapshot {
    var rows: [Row]
    var alerts: [Alert]
    var decisions: [Decision] = []
}

// A baseline on launch, then transitions per session. Idle expiry and file removal
// are never completions. Keep the baseline across transient reader failures.
struct Tracker {
    private var previous: [String: Session] = [:]
    private var lastPoll: Date?
    private var began: Date?
    mutating func collect(_ sessions: [Session], fallback: [Agent:AgentStatus] = [:], now: Date) -> Snapshot {
        var alerts: [Alert] = []
        previous = previous.filter { now.timeIntervalSince($0.value.date) < 7200 }
        for entry in sessions.sorted(by: { $0.date < $1.date }) {
            let old = previous[entry.key]
            previous[entry.key] = entry
            guard let lastPoll, entry.status.alerts,
                  entry.date > max(lastPoll.addingTimeInterval(-10), now.addingTimeInterval(-30)),
                  entry.date <= now.addingTimeInterval(60) else { continue }
            if let old {
                guard entry.date >= old.date else { continue }
                // Final answer and task_complete can land on different polls.
                // Only a newer user turn should repeat an identical alert.
                if entry.status == old.status && (entry.started ?? .distantPast) <= old.date { continue }
            } else if entry.date < (began ?? now) { continue }
            if let index = alerts.firstIndex(where: { $0.agent == entry.agent && $0.status == entry.status }) {
                alerts[index].count += 1
            } else {
                alerts.append(Alert(agent: entry.agent, status: entry.status))
            }
        }
        if began == nil { began = now }
        lastPoll = now
        let rows = Agent.allCases.map {
            Row.aggregate($0, sessions: sessions, fallback: fallback[$0] ?? .idle, now: now)
        }
        let decisions = sessions.compactMap { $0.pending(at: now) }.sorted {
            ($0.date, $0.id) < ($1.date, $1.id)
        }
        return Snapshot(rows: rows, alerts: alerts, decisions: decisions)
    }
}

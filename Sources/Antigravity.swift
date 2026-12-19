import Foundation
import SQLite3

enum AGY {
    enum ReadError: Error { case unavailable }

    // Never create a database. If no WAL exists, a short-lived immutable
    // reader avoids creating WAL/SHM files in the agent's directory.
    private static func query(_ url: URL, _ sql: String, row: (OpaquePointer) -> Void) throws {
        var db: OpaquePointer?
        let wal = FileManager.default.fileExists(atPath: url.path + "-wal")
        let path = wal ? url.path : url.absoluteString + "?mode=ro&immutable=1"
        let code = sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        defer { sqlite3_close(db) }
        guard code == SQLITE_OK, let db else { throw ReadError.unavailable }
        sqlite3_busy_timeout(db, 40)
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ReadError.unavailable
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row(stmt)
            case SQLITE_DONE: return
            default: throw ReadError.unavailable
            }
        }
    }

    static func read(_ folder: URL, now: Date) throws -> [Session] {
        let summaries = folder.appendingPathComponent("conversation_summaries.db")
        var entries = [Session]()
        try query(summaries, """
            SELECT conversation_id, status, not_fully_idle, killed,
                   (julianday(last_modified_time) - 2440587.5) * 86400,
                   (julianday(last_user_input_time) - 2440587.5) * 86400, step_count
            FROM conversation_summaries
            WHERE nesting_depth = 0 AND status != ''
            ORDER BY last_modified_time DESC LIMIT 48
            """) { stmt in
            guard let rawID = sqlite3_column_text(stmt, 0),
                  let rawStatus = sqlite3_column_text(stmt, 1) else { return }
            let id = String(cString: rawID)
            guard UUID(uuidString: id) != nil else { return }
            let status = String(cString: rawStatus)
            let busy = sqlite3_column_int(stmt, 2) != 0
            let killed = sqlite3_column_int(stmt, 3) != 0
            let modified = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
            let input = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
            let count = sqlite3_column_int(stmt, 6)
            let url = folder.appendingPathComponent("conversations/\(id).db")
            let stepTime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            guard now.timeIntervalSince(max(modified, stepTime ?? .distantPast)) < 7200 else { return }
            var step: Int32?
            var stepNumber = count
            var ahead = false
            try? query(url, "SELECT idx, status FROM steps ORDER BY idx DESC LIMIT 1") { result in
                stepNumber = sqlite3_column_int(result, 0) + 1
                ahead = stepNumber > count
                step = sqlite3_column_int(result, 1)
            }
            let running = busy || status.hasSuffix("_RUNNING") || status.hasSuffix("_BUSY")
            let latest = (running || ahead || step == 9) ? max(modified, stepTime ?? modified) : modified
            let phase: AgentStatus
            if killed || status.hasSuffix("_CANCELING") { phase = .stopped }
            else if step == 9 || status.hasSuffix("_WAITING") { phase = .waiting }
            else if running || (ahead && [1,2,8,11].contains(step ?? 0)) { phase = .working }
            else if step == 7 { phase = .failed }
            else if step == 6 || step == 12 { phase = .stopped }
            else if status.hasSuffix("_IDLE") && count > 0 { phase = .done }
            else { phase = .idle }
            entries.append(Session(agent: .agy, id: id, status: phase, date: latest,
                                   started: input.timeIntervalSince1970 > 0 && input <= latest ? input : nil,
                                   terminal: true, requestID: phase == .waiting ? String(stepNumber) : ""))
        }
        return entries
    }
}

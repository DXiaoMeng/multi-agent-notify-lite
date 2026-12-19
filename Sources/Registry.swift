// Adapted from Agents Island by Mustafa Halabi and Mohammad Hammoud.
// https://github.com/mustafahalabi/agents-island · MIT, see Resources/AgentsIsland-LICENSE.txt.
import Foundation

enum ClaudeSessions {
    struct Meta {
        let pid: Int32
        let sessionId: String
        let cwd: String
        let status: String?         // "busy" | "idle"
        let statusUpdatedAt: Double? // epoch ms
    }

    // MARK: - Session registry

    /// All live sessions keyed by pid. Files for dead pids may linger; the
    /// caller cross-checks against the process table.
    static func sessionsByPid(home: String) -> [Int32: Meta] {
        let dir = home + "/.claude/sessions"
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [:] }

        var result: [Int32: Meta] = [:]
        for file in files where file.hasSuffix(".json") {
            guard let data = FileManager.default.contents(atPath: dir + "/" + file),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let pid = (obj["pid"] as? NSNumber)?.int32Value,
                  let sessionId = obj["sessionId"] as? String,
                  UUID(uuidString: sessionId) != nil, pid > 0, kill(pid, 0) == 0,
                  let cwd = obj["cwd"] as? String
            else { continue }
            result[pid] = Meta(
                pid: pid,
                sessionId: sessionId,
                cwd: cwd,
                status: obj["status"] as? String,
                statusUpdatedAt: (obj["statusUpdatedAt"] as? NSNumber)?.doubleValue
            )
        }
        return result
    }

    static func transcriptPath(for meta: Meta, home: String) -> String {
        home + "/.claude/projects/\(projectDirName(for: meta.cwd))/\(meta.sessionId).jsonl"
    }

    /// Claude Code's own encoding of a project path into a directory name.
    ///
    /// It applies `/[^a-zA-Z0-9]/g → "-"` per UTF-16 code unit. Verified against
    /// the real CLI: a session in `/private/tmp/ai_probe_josé.test-dir` produced
    /// `-private-tmp-ai-probe-jos--test-dir` — the underscore, the `é` and the
    /// `.` each collapsing to a single dash.
    ///
    /// This used to test `isLetter || isNumber`, which is Unicode-wide: `é`,
    /// CJK and even `²` all pass and were kept verbatim. Any project path with a
    /// non-ASCII character therefore resolved to a directory that does not
    /// exist, and the card showed no title, prompt, activity, model or todos —
    /// permanently, with no error.
    ///
    /// Iterating UTF-16 code units rather than Characters matters: JavaScript's
    /// regex works per code unit, so a decomposed `é` (e + combining accent)
    /// yields `e-` there. Treating it as one Swift Character would produce `-`
    /// and diverge again.
    static func projectDirName(for cwd: String) -> String {
        var out = String.UnicodeScalarView()
        for unit in cwd.utf16 {
            let isASCIIAlphanumeric =
                (unit >= 48 && unit <= 57) ||    // 0-9
                (unit >= 65 && unit <= 90) ||    // A-Z
                (unit >= 97 && unit <= 122)      // a-z
            out.append(isASCIIAlphanumeric ? Unicode.Scalar(unit)! : "-")
        }
        return String(out)
    }

}

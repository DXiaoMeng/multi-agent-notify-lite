import Foundation

final class Scanner {
    private let home: URL
    private let fm = FileManager.default
    private let journal = Journal()
    private var tracker = Tracker()
    private var files = [Agent:Set<URL>]()
    private var lastDiscovery = Date.distantPast
    private var agyCache: [Session] = []
    private var agyStamp = [Date]()

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    // Codex can resume a thread filed under a date months ago. Look at mtimes,
    // not the calendar date in a rollout's filename. Skip archived .zst files,
    // Claude subagents, project attachments and linked directories.
    private func discover(_ root: URL, agent: Agent, now: Date) throws -> Set<URL> {
        let depth = agent == .codex ? 3 : 1
        var dirs = [root]
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        for level in 0..<depth {
            var next = [URL]()
            for dir in dirs {
                let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
                for item in items {
                    let name = item.lastPathComponent
                    if agent == .codex && (name.count != (level == 0 ? 4 : 2) || Int(name) == nil) { continue }
                    guard let values = try? item.resourceValues(forKeys: keys),
                          values.isDirectory == true, values.isSymbolicLink != true else { continue }
                    next.append(item)
                }
            }
            dirs = next
        }
        var hits = Set<URL>()
        for dir in dirs {
            for file in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            where file.pathExtension == "jsonl" {
                if agent == .codex && !file.lastPathComponent.hasPrefix("rollout-") { continue }
                if agent == .claude && UUID(uuidString: file.deletingPathExtension().lastPathComponent) == nil { continue }
                guard let values = try? file.resourceValues(forKeys: keys), values.isSymbolicLink != true,
                      let modified = values.contentModificationDate, now.timeIntervalSince(modified) < 7200 else { continue }
                hits.insert(file)
            }
        }
        return hits
    }

    private func agy(_ root: URL, now: Date) throws -> [Session] {
        let files = ["conversation_summaries.db", "conversation_summaries.db-wal", "conversations"]
        let stamp = files.map {
            (try? root.appendingPathComponent($0).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        if stamp != agyStamp || agyCache.contains(where: { $0.status.isActive }) || now.timeIntervalSince(lastDiscovery) >= 5 {
            agyCache = try AGY.read(root, now: now)
            agyStamp = stamp
        }
        return agyCache
    }

    func scan(now: Date = Date()) -> Snapshot {
        var entries = [Session]()
        var fallback = [Agent:AgentStatus]()
        let root = home.appendingPathComponent(".gemini/antigravity-cli")
        if fm.fileExists(atPath: root.appendingPathComponent("conversation_summaries.db").path) {
            do { entries += try agy(root, now: now) }
            catch { fallback[.agy] = .unavailable }
        } else { fallback[.agy] = .offline }

        let registry = ClaudeSessions.sessionsByPid(home: home.path)
        let refresh = now.timeIntervalSince(lastDiscovery) >= 5
        for agent in [Agent.claude, .codex] {
            let base = home.appendingPathComponent(agent == .claude ? ".claude/projects" : ".codex/sessions")
            if refresh || files[agent] == nil {
                do { files[agent] = try discover(base, agent: agent, now: now) }
                catch {
                    files[agent] = nil
                    fallback[agent] = fm.fileExists(atPath: base.path) ? .unavailable : .offline
                }
            }
            var paths = files[agent] ?? []
            var live: [String:ClaudeSessions.Meta] = [:]
            if agent == .claude {
                for meta in registry.values {
                    live[meta.sessionId] = meta
                    let path = ClaudeSessions.transcriptPath(for: meta, home: home.path)
                    if fm.fileExists(atPath: path) { paths.insert(URL(fileURLWithPath: path)) }
                }
            }
            for file in paths {
                do {
                    guard var s = try journal.read(file, agent: agent, now: now) else { continue }
                    if let meta = live.removeValue(forKey: s.id) { applyRegistry(meta, to: &s) }
                    if s.status != .idle { entries.append(s) }
                } catch {
                    if fm.fileExists(atPath: file.path) { fallback[agent] = .unavailable }
                }
            }
            for meta in live.values {
                var s = Session(agent: .claude, id: meta.sessionId, status: .idle, date: .distantPast, terminal: true)
                applyRegistry(meta, to: &s)
                if s.status.isActive { entries.append(s) }
            }
            files[agent] = paths
        }
        if refresh {
            journal.trim(to: Set(files.values.flatMap { $0 }))
            lastDiscovery = now
        }
        return tracker.collect(entries, fallback: fallback, now: now)
    }

    private func applyRegistry(_ meta: ClaudeSessions.Meta, to entry: inout Session) {
        guard let stamp = meta.statusUpdatedAt else { return }
        let time = Date(timeIntervalSince1970: stamp > 1e11 ? stamp / 1000 : stamp)
        guard time >= entry.date else { return }
        switch meta.status {
        case "busy", "running":
            if entry.status != .waiting { entry.update(.working, at: time) }
        case "waiting", "waiting_for_input", "permission", "needs_input":
            if entry.status != .waiting {
                entry.request(meta.status == "permission" ? .permission : .input, at: time)
            }
        case "idle" where entry.status.isActive: entry.update(.idle, at: time)
        default: break
        }
    }
}

// Adapted from Agents Island by Mustafa Halabi and Mohammad Hammoud.
// https://github.com/mustafahalabi/agents-island · MIT, see Resources/AgentsIsland-LICENSE.txt.
import AppKit
import SwiftUI

final class IslandModel: ObservableObject {
    @Published var rows = Agent.allCases.map { Row(agent: $0) }
    @Published var expanded = false
    @Published var pinned = false
    @Published var position = IslandPosition.centered
    @Published var banner: Alert?
    @Published private(set) var decision: Decision?
    @Published private(set) var pending: [Decision] = []
    private var postponed: [String:Date] = [:]
    private var reviewing: String?
    var focusDecision: (Decision) -> Void = { _ in }
    @Published var sound = UserDefaults.standard.bool(forKey: "sound")
    var previewing = false
    var focus: (Row) -> Void = { _ in }
    var notify: (Alert) -> Void = { _ in }
    var muted = UserDefaults.standard.bool(forKey: "muted") {
        didSet {
            if muted { queue.removeAll(); banner = nil; reviewing = nil }
            refreshDecision(now: Date())
        }
    }
    private var mouseInside = false
    private var hoverToken = 0
    private var queue: [Alert] = []

    private var expandSpring: Animation { .spring(response: 0.46, dampingFraction: 0.80) }
    private var collapseSpring: Animation { .spring(response: 0.32, dampingFraction: 0.95) }
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var working: Int { rows.reduce(0) { $0 + $1.working } }
    var waiting: Int { rows.reduce(0) { $0 + $1.waiting } }
    var overall: AgentStatus {
        if waiting > 0 { return .waiting }
        if working > 0 { return .working }
        return rows.filter { $0.status.alerts }.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }?.status ?? .idle
    }
    var summary: String {
        if waiting > 0 { return "\(waiting) 待确认" }
        if working > 0 { return "\(working) 工作中" }
        return overall == .idle ? "空闲" : overall.rawValue
    }

    func accept(_ snapshot: Snapshot, now: Date = Date()) {
        if rows != snapshot.rows { rows = snapshot.rows }
        if pending != snapshot.decisions { pending = snapshot.decisions }
        refreshDecision(now: now)
        guard !muted else { return }
        for item in snapshot.alerts {
            notify(item)
            if item.status != .waiting { enqueue(item) }
        }
    }

    private func display(_ next: Decision?) {
        guard decision?.id != next?.id else { return }
        cancelPendingHover()
        if next != nil && sound { NSSound(named: "Pop")?.play() }
        withAnimation(reduce ? nil : (next == nil ? collapseSpring : expandSpring)) {
            decision = next
            if !pinned { expanded = false }
        }
        if next == nil {
            reviewing = nil
            presentNext()
        }
    }

    private func refreshDecision(now: Date) {
        let ids = Set(pending.map(\.id))
        postponed = postponed.filter { ids.contains($0.key) && $0.value > now }
        let ready = pending.filter { postponed[$0.id] == nil }
        let next = ready.first(where: { $0.id == decision?.id }) ?? ready.first
        if decision?.demo == true && next == nil { return }
        display(muted && next?.id != reviewing ? nil : next)
    }

    func review(_ item: Decision) {
        guard item.demo || pending.contains(where: { $0.id == item.id }) else { return }
        postponed.removeValue(forKey: item.id)
        reviewing = item.id
        display(item)
    }

    func previewDecision() {
        guard decision == nil else { return }
        review(Decision(id: "demo", agent: .codex, kind: .command, date: Date(), demo: true))
    }

    func later(_ item: Decision, now: Date = Date()) {
        guard decision?.id == item.id else { return }
        if item.demo { display(nil); return }
        postponed[item.id] = now.addingTimeInterval(300)
        refreshDecision(now: now)
    }

    func confirmInApp(_ item: Decision) {
        guard decision?.id == item.id else { return }
        if item.demo { display(nil); return }
        postponed[item.id] = .distantFuture
        refreshDecision(now: Date())
        focusDecision(item)
    }

    func enqueue(_ item: Alert) {
        if let index = queue.firstIndex(where: { $0.agent == item.agent && $0.status == item.status && $0.demo == item.demo }) {
            queue[index].count += item.count
        } else { queue.append(item) }
        presentNext()
    }

    private func presentNext() {
        guard decision == nil, banner == nil, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        if sound { NSSound(named: item.status == .done ? "Glass" : "Pop")?.play() }
        withAnimation(reduce ? nil : expandSpring) { banner = item }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            withAnimation(reduce ? nil : collapseSpring) { self.banner = nil }
            presentNext()
        }
    }

    func toggleSound() {
        sound.toggle()
        UserDefaults.standard.set(sound, forKey: "sound")
    }

    // Hover intent and edge grace period adapted from IslandView.
    func cancelPendingHover() { hoverToken += 1 }

    func handleHover(_ hovering: Bool) {
        mouseInside = hovering
        hoverToken += 1
        let token = hoverToken
        DispatchQueue.main.asyncAfter(deadline: .now() + (hovering ? 0.14 : 0.22)) { [weak self] in
            guard let self, hoverToken == token, !pinned, decision == nil else { return }
            if mouseInside != expanded { setExpanded(mouseInside) }
        }
    }

    func setExpanded(_ value: Bool) {
        withAnimation(reduce ? nil : (value ? expandSpring : collapseSpring)) { expanded = value }
    }

    func togglePin() {
        pinned.toggle()
        if pinned { setExpanded(true) }
        else if !mouseInside { setExpanded(false) }
    }

    func close() {
        hoverToken += 1
        pinned = false
        setExpanded(false)
    }

    func open(_ row: Row) {
        if row.status == .waiting, let item = pending.first(where: { $0.agent == row.agent }) {
            review(item)
            return
        }
        if !pinned { close() }
        focus(row)
    }
}

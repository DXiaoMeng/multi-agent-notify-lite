import AppKit

@main
struct Interaction {
    @MainActor static func main() {
        let model = IslandModel()
        let eyes = LuluArtwork.eyes
        let angle = LuluArtwork.levelDegrees * .pi / 180
        let deltaY = (eyes[1].x - eyes[0].x) * sin(angle) + (eyes[1].y - eyes[0].y) * cos(angle)
        precondition(abs(deltaY) < 0.001)
        precondition(LuluPose.sample(0, waiting: false) == .still)
        precondition(LuluPose.sample(LuluPose.cycle, waiting: true) == .still)
        print("✓ 头像静止时双眼水平，循环首尾均居中")
        for waiting in [false, true] {
            let poses = (0..<192).map { LuluPose.sample(Double($0) / 20, waiting: waiting) }
            precondition(abs(poses.map(\.tilt).reduce(0, +)) < 0.0001)
            precondition(poses[24].tilt > 6 && poses[72].tilt < -6)
            precondition(poses.allSatisfy { abs($0.tilt) <= 8.5 && (0...1).contains($0.blink) })
            let closures = zip(poses, poses.dropFirst()).filter { $0.blink < 1 && $1.blink == 1 }
            precondition(closures.count == 4 && poses.contains { $0.blink > 0.1 && $0.blink < 0.9 })
        }
        print("✓ 左右摆幅对称，每轮眨眼四次，包含半闭和完全闭合")
        let display = CGRect(x: -1440, y: 74, width: 1440, height: 900)
        let start = CGPoint(x: display.midX, y: display.maxY - 24)
        var gesture = IslandDrag(target: .pill, start: start, initial: .centered, bounds: display, width: 204)
        precondition(gesture.update(to: CGPoint(x: start.x, y: 25)) == nil)
        precondition(!gesture.isClick(at: CGPoint(x: start.x, y: 25)))
        precondition(gesture.isClick(at: CGPoint(x: start.x + 2, y: start.y - 2)))
        print("✓ 轻微抖动仍是点击，垂直拖动不改变横坐标")
        let moved = gesture.update(to: CGPoint(x: start.x + 217, y: 30))!
        let x = moved.windowCenter(in: display) + moved.offset(for: 204)
        precondition(abs(x - start.x - 217) < 0.01)
        precondition(!gesture.isClick(at: start))
        print("✓ 横向移动跟随指针，拖回起点不触发点击")
        let left = gesture.update(to: CGPoint(x: -2050, y: 300))!
        let right = gesture.update(to: CGPoint(x: 1030, y: 600))!
        for frame in [display, CGRect(x: 512, y: 0, width: 1920, height: 1080)] {
            for width: CGFloat in [204, 272, 386] {
                let L = left.windowCenter(in: frame) + left.offset(for: width) - width / 2
                let R = right.windowCenter(in: frame) + right.offset(for: width) + width / 2
                precondition(L == frame.minX + 6 && R == frame.maxX - 6)
                precondition(IslandPosition.centered.windowCenter(in: frame) == frame.midX)
            }
        }
        print("✓ 左右边缘展开面板、显示通知和收起均不越界")
        let suite = "local.agent-island.tests." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        precondition(IslandPosition.load(from: store) == .centered)
        left.save(to: store)
        precondition(IslandPosition.load(from: store) == left)
        moved.save(to: store)
        precondition(IslandPosition.load(from: UserDefaults(suiteName: suite)!) == moved)
        IslandPosition.centered.save(to: store)
        precondition(IslandPosition.load(from: store) == .centered)
        store.removePersistentDomain(forName: suite)
        print("✓ 记住上次位置，最左端和恢复居中可区分")
        for (target, width) in [(IslandDrag.Target.title, CGFloat(386)), (.banner, 272)] {
            var drag = IslandDrag(target: target, start: start, initial: moved, bounds: display, width: width)
            let next = drag.update(to: CGPoint(x: start.x - 182, y: start.y - 80))!
            let diff = next.windowCenter(in: display) + next.offset(for: width)
                - moved.windowCenter(in: display) - moved.offset(for: width)
            precondition(abs(diff + 182) < 0.01)
        }
        print("✓ 标题栏、通知栏均可从任意位置继续拖动")
        func tick(_ interval: TimeInterval) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
        }
        model.handleHover(true)
        tick(0.05)
        model.handleHover(false)
        tick(0.29)
        precondition(!model.expanded)
        print("✓ 快速经过保持收起")
        model.handleHover(true)
        model.cancelPendingHover()
        tick(0.25)
        precondition(!model.expanded)
        print("✓ 按下拖动时取消待执行的悬停展开")
        model.handleHover(true)
        tick(0.25)
        precondition(model.expanded)
        print("✓ 悬停展开")
        model.handleHover(false)
        tick(0.09)
        model.handleHover(true)
        tick(0.25)
        precondition(model.expanded)
        print("✓ 短暂移出不会闪烁")
        model.togglePin()
        model.handleHover(false)
        tick(0.3)
        precondition(model.expanded && model.pinned)
        print("✓ 固定展开")
        model.togglePin()
        precondition(!model.expanded && !model.pinned)
        print("✓ 取消固定收起")
        model.handleHover(true)
        tick(0.25)
        model.handleHover(false)
        tick(0.32)
        precondition(!model.expanded)
        print("✓ 移出自动收起")
        model.sound = false
        model.muted = false
        model.accept(Snapshot(rows: model.rows, alerts: [Alert(agent: .codex, status: .done)]))
        precondition(model.banner?.status == .done)
        tick(4.25)
        precondition(model.banner == nil)
        print("✓ 通知关闭")
        model.muted = true
        model.accept(Snapshot(rows: model.rows, alerts: [Alert(agent: .agy, status: .waiting)]))
        precondition(model.banner == nil)
        print("✓ 暂停提醒生效")
        let now = Date()
        let running = Session(agent: .codex, id: "a", status: .working, date: now)
        let waiting = Session(agent: .codex, id: "b", status: .waiting, date: now)
        let done = Session(agent: .codex, id: "c", status: .done, date: now)
        func show(_ sessions: [Session]) {
            let rows = Agent.allCases.map { Row.aggregate($0, sessions: sessions, fallback: .idle, now: now) }
            model.accept(Snapshot(rows: rows, alerts: []))
        }
        show([running])
        precondition(model.overall == .working && model.rows.filter(\.hasRunningSession).map(\.agent) == [.codex])
        print("✓ 工作提示只跟随正在运行的工具")
        show([running, waiting, done])
        precondition(model.overall == .waiting && model.rows.last!.hasRunningSession)
        print("✓ 同一工具的待确认和工作中可以同时显示")
        show([waiting, done])
        precondition(!model.rows.contains(where: \.hasRunningSession) && model.overall == .waiting)
        show([done])
        precondition(!model.rows.contains(where: \.hasRunningSession) && model.overall == .done)
        print("✓ 最后一项工作结束后停止动画")
        model.muted = false
        var visits: [String] = []
        model.focusDecision = { visits.append($0.id) }
        let a = Decision(id: "one", agent: .codex, kind: .command, date: now)
        let b = Decision(id: "two", agent: .agy, kind: .input, date: now, terminal: true)
        let c = Decision(id: "three", agent: .codex, kind: .edit, date: now)
        func replace(_ list: [Decision], _ offset: TimeInterval = 0) {
            model.accept(Snapshot(rows: model.rows, alerts: [], decisions: list), now: now.addingTimeInterval(offset))
        }
        replace([a,b,c])
        model.handleHover(true)
        model.handleHover(false)
        tick(0.35)
        precondition(model.decision == a && visits.isEmpty)
        print("✓ 弹窗常驻，移出不会关闭或自动执行")
        model.later(a, now: now)
        precondition(model.decision == b && visits.isEmpty)
        model.confirmInApp(a)
        precondition(model.decision == b && visits.isEmpty)
        model.confirmInApp(b)
        precondition(model.decision == c && visits == ["two"])
        print("✓ 延后、跳转与旧按钮互不干扰")
        replace([a,b], 299)
        precondition(model.decision == nil)
        replace([a,b], 300)
        precondition(model.decision == a)
        print("✓ 5 分钟后仅重弹未处理事项")
        model.later(a, now: now)
        replace([])
        replace([], 301)
        precondition(model.decision == nil)
        print("✓ 外部确认后取消提醒")
        model.muted = true
        replace([a])
        precondition(model.decision == nil)
        model.muted = false
        precondition(model.decision == a)
        model.pinned = true
        model.setExpanded(true)
        replace([])
        precondition(model.decision == nil && model.pinned && model.expanded)
        print("✓ 遵循暂停提醒和固定展开设置")
        model.previewDecision()
        model.confirmInApp(model.decision!)
        precondition(model.decision == nil && visits == ["two"])
        print("✓ 预览不会唤起其他应用")
    }
}

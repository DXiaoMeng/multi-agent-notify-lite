// Adapted from Agents Island by Mustafa Halabi and Mohammad Hammoud.
// https://github.com/mustafahalabi/agents-island · MIT, see Resources/AgentsIsland-LICENSE.txt.
import SwiftUI

extension AgentStatus {
    var color: Color {
        switch self {
        case .working: return Color(red: 0.32, green: 0.80, blue: 1)
        case .waiting: return Color(red: 1, green: 0.74, blue: 0.30)
        case .done: return Color(red: 0.37, green: 0.92, blue: 0.67)
        case .failed, .unavailable: return Color(red: 1, green: 0.47, blue: 0.43)
        case .idle, .stopped, .offline: return Color(white: 0.66)
        }
    }
    var glyph: String {
        switch self {
        case .working: return "waveform"
        case .waiting: return "hand.raised.fill"
        case .done: return "checkmark.circle.fill"
        case .failed, .unavailable: return "exclamationmark.circle.fill"
        case .stopped: return "stop.circle"
        case .offline: return "link.badge.plus"
        case .idle: return "moon.fill"
        }
    }
}

struct AgentLogo: View {
    var agent: Agent
    var size: CGFloat
    private static let icons: [Agent:NSImage] = {
        var result = [Agent:NSImage]()
        for tool in Agent.allCases {
            guard let path = Bundle.main.url(forResource: tool.rawValue, withExtension: "png") else { continue }
            result[tool] = NSImage(contentsOf: path)
        }
        return result
    }()
    var body: some View {
        Group {
            if let img = Self.icons[agent] {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
            } else { Image(systemName: "terminal").resizable().scaledToFit() }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

// Use the same phase in the summary, badges and agent icons, including when
// changing between compact and expanded presentations mid-task.
private struct WorkIndicator: View {
    enum Style { case bars, ring }
    let style: Style
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let tint = AgentStatus.working.color

    var body: some View {
        Group {
            if reduce { mark(phase: 0.125) }
            else {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                    let turns = context.date.timeIntervalSinceReferenceDate / 1.6
                    mark(phase: turns - floor(turns))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func mark(phase: Double) -> some View {
        switch style {
        case .bars:
            HStack(spacing: size * 0.095) {
                ForEach(0..<4, id: \.self) { index in
                    let wave = (1 + sin(2 * .pi * (phase * 2 - Double(index) * 0.21))) / 2
                    Capsule()
                        .fill(tint)
                        .frame(width: size * 0.155, height: size * (0.27 + 0.65 * wave))
                }
            }
        case .ring:
            let width: CGFloat = size < 30 ? 1.5 : 1.8
            ZStack {
                Circle().stroke(tint.opacity(0.22), lineWidth: width)
                Circle().trim(from: 0, to: 0.73)
                    .stroke(AngularGradient(colors: [tint.opacity(0.08), tint, .white],
                                            center: .center, startAngle: .zero, endAngle: .degrees(263)),
                            style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(360 * phase))
            }
            .padding(width / 2)
        }
    }
}

private struct LiveLogo: View {
    let row: Row
    let size: CGFloat

    var body: some View {
        AgentLogo(agent: row.agent, size: size)
            .scaleEffect(row.hasRunningSession && row.agent == .agy ? 0.84 : 1)
            .overlay {
                if row.hasRunningSession {
                    WorkIndicator(style: .ring, size: size + (size < 20 ? 6 : 9))
                }
            }
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    let notch: NotchMetrics
    var previewPose: LuluPose? = nil
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var expanded: Bool { model.expanded || model.decision != nil }
    private var islandWidth: CGFloat {
        expanded ? notch.panelWidth : (model.banner == nil ? notch.compactWidth : notch.bannerWidth)
    }
    private var transition: AnyTransition { reduce ? .identity : .islandContent }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if let item = model.decision {
                    decisionBody(item)
                        .frame(width: notch.panelWidth, height: notch.decisionHeight, alignment: .top)
                        .id(item.id)
                        .transition(transition)
                } else if expanded {
                    expandedBody.frame(width: notch.panelWidth, height: notch.expandedHeight, alignment: .top)
                        .transition(transition)
                } else if let alert = model.banner {
                    banner(alert)
                        .frame(width: notch.bannerWidth, height: notch.bannerHeight)
                        .transition(transition)
                } else {
                    compact
                        .frame(width: notch.compactWidth, height: notch.height)
                        .contentShape(Rectangle())
                        .onTapGesture { model.togglePin() }
                        .accessibilityHint("按住左右拖动可调整位置")
                        .transition(transition)
                }
            }
            .clipShape(islandShape)
            .background(islandBackground)
            .geometryGroup()
            .offset(x: model.position.offset(for: islandWidth))
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var islandShape: NotchShape {
        NotchShape(topRadius: expanded ? 14 : 9, bottomRadius: expanded ? 30 : (notch.hasNotch ? 13 : (model.banner == nil ? 17 : 26)),
                   floating: !notch.hasNotch)
    }

    private var islandBackground: some View {
        let shape = islandShape
        return shape
            .fill(LinearGradient(
                colors: [Color(white: 0.01), Color(white: expanded ? 0.055 : 0.03)],
                startPoint: .top, endPoint: .bottom
            ))
            .overlay(
                // Hairline edge highlight — reads as machined depth.
                shape.stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.02), .white.opacity(expanded ? 0.14 : 0.09)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .padding(0.5)
            )
            // ImageRenderer has no NSWindow to provide the system shadow.
            .shadow(color: model.previewing ? .black.opacity(expanded ? 0.5 : 0.3) : .clear,
                    radius: model.previewing ? (expanded ? 20 : 8) : 0, y: expanded ? 8 : 3)
    }


    @ViewBuilder private func summaryIcon(size: CGFloat) -> some View {
        LuluAvatar(size: size, waiting: model.overall == .waiting, previewPose: previewPose)
        if model.overall == .working {
            WorkIndicator(style: .bars, size: 13)
        }
    }

    private var compact: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                summaryIcon(size: min(23, notch.height))
                if notch.hasNotch {
                    let count = model.waiting > 0 ? model.waiting : model.working
                    if count > 0 {
                        Text("\(count)").font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(model.waiting > 0 ? AgentStatus.waiting.color : .white)
                            .contentTransition(.numericText())
                    } else {
                        Image(systemName: model.overall.glyph).font(.system(size: 10))
                            .foregroundStyle(model.overall.color)
                    }
                } else {
                    Text(model.summary).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.waiting > 0 ? AgentStatus.waiting.color : .white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.trailing, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if notch.hasNotch { Color.clear.frame(width: notch.width) }
            else { Capsule().fill(.white.opacity(0.17)).frame(width: 1, height: 12) }
            HStack(spacing: notch.hasNotch ? 7 : 9) {
                ForEach(model.rows) { row in
                    LiveLogo(row: row, size: notch.hasNotch ? 15 : 17)
                        .opacity(row.status == .idle || row.status == .offline ? 0.48 : 1)
                        .overlay(alignment: .bottomTrailing) {
                            if row.status == .waiting || row.status == .failed || row.status == .done {
                                Circle().fill(row.status.color).frame(width: 5, height: 5)
                                    .overlay(Circle().stroke(.black, lineWidth: 1))
                                    .offset(x: 2, y: 1)
                            }
                        }
                }
            }.frame(maxWidth: notch.hasNotch ? .infinity : 77, alignment: .trailing)
        }
        .padding(.leading, notch.hasNotch ? 22 : 13)
        .padding(.trailing, notch.hasNotch ? 20 : 15)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.rows.map { "\($0.agent.name) \($0.status.rawValue)" }.joined(separator: "，"))
        .accessibilityAction { model.togglePin() }
    }

    private func banner(_ alert: Alert) -> some View {
        VStack(spacing: 0) {
            if notch.hasNotch { compact.frame(height: notch.height) }
            HStack(spacing: 9) {
                AgentLogo(agent: alert.agent, size: 22)
                Text(alert.agent.name).font(.system(size: 14, weight: .semibold))
                Spacer()
                Label(alert.text, systemImage: alert.status.glyph)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(alert.status.color)
                    .lineLimit(1).minimumScaleFactor(0.78)
            }
            .padding(.horizontal, notch.hasNotch ? 25 : 19)
            .frame(maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.setExpanded(true) }
    }

    private func decisionBody(_ item: Decision) -> some View {
        let amber = AgentStatus.waiting.color
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                Text("等你确认")
                Spacer()
                Text(item.demo ? "演示" : (model.pending.count > 1 ? "\(model.pending.count) 项待办" : item.destination))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(white: 0.70))
            }
            .foregroundStyle(amber)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 6)
            .frame(height: notch.headerHeight)
            HStack(spacing: 13) {
                AgentLogo(agent: item.agent, size: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.agent.name).font(.system(size: 15, weight: .semibold))
                    Text(item.kind.rawValue)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(white: 0.83)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15)
            .frame(height: 64)
            .background(amber.opacity(0.10), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(amber.opacity(0.21), lineWidth: 1))
            HStack(spacing: 10) {
                Button { model.later(item) } label: {
                    Text(item.demo ? "关闭预览" : "5 分钟后提醒")
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(.white.opacity(0.11), in: Capsule())
                }
                Button { model.confirmInApp(item) } label: {
                    HStack(spacing: 5) {
                        Text(item.demo ? "知道了" : "去确认")
                        if !item.demo { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .foregroundStyle(.black).background(amber, in: Capsule())
                }
                .help(item.demo ? "关闭预览" : "打开\(item.destination)处理，不会自动同意")
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .padding(.top, 12)
        }
        .padding(.horizontal, notch.hasNotch ? 24 : 16)
    }

    private var expandedBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                summaryIcon(size: 26)
                Text(notch.hasNotch ? model.summary : "Agent Island")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.82)
                    .help("按住标题栏左右拖动")
                Spacer()
                control(model.sound ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        model.sound ? "关闭提示音" : "开启提示音", action: model.toggleSound)
                control(model.pinned ? "pin.fill" : "pin", model.pinned ? "取消固定" : "固定展开",
                        active: model.pinned, action: model.togglePin)
                control("chevron.up", "收起", action: model.close)
            }
            .padding(.horizontal, notch.hasNotch ? 23 : 19)
            .frame(height: notch.headerHeight)
            VStack(spacing: 6) {
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    let card = AgentCard(row: row, alert: model.banner?.agent == row.agent ? model.banner : nil) {
                        model.open(row)
                    }
                    if model.previewing || reduce { card }
                    else { card.staggeredEntrance(index: index) }
                }
            }
            .padding(.horizontal, notch.hasNotch ? 24 : 14)
        }
    }

    private func control(_ symbol: String, _ title: String, active: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? AgentStatus.working.color : Color(white: 0.73))
                .frame(width: 23, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}

private struct AgentCard: View {
    let row: Row
    let alert: Alert?
    let open: () -> Void
    @State private var hover = false

    private var status: AgentStatus { alert?.status ?? row.status }
    private var tint: Color { status.color }
    private var active: Bool { status.isActive || status.alerts || status == .unavailable }

    private func detail(_ now: Date) -> String {
        if let alert, alert.status != row.status { return "当前" + row.status.rawValue }
        if row.working + row.waiting > 1 {
            var counts = [String]()
            if row.working > 0 { counts.append("\(row.working) 个工作中") }
            if row.waiting > 0 { counts.append("\(row.waiting) 个待确认") }
            return counts.joined(separator: " · ")
        }
        switch row.status {
        case .idle: return row.agent.source
        case .offline: return "未找到本地记录"
        case .unavailable: return "无法读取状态，将自动重试"
        case .waiting: return "请回到应用查看"
        case .working:
            let activity = row.activity.isEmpty ? "处理任务" : row.activity
            guard let start = row.started else { return activity }
            let seconds = max(0, Int(now.timeIntervalSince(start)))
            return activity + " · " + String(format: "%02d:%02d", seconds / 60, seconds % 60)
        default:
            guard let end = row.date else { return row.agent.source }
            let ago = Int(now.timeIntervalSince(end))
            let relative = ago < 60 ? "刚刚" : "\(ago / 60) 分钟前"
            guard let start = row.started, start < end else { return relative }
            let sec = Int(end.timeIntervalSince(start))
            let duration = sec < 60 ? "\(sec) 秒" : "\(sec / 60) 分 \(sec % 60) 秒"
            return "\(relative) · 用时 \(duration)"
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                LiveLogo(row: row, size: 26).frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.agent.name).font(.system(size: 14.5, weight: .semibold))
                    TimelineView(.periodic(from: .now, by: row.status.isActive ? 1 : 15)) { clock in
                        Text(detail(clock.date))
                            .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Color(white: 0.64)).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                Spacer(minLength: 1)
                HStack(spacing: 5) {
                    if status == .working {
                        WorkIndicator(style: .bars, size: 13)
                    } else { Image(systemName: status.glyph) }
                    Text(alert?.text ?? status.rawValue)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(tint.opacity(active ? 0.11 : 0.06), in: Capsule())
                if hover {
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.67))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 61)
            .background {
                let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
                shape.fill(Color(white: hover ? 0.15 : 0.095))
                    .overlay(shape.fill(LinearGradient(colors: [tint.opacity(active ? 0.09 : 0), .clear],
                                                       startPoint: .leading, endPoint: .trailing)))
                    .overlay(shape.stroke(active ? tint.opacity(0.16) : .white.opacity(0.045), lineWidth: 1))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { value in withAnimation(.easeOut(duration: 0.15)) { hover = value } }
        .help(row.status == .waiting ? "查看待确认项" : (row.terminal || row.agent != .codex ? "切换到终端" : "切换到 Codex"))
    }
}

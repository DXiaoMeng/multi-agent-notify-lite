import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct Render {
    @MainActor static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        precondition(LuluAvatar.portrait != nil, "露露头像资源未载入")
        let model = IslandModel()
        model.previewing = true
        model.sound = false
        if CommandLine.arguments.contains("--motion") {
            try motion(output, model: model)
            return
        }
        let now = Date()
        model.rows = [
            Row(agent: .agy, status: .working, date: now, started: now.addingTimeInterval(-83),
                activity: "处理任务", working: 1, terminal: true),
            Row(agent: .claude, status: .waiting, date: now, waiting: 1, terminal: true),
            Row(agent: .codex, status: .done, date: now.addingTimeInterval(-62), started: now.addingTimeInterval(-170))
        ]
        if CommandLine.arguments.contains("--positions") {
            let screen = CGRect(x: 0, y: 0, width: 720, height: 900)
            let floating = NotchMetrics(width: 0, height: 34, hasNotch: false)
            for (name, fraction) in [("left", 0.0), ("right", 1.0), ("custom", 0.73)] {
                model.position = IslandPosition(fraction)
                for state in ["compact", "expanded", "banner"] {
                    model.expanded = state == "expanded"
                    model.banner = state == "banner" ? Alert(agent: .codex, status: .done) : nil
                    let height: CGFloat = model.expanded ? 300 : 78
                    let view = IslandView(model: model, notch: floating)
                        .frame(width: NotchPanel.panelSize.width, height: NotchPanel.panelSize.height)
                        .offset(x: model.position.windowCenter(in: screen) - screen.midX, y: 8)
                        .frame(width: screen.width, height: height, alignment: .top)
                        .background(Color(red: 0.57, green: 0.62, blue: 0.72))
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    let rep = NSBitmapImageRep(cgImage: renderer.cgImage!)
                    let file = output.appendingPathComponent(name + "-" + state + ".png")
                    try rep.representation(using: .png, properties: [:])!.write(to: file)
                }
            }
            return
        }
        for hasNotch in [true, false] {
            let notch = NotchMetrics(width: hasNotch ? 185 : 0, height: hasNotch ? 37 : 34, hasNotch: hasNotch)
            for state in ["compact", "expanded", "banner", "idle", "resting", "working", "parallel", "mixed", "all", "decision", "queue"] {
                model.expanded = ["expanded", "idle", "parallel"].contains(state)
                model.banner = state == "banner" ? Alert(agent: .codex, status: .done) : nil
                let original = model.rows
                if state == "idle" || state == "resting" { model.rows = Agent.allCases.map { Row(agent: $0) } }
                if ["working", "parallel", "mixed", "all"].contains(state) {
                    model.rows = Agent.allCases.map { tool in
                        if state == "working" && tool != .codex { return Row(agent: tool) }
                        let waiting = state == "mixed" && tool == .codex
                        return Row(agent: tool, status: waiting ? .waiting : .working, date: now,
                                   started: now.addingTimeInterval(-83), working: 1, waiting: waiting ? 1 : 0)
                    }
                }
                if state == "decision" || state == "queue" {
                    let first = Decision(id: "one", agent: .codex, kind: .command, date: now, threadID: UUID())
                    let second = Decision(id: "two", agent: .claude, kind: .plan, date: now, terminal: true)
                    model.muted = false
                    model.accept(Snapshot(rows: model.rows, alerts: [], decisions: state == "queue" ? [second,first] : [first]))
                }
                let height: CGFloat = model.decision != nil ? 224 : (model.expanded ? 310 : (model.banner != nil ? 124 : 90))
                let view = IslandView(model: model, notch: notch, previewPose: .still)
                    .padding(.top, hasNotch ? 0 : 12)
                    .frame(width: 500, height: height)
                    .background(LinearGradient(colors: [Color(red: 0.28, green: 0.34, blue: 0.52),
                                                       Color(red: 0.65, green: 0.68, blue: 0.81)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage else { fatalError("Cannot render") }
                let rep = NSBitmapImageRep(cgImage: image)
                let name = (hasNotch ? "notch" : "pill") + "-" + state + ".png"
                try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
                if model.decision != nil { model.accept(Snapshot(rows: original, alerts: [])) }
                model.rows = original
            }
        }
    }

    @MainActor private static func motion(_ output: URL, model: IslandModel) throws {
        let metrics = NotchMetrics(width: 0, height: 34, hasNotch: false)
        let states: [LuluPose] = [.still, .sample(0.89, waiting: false),
                                  .sample(0.96, waiting: false), .sample(3.6, waiting: false)]
        let strip = HStack(spacing: 2) {
            ForEach(states.indices, id: \.self) { index in
                LuluAvatar(size: 110, waiting: false, previewPose: states[index])
            }
        }.background(.black)
        let preview = ImageRenderer(content: strip)
        preview.scale = 2
        let rep = NSBitmapImageRep(cgImage: preview.cgImage!)
        try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("lulu-poses.png"))

        let url = output.appendingPathComponent("lulu-motion.gif")
        let frames = Int(LuluPose.cycle * 20)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil)!
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<frames {
            autoreleasepool {
                let view = IslandView(model: model, notch: metrics, previewPose: .sample(Double(i) / 20, waiting: false))
                    .padding(.top, 10)
                    .frame(width: 236, height: 54)
                    .background(Color(red: 0.48, green: 0.54, blue: 0.68))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]]
                CGImageDestinationAddImage(dest, renderer.cgImage!, props as CFDictionary)
            }
        }
        precondition(CGImageDestinationFinalize(dest))
    }
}

// Adapted from Agents Island by Mustafa Halabi and Mohammad Hammoud.
// https://github.com/mustafahalabi/agents-island · MIT, see Resources/AgentsIsland-LICENSE.txt.
import AppKit
import SwiftUI

/// Physical notch (or fallback pill) dimensions for the target screen.
struct NotchMetrics: Equatable {
    let width: CGFloat
    let height: CGFloat
    let hasNotch: Bool

    static func detect(on screen: NSScreen) -> NotchMetrics {
        let inset = screen.safeAreaInsets.top
        if inset > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return NotchMetrics(width: max(80, width), height: max(20, inset), hasNotch: true)
        }
        // No notch (external display / older Mac): draw a compact floating pill.
        return NotchMetrics(width: 0, height: 34, hasNotch: false)
    }
}


extension NotchMetrics {
    var panelWidth: CGFloat { max(386, width + 212) }
    var compactWidth: CGFloat { hasNotch ? width + 170 : 204 }
    var headerHeight: CGFloat { hasNotch ? max(42, height + 9) : 46 }
    var expandedHeight: CGFloat { headerHeight + 3 * 61 + 2 * 6 + 15 }
    var decisionHeight: CGFloat { headerHeight + 64 + 12 + 34 + 16 }
    var bannerWidth: CGFloat { hasNotch ? max(318, compactWidth) : 272 }
    var bannerHeight: CGFloat { hasNotch ? height + 48 : 52 }
}

/// Borderless, non-activating panel that moves along the top of the screen.
/// The window itself is large and transparent; the island draws inside it.
final class NotchPanel: NSPanel {
    static let panelSize = NSSize(width: 520, height: 340)
    private let model: IslandModel
    private var tracking: Timer?
    private var inside = false
    private var drag: IslandDrag?
    private var targetScreen: NSScreen?
    private var metrics = NotchMetrics(width: 0, height: 34, hasNotch: false)

    init(model: IslandModel) {
        self.model = model
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        // The system draws the shadow outside the clickable pixels. Keeping
        // those pixels clear lets clicks through to the underlying application.
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        model.position = .load()
        reposition()
        // Only hover intent is sampled. Mouse-down and drag events do not wait
        // for the next timer tick.
        let timer = Timer(timeInterval: 0.085, repeats: true) { [weak self] _ in self?.track() }
        timer.tolerance = 0.018
        RunLoop.main.add(timer, forMode: .common)
        tracking = timer
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Allow the top edge of the panel to enter the menu bar on a notched Mac.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        targetScreen = screen
        drag = nil
        place(model.position)
    }

    func restoreCenter() {
        drag = nil
        place(.centered)
        model.position.save()
    }

    private func place(_ position: IslandPosition) {
        guard let screen = targetScreen else { return }
        // Only the centered layout wraps the physical camera. A moved pill
        // stays on the single horizontal track below the menu bar.
        let next = position == .centered && drag?.moved != true
            ? NotchMetrics.detect(on: screen)
            : NotchMetrics(width: 0, height: 34, hasNotch: false)
        if contentView as? NSHostingView<IslandView> == nil || metrics != next {
            metrics = next
            let host = NSHostingView(rootView: IslandView(model: model, notch: metrics))
            host.sizingOptions = []
            contentView = host
        }
        if model.position != position { model.position = position }
        let visible = screen.visibleFrame
        let center = metrics.hasNotch ? screen.frame.midX : position.windowCenter(in: visible)
        let top = metrics.hasNotch ? screen.frame.maxY
            : min(visible.maxY, screen.frame.maxY - screen.safeAreaInsets.top) - 6
        setFrameOrigin(NSPoint(x: center - Self.panelSize.width / 2, y: top - Self.panelSize.height))
    }

    private var islandRect: NSRect {
        let banner = model.banner != nil
        let width = model.decision != nil || model.expanded ? metrics.panelWidth : (banner ? metrics.bannerWidth : metrics.compactWidth)
        let height = model.decision != nil ? metrics.decisionHeight :
            (model.expanded ? metrics.expandedHeight : (banner ? metrics.bannerHeight : metrics.height))
        let center = frame.midX + model.position.offset(for: width)
        return NSRect(x: center - width / 2, y: frame.maxY - height, width: width, height: height)
    }

    private func dragTarget(at point: CGPoint) -> IslandDrag.Target? {
        let rect = islandRect
        guard rect.contains(point) else { return nil }
        if model.decision != nil { return point.y >= rect.maxY - metrics.headerHeight ? .title : nil }
        if !model.expanded { return model.banner == nil ? .pill : .banner }
        // Preserve native button handling for the sound, pin and close controls,
        // as well as every agent row below the header.
        guard point.y >= rect.maxY - metrics.headerHeight,
              point.x < rect.maxX - (metrics.hasNotch ? 102 : 98) else { return nil }
        return .title
    }

    // Each mouse event has its own screen position. Sampling the current cursor
    // while the window moves can use a newer point than the event being handled.
    private func pointer(_ event: NSEvent) -> CGPoint {
        event.cgEvent?.unflippedLocation ?? convertPoint(toScreen: event.locationInWindow)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let point = convertPoint(toScreen: event.locationInWindow)
            guard let target = dragTarget(at: point), let screen = targetScreen else { break }
            model.cancelPendingHover()
            let floating = NotchMetrics(width: 0, height: 34, hasNotch: false)
            let width = target == .title ? floating.panelWidth :
                (target == .banner ? floating.bannerWidth : floating.compactWidth)
            drag = IslandDrag(target: target, start: pointer(event), initial: model.position,
                              bounds: screen.visibleFrame, width: width)
            return
        case .leftMouseDragged, .leftMouseUp:
            guard var gesture = drag else { break }
            let point = pointer(event)
            let position = gesture.update(to: point)
            let finished = event.type == .leftMouseUp
            drag = finished ? nil : gesture
            if let position { place(position) }
            if finished {
                if gesture.moved { model.position.save() }
                else if gesture.isClick(at: point) {
                    switch gesture.target {
                    case .pill: model.togglePin()
                    case .banner: model.setExpanded(true)
                    case .title: break
                    }
                }
                track()
            }
            return
        default: break
        }
        super.sendEvent(event)
    }

    private func track() {
        guard isVisible, drag == nil else { return }
        let rect = islandRect
        let point = NSEvent.mouseLocation
        let nowInside = abs(point.x - rect.midX) < rect.width / 2 - (metrics.hasNotch ? 8 : 0)
            && point.y >= rect.minY && point.y <= rect.maxY
        if nowInside != inside {
            inside = nowInside
            model.handleHover(inside)
        }
    }
}

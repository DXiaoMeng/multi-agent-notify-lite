import Foundation

// The saved fraction measures progress along the available horizontal travel.
// At the endpoints, the compact pill, banner and full panel share the same edge.
struct IslandPosition: Equatable {
    private static let key = "islandHorizontalPosition"
    static let centered = IslandPosition(0.5)
    static let margin: CGFloat = 6
    static let referenceWidth: CGFloat = 424
    let fraction: CGFloat

    init(_ value: CGFloat) {
        fraction = value.isFinite ? min(1, max(0, value)) : 0.5
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let number = defaults.object(forKey: key) as? NSNumber else { return .centered }
        return Self(CGFloat(number.doubleValue))
    }

    func save(to defaults: UserDefaults = .standard) {
        if self == .centered { defaults.removeObject(forKey: Self.key) }
        else { defaults.set(Double(fraction), forKey: Self.key) }
    }

    static func travel(in bounds: CGRect, width: CGFloat) -> CGFloat {
        max(0, bounds.width - width - 2 * margin)
    }

    // The actual panel has extra transparent room for animation and shadows.
    func windowCenter(in bounds: CGRect) -> CGFloat {
        bounds.midX + (fraction - 0.5) * Self.travel(in: bounds, width: Self.referenceWidth)
    }

    func offset(for width: CGFloat) -> CGFloat {
        (fraction - 0.5) * (Self.referenceWidth - width)
    }
}

struct IslandDrag {
    enum Target { case pill, banner, title }
    let target: Target
    let start: CGPoint
    let initial: IslandPosition
    let travel: CGFloat
    private(set) var moved = false

    init(target: Target, start: CGPoint, initial: IslandPosition, bounds: CGRect, width: CGFloat) {
        self.target = target
        self.start = start
        self.initial = initial
        self.travel = IslandPosition.travel(in: bounds, width: width)
    }

    // Use absolute screen coordinates so moving the window never feeds back
    // into the pointer delta. Vertical movement alone cannot reposition it.
    mutating func update(to point: CGPoint) -> IslandPosition? {
        let dx = point.x - start.x
        guard travel > 0, moved || abs(dx) >= 4 else { return nil }
        moved = true
        return IslandPosition(initial.fraction + dx / travel)
    }

    func isClick(at point: CGPoint) -> Bool {
        !moved && abs(point.x - start.x) < 4 && abs(point.y - start.y) < 4
    }
}

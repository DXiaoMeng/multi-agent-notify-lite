import Foundation

// Landmark coordinates in the original 1254 px portrait, with the origin at top left.
enum LuluArtwork {
    static let side: CGFloat = 1254
    // Leave room for the ears and antlers even at maximum tilt.
    static let fit: CGFloat = 0.93
    static let center = CGPoint(x: 627, y: 654)
    static let eyes = [CGPoint(x: 462, y: 756), CGPoint(x: 791, y: 756)]
    static let levelDegrees = atan2(eyes[0].y - eyes[1].y, eyes[1].x - eyes[0].x) * 180 / .pi
}

struct LuluPose: Equatable {
    let tilt: Double
    let blink: Double
    static let still = LuluPose(tilt: 0, blink: 0)
    static let cycle = 9.6

    // The compact and expanded views share one clock. A hover never restarts a blink.
    static func sample(_ seconds: TimeInterval, waiting: Bool) -> Self {
        let t = seconds.truncatingRemainder(dividingBy: cycle)
        let angle = sin(4 * .pi * t / cycle) * (waiting ? 8.5 : 6.5)
        // Fast downstroke, a fully closed frame, then a slightly slower recovery.
        // The middle pair is a double blink.
        for start in [0.85, 4.05, 4.44, 7.32] {
            let dt = t - start
            if dt >= 0 && dt < 0.25 {
                return Self(tilt: angle, blink: min(1, dt / 0.07, (0.25 - dt) / 0.11))
            }
        }
        return Self(tilt: angle, blink: 0)
    }
}

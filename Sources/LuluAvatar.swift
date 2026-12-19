import SwiftUI
import ImageIO

struct LuluAvatar: View {
    let size: CGFloat
    let waiting: Bool
    var previewPose: LuluPose? = nil
    @Environment(\.accessibilityReduceMotion) private var reduce

    // Decode once at menu-bar scale, keeping the original transparent PNG for the app icon.
    static let portrait: CGImage? = {
        guard let url = Bundle.main.url(forResource: "lulu", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }()

    var body: some View {
        Group {
            if let image = Self.portrait {
                if let pose = previewPose {
                    face(image, pose: pose)
                } else if reduce {
                    face(image, pose: .still)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 20)) { clock in
                        face(image, pose: .sample(clock.date.timeIntervalSinceReferenceDate, waiting: waiting))
                    }
                }
            } else {
                Image(systemName: "pawprint.fill")
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func face(_ image: CGImage, pose: LuluPose) -> some View {
        Canvas { context, bounds in
            let scale = bounds.width * LuluArtwork.fit / LuluArtwork.side
            context.translateBy(x: bounds.width / 2, y: bounds.height / 2)
            context.rotate(by: .degrees(LuluArtwork.levelDegrees + pose.tilt))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -LuluArtwork.center.x, y: -LuluArtwork.center.y)
            let frame = CGRect(x: 0, y: 0, width: LuluArtwork.side, height: LuluArtwork.side)
            context.draw(Image(decorative: image, scale: 1).interpolation(.high), in: frame)
            if pose.blink > 0 {
                for eye in LuluArtwork.eyes {
                    drawLids(in: context, at: eye, closed: pose.blink)
                }
            }
        }
    }

    // A pair of moving lids covers the eye and its catchlight, leaving the
    // brows, curled cheeks, nose and silhouette untouched.
    private func drawLids(in context: GraphicsContext, at eye: CGPoint, closed: CGFloat) {
        var layer = context
        layer.translateBy(x: eye.x, y: eye.y)
        layer.rotate(by: .degrees(-LuluArtwork.levelDegrees))
        layer.clip(to: Path(roundedRect: CGRect(x: -79, y: -86, width: 158, height: 175), cornerRadius: 51))
        let top = -105 + 110 * closed
        let bottom = 98 - 93 * closed
        let fur = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color(red: 0.98, green: 0.48, blue: 0.33),
                              Color(red: 1, green: 0.84, blue: 0.67)]),
            startPoint: CGPoint(x: 0, y: -84), endPoint: CGPoint(x: 0, y: 85))
        var lid = Path()
        lid.move(to: CGPoint(x: -90, y: top - 14))
        lid.addQuadCurve(to: CGPoint(x: 90, y: top - 14), control: CGPoint(x: 0, y: top + 35))
        var upper = lid
        upper.addLine(to: CGPoint(x: 90, y: -120))
        upper.addLine(to: CGPoint(x: -90, y: -120))
        layer.fill(upper, with: fur)
        layer.fill(Path(CGRect(x: -90, y: bottom, width: 180, height: 100)), with: fur)
        layer.stroke(lid, with: .color(Color(red: 0.19, green: 0.09, blue: 0.06)), lineWidth: 32)
    }
}

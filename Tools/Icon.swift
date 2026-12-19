import AppKit

@main struct Icon {
    static func main() throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let portraitURL = URL(fileURLWithPath: CommandLine.arguments[2])
        guard let portrait = NSImage(contentsOf: portraitURL) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let n = size * scale
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                        bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                let g = NSGraphicsContext(bitmapImageRep: rep)!
                NSGraphicsContext.current = g
                g.cgContext.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
                let bg = NSBezierPath(roundedRect: NSRect(x: 84, y: 84, width: 856, height: 856), xRadius: 200, yRadius: 200)
                NSGradient(colors: [NSColor(srgbRed: 0.12, green: 0.20, blue: 0.3, alpha: 1), .black])!.draw(in: bg, angle: -90)
                NSColor.white.withAlphaComponent(0.24).setStroke()
                bg.lineWidth = 5
                bg.stroke()
                g.imageInterpolation = .high
                // AppKit's icon canvas uses a bottom-left origin.
                let portraitScale = 770 * LuluArtwork.fit / LuluArtwork.side
                g.cgContext.translateBy(x: 512, y: 512)
                g.cgContext.rotate(by: -LuluArtwork.levelDegrees * .pi / 180)
                g.cgContext.scaleBy(x: portraitScale, y: portraitScale)
                portrait.draw(in: NSRect(x: -LuluArtwork.center.x, y: LuluArtwork.center.y - LuluArtwork.side,
                                         width: LuluArtwork.side, height: LuluArtwork.side),
                              from: .zero, operation: .sourceOver, fraction: 1)
                NSGraphicsContext.restoreGraphicsState()
                let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try rep.representation(using: .png, properties: [:])!.write(to: path.appendingPathComponent(name))
            }
        }
    }
}

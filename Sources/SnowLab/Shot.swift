import CoreGraphics
import Foundation
import SnowCore
import SnowRender

@MainActor
enum Shot {
    // Desktop points, fixed throughout. Keep the entire screen in the simulation.
    static let crop = CGRect(x: 570, y: 87, width: 204, height: 189)

    static func render(_ canvas: CGContext, _ directory: URL, stream: FileHandle?) throws {
        let engine = SnowEngine(screen: Scene.canvas, seed: Scene.seed)
        let provider = MockWindowProvider()
        let dt = 1 / Double(Scene.fps)
        func global(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: Scene.screen.minX + x, y: Scene.screen.minY + y)
        }
        let upper = SnowWindow(id: 1, frame: CGRect(origin: global(582, 137),
                                                    size: CGSize(width: 840, height: 740)))
        let lower = SnowWindow(id: 4, frame: CGRect(origin: global(26, 231),
                                                    size: CGSize(width: 736, height: 612)))
        provider.customWindows = [upper]
        let initial = provider.snapshot(for: Scene.screen)
        for _ in 0..<(60 * Scene.fps) {
            _ = engine.step(dt: dt, snapshot: initial, cursor: nil, density: .fine)
        }

        // The lower document opens at frame zero. Only the upper one has had a minute to settle.
        provider.customWindows = [lower, upper]
        let snapshot = provider.snapshot(for: Scene.screen)
        let background = try makeBitmap(for: crop)
        for context in [canvas, background] {
            context.translateBy(x: -crop.minX, y: -crop.minY)
        }
        Desktop(context: background, light: false).draw(windows: snapshot.windows, fullscreen: false)
        let bytes = canvas.height * canvas.bytesPerRow
        let keys: Set<Int> = [36, 48, 59, 66, 69, 74, 120]
        for tick in 0..<(6 * Scene.fps) {
            try autoreleasepool {
                // A single arc crossing the upper edge. The pointer exits above the crop.
                let u = (Double(tick) * dt - 2) / 0.5
                let cursor = abs(u) <= 1 ? global(702 + 66 * u, 136 - 90 * u * u) : nil
                let frame = engine.step(dt: dt, snapshot: snapshot, cursor: cursor, density: .fine)
                guard stream != nil || keys.contains(tick) else { return }

                memcpy(canvas.data!, background.data!, bytes)
                canvas.saveGState()
                canvas.translateBy(x: 0, y: Scene.menuHeight)
                SnowPainter.draw(frame, in: canvas, screen: Scene.canvas, opacity: Scene.opacity)
                canvas.restoreGState()
                if let cursor { Desktop(context: canvas, light: false).drawCursor(cursor) }
                if keys.contains(tick) {
                    let file = directory.appendingPathComponent(String(format: "shot-%03d.png", tick))
                    try Demo.savePNG(canvas, to: file)
                    print(file.path)
                }
                if let stream {
                    try stream.write(contentsOf: Data(bytesNoCopy: canvas.data!, count: bytes, deallocator: .none))
                }
            }
        }
    }
}

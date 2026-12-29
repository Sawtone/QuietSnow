import Foundation
import SnowCore

// Use a secondary screen so an accidental mixing of local and Quartz coordinates shows up.
enum Scene {
    static let screen = CGRect(x: -1440, y: 80, width: 1440, height: 900)
    static let menuHeight: CGFloat = 29
    static let canvas = screen.divided(atDistance: menuHeight, from: .minYEdge).remainder
    static let scale = 2
    static let fps = 24
    static let opacity: CGFloat = 0.8
    static let seed: UInt64 = 0x51_4e_4f_57
    static let reader = CGRect(x: 368, y: 137, width: 704, height: 612)

    static func local(_ frame: CGRect) -> CGRect {
        frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
    }

    static func ease(_ value: Double) -> Double {
        let u = min(1, max(0, value))
        return u * u * (3 - 2 * u)
    }
}

@MainActor
final class MockWindowProvider: WindowProvider {
    var drag: CGFloat = 0
    var fullscreen = false
    var editorInFront = false
    var customWindows: [SnowWindow]?

    func snapshot(for screen: CGRect) -> WindowSnapshot {
        if let customWindows { return WindowSnapshot(windows: customWindows, fullscreen: false) }
        if fullscreen {
            return WindowSnapshot(windows: [SnowWindow(id: 1, frame: screen)], fullscreen: true)
        }
        let frames = [
            Scene.reader.offsetBy(dx: drag, dy: 0),
            CGRect(x: 75, y: 238, width: 736, height: 549),
            CGRect(x: 817, y: 292, width: 551, height: 424)
        ]
        var windows = frames.enumerated().map { index, rect in
            SnowWindow(id: UInt32(index + 1), frame: rect.offsetBy(dx: screen.minX, dy: screen.minY))
        }
        if editorInFront { windows.swapAt(0, 1) }
        return WindowSnapshot(windows: windows, fullscreen: false)
    }
}

// One sweep, grip, drag and release. Alternate direction in the benchmark so the
// window never teleports between cycles. Both screen and cursor are global points.
struct Gesture {
    let offset: CGFloat
    let cursor: CGPoint?
    let dragging: Bool

    init(time t: Double, screen: CGRect, returning: Bool = false) {
        // 0.3 s acceleration, 1.2 s uniform motion, then stop without easing.
        let u = min(1.5, max(0, t - 3))
        let dx = 160 * (u < 0.3 ? u * u / 0.6 : u - 0.15)
        offset = returning ? 216 - dx : dx
        dragging = (3..<4.8).contains(t)
        let edge = Scene.reader.offsetBy(dx: screen.minX + offset, dy: screen.minY)
        switch t {
        case 0..<1:
            let progress = Scene.ease(t)
            cursor = CGPoint(x: edge.minX + 95 + 105 * progress, y: edge.minY + 185 * (1 - progress))
        case 1..<2:
            cursor = CGPoint(x: edge.minX + 200 + 180 * Scene.ease(t - 1), y: edge.minY - 1)
        case 2..<5.5:
            let grip = Scene.ease((t - 2) * 1.5)
            let release = Scene.ease((t - 4.8) / 0.7)
            cursor = CGPoint(x: edge.minX + 380 + 95 * grip - 50 * release,
                             y: edge.minY - 1 + 23 * grip + 108 * release)
        default:
            cursor = nil
        }
    }
}

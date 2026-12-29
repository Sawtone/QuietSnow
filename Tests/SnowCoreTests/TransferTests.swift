import CoreGraphics
import XCTest
@testable import SnowCore

final class TransferTests: XCTestCase {
    private let screen = CGRect(x: -1440, y: 109, width: 1440, height: 871)
    private let upper = SnowWindow(id: 1, frame: CGRect(x: -1018, y: 217, width: 840, height: 612))
    private let lower = SnowWindow(id: 4, frame: CGRect(x: -981, y: 311, width: 840, height: 612))

    func testDraggedWindowCollapseSettlesOnLowerWindow() throws {
        let engine = SnowEngine(screen: screen, seed: 0x514e4f57, enableFloor: true)
        let initial = WindowSnapshot(windows: [upper], fullscreen: false)
        for _ in 0..<120 { _ = engine.step(dt: 0.1, snapshot: initial) }

        let shifted = SnowWindow(id: upper.id, frame: upper.frame.offsetBy(dx: 120, dy: 0))
        let scene = WindowSnapshot(windows: [lower, shifted], fullscreen: false)
        var frame = engine.step(dt: 1.0 / 24, snapshot: scene)
        for _ in 0..<60 {
            frame = engine.step(dt: 1.0 / 24, snapshot: scene)
        }
        let caught = frame.frost.first { $0.baseY == 311 }
        XCTAssertNotNil(caught)
    }

    func testPauseCancelsInFlightGravityFragments() {
        let engine = SnowEngine(screen: screen, seed: 77, enableFloor: true)
        let initial = WindowSnapshot(windows: [upper], fullscreen: false)
        for _ in 0..<120 { _ = engine.step(dt: 0.1, snapshot: initial) }
        let shifted = SnowWindow(id: upper.id, frame: upper.frame.offsetBy(dx: 80, dy: 30))
        let falling = engine.step(dt: 1.0 / 24, snapshot: WindowSnapshot(windows: [shifted], fullscreen: false))
        XCTAssertGreaterThan(falling.particles.count, 5)
        let paused = engine.step(dt: 1.0, snapshot: WindowSnapshot(windows: [], fullscreen: true))
        XCTAssertTrue(paused.particles.isEmpty)
    }
}

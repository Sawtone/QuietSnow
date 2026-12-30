import CoreGraphics
import XCTest
import SnowCore

final class SnowEngineTests: XCTestCase {
    private let screen = CGRect(x: -1440, y: 80, width: 1440, height: 900)
    private let reader = SnowWindow(id: 1, frame: CGRect(x: -1100, y: 220, width: 710, height: 500))

    private func run(_ engine: SnowEngine, _ windows: [SnowWindow], seconds: Int = 8,
                     fps: Int = 30, density: Density = .fine) -> SnowFrame {
        let snapshot = WindowSnapshot(windows: windows, fullscreen: false)
        var frame = SnowFrame(particles: [], frost: [])
        for _ in 0..<(seconds * fps) {
            frame = engine.step(dt: 1 / Double(fps), snapshot: snapshot, cursor: nil, density: density)
        }
        return frame
    }

    private func sample(_ engine: SnowEngine, _ windows: [SnowWindow],
                        dt: Double = 0, cursor: CGPoint? = nil, fullscreen: Bool = false) -> SnowFrame {
        engine.step(dt: dt, snapshot: WindowSnapshot(windows: windows, fullscreen: fullscreen), cursor: cursor)
    }

    func testFrameRateDeterminism() {
        let a = run(SnowEngine(screen: screen, seed: 0), [reader])
        XCTAssertFalse(a.frost.isEmpty)
        for fps in [15, 24, 60, 120] {
            let b = run(SnowEngine(screen: screen, seed: 0), [reader], fps: fps)
            XCTAssertEqual(a, b)
        }
    }

    func testFrontToBackMaskIncludesOverlapsAndSuspendedEdges() {
        let engine = SnowEngine(screen: screen, seed: 0, enableFloor: false)
        let original = run(engine, [reader])
        let front = [
            SnowWindow(id: 2, frame: CGRect(x: -900, y: 100, width: 200, height: 320)),
            SnowWindow(id: 3, frame: CGRect(x: -970, y: -25, width: 140, height: 260)),
            SnowWindow(id: 4, frame: CGRect(x: -597.25, y: 130, width: 67.125, height: 89.9)),
            SnowWindow(id: 5, frame: CGRect(x: -650, y: 130, width: 40, height: 85))
        ]
        let covered = sample(engine, front + [reader]).frost.filter { $0.baseY == 220 }
        XCTAssertEqual(covered.map { $0.points.first!.x }, [-1086, -700, -530.125])
        XCTAssertEqual(covered.map { $0.points.last!.x }, [-970, -597.25, -404])
        XCTAssertEqual(sample(engine, [reader] + front).frost, original.frost)
        let whole = SnowWindow(id: 6, frame: screen)
        XCTAssertTrue(sample(engine, [whole, reader]).frost.isEmpty)
    }

    func testSpaceSwitchPreservesAccumulatedWindowSnow() throws {
        let engine = SnowEngine(screen: screen, seed: 42, enableFloor: false)
        let before = try XCTUnwrap(run(engine, [reader], seconds: 10).frost.first)
        let massBefore = before.mass(in: -1050 ... -450)
        XCTAssertGreaterThan(massBefore, 20)

        // Simulate 3-finger Space switch to another Space with a different window
        let otherSpaceWindow = SnowWindow(id: 99, frame: CGRect(x: -900, y: 300, width: 500, height: 300))
        let spaceSwitch = WindowSnapshot(windows: [otherSpaceWindow], fullscreen: false, spaceTransition: true)
        _ = engine.step(dt: 0, snapshot: spaceSwitch)
        _ = run(engine, [otherSpaceWindow], seconds: 4)

        // Swipe back to original Space: reader's accumulated snow must still be intact!
        let returnSwitch = WindowSnapshot(windows: [reader], fullscreen: false, spaceTransition: true)
        let restored = try XCTUnwrap(engine.step(dt: 0, snapshot: returnSwitch).frost.first)
        XCTAssertEqual(restored.mass(in: -1050 ... -450), massBefore, accuracy: 0.01)
    }

    func testMinimizingOrClosingWindowCollapsesSnowImmediatelyByGravity() throws {
        let engine = SnowEngine(screen: screen, seed: 29, enableFloor: true)
        let upper = SnowWindow(id: 1, frame: CGRect(x: -1000, y: 220, width: 600, height: 300))
        let lower = SnowWindow(id: 2, frame: CGRect(x: -880, y: 420, width: 420, height: 300))
        _ = run(engine, [upper, lower], seconds: 14)
        let initialFloor = engine.floorSnowMass

        // Minimize / close upper window on the same Space (spaceTransition == false)
        let afterMinimize = WindowSnapshot(windows: [lower], fullscreen: false, spaceTransition: false)
        let immediate = engine.step(dt: 1.0 / 24, snapshot: afterMinimize, snowing: false)
        // Snow from upper window must immediately collapse into falling gravity fragments!
        XCTAssertGreaterThan(immediate.particles.count, 10)
        XCTAssertFalse(immediate.frost.contains { $0.baseY == 220 })

        // Let fragments cascade down onto lower window & all the way to the bottom floor
        var later = immediate
        for _ in 0..<140 { later = engine.step(dt: 1.0 / 24, snapshot: afterMinimize, snowing: false) }
        XCTAssertTrue(later.frost.contains { $0.baseY == 420 })
        XCTAssertGreaterThan(engine.floorSnowMass, initialFloor)
    }

    func testMinimizeAfterDragStillSpawnsVisibleCollapseCascade() {
        let engine = SnowEngine(screen: screen, seed: 42, enableFloor: true)
        let term = SnowWindow(id: 1, frame: CGRect(x: -900, y: 420, width: 650, height: 320))
        let browser = SnowWindow(id: 2, frame: CGRect(x: -1000, y: 180, width: 720, height: 340))
        _ = run(engine, [term, browser], seconds: 45, density: .light)

        // Drag term across 20 frames first (saturating lots of fragments)
        var curTerm = term
        for step in 1...20 {
            curTerm = SnowWindow(id: 1, frame: term.frame.offsetBy(dx: CGFloat(step) * 5, dy: CGFloat(step) * 3))
            _ = engine.step(dt: 1.0 / 24, snapshot: WindowSnapshot(windows: [curTerm, browser], fullscreen: false), density: .light)
        }

        // Now immediately minimize browser: must STILL spawn bright fragments right below y=180!
        let minimized = engine.step(dt: 1.0 / 18, snapshot: WindowSnapshot(windows: [curTerm], fullscreen: false), density: .light)
        let cascade = minimized.particles.filter { $0.x >= -1000 && $0.x <= -280 && $0.y >= 176 && $0.y <= 215 && $0.opacity >= 0.55 }
        XCTAssertGreaterThan(cascade.count, 30)
    }

    func testFreshWindowDropsNoExcessSnowComparedToMatureWindow() {
        let freshEngine = SnowEngine(screen: screen, seed: 77, enableFloor: false)
        let matureEngine = SnowEngine(screen: screen, seed: 77, enableFloor: false)
        let win = SnowWindow(id: 5, frame: CGRect(x: -1000, y: 200, width: 640, height: 320))

        // Fresh window: only 1 second of snowfall -> barely any visible snow accumulated
        let freshBefore = run(freshEngine, [win], seconds: 1, density: .fine).particles.count
        let freshAfter = freshEngine.step(dt: 1.0 / 24, snapshot: WindowSnapshot(windows: [], fullscreen: false)).particles.count
        let freshFragments = max(0, freshAfter - freshBefore)

        // Mature window: 45 seconds of snowfall -> substantial snow accumulated
        let matureBefore = run(matureEngine, [win], seconds: 45, density: .fine).particles.count
        let matureAfter = matureEngine.step(dt: 1.0 / 24, snapshot: WindowSnapshot(windows: [], fullscreen: false)).particles.count
        let matureFragments = max(0, matureAfter - matureBefore)

        XCTAssertLessThanOrEqual(freshFragments, 6)
        XCTAssertGreaterThan(matureFragments, 40)
        XCTAssertGreaterThan(matureFragments, freshFragments * 8)
    }

    func testNewWindowWarmupSuppressesTransientPopupSnow() {
        let engine = SnowEngine(screen: screen, seed: 91, enableFloor: false, ledgeWarmup: 2.2)
        let popup = SnowWindow(id: 10, frame: CGRect(x: -1000, y: 200, width: 420, height: 280))
        let snap = WindowSnapshot(windows: [popup], fullscreen: false)

        // During the first 2 seconds, a brand-new transient popup must accumulate zero frost
        var early = SnowFrame(particles: [], frost: [])
        for _ in 0..<48 { early = engine.step(dt: 1.0 / 24, snapshot: snap, density: .light) }
        XCTAssertTrue(early.frost.isEmpty)

        // Once the window stays open past warm-up, snow accumulates normally
        var settled = early
        for _ in 0..<180 { settled = engine.step(dt: 1.0 / 24, snapshot: snap, density: .light) }
        XCTAssertEqual(settled.frost.count, 1)
    }

    func testCursorMovementDoesNotDisturbAccumulatedSnow() throws {
        let engine = SnowEngine(screen: screen, seed: 7, enableFloor: false)
        let before = try XCTUnwrap(run(engine, [reader], seconds: 10).frost.first)
        let dt = 1.0 / 30
        _ = sample(engine, [reader], dt: dt, cursor: CGPoint(x: -940, y: 220))
        let after = try XCTUnwrap(sample(engine, [reader], dt: dt, cursor: CGPoint(x: -640, y: 220)).frost.first)
        XCTAssertGreaterThanOrEqual(after.mass(in: -940 ... -640), before.mass(in: -940 ... -640))
    }

    func testWindowDragCollapsesSnowByGravityOntoLowerWindowAndFloor() throws {
        let engine = SnowEngine(screen: screen, seed: 11, enableFloor: true)
        let upper = SnowWindow(id: 1, frame: CGRect(x: -1000, y: 220, width: 600, height: 300))
        let lower = SnowWindow(id: 2, frame: CGRect(x: -1000, y: 420, width: 600, height: 300))
        _ = run(engine, [upper], seconds: 16)
        let initialFloor = engine.floorSnowMass

        // Drag upper window sharply downward/sideways -> snow collapses from old y=220!
        let dragged = SnowWindow(id: 1, frame: CGRect(x: -920, y: 260, width: 600, height: 300))
        let snap = WindowSnapshot(windows: [dragged, lower], fullscreen: false)
        let immediate = engine.step(dt: 1.0 / 24, snapshot: snap)
        // Falling fragments should be spawned immediately
        XCTAssertGreaterThan(immediate.particles.count, 10)

        // Let fragments fall under gravity onto lower window & floor
        var later = immediate
        for _ in 0..<72 { later = engine.step(dt: 1.0 / 24, snapshot: snap) }
        XCTAssertTrue(later.frost.contains { $0.baseY == 420 })
        XCTAssertGreaterThan(engine.floorSnowMass, initialFloor)
    }

    func testFloorSnowAccumulatesAndPetSweepClearsIt() {
        let engine = SnowEngine(screen: screen, seed: 88, enableFloor: true)
        _ = run(engine, [], seconds: 12)
        let before = engine.floorSnowMass
        XCTAssertGreaterThan(before, 20)

        // Sweep across the entire floor width like the snow-clearing pet
        for x in stride(from: screen.minX, through: screen.maxX, by: 24) {
            engine.sweepFloor(at: x, radius: 32, direction: 1)
        }
        XCTAssertLessThan(engine.floorSnowMass, before * 0.25)
    }

    func testScreenSeamsAndRoundedEnds() throws {
        let window = SnowWindow(id: 2, frame: CGRect(x: -301.125, y: 81, width: 600, height: 500))
        let other = screen.offsetBy(dx: screen.width, dy: 0)
        let a = try XCTUnwrap(run(SnowEngine(screen: screen, seed: 42, enableFloor: false), [window]).frost.first)
        let b = try XCTUnwrap(run(SnowEngine(screen: other, seed: 99, frostSeed: 42, enableFloor: false), [window]).frost.first)
        XCTAssertEqual(a.points.first!, CGPoint(x: -287.125, y: 81))
        XCTAssertEqual(b.points.last!, CGPoint(x: 284.875, y: 81))
        XCTAssertEqual(a.points.last!.x, 0)
        XCTAssertEqual(b.points.first!.x, 0)
        XCTAssertEqual(a.points.last!.y, b.points.first!.y, accuracy: 0.0001)
    }

    func testBoundedSceneAndInvalidSamples() {
        let large = CGRect(x: -10_000, y: -400, width: 20_000, height: 5000)
        let engine = SnowEngine(screen: large, seed: .max, enableFloor: false)
        let windows = (1...100).map {
            SnowWindow(id: UInt32($0), frame: CGRect(x: -9000, y: $0 * 40, width: 18_000, height: 20))
        }
        let result = sample(engine, windows, dt: 3600)
        XCTAssertLessThanOrEqual(result.particles.count, 320)
        XCTAssertEqual(result.frost.count, 64)
        XCTAssertTrue(result.frost.allSatisfy { $0.points.count <= 1025 })
    }

    func testPausingSnowfallPreservesAccumulatedFrostWhileFadingFlakes() {
        let engine = SnowEngine(screen: screen, seed: 55)
        let snap = WindowSnapshot(windows: [reader], fullscreen: false)
        var before = SnowFrame(particles: [], frost: [])
        for _ in 0..<480 {
            before = engine.step(dt: 1.0 / 24, snapshot: snap, cursor: nil, density: .light, snowing: true)
        }
        XCTAssertFalse(before.particles.isEmpty)
        XCTAssertGreaterThanOrEqual(before.frost.count, 2) // window + floor

        // Pause snowfall for 2 seconds -> airborne flakes fade away, accumulated snow remains intact!
        var paused = before
        for _ in 0..<48 {
            paused = engine.step(dt: 1.0 / 24, snapshot: snap, cursor: nil, density: .fine, snowing: false)
        }
        XCTAssertTrue(paused.particles.isEmpty)
        XCTAssertEqual(paused.frost.count, before.frost.count)
        XCTAssertGreaterThan(engine.floorSnowMass, 0)
    }
}

private extension FrostStrip {
    func mass(in range: ClosedRange<CGFloat>) -> CGFloat {
        points.reduce(0) { $0 + (range.contains($1.x) ? baseY - $1.y : 0) }
    }
}

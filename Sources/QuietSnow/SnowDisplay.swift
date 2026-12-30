import AppKit
import SnowCore
import SnowRender

/// One clock for all screens. Outside a drag or post-click burst, sample windows
/// every ~0.22s so minimize/close/Mission Control respond briskly while staying lightweight.
struct FrameClock {
    static let frameInterval = 1.0 / 24
    static let fallbackInterval = 1.0 / 18
    static let shortHiddenInterval: TimeInterval = 0.16
    static let hiddenInterval: TimeInterval = 1.5
    static let deepSleepAfter: TimeInterval = 30.0
    static let idleSampleInterval: TimeInterval = 0.22
    static let burstSampleInterval: TimeInterval = 0.04
    private var lastFrame: TimeInterval?
    private var nextSample: TimeInterval = 0
    private var burstUntil: TimeInterval = 0
    private var lastDrag: CGPoint?

    mutating func tick(at now: TimeInterval, drag: CGPoint?, force: Bool) -> (dt: TimeInterval, sample: Bool) {
        let elapsed = lastFrame.map { now - $0 } ?? Self.frameInterval
        let interrupted = force || elapsed > 0.125 || elapsed <= 0
        // A zero step updates the scene but breaks velocity and cursor history.
        let dt = interrupted ? 0 : min(1.0 / 12, elapsed)
        lastFrame = now
        // Releasing a mouse click (e.g. opening a popover or clicking minimize/close)
        // opens a short 1-frame burst window so occlusion and collapse respond immediately.
        if lastDrag != nil && drag == nil {
            burstUntil = max(burstUntil, now + 0.35)
        }
        let sample = interrupted || drag != lastDrag || now >= nextSample
        lastDrag = drag
        if sample {
            let interval = now < burstUntil ? Self.burstSampleInterval : Self.idleSampleInterval
            nextSample = now + interval
        }
        return (dt, sample)
    }

    mutating func windowsMoved() { nextSample = 0 }

    mutating func triggerBurst(at now: TimeInterval, duration: TimeInterval = 0.60) {
        burstUntil = max(burstUntil, now + duration)
        nextSample = min(nextSample, now)
    }
}

@MainActor
struct ScreenSnow {
    let layout: DisplayLayout
    private let engine: SnowEngine
    private let usesMetal: Bool
    private var airborne: SnowFrame?
    private var snapshot = WindowSnapshot(windows: [], fullscreen: true)
    private(set) var visibility: CGFloat = 0
    private var asleepElapsed: TimeInterval = 0

    var asleep: Bool { snapshot.fullscreen && visibility == 0 }
    var interval: TimeInterval {
        if asleep {
            return asleepElapsed < FrameClock.deepSleepAfter
                ? FrameClock.shortHiddenInterval
                : FrameClock.hiddenInterval
        }
        return usesMetal ? FrameClock.frameInterval : FrameClock.fallbackInterval
    }
    var tracksCursor: Bool { false }

    func sweepFloor(localX: CGFloat, radius: CGFloat, direction: CGFloat) {
        engine.sweepFloor(at: layout.canvas.minX + localX, radius: radius, direction: direction)
    }

    var fullscreenWindow: SnowWindow? {
        snapshot.fullscreen ? WindowMetadata.foreground(snapshot.windows, on: layout.screen) : nil
    }

    init(layout: DisplayLayout, seed: UInt64, frostSeed: UInt64? = nil,
         usesMetal: Bool = true, ledgeWarmup: TimeInterval = 2.2) {
        self.layout = layout
        self.usesMetal = usesMetal
        engine = SnowEngine(screen: layout.canvas, seed: seed, frostSeed: frostSeed,
                            ledgeWarmup: ledgeWarmup)
    }

    mutating func sample(_ provider: any WindowProvider) -> Bool {
        let wasAsleep = asleep
        let previous = snapshot
        snapshot = provider.snapshot(for: layout.screen)
        if snapshot.fullscreen {
            if !previous.fullscreen {
                // Break the engine's cursor and velocity history once, then freeze.
                _ = engine.step(dt: 0, snapshot: snapshot, cursor: nil, density: .fine)
                asleepElapsed = 0
            } else if wasAsleep {
                asleepElapsed += interval
            }
        } else {
            asleepElapsed = 0
        }
        return !snapshot.fullscreen && previous.windows != snapshot.windows
    }

    mutating func step(dt: TimeInterval, cursor: CGPoint?, density: Density, snowing: Bool = true) -> SnowFrame? {
        if snapshot.fullscreen {
            visibility = max(0, visibility - CGFloat(dt / 0.12))
            if visibility == 0 { airborne = nil }
            // Quartz retains the replacement. Metal can drop a busy drawable,
            // so offer the same frozen particle buffer until the panel is out.
            defer { if !usesMetal { airborne = nil } }
            return airborne
        }
        visibility = min(1, visibility + CGFloat(dt / 0.18))
        let onScreen = cursor.flatMap { dt > 0 && layout.canvas.contains($0) ? $0 : nil }
        let frame = engine.step(dt: dt, snapshot: snapshot, cursor: onScreen, density: density, snowing: snowing)
        // A nil update leaves the old composite on screen. Keep a frost-free
        // replacement only when needed, sharing the particle array.
        airborne = frame.frost.isEmpty ? nil : SnowFrame(particles: frame.particles, frost: [])
        return frame
    }
}

private final class SnowPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SnowDisplay {
    // `.stationary` keeps both snow and pet unaffected by Mission Control / Exposé
    // scaling transforms so the pet never shrinks and frost never shifts across windows.
    static let behavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone, .fullScreenDisallowsTiling
    ]
    // Window profiles straddling a seam share terrain. Falling particles vary per display.
    private static let frostSeed = UInt64.random(in: 1...UInt64.max)
    private let panel: SnowPanel
    private let surface: SnowSurface
    var snow: ScreenSnow

    init(layout: DisplayLayout) {
        surface = SnowSurface(frame: CGRect(origin: .zero, size: layout.canvas.size))
        snow = ScreenSnow(layout: layout, seed: UInt64.random(in: 1...UInt64.max),
                          frostSeed: Self.frostSeed, usesMetal: surface.usesMetal)
        panel = SnowPanel(contentRect: layout.panel, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
        panel.collectionBehavior = Self.behavior
        panel.contentView = surface
        panel.setFrame(layout.panel, display: false)
    }

    func draw(dt: TimeInterval, cursor: CGPoint?, density: Density, opacity: CGFloat, snowing: Bool = true) {
        guard !snow.asleep else { return }
        let previous = snow.visibility
        let frame = snow.step(dt: dt, cursor: cursor, density: density, snowing: snowing)
        if let frame {
            surface.display(frame, screen: snow.layout.canvas, opacity: opacity)
        }
        let t = snow.visibility
        if t != previous { panel.alphaValue = t * t * (3 - 2 * t) }
        if t == 0 {
            panel.orderOut(nil)
        } else if previous == 0 {
            panel.orderFrontRegardless()
        }
    }

    func sweepFloor(localX: CGFloat, radius: CGFloat, direction: CGFloat) {
        snow.sweepFloor(localX: localX, radius: radius, direction: direction)
    }

    func close() { panel.close() }
}

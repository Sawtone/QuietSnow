import CoreGraphics
import Foundation

/// One deterministic simulation per display, in global Quartz points.
public final class SnowEngine {
    private static let windowLimit = 64
    private static let dormantLimit = 128
    private static let dormantTTL: TimeInterval = 600 // Keep snow across Space switches for 10 min
    private static let empty = SnowFrame(particles: [], frost: [])
    private static let tick: TimeInterval = 1 / 60
    private let screen: CGRect
    private let seed: UInt64
    private let ledgeWarmup: TimeInterval
    private var snowfall: Snowfall
    private var windows: [SnowWindow]?
    private var ledges: [Ledge] = []
    private var dormant: [UInt32: (ledge: Ledge, seenAt: TimeInterval)] = [:]
    private let floorLedge: Ledge?
    private var paused = false
    private var flakeVisibility: CGFloat = 1
    private var remainder: TimeInterval = 0
    private var time: TimeInterval = 0

    public init(screen: CGRect, seed: UInt64, frostSeed: UInt64? = nil,
                enableFloor: Bool = true, ledgeWarmup: TimeInterval = 0) {
        self.screen = screen
        self.seed = frostSeed ?? seed
        self.ledgeWarmup = max(0, ledgeWarmup)
        snowfall = Snowfall(screen: screen, seed: seed)
        if enableFloor && screen.isUsable {
            let floorRect = CGRect(x: screen.minX, y: screen.maxY, width: screen.width, height: 1)
            let floor = Ledge(window: SnowWindow(id: 0, frame: floorRect), seed: self.seed, isFloor: true)
            floor.place(floorRect, screen: screen, front: [])
            floorLedge = floor
        } else {
            floorLedge = nil
        }
    }

    public var floorSnowMass: CGFloat {
        floorLedge?.totalMass ?? 0
    }

    /// Called by the bottom-left snow-clearing pet while running across the bottom edge.
    public func sweepFloor(at x: CGFloat, radius: CGFloat, direction: CGFloat) {
        floorLedge?.sweep(aroundX: x, radius: radius, direction: direction, fragments: &snowfall.fragments)
    }

    public func step(dt: TimeInterval, snapshot: WindowSnapshot, cursor: CGPoint? = nil,
                     density: Density = .fine, snowing: Bool = true) -> SnowFrame {
        _ = cursor // Cursor brushing intentionally removed to avoid disturbing work windows.
        guard !snapshot.fullscreen, screen.isUsable else {
            if !paused { snowfall.fragments.removeAll { $0.source != nil } }
            paused = true
            return Self.empty
        }

        let elapsed = dt.isFinite ? min(0.25, max(0, dt)) : 0
        if snapshot.windows != windows {
            update(snapshot.windows, spaceTransition: snapshot.spaceTransition)
        }

        for ledge in ledges {
            ledge.collapseOnMove(dt: paused ? 0 : elapsed, fragments: &snowfall.fragments)
        }
        paused = false

        // Smoothly fade airborne flakes out when snowfall is paused while keeping all
        // accumulated window & floor snow ledges intact and interactive.
        if snowing {
            flakeVisibility = min(1, flakeVisibility + CGFloat(elapsed / 0.55))
            snowfall.setDensity(density)
        } else {
            flakeVisibility = max(0, flakeVisibility - CGFloat(elapsed / 0.55))
        }

        remainder += elapsed
        while remainder + 1e-10 >= Self.tick {
            remainder -= Self.tick
            time += Self.tick
            for ledge in ledges { ledge.advanceAge(by: Self.tick) }
            if snowing {
                for ledge in ledges { ledge.settle(rate: density.deposition * Self.tick) }
                floorLedge?.settle(rate: density.deposition * 0.45 * Self.tick)
            }
            snowfall.advance(by: Self.tick, time: time, ledges: ledges, floor: floorLedge,
                             activeSnowfall: snowing || flakeVisibility > 0.001)
        }
        var allFrost = ledges.flatMap { $0.strips(screen: screen) }
        if let floorLedge {
            allFrost.append(contentsOf: floorLedge.strips(screen: screen))
        }
        return SnowFrame(particles: snowfall.particles(flakeAlpha: flakeVisibility), frost: allFrost)
    }

    private func update(_ input: [SnowWindow], spaceTransition: Bool) {
        // Keep active ledges by window ID. On Space switches, park off-Space windows in
        // dormant cache so 3-finger Space switches never wipe accumulated snow. On the same
        // Space (window minimized, closed, or hidden), collapse the unsupported snow under gravity!
        var previous = Dictionary(uniqueKeysWithValues: ledges.map { ($0.id, $0) })
        ledges.removeAll(keepingCapacity: true)
        var front: [CGRect] = []
        var seen = Set<UInt32>()

        for window in input {
            let rect = window.frame
            guard rect.isUsable, rect.intersects(screen) else { continue }
            if window.canAccumulate, rect.minY > screen.minY, rect.minY < screen.maxY,
               rect.width > 2 * Ledge.corner, seen.insert(window.id).inserted {
                let ledge: Ledge
                if let active = previous.removeValue(forKey: window.id) {
                    ledge = active
                } else if let restored = dormant.removeValue(forKey: window.id)?.ledge {
                    ledge = restored
                    ledge.place(rect, screen: screen, front: front)
                    ledge.syncMotionFrame()
                    ledges.append(ledge)
                    front.append(rect)
                    if front.count == Self.windowLimit { break }
                    continue
                } else {
                    ledge = Ledge(window: window, seed: seed, warmupDuration: ledgeWarmup)
                }
                ledge.place(rect, screen: screen, front: front)
                ledges.append(ledge)
            }
            front.append(rect)
            if front.count == Self.windowLimit { break }
        }

        for (id, ledge) in previous {
            if spaceTransition {
                ledge.syncMotionFrame()
                dormant[id] = (ledge, time)
            } else {
                ledge.collapseAll(fragments: &snowfall.fragments)
            }
        }
        // Evict stale or excess dormant entries.
        if !dormant.isEmpty {
            dormant = dormant.filter { time - $0.value.seenAt <= Self.dormantTTL }
            if dormant.count > Self.dormantLimit {
                let sorted = dormant.sorted { $0.value.seenAt > $1.value.seenAt }.prefix(Self.dormantLimit)
                dormant = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
            }
        }

        windows = input.count <= Self.windowLimit ? input : nil
    }
}

private extension CGRect {
    var isUsable: Bool {
        !isInfinite && !isNull && size.width >= 1 && size.height >= 1 &&
            minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite
    }
}

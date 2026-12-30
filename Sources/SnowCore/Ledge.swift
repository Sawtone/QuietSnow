import CoreGraphics
import Foundation

/// A normalized snow profile on either a window top edge or the bottom of the screen.
final class Ledge {
    private struct Grain {
        let limit: CGFloat
        var depth: CGFloat = 0
        var loose: CGFloat = 0
        var span: Int?
        var height: CGFloat { depth + loose }
    }

    static let corner: CGFloat = 14
    static let windowMaxDepth: CGFloat = 2.8
    static let floorMaxDepth: CGFloat = 6.2

    let id: UInt32
    let isFloor: Bool
    private let maxDepth: CGFloat
    private let edgeCorner: CGFloat
    private var grains: [Grain]
    private var random: SnowRandom
    private var dust: CGFloat = 0
    private var powder: SnowRandom
    private var fading = false
    private var cached: [FrostStrip]?
    private var spans: [ClosedRange<CGFloat>] = []
    private var motionFrame: CGRect
    private var frame: CGRect
    private var age: TimeInterval = 0
    private let warmupDuration: TimeInterval

    var baseY: CGFloat { frame.minY }
    var isWarmedUp: Bool { isFloor || age >= warmupDuration }
    private var left: CGFloat { frame.minX + edgeCorner }
    private var right: CGFloat { frame.maxX - edgeCorner }
    private var pitch: CGFloat { (right - left) / CGFloat(max(1, grains.count - 1)) }

    var totalMass: CGFloat {
        grains.reduce(0) { $0 + $1.height } * pitch
    }

    init(window: SnowWindow, seed: UInt64, isFloor: Bool = false, warmupDuration: TimeInterval = 0) {
        id = window.id
        self.isFloor = isFloor
        self.warmupDuration = isFloor ? 0 : max(0, warmupDuration)
        let cap = isFloor ? Self.floorMaxDepth : Self.windowMaxDepth
        maxDepth = cap
        edgeCorner = isFloor ? 0 : Self.corner
        frame = window.frame
        motionFrame = window.frame
        var rng = SnowRandom(state: seed ^ UInt64(id) ^ (isFloor ? 0x666c6f6f72 : 0))
        let count = Self.intervals(for: frame.width, isFloor: isFloor)
        func drift(_ stride: Int) -> [CGFloat] {
            let knots = (0...(count / stride + 1)).map { _ in rng.unit() - 0.5 }
            return (0...count).map { i in
                let j = i / stride
                let t = CGFloat(i % stride) / CGFloat(stride)
                return knots[j] + (knots[j + 1] - knots[j]) * t * t * (3 - 2 * t)
            }
        }
        let bank = drift(isFloor ? 8 : 14), ripple = drift(isFloor ? 3 : 4)
        let scale = cap / 2.2
        grains = (0...count).map { i in
            let raw = isFloor
                ? (1.55 + 1.40 * bank[i] + 1.15 * ripple[i] + 0.45 * (rng.unit() - 0.5)) * scale
                : (1.03 + 1.80 * bank[i] + 1.75 * ripple[i] + 0.72 * (rng.unit() - 0.5)) * scale
            return Grain(limit: min(cap, max(isFloor ? 1.2 : 0, raw)))
        }
        random = rng
        powder = SnowRandom(state: rng.state ^ 0x706f77646572)
    }

    private static func intervals(for width: CGFloat, isFloor: Bool = false) -> Int {
        let pitch: CGFloat = isFloor ? 12 : 4
        return Int(min(1024, max(4, width / pitch)))
    }

    private func sample(_ position: CGFloat) -> Grain {
        let u = min(CGFloat(grains.count - 1), max(0, position))
        let i = min(grains.count - 2, Int(u))
        let a = grains[i], b = grains[i + 1]
        let t = u - CGFloat(i)
        return Grain(limit: a.limit + t * (b.limit - a.limit),
                     depth: a.depth + t * (b.depth - a.depth),
                     loose: a.loose + t * (b.loose - a.loose))
    }

    func syncMotionFrame() {
        motionFrame = frame
    }

    /// Recompute visible unoccluded spans. Floor snow always stays unoccluded along screen bottom.
    func place(_ rect: CGRect, screen: CGRect, front: [CGRect]) {
        let count = Self.intervals(for: rect.width, isFloor: isFloor)
        let old = grains.count - 1
        if count > 2 * old || old > 2 * count {
            grains = (0...count).map { sample(CGFloat($0 * old) / CGFloat(count)) }
        }
        frame = rect
        cached = nil
        spans.removeAll(keepingCapacity: true)
        var start = max(left, screen.minX)
        let end = min(right, screen.maxX)

        if !isFloor {
            let covers = front.filter {
                $0.minY <= baseY && $0.maxY > baseY - maxDepth &&
                $0.maxX > start && $0.minX < end
            }.sorted { $0.minX < $1.minX }

            for cover in covers {
                if start < cover.minX { spans.append(start...cover.minX) }
                start = max(start, cover.maxX)
                if start >= end { break }
            }
        }
        if start < end { spans.append(start...end) }

        let step = pitch
        for i in grains.indices {
            let x = left + CGFloat(i) * step
            let edge = min(screen.maxX, max(screen.minX, x))
            grains[i].span = abs(edge - x) <= 3 * step ? spans.firstIndex { $0.contains(edge) } : nil
        }
    }

    func contains(_ x: CGFloat) -> Bool {
        spans.contains { $0.contains(x) }
    }

    func advanceAge(by dt: TimeInterval) {
        if !isFloor && age < warmupDuration {
            age += dt
        }
    }

    func settle(rate: CGFloat) {
        guard !spans.isEmpty, isWarmedUp else { return }
        dust += rate * CGFloat(grains.count)
        while dust >= 1 {
            dust -= 1
            let i = Int(random.unit() * CGFloat(grains.count))
            deposit(at: i, amount: (isFloor ? 0.14 : 0.22) + 0.24 * random.unit())
        }
        if fading {
            fading = false
            for i in grains.indices where grains[i].loose > 0 {
                let remaining = grains[i].loose * 0.78
                grains[i].loose = remaining > 0.002 ? remaining : 0
                fading = fading || grains[i].loose > 0
            }
            cached = nil
        }
    }

    func land(at x: CGFloat, drift: CGFloat? = nil, amount: CGFloat? = nil) {
        guard isWarmedUp else { return }
        let rawIndex = Int(((x - left) / pitch).rounded())
        guard rawIndex >= 0, rawIndex < grains.count else { return }
        guard let span = grains[rawIndex].span, spans[span].contains(x) else { return }
        let baseAmount = amount.map { $0 / max(1, pitch) } ?? (drift == nil ? 0.56 : Fragment.load / max(1, pitch))
        deposit(at: rawIndex, amount: baseAmount, drift: drift)
    }

    private func deposit(at index: Int, amount: CGFloat, drift: CGFloat? = nil) {
        guard let span = grains[index].span else { return }
        for i in max(0, index - 2)...min(grains.count - 1, index + 2) where grains[i].span == span {
            let grain = grains[i]
            let ceiling = drift == nil ? grain.limit : maxDepth
            guard grain.height < ceiling else { continue }
            let weight: CGFloat
            if let drift {
                let offset = drift < 0 ? index - i : i - index
                weight = [0, 0.06, 0.52, 0.30, 0.12][offset + 2]
            } else {
                weight = [1, 0.63, 0.18][abs(i - index)]
            }
            let delta = amount * weight * (1 - grain.height / ceiling)
            guard delta > 0.001 else { continue }
            grains[i].depth += min(delta, ceiling - grain.height)
            cached = nil
        }
    }

    /// When a window is dragged away, snow loses its supporting sill and collapses
    /// straight down under gravity from its original world position!
    func collapseOnMove(dt: CGFloat, fragments: inout [Fragment]) {
        guard !isFloor else { return }
        guard dt > 0, dt <= 0.125 else {
            motionFrame = frame
            return
        }
        // If a window shrinks/resizes while its top edge shifts (e.g. Scale minimize),
        // release the snow from its old top edge instead of silently swallowing it.
        if frame.size != motionFrame.size {
            if abs(frame.minY - motionFrame.minY) >= 4.0 && abs(frame.minY - motionFrame.minY) <= 480 {
                collapseAll(fragments: &fragments)
            } else {
                motionFrame = frame
            }
            return
        }
        let dx = frame.minX - motionFrame.minX
        let dy = frame.minY - motionFrame.minY
        let distance = hypot(dx, dy)
        // Ignore subpixel jitter and massive instantaneous Space/display teleports.
        guard distance >= 2.0 else { return }
        guard distance <= 480 else {
            motionFrame = frame
            return
        }

        let oldLeft = motionFrame.minX + edgeCorner
        let oldRight = motionFrame.maxX - edgeCorner
        let oldY = motionFrame.minY
        let oldPitch = (oldRight - oldLeft) / CGFloat(max(1, grains.count - 1))
        let newSupportLeft = frame.minX + edgeCorner
        let newSupportRight = frame.maxX - edgeCorner

        let verticalDrop = abs(dy) >= 2.5
        let shearRelease = min(0.95, distance / 18.0)

        var pendingSnow: CGFloat = 0
        var dropped = false

        for i in grains.indices {
            let available = grains[i].depth
            guard available >= 0.50 else { continue }
            let oldX = oldLeft + CGFloat(i) * oldPitch
            let lostHorizontalSupport = oldX < newSupportLeft || oldX > newSupportRight

            let releaseFraction: CGFloat
            if lostHorizontalSupport || verticalDrop {
                releaseFraction = min(1.0, max(0.55, shearRelease))
            } else if abs(dx) >= 4.0 {
                releaseFraction = min(0.85, abs(dx) / 28.0)
            } else {
                continue
            }

            let shed = available * releaseFraction
            grains[i].depth -= shed
            dropped = true
            pendingSnow += shed * oldPitch

            if pendingSnow >= Fragment.load * 1.25 {
                let carry = min(pendingSnow, Fragment.load * 1.8)
                pendingSnow -= carry
                let fill = min(1.0, available / Self.windowMaxDepth)
                Fragment.append(Fragment(
                    x: oldX + (powder.unit() - 0.5) * 3.5,
                    y: oldY - min(1.5, available * 0.5),
                    vx: (powder.unit() - 0.5) * 20.0 - dx * 0.30,
                    vy: 8.0 + 24.0 * powder.unit() + max(0, dy * 0.20),
                    radius: 0.62 + (0.45 + 0.72 * fill) * powder.unit(),
                    lifetime: 3.8 + 1.0 * powder.unit(),
                    source: id,
                    settlesOnFloor: true,
                    depositAmount: carry,
                    baseOpacity: 0.50 + 0.42 * fill
                ), to: &fragments)
            }
        }

        if dropped { cached = nil }
        motionFrame = frame
    }

    /// When a window is minimized, closed, or hidden on the current Space, its supporting
    /// sill vanishes immediately and all accumulated snow collapses straight down by gravity.
    func collapseAll(fragments: inout [Fragment]) {
        guard !isFloor else { return }
        let oldLeft = motionFrame.minX + edgeCorner
        let oldRight = motionFrame.maxX - edgeCorner
        let oldY = motionFrame.minY
        let oldPitch = (oldRight - oldLeft) / CGFloat(max(1, grains.count - 1))

        var pendingSnow: CGFloat = 0
        var dropped = false

        for i in grains.indices {
            guard grains[i].span != nil else { continue }
            let available = grains[i].height
            guard available >= 0.50 else {
                grains[i].depth = 0
                grains[i].loose = 0
                continue
            }
            let oldX = oldLeft + CGFloat(i) * oldPitch
            grains[i].depth = 0
            grains[i].loose = 0
            dropped = true
            pendingSnow += available * oldPitch

            if pendingSnow >= Fragment.load * 1.40 {
                let carry = min(pendingSnow, Fragment.load * 1.85)
                pendingSnow -= carry
                let fill = min(1.0, available / Self.windowMaxDepth)
                Fragment.append(Fragment(
                    x: oldX + (powder.unit() - 0.5) * 4.5,
                    y: oldY - min(2.0, available * 0.5) + powder.unit() * 2.0,
                    vx: (powder.unit() - 0.5) * 22.0,
                    vy: 10.0 + 30.0 * powder.unit(),
                    radius: 0.65 + (0.45 + 1.00 * fill) * powder.unit(),
                    lifetime: 7.2 + 1.2 * powder.unit(),
                    source: id,
                    settlesOnFloor: true,
                    depositAmount: carry,
                    baseOpacity: 0.50 + 0.44 * fill
                ), to: &fragments)
            }
        }

        if pendingSnow >= Fragment.load * 1.15 {
            Fragment.append(Fragment(
                x: (oldLeft + oldRight) * 0.5,
                y: oldY - 0.8,
                vx: (powder.unit() - 0.5) * 18.0,
                vy: 12.0 + 22.0 * powder.unit(),
                radius: 0.90,
                lifetime: 7.2,
                source: id,
                settlesOnFloor: true,
                depositAmount: pendingSnow,
                baseOpacity: 0.70
            ), to: &fragments)
        }

        if dropped { cached = nil }
        motionFrame = frame
    }

    /// Used by the snow-clearing pet to physically scoop and toss away bottom snow.
    func sweep(aroundX centerX: CGFloat, radius: CGFloat, direction: CGFloat, fragments: inout [Fragment]) {
        guard !spans.isEmpty else { return }
        let step = pitch
        var scooped: CGFloat = 0
        var changed = false
        for i in grains.indices {
            let x = left + CGFloat(i) * step
            let dist = abs(x - centerX)
            guard dist <= radius, grains[i].height > 0.02 else { continue }
            let t = 1 - dist / max(1, radius)
            let take = grains[i].height * min(1, 0.85 + 0.25 * t)
            grains[i].depth = max(0, grains[i].depth - take)
            grains[i].loose = max(0, grains[i].loose - take)
            scooped += take * step
            changed = true
            if scooped >= Fragment.load * 0.9 {
                scooped -= Fragment.load * 0.9
                let dir: CGFloat = direction >= 0 ? 1 : -1
                Fragment.append(Fragment(
                    x: x,
                    y: baseY - 2.0,
                    vx: dir * (38 + 46 * powder.unit()),
                    vy: -(52 + 48 * powder.unit()),
                    radius: 0.90 + 0.65 * powder.unit(),
                    lifetime: 0.70 + 0.35 * powder.unit(),
                    source: nil,
                    settlesOnFloor: false,
                    depositAmount: 0,
                    baseOpacity: 0.88
                ), to: &fragments)
            }
        }
        if changed { cached = nil }
    }

    func strips(screen: CGRect) -> [FrostStrip] {
        if let cached { return cached }
        let step = pitch
        func point(_ x: CGFloat) -> CGPoint {
            let depth = sample((x - left) / step).height
            let taper: CGFloat
            if isFloor {
                taper = 1
            } else {
                let u = min(1, min(x - left, right - x) / max(1, edgeCorner))
                taper = u * u * (3 - 2 * u)
            }
            return CGPoint(x: x, y: max(screen.minY, baseY - depth * taper))
        }
        let result: [FrostStrip] = spans.compactMap { span in
            let last = grains.count - 1
            let first = min(last, Int((span.lowerBound - left) / step) + 1)
            var points = [point(span.lowerBound)]
            points.reserveCapacity(Int((span.upperBound - span.lowerBound) / step) + 3)
            for i in first..<last {
                let x = left + CGFloat(i) * step
                if x >= span.upperBound { break }
                if x > span.lowerBound { points.append(point(x)) }
            }
            points.append(point(span.upperBound))
            guard points.contains(where: { $0.y < baseY - 0.01 }) else { return nil }
            return FrostStrip(points: points, baseY: baseY, opacity: isFloor ? 0.74 : 0.68)
        }
        cached = result
        return result
    }
}

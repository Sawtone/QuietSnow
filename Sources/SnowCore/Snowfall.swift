import CoreGraphics
import Foundation

/// SplitMix64. The weather and each ledge have independent streams.
struct SnowRandom {
    var state: UInt64

    mutating func unit() -> CGFloat {
        state &+= 0x9e3779b97f4a7c15
        var n = state
        n = (n ^ (n >> 30)) &* 0xbf58476d1ce4e5b9
        n = (n ^ (n >> 27)) &* 0x94d049bb133111eb
        return CGFloat((n ^ (n >> 31)) >> 11) * 0x1p-53
    }
}

extension Density {
    var spacing: CGFloat {
        switch self {
        case .trace: 28_000
        case .fine: 15_000
        case .light: 9_500
        }
    }

    var deposition: CGFloat {
        switch self {
        case .trace: 0.12
        case .fine: 0.22
        case .light: 0.32
        }
    }
}

struct Fragment {
    static let capacity = 640
    static let load: CGFloat = 2.4 // point² carried per falling gravity grain
    var x, y, vx, vy: CGFloat
    let radius, lifetime: CGFloat
    var source: UInt32?
    var settlesOnFloor: Bool
    var depositAmount: CGFloat
    var baseOpacity: CGFloat
    var age: CGFloat = 0

    static func append(_ fragment: Fragment, to list: inout [Fragment]) {
        if list.count >= capacity {
            let overflow = list.count - capacity + 1
            list.removeFirst(overflow)
        }
        list.append(fragment)
    }

    init(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, radius: CGFloat,
         lifetime: CGFloat, source: UInt32? = nil, settlesOnFloor: Bool = true,
         depositAmount: CGFloat = Fragment.load, baseOpacity: CGFloat = 0.76) {
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.radius = radius
        self.lifetime = lifetime
        self.source = source
        self.settlesOnFloor = settlesOnFloor
        self.depositAmount = depositAmount
        self.baseOpacity = baseOpacity
    }

    mutating func advance(by dt: CGFloat, ledges: [Ledge], floor: Ledge?, screen: CGRect) {
        let oldX = x, oldY = y
        age += dt
        guard age < lifetime else { return }
        x += vx * dt
        y += vy * dt
        vx *= max(0, 1 - 1.6 * dt)
        vy = min(155, vy + 165 * dt)

        if let source {
            var hit: Ledge?
            var contact: CGFloat = 0
            for ledge in ledges where ledge.id != source && oldY < ledge.baseY && ledge.baseY <= y {
                if let hit, hit.baseY <= ledge.baseY { continue }
                let cross = oldX + (x - oldX) * ((ledge.baseY - oldY) / max(0.0001, y - oldY))
                if cross >= screen.minX, cross < screen.maxX, ledge.contains(cross) {
                    hit = ledge
                    contact = cross
                }
            }
            if let hit {
                hit.land(at: contact, drift: vx, amount: depositAmount)
                age = lifetime
                return
            }
        }

        if settlesOnFloor, let floor, y >= floor.baseY - 0.5 {
            let clampedX = min(screen.maxX - 1, max(screen.minX + 1, x))
            floor.land(at: clampedX, drift: vx, amount: depositAmount * 1.15)
            age = lifetime
            return
        }

        if x < screen.minX - 24 || x > screen.maxX + 24 || y > screen.maxY + 24 {
            age = lifetime
        }
    }

    var particle: SnowParticle {
        let t = age / lifetime
        let fade = 1 - t * t * t
        return SnowParticle(x: x, y: y, radius: radius, opacity: baseOpacity * fade)
    }
}

struct Snowfall {
    private struct Flake {
        var x, y: CGFloat
        let depth, phase, radius, opacity: CGFloat
        let settles: Bool
    }

    private var random: SnowRandom
    private var flakes: [Flake] = []
    private let screen: CGRect
    var fragments: [Fragment] = []

    init(screen: CGRect, seed: UInt64) {
        self.screen = screen
        random = SnowRandom(state: seed)
    }

    private mutating func spawn(scattered: Bool) -> Flake {
        let d = random.unit()
        return Flake(
            x: screen.minX + screen.width * random.unit(),
            y: screen.minY + (scattered ? screen.height * random.unit() : 0),
            depth: d, phase: random.unit() * 2 * .pi,
            radius: 0.47 + 0.76 * d + 0.14 * random.unit(),
            opacity: 0.24 + 0.35 * d + 0.12 * random.unit(),
            settles: random.unit() < 0.32
        )
    }

    mutating func setDensity(_ density: Density) {
        let area = screen.width * screen.height
        let count = Int(min(320, max(1, (area / density.spacing).rounded())))
        if count < flakes.count { flakes.removeLast(flakes.count - count) }
        while flakes.count < count {
            flakes.append(spawn(scattered: true))
        }
    }

    mutating func advance(by dt: CGFloat, time: CGFloat, ledges: [Ledge], floor: Ledge?,
                          activeSnowfall: Bool = true) {
        if activeSnowfall {
            let breeze = 5.5 * sin(0.41 * time) + 2.8 * sin(0.93 * time)
            for i in flakes.indices {
                var f = flakes[i]
                let phase = f.phase + time * (0.73 + 0.58 * f.depth)
                let oldY = f.y
                f.x += dt * (breeze + (4 + 6 * f.depth) * sin(phase))
                f.y += dt * (18 + 32 * f.depth + 2.7 * cos(phase * 0.81))
                if f.x < screen.minX { f.x += screen.width }
                if f.x >= screen.maxX { f.x -= screen.width }

                // Only a fraction share the ledge's depth. Others continue past it.
                if f.settles, let hit = ledges.first(where: {
                    oldY < $0.baseY && $0.baseY <= f.y && $0.contains(f.x)
                }) {
                    hit.land(at: f.x)
                    f.y = screen.maxY
                } else if f.y >= screen.maxY {
                    if f.settles, let floor {
                        floor.land(at: f.x)
                    }
                }
                flakes[i] = f.y >= screen.maxY ? spawn(scattered: false) : f
            }
        }
        guard !fragments.isEmpty else { return }
        for i in fragments.indices {
            fragments[i].advance(by: dt, ledges: ledges, floor: floor, screen: screen)
        }
        fragments.removeAll { $0.age >= $0.lifetime }
    }

    func particles(flakeAlpha: CGFloat = 1) -> [SnowParticle] {
        var result: [SnowParticle] = []
        let showFlakes = flakeAlpha > 0.001
        result.reserveCapacity((showFlakes ? flakes.count : 0) + fragments.count)
        if showFlakes {
            for f in flakes {
                let edge = min(f.y - screen.minY, screen.maxY - f.y)
                result.append(SnowParticle(x: f.x, y: f.y, radius: f.radius,
                                           opacity: f.opacity * flakeAlpha * min(1, max(0, edge / 14))))
            }
        }
        for f in fragments where screen.contains(CGPoint(x: f.x, y: f.y)) {
            result.append(f.particle)
        }
        return result
    }
}

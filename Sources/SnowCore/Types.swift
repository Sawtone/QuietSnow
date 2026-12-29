import CoreGraphics
import Foundation

/// Global Quartz points, with positive y downwards.
public struct SnowWindow: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect

    /// Small or translucent panels may cover an edge without supporting frost.
    public let canAccumulate: Bool

    public init(id: UInt32, frame: CGRect, canAccumulate: Bool = true) {
        self.canAccumulate = canAccumulate
        self.id = id
        self.frame = frame
    }
}

public struct WindowSnapshot: Equatable, Sendable {
    /// Front to back, including windows that occlude other ledges.
    public let windows: [SnowWindow]
    public let fullscreen: Bool
    /// True during Space switches or fullscreen/Mission Control exits so windows from
    /// another Space are parked in dormant cache instead of collapsing under gravity.
    public let spaceTransition: Bool

    public init(windows: [SnowWindow], fullscreen: Bool, spaceTransition: Bool = false) {
        self.windows = windows
        self.fullscreen = fullscreen
        self.spaceTransition = spaceTransition
    }
}

@MainActor
public protocol WindowProvider {
    func snapshot(for screen: CGRect) -> WindowSnapshot
}

public enum Density: Int, CaseIterable, Sendable {
    case trace, fine, light
}

public struct SnowParticle: Equatable, Sendable {
    public let x: CGFloat
    public let y: CGFloat
    public let radius: CGFloat
    public let opacity: CGFloat

    public init(x: CGFloat, y: CGFloat, radius: CGFloat, opacity: CGFloat) {
        self.x = x
        self.y = y
        self.radius = radius
        self.opacity = opacity
    }
}

public struct FrostStrip: Equatable, Sendable {
    /// Visible upper contour, left to right. Close vertically to baseY at both ends.
    public let points: [CGPoint]
    public let baseY: CGFloat
    public let opacity: CGFloat

    public init(points: [CGPoint], baseY: CGFloat, opacity: CGFloat) {
        self.points = points
        self.baseY = baseY
        self.opacity = opacity
    }
}

public struct SnowFrame: Equatable, Sendable {
    public let particles: [SnowParticle]
    public let frost: [FrostStrip]

    public init(particles: [SnowParticle], frost: [FrostStrip]) {
        self.particles = particles
        self.frost = frost
    }
}

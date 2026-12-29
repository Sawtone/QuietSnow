import CoreGraphics
import Foundation
import SnowCore

public enum SnowTone: Sendable, Equatable {
    case dark
    case light
}

public enum SnowPainter {
    struct Palette {
        let flakeTint: CGColor
        let frostTint: CGColor
        let contactTint: CGColor
        let frostGradient: CGGradient
        let flakeBoost: CGFloat
        let frostBoost: CGFloat

        init(flake: (CGFloat, CGFloat, CGFloat), frost: (CGFloat, CGFloat, CGFloat),
             contact: (CGFloat, CGFloat, CGFloat), flakeBoost: CGFloat, frostBoost: CGFloat) {
            flakeTint = CGColor(srgbRed: flake.0, green: flake.1, blue: flake.2, alpha: 1)
            frostTint = CGColor(srgbRed: frost.0, green: frost.1, blue: frost.2, alpha: 1)
            contactTint = CGColor(srgbRed: contact.0, green: contact.1, blue: contact.2, alpha: 1)
            frostGradient = CGGradient(colorsSpace: frostTint.colorSpace,
                                       colors: [frostTint, contactTint] as CFArray, locations: nil)!
            self.flakeBoost = flakeBoost
            self.frostBoost = frostBoost
        }
    }

    // Dark mode preserves the original airy winter luminance. Light mode uses a
    // luminous porcelain-ice crest anchored by a crisp glacial-blue contact hairline
    // so flakes and ledges stay effortlessly legible over white windows without
    // feeling heavy or dusty.
    static let darkPalette = Palette(
        flake: (0.77, 0.83, 0.90),
        frost: (0.86, 0.91, 0.96),
        contact: (0.52, 0.64, 0.76),
        flakeBoost: 1.0,
        frostBoost: 1.0
    )
    static let lightPalette = Palette(
        flake: (0.48, 0.65, 0.84),
        frost: (0.73, 0.84, 0.95),
        contact: (0.36, 0.54, 0.75),
        flakeBoost: 1.32,
        frostBoost: 1.28
    )

    static func palette(for tone: SnowTone) -> Palette {
        tone == .dark ? darkPalette : lightPalette
    }

    static var flakeTint: CGColor { darkPalette.flakeTint }
    static var frostTint: CGColor { darkPalette.frostTint }
    static var contactTint: CGColor { darkPalette.contactTint }

    // A single 16 KiB Gaussian mask. Drawing a tiny radial gradient afresh in
    // Quartz quantizes its falloff, especially while crossing pixel boundaries.
    static let side = 128
    static let coverage = Data((0..<(side * side)).map { i -> UInt8 in
        let x = (Double(i % side) + 0.5) * 2 / Double(side) - 1
        let y = (Double(i / side) + 0.5) * 2 / Double(side) - 1
        let r2 = x * x + y * y
        return r2 < 1 ? UInt8((255 * exp(-5 * r2)).rounded()) : 0
    })

    // CGImage masks use zero for opaque. Invert the decode range to consume
    // exactly the same alpha bytes as the Metal R8 texture.
    private static let mask = CGImage(maskWidth: side, height: side, bitsPerComponent: 8,
                                      bitsPerPixel: 8, bytesPerRow: side,
                                      provider: CGDataProvider(data: coverage as CFData)!,
                                      decode: [1, 0], shouldInterpolate: false)!

    // Both backends consume the same footprint, paint order and effective opacity.
    static func visit(_ snow: SnowFrame, scale: CGFloat, opacity: CGFloat, tone: SnowTone = .dark,
                      strip: (FrostStrip, CGFloat) -> Void,
                      flake: (CGRect, CGFloat) -> Void) {
        guard opacity > 0, scale > 0 else { return }
        let fade = min(1, opacity)
        let style = palette(for: tone)
        for band in snow.frost where band.opacity > 0 && band.points.count > 1 {
            strip(band, min(1, fade * min(1, band.opacity) * style.frostBoost))
        }

        // Convolve with a pixel-sized blur and conserve integrated alpha. Small
        // flakes can cross pixel boundaries without blinking, even at 1x.
        let blur = 1.7 / scale
        for p in snow.particles where p.opacity > 0 && p.radius > 0 {
            let radius = 1.8 * p.radius
            let area = radius * radius
            let filtered = area + blur * blur
            let r = sqrt(filtered)
            let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
            flake(rect, min(1, fade * min(1, p.opacity) * style.flakeBoost) * area / filtered)
        }
    }

    // Local view damage. Round outwards so Quartz can replace every partially
    // covered pixel. Use the same filter radius as the draw pass.
    package static func affectedRects(_ snow: SnowFrame, screen: CGRect, scale: CGFloat) -> [CGRect] {
        var rects: [CGRect] = []
        rects.reserveCapacity(snow.frost.count + snow.particles.count)
        func include(_ rect: CGRect) {
            let local = rect.offsetBy(dx: -screen.minX, dy: -screen.minY)
            rects.append(local.integral)
        }
        visit(snow, scale: scale, opacity: 1) { band, _ in
            let top = band.points.reduce(band.baseY) { min($0, $1.y) }
            let left = band.points[0].x
            include(CGRect(x: left, y: top, width: band.points.last!.x - left, height: band.baseY - top))
        } flake: { rect, _ in
            include(rect)
        }
        return rects
    }

    /// Composite onto a local, top-left-origin context in points. The caller owns the background.
    public static func draw(_ snow: SnowFrame, in context: CGContext, screen: CGRect,
                            opacity: CGFloat = 0.8, tone: SnowTone = .dark) {
        guard opacity > 0, !screen.isEmpty else { return }
        // Quartz does not include the current path in the graphics state.
        let pendingPath = context.isPathEmpty ? nil : context.path
        context.saveGState()
        defer {
            context.restoreGState()
            if let pendingPath {
                context.beginPath()
                context.addPath(pendingPath)
            }
        }
        context.translateBy(x: -screen.minX, y: -screen.minY)
        context.clip(to: screen)
        context.setBlendMode(.normal)
        context.interpolationQuality = .low
        let scale = hypot(context.ctm.a, context.ctm.b)
        let style = palette(for: tone)
        visit(snow, scale: scale, opacity: opacity, tone: tone) { band, alpha in
            context.beginPath()
            context.addLines(between: band.points)
            context.addLine(to: CGPoint(x: band.points.last!.x, y: band.baseY))
            context.addLine(to: CGPoint(x: band.points[0].x, y: band.baseY))
            context.closePath()
            context.saveGState()
            context.clip()
            context.setAlpha(alpha)
            context.drawLinearGradient(style.frostGradient, start: CGPoint(x: 0, y: band.baseY - 1 / scale),
                                       end: CGPoint(x: 0, y: band.baseY),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        } flake: { rect, alpha in
            context.setAlpha(alpha)
            context.setFillColor(style.flakeTint)
            context.draw(mask, in: rect)
        }
    }
}

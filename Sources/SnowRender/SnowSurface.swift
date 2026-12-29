import AppKit
import Metal
import QuartzCore
import SnowCore

/// Driven exclusively by the display owner's clock. No redraw loop when paused.
@MainActor
public final class SnowSurface: NSView {
    private static let renderer = MTLCreateSystemDefaultDevice().flatMap { try? MetalSnow(device: $0) }
    private let inFlight = DispatchSemaphore(value: 2)
    private var submittedFrost = false
    private var previousRects: [CGRect] = []
    private var fallback: (frame: SnowFrame, screen: CGRect, opacity: CGFloat, tone: SnowTone)?
    private var cachedTone: SnowTone = .dark

    private func refreshTone() {
        let appearance = NSApp?.effectiveAppearance ?? effectiveAppearance
        cachedTone = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshTone()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshTone()
    }

    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }
    public var usesMetal: Bool { Self.renderer != nil && layer is CAMetalLayer }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        refreshTone()
        if let renderer = Self.renderer {
            let metal = CAMetalLayer()
            metal.device = renderer.device
            metal.pixelFormat = .bgra8Unorm
            metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            metal.isOpaque = false
            metal.framebufferOnly = true
            // Double-buffered instead of triple-buffered: cuts full-screen Retina swapchain VRAM by 33%.
            metal.maximumDrawableCount = 2
            layer = metal
        }
        wantsLayer = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    public func display(_ snow: SnowFrame, screen: CGRect, opacity: CGFloat = 0.8) {
        let hidden = !(opacity > 0) || screen.isEmpty || (snow.particles.isEmpty && snow.frost.isEmpty)
        if hidden != isHidden { isHidden = hidden }
        guard !hidden else {
            fallback = nil
            return
        }

        let scale = convertToBacking(CGSize(width: 1, height: 1)).width
        let tone = cachedTone
        guard let renderer = Self.renderer, let metal = layer as? CAMetalLayer else {
            // AppKit unions invalidations until draw(_:). Include both positions
            // even if an intermediate frame is skipped or particles disappear.
            for rect in previousRects { setNeedsDisplay(rect) }
            previousRects = SnowPainter.affectedRects(snow, screen: screen, scale: scale)
            for rect in previousRects { setNeedsDisplay(rect) }
            fallback = (snow, screen, opacity, tone)
            return
        }

        // The owner can stop ticking after a single particle-only submission.
        // If that submission fails, never fade the old ledges over a new Space.
        if submit(snow, screen: screen, opacity: opacity, tone: tone, renderer: renderer,
                  metal: metal, scale: scale) {
            submittedFrost = !snow.frost.isEmpty
        } else if submittedFrost && snow.frost.isEmpty {
            isHidden = true
        }
    }

    private func submit(_ snow: SnowFrame, screen: CGRect, opacity: CGFloat, tone: SnowTone,
                        renderer: MetalSnow, metal: CAMetalLayer, scale: CGFloat) -> Bool {
        let size = convertToBacking(bounds).integral.size
        guard size.width > 0, size.height > 0, inFlight.wait(timeout: .now()) == .success else { return false }
        return autoreleasepool {
            if metal.contentsScale != scale { metal.contentsScale = scale }
            if metal.drawableSize != size { metal.drawableSize = size }
            guard let drawable = metal.nextDrawable(),
                  let command = renderer.encode(snow, screen: screen, opacity: opacity, tone: tone,
                                                into: drawable.texture) else {
                inFlight.signal()
                return false
            }
            command.addCompletedHandler { [inFlight] _ in inFlight.signal() }
            command.present(drawable)
            command.commit()
            return true
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let fallback, let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        SnowPainter.draw(fallback.frame, in: context, screen: fallback.screen,
                         opacity: fallback.opacity, tone: fallback.tone)
    }
}

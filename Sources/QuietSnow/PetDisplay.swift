import AppKit
import QuartzCore
import SnowPet

private final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Allow transparent particle/swing padding to extend harmlessly beyond screen edges
    // so the pet sprite itself stays pixel-flush with the top/bottom/side edges.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Crisp pre-rendered pixel-art micro-particles (`♥`, `✦`, `♪`) floated softly on pat/rub.
private enum PixelParticleSprites {
    static let heart: CGImage? = renderGrid([
        ".........",
        ".RR...RR.",
        "RWRR.RRRR",
        "RWRRRRRRR",
        "RRRRRRRRR",
        ".RRRRRRR.",
        "..RRRRR..",
        "...RRR...",
        "....R...."
    ], palette: [
        "R": (255, 132, 162, 245),
        "W": (255, 224, 234, 255)
    ])

    static let sparkle: CGImage? = renderGrid([
        "....B....",
        "....B....",
        "...BWB...",
        "..BWWWB..",
        "BBWWWWWBB",
        "..BWWWB..",
        "...BWB...",
        "....B....",
        "....B...."
    ], palette: [
        "B": (140, 212, 255, 240),
        "W": (244, 251, 255, 255)
    ])

    static let note: CGImage? = renderGrid([
        "....NNNN.",
        "....N..N.",
        "....NNNN.",
        "....N....",
        "....N....",
        "..NNN....",
        ".NWN.....",
        ".NNN.....",
        "........."
    ], palette: [
        "N": (162, 218, 255, 245),
        "W": (240, 249, 255, 255)
    ])

    private static func renderGrid(_ rows: [String], palette: [Character: (UInt8, UInt8, UInt8, UInt8)]) -> CGImage? {
        let h = rows.count
        let w = rows.first?.count ?? 0
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where x < w {
                guard let (r, g, b, a) = palette[ch] else { continue }
                let idx = (y * w + x) * 4
                let af = Double(a) / 255.0
                bytes[idx] = UInt8(Double(r) * af)
                bytes[idx + 1] = UInt8(Double(g) * af)
                bytes[idx + 2] = UInt8(Double(b) * af)
                bytes[idx + 3] = a
            }
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        return ctx.makeImage()
    }
}

/// Distinguishes an intentional crisp fast double-click (<= 0.24s, <= 6pt drift)
/// from relaxed consecutive single-click petting.
struct PetClickClassifier {
    static let maxDoubleClickInterval: TimeInterval = 0.24
    static let maxDoubleClickDrift: CGFloat = 6

    private var lastSingleTime: TimeInterval?
    private var lastSingleLocation: CGPoint = .zero

    mutating func reset() {
        lastSingleTime = nil
    }

    /// Returns `true` when this click completes a brisk double-click, `false` for a single click.
    mutating func registerClick(at timestamp: TimeInterval, location: CGPoint) -> Bool {
        if let prev = lastSingleTime {
            let dt = timestamp - prev
            let dist = hypot(location.x - lastSingleLocation.x, location.y - lastSingleLocation.y)
            if dt >= 0 && dt <= Self.maxDoubleClickInterval && dist <= Self.maxDoubleClickDrift {
                lastSingleTime = nil
                return true
            }
        }
        lastSingleTime = timestamp
        lastSingleLocation = location
        return false
    }
}

@MainActor
private final class PetView: NSView {
    static let padX: CGFloat = 18
    static let padBottom: CGFloat = 16
    static let padTop: CGFloat = 28

    private let idleHangLayer = CALayer()
    private let motionLayer = CALayer()
    private let spriteLayer = CALayer()
    private let particleLayer = CALayer()

    private let onSingleClick: () -> Void
    private let onDoubleClick: () -> Void
    private let onRightClick: () -> Void
    private let onHoverRub: () -> Void
    private let onDragBegan: () -> Void
    private let onDragMoved: (CGSize) -> Void
    private let onDragEnded: () -> Void

    private var spriteSize: CGSize
    private var currentDockEdge: PetDockEdge = .bottom
    private var hoverArea: NSTrackingArea?

    // Drag & click disambiguation
    private var mouseDownScreen: NSPoint?
    private var lastDragScreen: NSPoint?
    private var didDrag = false
    private var pendingSingleClick: DispatchWorkItem?
    private var clickClassifier = PetClickClassifier()

    // Gentle hover cursor head-rubbing detector ("撸猫")
    private var lastHoverX: CGFloat?
    private var lastHoverDir: Int = 0
    private var rubDistance: CGFloat = 0
    private var rubReversals: Int = 0
    private var rubWindowStart: TimeInterval = 0
    private var lastRubTriggered: TimeInterval = 0

    var spriteRect: NSRect {
        NSRect(x: Self.padX, y: Self.padBottom, width: spriteSize.width, height: spriteSize.height)
    }

    init(
        spriteSize: CGSize,
        onSingleClick: @escaping () -> Void,
        onDoubleClick: @escaping () -> Void,
        onRightClick: @escaping () -> Void,
        onHoverRub: @escaping () -> Void,
        onDragBegan: @escaping () -> Void,
        onDragMoved: @escaping (CGSize) -> Void,
        onDragEnded: @escaping () -> Void
    ) {
        self.spriteSize = spriteSize
        self.onSingleClick = onSingleClick
        self.onDoubleClick = onDoubleClick
        self.onRightClick = onRightClick
        self.onHoverRub = onHoverRub
        self.onDragBegan = onDragBegan
        self.onDragMoved = onDragMoved
        self.onDragEnded = onDragEnded
        let total = Self.totalSize(for: spriteSize)
        super.init(frame: NSRect(origin: .zero, size: total))

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = false

        idleHangLayer.masksToBounds = false
        motionLayer.masksToBounds = false
        spriteLayer.contentsGravity = .resizeAspect
        spriteLayer.magnificationFilter = .nearest
        spriteLayer.minificationFilter = .trilinear
        motionLayer.addSublayer(spriteLayer)
        idleHangLayer.addSublayer(motionLayer)

        particleLayer.masksToBounds = false
        layer?.addSublayer(idleHangLayer)
        layer?.addSublayer(particleLayer)

        layoutSpriteLayers(for: .bottom)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static func totalSize(for spriteSize: CGSize) -> CGSize {
        CGSize(width: spriteSize.width + padX * 2, height: spriteSize.height + padBottom + padTop)
    }

    func setSpriteSize(_ size: CGSize) {
        spriteSize = size
        frame = NSRect(origin: .zero, size: Self.totalSize(for: size))
        layoutSpriteLayers(for: currentDockEdge)
        updateTrackingAreas()
        window?.invalidateCursorRects(for: self)
    }

    private func anchorPoint(for edge: PetDockEdge) -> CGPoint {
        switch edge {
        case .top:    return CGPoint(x: 0.5, y: 1.0) // Top bar pivot!
        case .left:   return CGPoint(x: 0.0, y: 0.5) // Left wall pivot!
        case .right:  return CGPoint(x: 1.0, y: 0.5) // Right wall pivot!
        case .bottom, .floating: return CGPoint(x: 0.5, y: 0.0) // Grounded feet pivot!
        }
    }

    private func layoutSpriteLayers(for edge: PetDockEdge) {
        currentDockEdge = edge
        let rect = spriteRect
        let anchor = anchorPoint(for: edge)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        idleHangLayer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        idleHangLayer.bounds = CGRect(origin: .zero, size: rect.size)
        idleHangLayer.position = CGPoint(x: rect.midX, y: rect.maxY)

        motionLayer.anchorPoint = anchor
        motionLayer.bounds = CGRect(origin: .zero, size: rect.size)
        motionLayer.position = CGPoint(
            x: rect.width * anchor.x,
            y: rect.height * anchor.y
        )
        spriteLayer.frame = CGRect(origin: .zero, size: rect.size)
        particleLayer.frame = bounds
        CATransaction.commit()
        if edge != .top {
            idleHangLayer.removeAllAnimations()
        }
    }

    /// Finite gentle breath micro-sway played ONLY when the top-hanging pet shifts frame
    /// (zero 120Hz infinite CoreAnimation compositing when resting!).
    func playGentleHangBreath(direction: CGFloat) {
        guard currentDockEdge == .top, motionLayer.animation(forKey: "petReaction") == nil else { return }
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        let a: CGFloat = 0.042 * direction // subtle ~2.4° gentle gravity breath
        sway.values = [0, a, -a * 0.45, 0]
        sway.keyTimes = [0, 0.35, 0.72, 1.0]
        sway.duration = 1.35
        sway.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        idleHangLayer.add(sway, forKey: "gentleBreath")
    }

    override func layout() {
        super.layout()
        layoutSpriteLayers(for: currentDockEdge)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: spriteRect,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return spriteRect.insetBy(dx: -4, dy: -4).contains(local) ? self : nil
    }

    func update(image: CGImage?, pixelated: Bool, facingLeft: Bool, dockEdge: PetDockEdge) {
        if dockEdge != currentDockEdge {
            motionLayer.removeAllAnimations()
            layoutSpriteLayers(for: dockEdge)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spriteLayer.contents = image
        spriteLayer.magnificationFilter = pixelated ? .nearest : .linear
        spriteLayer.transform = facingLeft
            ? CATransform3DMakeScale(-1, 1, 1)
            : CATransform3DIdentity
        CATransaction.commit()
    }

    func playReaction(_ event: PetReactionEvent) {
        if event.dockEdge != currentDockEdge {
            layoutSpriteLayers(for: event.dockEdge)
        }
        playEdgePhysics(event)
        spawnEmotionParticles(event)
    }

    private func playEdgePhysics(_ event: PetReactionEvent) {
        motionLayer.removeAnimation(forKey: "petReaction")
        let escalated = event.kind == .happyEscalation

        switch event.dockEdge {
        case .top:
            // True damped harmonic pendulum pivoted at the top hanging bar!
            let sign: CGFloat = (event.streak % 2 == 0) ? 1 : -1
            let amp: CGFloat = escalated ? 0.27 : (event.kind == .rubPurr ? 0.14 : 0.18)
            let swing = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            swing.values = [
                0,
                sign * amp,
                -sign * amp * 0.72,
                sign * amp * 0.48,
                -sign * amp * 0.28,
                sign * amp * 0.13,
                0
            ]
            swing.keyTimes = [0, 0.15, 0.34, 0.54, 0.72, 0.87, 1.0]
            swing.duration = escalated ? 1.38 : 1.05
            swing.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 6)
            motionLayer.add(swing, forKey: "petReaction")

        case .left, .right:
            // Edge-anchored elastic lean so the wooden side ledge NEVER detaches from the screen wall!
            let dir: CGFloat = event.dockEdge == .left ? -1 : 1
            let lean = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let angle: CGFloat = escalated ? 0.13 : 0.075
            lean.values = escalated
                ? [0, dir * angle, -dir * angle * 0.55, dir * angle * 0.82, -dir * angle * 0.35, 0]
                : [0, dir * angle, -dir * angle * 0.48, dir * angle * 0.2, 0]

            let stretch = CAKeyframeAnimation(keyPath: "transform.scale.x")
            stretch.values = escalated
                ? [1.0, 1.12, 0.95, 1.09, 0.98, 1.0]
                : [1.0, 1.06, 0.97, 1.02, 1.0]

            let group = CAAnimationGroup()
            group.animations = [lean, stretch]
            group.duration = escalated ? 0.78 : 0.54
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            motionLayer.add(group, forKey: "petReaction")

        case .bottom, .floating:
            // Juicy grounded squash-and-stretch spring (escalating into a delighted double-hop on streak >= 3)
            let sx = CAKeyframeAnimation(keyPath: "transform.scale.x")
            let sy = CAKeyframeAnimation(keyPath: "transform.scale.y")
            if escalated {
                sx.values = [1.0, 1.18, 0.88, 1.10, 0.92, 1.04, 1.0]
                sy.values = [1.0, 0.82, 1.16, 0.91, 1.10, 0.97, 1.0]
            } else if event.kind == .rubPurr {
                sx.values = [1.0, 1.08, 0.97, 1.03, 1.0]
                sy.values = [1.0, 0.91, 1.04, 0.98, 1.0]
            } else {
                sx.values = [1.0, 1.12, 0.94, 1.03, 1.0]
                sy.values = [1.0, 0.88, 1.07, 0.98, 1.0]
            }

            var anims: [CAAnimation] = [sx, sy]
            if escalated {
                let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
                hop.values = [0, -1, 9.5, 0, 6.0, 0, 0]
                anims.append(hop)
            }
            let group = CAAnimationGroup()
            group.animations = anims
            group.duration = escalated ? 0.76 : 0.46
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            motionLayer.add(group, forKey: "petReaction")
        }
    }

    private func spawnEmotionParticles(_ event: PetReactionEvent) {
        let count: Int
        switch event.kind {
        case .happyEscalation: count = 3
        case .gentlePat, .rubPurr: count = 1
        }

        let sprites: [CGImage?] = [
            PixelParticleSprites.heart,
            PixelParticleSprites.sparkle,
            PixelParticleSprites.note
        ]
        let rect = spriteRect

        for i in 0..<count {
            let pickIdx: Int
            if event.kind == .rubPurr {
                pickIdx = Int((event.sequence &+ UInt64(i)) % 2)
            } else if event.kind == .happyEscalation {
                pickIdx = i % sprites.count // full heart + sparkle + note trio!
            } else {
                pickIdx = Int((event.sequence &+ UInt64(i)) % UInt64(sprites.count))
            }
            guard let img = sprites[pickIdx] else { continue }

            let pLayer = CALayer()
            pLayer.contents = img
            pLayer.magnificationFilter = .nearest
            pLayer.bounds = CGRect(x: 0, y: 0, width: 11, height: 11)
            pLayer.opacity = 0

            let spread: CGFloat
            if count == 1 {
                spread = (event.sequence % 2 == 0) ? 7 : -7
            } else if count == 3 {
                spread = CGFloat(i - 1) * 14
            } else {
                spread = (i == 0 ? -11 : 11)
            }

            let start: CGPoint
            let end: CGPoint
            switch event.dockEdge {
            case .top:
                // Spawn beside the cheek/ear so particles float clearly below the menu bar
                let side: CGFloat = (event.sequence &+ UInt64(i)) % 2 == 0 ? 1 : -1
                start = CGPoint(x: rect.midX + side * (rect.width * 0.36), y: rect.midY + 2)
                end = CGPoint(x: start.x + side * 10, y: start.y - 12)
            case .left:
                start = CGPoint(x: rect.maxX - 4, y: rect.maxY - 12 + CGFloat(i) * 6)
                end = CGPoint(x: start.x + 12, y: start.y + 14)
            case .right:
                start = CGPoint(x: rect.minX + 4, y: rect.maxY - 12 + CGFloat(i) * 6)
                end = CGPoint(x: start.x - 12, y: start.y + 14)
            case .bottom, .floating:
                start = CGPoint(x: rect.midX + spread, y: rect.maxY - 6)
                end = CGPoint(x: start.x + spread * 0.45, y: start.y + 20)
            }

            pLayer.position = start
            particleLayer.addSublayer(pLayer)

            let duration: CFTimeInterval = 0.92 + Double(i) * 0.14
            let delay: CFTimeInterval = Double(i) * 0.08

            let path = CGMutablePath()
            path.move(to: start)
            let ctrl = CGPoint(x: (start.x + end.x) * 0.5 + (i == 0 ? -5 : 5),
                               y: (start.y + end.y) * 0.5 + 3)
            path.addQuadCurve(to: end, control: ctrl)

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = path

            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0.35, 1.12, 0.95, 0.72]
            scale.keyTimes = [0, 0.22, 0.65, 1.0]

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.0, 0.96, 0.88, 0.0]
            fade.keyTimes = [0, 0.18, 0.68, 1.0]

            let group = CAAnimationGroup()
            group.animations = [move, scale, fade]
            group.duration = duration
            group.beginTime = CACurrentMediaTime() + delay
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = true

            CATransaction.begin()
            CATransaction.setCompletionBlock {
                pLayer.removeFromSuperlayer()
            }
            pLayer.add(group, forKey: "floatUp")
            CATransaction.commit()
        }
    }

    // MARK: - Hover Head-Rubbing ("撸猫")

    override func mouseExited(with event: NSEvent) {
        resetRubDetector()
    }

    override func mouseMoved(with event: NSEvent) {
        guard NSEvent.pressedMouseButtons == 0, !didDrag else { return }
        let local = convert(event.locationInWindow, from: nil)
        guard spriteRect.contains(local) else {
            resetRubDetector()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - rubWindowStart > 0.95 {
            rubWindowStart = now
            rubDistance = 0
            rubReversals = 0
            lastHoverDir = 0
        }
        if let prevX = lastHoverX {
            let dx = local.x - prevX
            if abs(dx) >= 2.0 {
                let dir = dx > 0 ? 1 : -1
                if lastHoverDir != 0 && dir != lastHoverDir {
                    rubReversals += 1
                }
                lastHoverDir = dir
                rubDistance += abs(dx)
                lastHoverX = local.x

                if rubReversals >= 1 && rubDistance >= 22 && (now - lastRubTriggered) >= 0.55 {
                    lastRubTriggered = now
                    rubDistance = 0
                    rubReversals = 0
                    rubWindowStart = now
                    onHoverRub()
                }
            }
        } else {
            lastHoverX = local.x
            rubWindowStart = now
        }
    }

    private func resetRubDetector() {
        lastHoverX = nil
        lastHoverDir = 0
        rubDistance = 0
        rubReversals = 0
    }

    // MARK: - Click & Drag

    override func mouseDown(with event: NSEvent) {
        mouseDownScreen = NSEvent.mouseLocation
        lastDragScreen = mouseDownScreen
        didDrag = false
        resetRubDetector()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownScreen, let prev = lastDragScreen else { return }
        let now = NSEvent.mouseLocation
        if !didDrag {
            if hypot(now.x - start.x, now.y - start.y) < 5 { return }
            didDrag = true
            pendingSingleClick?.cancel()
            pendingSingleClick = nil
            onDragBegan()
        }
        let delta = CGSize(width: now.x - prev.x, height: now.y - prev.y)
        lastDragScreen = now
        onDragMoved(delta)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownScreen = nil
            lastDragScreen = nil
            didDrag = false
        }
        if didDrag {
            clickClassifier.reset()
            onDragEnded()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let loc = NSEvent.mouseLocation
        if clickClassifier.registerClick(at: now, location: loc) {
            pendingSingleClick?.cancel()
            pendingSingleClick = nil
            onDoubleClick()
        } else {
            let work = DispatchWorkItem { [weak self] in
                self?.onSingleClick()
            }
            pendingSingleClick?.cancel()
            pendingSingleClick = work
            DispatchQueue.main.asyncAfter(deadline: .now() + PetClickClassifier.maxDoubleClickInterval, execute: work)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick()
    }

    override func resetCursorRects() {
        addCursorRect(spriteRect, cursor: .pointingHand)
    }
}

@MainActor
final class PetDisplay {
    struct Callbacks {
        let isSnowPaused: () -> Bool
        let allPacks: () -> [LoadedPetPack]
        let selectedPackID: () -> String
        let onToggleSnow: () -> Void
        let onSelectPet: (String) -> Void
    }

    private struct FrameKey: Equatable {
        let packID: String
        let kind: PetAnimationKind
        let frameIndex: Int
        let facingLeft: Bool
        let dockEdge: PetDockEdge
    }

    private let panel: PetPanel
    private let view: PetView
    private let controller = PetController()
    private let pill = PetPillController()
    private let callbacks: Callbacks
    private var pack: LoadedPetPack
    private var layout: DisplayLayout
    private var lastFrameKey: FrameKey?
    private var lastSyncedFrame: NSRect?
    private var lastReactionSeq: UInt64 = 0
    private var breathFlip: CGFloat = 1
    private var visible = false

    init(layout: DisplayLayout, pack: LoadedPetPack, callbacks: Callbacks) {
        self.layout = layout
        self.pack = pack
        self.callbacks = callbacks
        let size = pack.manifest.displaySize

        let savedX = UserDefaults.standard.object(forKey: "petPosX") as? Double
        let savedY = UserDefaults.standard.object(forKey: "petPosY") as? Double
        if let sx = savedX, let sy = savedY {
            controller.restorePosition(CGPoint(x: sx, y: sy), panelSize: layout.panel.size, petSize: size)
        }

        let panelRect = Self.panelFrame(for: controller.currentPosition, spriteSize: size, layout: layout)

        var displayRef: PetDisplay?
        view = PetView(
            spriteSize: size,
            onSingleClick: { displayRef?.handleSingleClick() },
            onDoubleClick: { displayRef?.handleDoubleClick() },
            onRightClick: { displayRef?.toggleFloatingPill() },
            onHoverRub: { displayRef?.handleHoverRub() },
            onDragBegan: { displayRef?.handleDragBegan() },
            onDragMoved: { delta in displayRef?.handleDragMoved(delta) },
            onDragEnded: { displayRef?.handleDragEnded() }
        )

        panel = PetPanel(contentRect: panelRect, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 2)
        panel.collectionBehavior = SnowDisplay.behavior
        panel.contentView = view
        panel.setFrame(panelRect, display: false)

        displayRef = self
    }

    private static func panelFrame(for pos: CGPoint, spriteSize: CGSize, layout: DisplayLayout) -> NSRect {
        let total = PetView.totalSize(for: spriteSize)
        return NSRect(
            x: (layout.panel.minX + pos.x - PetView.padX).rounded(),
            y: (layout.panel.minY + pos.y - PetView.padBottom).rounded(),
            width: total.width,
            height: total.height
        )
    }

    private func petScreenRect() -> NSRect {
        let pos = controller.currentPosition
        let size = pack.manifest.displaySize
        return NSRect(
            x: (layout.panel.minX + pos.x).rounded(),
            y: (layout.panel.minY + pos.y).rounded(),
            width: size.width,
            height: size.height
        )
    }

    private func handleSingleClick() {
        pill.close(animated: true)
        controller.triggerPat()
    }

    private func handleHoverRub() {
        guard !pill.isShown else { return }
        controller.triggerRub()
    }

    private func handleDoubleClick() {
        pill.close(animated: true)
        if !controller.triggerClear() {
            controller.triggerPat()
        }
    }

    private func handleDragBegan() {
        pill.close(animated: false)
        controller.beginDrag()
    }

    private func handleDragMoved(_ delta: CGSize) {
        let cur = controller.currentPosition
        let next = CGPoint(x: cur.x + delta.width, y: cur.y + delta.height)
        controller.updateDrag(to: next, panelSize: layout.panel.size, petSize: pack.manifest.displaySize)
        syncPanelFrame()
    }

    private func handleDragEnded() {
        controller.endDrag(panelSize: layout.panel.size, petSize: pack.manifest.displaySize)
        savePosition()
        syncPanelFrame()
    }

    private func savePosition() {
        let pos = controller.currentPosition
        UserDefaults.standard.set(Double(pos.x), forKey: "petPosX")
        UserDefaults.standard.set(Double(pos.y), forKey: "petPosY")
    }

    private func syncPanelFrame() {
        let rect = Self.panelFrame(
            for: controller.currentPosition,
            spriteSize: pack.manifest.displaySize,
            layout: layout
        )
        if lastSyncedFrame != rect {
            lastSyncedFrame = rect
            panel.setFrame(rect, display: false)
        }
    }

    private func toggleFloatingPill() {
        if pill.isShown {
            pill.close(animated: true)
            return
        }
        let actions = PetPillController.Actions(
            dockEdge: controller.currentDockEdge,
            canClearSnow: controller.canClearSnow,
            isSnowPaused: callbacks.isSnowPaused(),
            selectedPackID: callbacks.selectedPackID(),
            packs: callbacks.allPacks(),
            onClearSnow: { [weak self] in _ = self?.controller.triggerClear() },
            onCycleAction: { [weak self] in
                guard let self else { return }
                self.controller.cycleCozyAction(pack: self.pack.manifest)
            },
            onSelectPet: { [weak self] id in self?.callbacks.onSelectPet(id) },
            onReturnBottom: { [weak self] in
                guard let self else { return }
                self.controller.resetHome()
                self.savePosition()
                self.syncPanelFrame()
            },
            onToggleSnow: { [weak self] in self?.callbacks.onToggleSnow() }
        )
        pill.show(relativeTo: petScreenRect(), visibleBounds: layout.panel, actions: actions)
    }

    func setPack(_ newPack: LoadedPetPack) {
        if pack.manifest.id != newPack.manifest.id {
            pack.releaseSheetCache()
        }
        pack = newPack
        lastFrameKey = nil
        let size = pack.manifest.displaySize
        controller.restorePosition(controller.currentPosition, panelSize: layout.panel.size, petSize: size)
        view.setSpriteSize(size)
        syncPanelFrame()
    }

    func updateLayout(_ newLayout: DisplayLayout) {
        guard layout != newLayout else { return }
        layout = newLayout
        controller.restorePosition(controller.currentPosition, panelSize: layout.panel.size, petSize: pack.manifest.displaySize)
        syncPanelFrame()
    }

    func triggerClear() {
        _ = controller.triggerClear()
    }

    func returnHome() {
        controller.resetHome()
        savePosition()
        syncPanelFrame()
    }

    func step(dt: TimeInterval, visibility: CGFloat, enabled: Bool, onSweep: (CGFloat, CGFloat, CGFloat) -> Void) {
        let shouldShow = enabled && visibility > 0.01
        if !shouldShow {
            pill.close(animated: false)
            if visible {
                panel.orderOut(nil)
                visible = false
            }
            return
        }

        let snap = controller.step(
            dt: dt,
            panelSize: layout.panel.size,
            pack: pack.manifest,
            onSweep: onSweep
        )

        syncPanelFrame()

        let ignoreMouse = snap.isClearing
        if panel.ignoresMouseEvents != ignoreMouse {
            panel.ignoresMouseEvents = ignoreMouse
        }

        let key = FrameKey(
            packID: pack.manifest.id,
            kind: snap.animationKind,
            frameIndex: snap.frameIndex,
            facingLeft: snap.facingLeft,
            dockEdge: snap.dockEdge
        )
        if key != lastFrameKey {
            let prevFrame = lastFrameKey?.frameIndex
            lastFrameKey = key
            let img = pack.frame(for: snap.animationKind, index: snap.frameIndex)
            view.update(
                image: img,
                pixelated: pack.manifest.pixelated,
                facingLeft: snap.facingLeft,
                dockEdge: snap.dockEdge
            )
            if snap.dockEdge == .top && !snap.isEdgeActive && snap.frameIndex == 1 && prevFrame == 0 {
                breathFlip = -breathFlip
                view.playGentleHangBreath(direction: breathFlip)
            }
        }

        if let reaction = snap.lastReaction, reaction.sequence != lastReactionSeq {
            lastReactionSeq = reaction.sequence
            view.playReaction(reaction)
        }

        let alpha = visibility * visibility * (3 - 2 * visibility)
        if abs(panel.alphaValue - alpha) > 0.005 {
            panel.alphaValue = alpha
        }
        if !visible {
            panel.orderFrontRegardless()
            visible = true
        }
    }

    func close() {
        pill.close(animated: false)
        panel.close()
    }
}

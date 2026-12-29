import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SnowCore
import SnowPet
import SnowRender

enum ReadmeAssets {
    private static let scale: CGFloat = 1.5
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: true])

    @MainActor
    static func generate(outputDirectory: URL) throws {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let petsRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Pets", isDirectory: true)
        let packs = loadBundledPacks(from: petsRoot)
        guard let whale = packs.first(where: { $0.manifest.id == "whale-chan" }),
              let oneko = packs.first(where: { $0.manifest.id == "oneko" }),
              let ferris = packs.first(where: { $0.manifest.id == "ferris" }),
              let capy = packs.first(where: { $0.manifest.id == "capybara" }) else {
            throw LabError("Missing bundled pets under Resources/Pets")
        }

        try renderHero(light: false, packs: packs, activePet: whale,
                       to: outputDirectory.appendingPathComponent("hero-dark.png"))
        try renderHero(light: true, packs: packs, activePet: whale,
                       to: outputDirectory.appendingPathComponent("hero-light.png"))
        try renderPhysicsAndGlassCard(packs: packs, activePet: whale,
                                      to: outputDirectory.appendingPathComponent("card-physics-glass.png"))
        try renderCompanionsCard(whale: whale, oneko: oneko, ferris: ferris, capy: capy,
                                 to: outputDirectory.appendingPathComponent("card-companions.png"))
    }

    /// Renders an 8.5s (153-frame @ 18fps) authentic real-engine demo sequence showcasing:
    /// calm snowfall -> window drag gravity collapse -> window minimize collapse -> petting & floor sweep.
    @MainActor
    static func generateDemoFrames(outputDirectory: URL) throws {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let petsRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Pets", isDirectory: true)
        let packs = loadBundledPacks(from: petsRoot)
        guard let whale = packs.first(where: { $0.manifest.id == "whale-chan" }) else {
            throw LabError("Missing whale-chan pet under Resources/Pets")
        }

        let fps = 18
        let totalFrames = 153
        let dt = 1.0 / Double(fps)
        let desktopSize = CGSize(width: 1440, height: 900)
        let pad: CGFloat = 24
        let canvasSize = CGSize(width: desktopSize.width + pad * 2, height: desktopSize.height + pad * 2)
        let renderScale: CGFloat = 2.0 / 3.0 // -> 992x632 crisp even frame
        let screenRect = CGRect(origin: .zero, size: desktopSize)

        let ideRect = CGRect(x: 68, y: 122, width: 790, height: 585)
        let baseTermRect = CGRect(x: 660, y: 392, width: 650, height: 395)
        let browserRect = CGRect(x: 560, y: 74, width: 740, height: 405)

        // Pre-render static desktop backdrop (wallpaper + menu bar) once for speed
        let bgImage = try renderImage(size: desktopSize, customScale: renderScale) { ctx in
            drawDevWallpaper(in: ctx, size: desktopSize, light: false)
            drawEnglishMenuBar(in: ctx, width: desktopSize.width, light: false, highlightSnow: false)
        }

        let engine = SnowEngine(screen: screenRect, seed: 42)
        let initialWindows = [
            SnowWindow(id: 2, frame: baseTermRect),
            SnowWindow(id: 1, frame: ideRect),
            SnowWindow(id: 3, frame: browserRect)
        ]
        let warmSnap = WindowSnapshot(windows: initialWindows, fullscreen: false)
        for _ in 0..<(24 * 80) {
            _ = engine.step(dt: 1.0 / 24, snapshot: warmSnap, cursor: nil, density: .light)
        }

        func smoothstep(_ t: CGFloat) -> CGFloat {
            let x = max(0, min(1, t))
            return x * x * (3 - 2 * x)
        }

        var petX: CGFloat = 34
        let petSize: CGFloat = 84

        for idx in 0..<totalFrames {
            // Scene 2 (frames 34..68): Smoothly drag Terminal window right & down
            let dragT: CGFloat
            if idx < 34 { dragT = 0 }
            else if idx <= 68 { dragT = smoothstep(CGFloat(idx - 34) / 34.0) }
            else { dragT = 1 }
            let termRect = baseTermRect.offsetBy(dx: 108 * dragT, dy: 58 * dragT)

            // Scene 3 (frames 74..78): Minimize Browser window -> immediate gravity collapse!
            let browserPresent = idx < 76
            let browserShrink: CGFloat = (idx >= 73 && idx < 76) ? CGFloat(idx - 72) / 4.0 : 0

            var activeWindows: [SnowWindow] = [
                SnowWindow(id: 2, frame: termRect),
                SnowWindow(id: 1, frame: ideRect)
            ]
            if browserPresent {
                activeWindows.append(SnowWindow(id: 3, frame: browserRect))
            }

            let snap = WindowSnapshot(windows: activeWindows, fullscreen: false, spaceTransition: false)
            let snowFrame = engine.step(dt: dt, snapshot: snap, cursor: nil, density: .light)

            // Scene 4 (frames 118..152): Whale-chan sweeps bottom snow clean!
            let petKind: PetAnimationKind
            let petFrameIdx: Int
            var flipPet = false
            if idx < 104 {
                petKind = .read
                petFrameIdx = (idx / 10) % 4
            } else if idx < 118 {
                petKind = .happy
                petFrameIdx = (idx / 4) % 4
            } else {
                petKind = .clear
                petFrameIdx = (idx / 3) % 4
                let sweepT = CGFloat(idx - 118) / 34.0
                let nextX = 34 + smoothstep(sweepT) * 1240
                engine.sweepFloor(at: nextX + petSize * 0.5, radius: 56, direction: 1)
                petX = nextX
                flipPet = false
            }

            let frameImg = try renderImage(size: canvasSize, customScale: renderScale) { ctx in
                let borderColors = [hex(0x0b1120), hex(0x16223a), hex(0x0e1628)]
                drawGradient(in: ctx, rect: CGRect(origin: .zero, size: canvasSize),
                             colors: borderColors, start: .zero,
                             end: CGPoint(x: canvasSize.width, y: canvasSize.height))

                let frameRect = CGRect(x: pad, y: pad, width: desktopSize.width, height: desktopSize.height)
                let bezel = CGPath(roundedRect: frameRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: hex(0x020617, 0.56))
                ctx.setFillColor(hex(0x0b101b))
                ctx.addPath(bezel)
                ctx.fillPath()
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(bezel)
                ctx.clip()
                ctx.translateBy(x: frameRect.minX, y: frameRect.minY)

                drawImageFlipped(bgImage, in: ctx, rect: CGRect(origin: .zero, size: desktopSize))

                if browserPresent {
                    if browserShrink > 0 {
                        ctx.saveGState()
                        let sc = 1 - browserShrink * 0.35
                        let cx = browserRect.midX
                        let cy = browserRect.maxY + browserShrink * 120
                        ctx.translateBy(x: cx, y: cy)
                        ctx.scaleBy(x: sc, y: sc)
                        ctx.translateBy(x: -browserRect.midX, y: -browserRect.maxY)
                        ctx.setAlpha(1 - browserShrink * 0.75)
                        drawDocsBrowserWindow(in: ctx, rect: browserRect, light: false)
                        ctx.restoreGState()
                    } else {
                        drawDocsBrowserWindow(in: ctx, rect: browserRect, light: false)
                    }
                }
                drawIDEWindow(in: ctx, rect: ideRect, light: false)
                drawTerminalWindow(in: ctx, rect: termRect, light: false)

                // Real SnowPainter output (accumulated snow + collapsing fragments + floor snow)
                SnowPainter.draw(snowFrame, in: ctx, screen: screenRect, opacity: 0.96, tone: .dark)

                // Whale-chan sprite
                let bounceY: CGFloat = (petKind == .happy) ? -abs(sin(CGFloat(idx - 104) * 0.55)) * 10 : 0
                let petRect = CGRect(x: petX, y: desktopSize.height - petSize - 2 + bounceY,
                                     width: petSize, height: petSize)
                if let sprite = whale.frame(for: petKind, index: petFrameIdx) {
                    drawPixelSprite(sprite, in: ctx, rect: petRect, flipX: flipPet)
                }

                // Floating pixel hearts during happy petting scene (frames 104..119)
                if idx >= 104 && idx < 120 {
                    let t = CGFloat(idx - 104) / 16.0
                    let alpha = min(1, t * 4) * max(0, 1 - max(0, (t - 0.65) / 0.35))
                    ctx.saveGState()
                    ctx.setAlpha(alpha)
                    drawPixelHeart(in: ctx, at: CGPoint(x: petX + 26 - t * 8, y: desktopSize.height - 92 - t * 28), size: 12)
                    drawPixelHeart(in: ctx, at: CGPoint(x: petX + 62 + t * 10, y: desktopSize.height - 96 - t * 34), size: 10)
                    ctx.restoreGState()
                }

                // Subtle pointer cue during drag & minimize click
                if idx >= 30 && idx <= 70 {
                    let pt = CGPoint(x: termRect.minX + 190, y: termRect.minY + 18)
                    drawSubtleCursor(in: ctx, at: pt)
                } else if idx >= 71 && idx <= 76 {
                    let pt = CGPoint(x: browserRect.minX + 42, y: browserRect.minY + 20)
                    drawSubtleCursor(in: ctx, at: pt)
                }

                ctx.restoreGState()

                ctx.setStrokeColor(hex(0xffffff, 0.14))
                ctx.setLineWidth(1)
                ctx.addPath(bezel)
                ctx.strokePath()
            }

            let fileURL = outputDirectory.appendingPathComponent(String(format: "frame_%04d.png", idx))
            try writePNG(frameImg, to: fileURL)
        }
    }

    private static func drawSubtleCursor(in ctx: CGContext, at p: CGPoint) {
        let arrow = CGMutablePath()
        arrow.move(to: p)
        arrow.addLine(to: CGPoint(x: p.x, y: p.y + 18))
        arrow.addLine(to: CGPoint(x: p.x + 4.8, y: p.y + 13.8))
        arrow.addLine(to: CGPoint(x: p.x + 8.6, y: p.y + 20.5))
        arrow.addLine(to: CGPoint(x: p.x + 11.2, y: p.y + 19.2))
        arrow.addLine(to: CGPoint(x: p.x + 7.4, y: p.y + 12.6))
        arrow.addLine(to: CGPoint(x: p.x + 13.2, y: p.y + 12.4))
        arrow.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: hex(0x000000, 0.55))
        ctx.addPath(arrow)
        ctx.setFillColor(hex(0x0f172a))
        ctx.fillPath()
        ctx.addPath(arrow)
        ctx.setStrokeColor(hex(0xffffff, 0.95))
        ctx.setLineWidth(1.4)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func loadBundledPacks(from root: URL) -> [LoadedPetPack] {
        let order = ["whale-chan", "oneko", "ferris", "capybara"]
        return order.compactMap { slug in
            try? PetPackLoader.load(from: root.appendingPathComponent(slug, isDirectory: true), sourceTag: "built-in")
        }
    }

    // MARK: - Hero Dark & Hero Light (Authentic English macOS Developer Desktop)

    @MainActor
    private static func renderHero(
        light: Bool,
        packs: [LoadedPetPack],
        activePet: LoadedPetPack,
        to url: URL
    ) throws {
        let pad: CGFloat = 38
        let desktopSize = CGSize(width: 1440, height: 900)
        let canvasSize = CGSize(width: desktopSize.width + pad * 2, height: desktopSize.height + pad * 2)
        let screenRect = CGRect(origin: .zero, size: desktopSize)

        // Authentic 3-window developer workspace (front-to-back order for exact snow occlusion)
        let ideRect      = CGRect(x: 68, y: 112, width: 790, height: 595)
        let termRect     = CGRect(x: 694, y: 408, width: 668, height: 406)
        let browserRect  = CGRect(x: 562, y: 78, width: 730, height: 420)

        // Front-to-back: Terminal in front, IDE middle, Docs/Browser back
        let windows = [
            SnowWindow(id: 2, frame: termRect),
            SnowWindow(id: 1, frame: ideRect),
            SnowWindow(id: 3, frame: browserRect)
        ]

        let engine = SnowEngine(screen: screenRect, seed: light ? 71 : 42)
        let snap = WindowSnapshot(windows: windows, fullscreen: false)
        var snowFrame = SnowFrame(particles: [], frost: [])
        for _ in 0..<(24 * 105) {
            snowFrame = engine.step(dt: 1.0 / 24, snapshot: snap, cursor: nil, density: .light)
        }

        let desktopImage = try renderImage(size: desktopSize) { ctx in
            drawDevWallpaper(in: ctx, size: desktopSize, light: light)
            drawEnglishMenuBar(in: ctx, width: desktopSize.width, light: light, highlightSnow: !light)

            // Draw back-to-front windows
            drawDocsBrowserWindow(in: ctx, rect: browserRect, light: light)
            drawIDEWindow(in: ctx, rect: ideRect, light: light)
            drawTerminalWindow(in: ctx, rect: termRect, light: light)

            // Real SnowPainter snow ledges & snowflakes (strictly clipped behind overlapping windows)
            SnowPainter.draw(snowFrame, in: ctx, screen: screenRect, opacity: 0.96,
                             tone: light ? .light : .dark)

            // Whale-chan in bottom-left cozy corner
            let petSize: CGFloat = 84
            let petRect = CGRect(x: 24, y: desktopSize.height - petSize - 2, width: petSize, height: petSize)
            if let sprite = activePet.frame(for: light ? .idle : .read, index: light ? 0 : 1) {
                drawPixelSprite(sprite, in: ctx, rect: petRect, flipX: false)
            }
        }

        // Compose inside Myon-style soft gradient frame with zero marketing copy
        let finalImage = try renderImage(size: canvasSize) { ctx in
            let borderColors = light
                ? [hex(0xdcebf7), hex(0xeff4fb), hex(0xd5e4f4)]
                : [hex(0x0b1120), hex(0x16223a), hex(0x0e1628)]
            drawGradient(in: ctx, rect: CGRect(origin: .zero, size: canvasSize),
                         colors: borderColors, start: .zero,
                         end: CGPoint(x: canvasSize.width, y: canvasSize.height))

            let frameRect = CGRect(x: pad, y: pad, width: desktopSize.width, height: desktopSize.height)
            let bezel = CGPath(roundedRect: frameRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 48,
                          color: hex(0x020617, light ? 0.18 : 0.62))
            ctx.setFillColor(hex(light ? 0xffffff : 0x0b101b))
            ctx.addPath(bezel)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(bezel)
            ctx.clip()
            drawImageFlipped(desktopImage, in: ctx, rect: frameRect)

            if !light {
                // Dark hero: frosted Liquid Glass Menu Bar Card beneath top-right snowflake icon
                let cardRect = CGRect(
                    x: frameRect.minX + 1072,
                    y: frameRect.minY + 34,
                    width: 268,
                    height: 350
                )
                drawLiquidGlassMenuCard(
                    in: ctx,
                    rect: cardRect,
                    backdrop: desktopImage,
                    backdropOrigin: frameRect.origin,
                    packs: packs,
                    selectedID: activePet.manifest.id,
                    light: false
                )
            } else {
                // Light hero: Floating Liquid Glass Micro-Pill (expanded Dynamic-Island) above Whale-chan
                let pillRect = CGRect(
                    x: frameRect.minX + 24,
                    y: frameRect.maxY - 86 - 108,
                    width: 196,
                    height: 98
                )
                drawLiquidGlassMicroPill(
                    in: ctx,
                    rect: pillRect,
                    backdrop: desktopImage,
                    backdropOrigin: frameRect.origin,
                    packs: packs,
                    selectedID: activePet.manifest.id,
                    expanded: true,
                    canClear: true,
                    light: true
                )
                drawPixelHeart(in: ctx, at: CGPoint(x: frameRect.minX + 104, y: frameRect.maxY - 74), size: 12)
            }
            ctx.restoreGState()

            ctx.setStrokeColor(hex(light ? 0x0f172a : 0xffffff, light ? 0.10 : 0.15))
            ctx.setLineWidth(1)
            ctx.addPath(bezel)
            ctx.strokePath()
        }

        try writePNG(finalImage, to: url)
    }

    // MARK: - Developer Desktop Drawing Primitives

    private static func drawDevWallpaper(in ctx: CGContext, size: CGSize, light: Bool) {
        let base = light
            ? [hex(0xdce8f5), hex(0xeef4fa), hex(0xd4e2f2)]
            : [hex(0x0b1220), hex(0x132038), hex(0x0d1526)]
        drawGradient(in: ctx, rect: CGRect(origin: .zero, size: size), colors: base,
                     start: .zero, end: CGPoint(x: size.width, y: size.height))

        // Subtle Apple-style abstract mesh aurora glows
        let orbs: [(CGPoint, CGFloat, CGColor)] = light
            ? [
                (CGPoint(x: size.width * 0.22, y: size.height * 0.24), 520, hex(0x93c5fd, 0.34)),
                (CGPoint(x: size.width * 0.80, y: size.height * 0.30), 560, hex(0xc7d2fe, 0.30)),
                (CGPoint(x: size.width * 0.55, y: size.height * 0.82), 620, hex(0xbae6fd, 0.32))
            ]
            : [
                (CGPoint(x: size.width * 0.20, y: size.height * 0.22), 540, hex(0x1d4ed8, 0.24)),
                (CGPoint(x: size.width * 0.82, y: size.height * 0.28), 580, hex(0x4f46e5, 0.20)),
                (CGPoint(x: size.width * 0.50, y: size.height * 0.86), 620, hex(0x0ea5e9, 0.16))
            ]
        for (center, radius, tint) in orbs {
            guard let grad = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [tint, tint.copy(alpha: 0)!] as CFArray,
                locations: [0, 1]
            ) else { continue }
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius, options: [])
        }
    }

    private static func drawEnglishMenuBar(in ctx: CGContext, width: CGFloat, light: Bool, highlightSnow: Bool) {
        let barH: CGFloat = 29
        ctx.setFillColor(hex(light ? 0xffffff : 0x090d16, light ? 0.58 : 0.48))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: barH))
        ctx.setFillColor(hex(light ? 0x0f172a : 0xffffff, 0.08))
        ctx.fill(CGRect(x: 0, y: barH - 0.5, width: width, height: 0.5))

        let ink = hex(light ? 0x0f172a : 0xf1f5f9, 0.92)
        drawText("", in: ctx, at: CGPoint(x: 20, y: 20), size: 15.5, weight: .semibold, color: ink)
        drawText("Finder", in: ctx, at: CGPoint(x: 48, y: 19), size: 13, weight: .semibold, color: ink)
        drawText("File    Edit    View    Go    Window    Help",
                 in: ctx, at: CGPoint(x: 108, y: 19), size: 12.5, weight: .regular, color: ink)

        drawMenuBarSnowflake(in: ctx, x: 1204, y: 14.5, light: light, highlighted: highlightSnow)
        drawSymbol("wifi", in: ctx, center: CGPoint(x: 1236, y: 14.5), size: 11.5, color: ink)
        // Battery
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(1)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1255, y: 9.5, width: 21, height: 10),
                           cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.strokePath()
        ctx.setFillColor(ink)
        ctx.fill(CGRect(x: 1257, y: 11.5, width: 15, height: 6))
        ctx.fill(CGRect(x: 1277, y: 13, width: 1.5, height: 3))
        drawText("Mon Dec 29   11:42", in: ctx, at: CGPoint(x: 1292, y: 19), size: 12.5, weight: .medium, color: ink)
    }

    private static func drawWindowShell(in ctx: CGContext, rect: CGRect, light: Bool, front: Bool, bgHex: Int) {
        let shape = CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: front ? 46 : 32,
                      color: hex(0x020617, light ? (front ? 0.22 : 0.14) : (front ? 0.56 : 0.38)))
        ctx.setFillColor(hex(bgHex))
        ctx.addPath(shape)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.setStrokeColor(hex(light ? 0x0f172a : 0xffffff, light ? 0.11 : 0.11))
        ctx.setLineWidth(0.9)
        ctx.addPath(shape)
        ctx.strokePath()
    }

    private static func drawTrafficLights(in ctx: CGContext, origin: CGPoint, active: Bool) {
        let colors = active ? [0xff5f57, 0xfebc2e, 0x28c840] : [0x64748b, 0x64748b, 0x64748b]
        for (i, c) in colors.enumerated() {
            ctx.setFillColor(hex(c, active ? 1 : 0.45))
            ctx.fillEllipse(in: CGRect(x: origin.x + CGFloat(i) * 19, y: origin.y, width: 11.5, height: 11.5))
        }
    }

    private static func drawDocsBrowserWindow(in ctx: CGContext, rect: CGRect, light: Bool) {
        let bg = light ? 0xffffff : 0x161b22
        let chrome = light ? 0xf6f8fa : 0x0d1117
        let ink = hex(light ? 0x0f172a : 0xe6edf3)
        let dim = hex(light ? 0x64748b : 0x8b949e)
        let border = hex(light ? 0x0f172a : 0xffffff, 0.08)

        drawWindowShell(in: ctx, rect: rect, light: light, front: false, bgHex: bg)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.clip()

        // Top Safari toolbar
        ctx.setFillColor(hex(chrome))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 42))
        ctx.setFillColor(border)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY + 42, width: rect.width, height: 0.7))
        drawTrafficLights(in: ctx, origin: CGPoint(x: rect.minX + 16, y: rect.minY + 15), active: false)

        // URL pill
        let urlPill = CGRect(x: rect.midX - 150, y: rect.minY + 9, width: 300, height: 24)
        ctx.setFillColor(hex(light ? 0xeef2f6 : 0x21262d))
        ctx.addPath(CGPath(roundedRect: urlPill, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.fillPath()
        drawText("github.com/Sawtone/quiet-snow", in: ctx, at: CGPoint(x: urlPill.midX, y: urlPill.minY + 16),
                 size: 11.5, weight: .medium, color: dim, center: true)

        // Repo overview
        drawText("Sawtone / quiet-snow", in: ctx, at: CGPoint(x: rect.minX + 34, y: rect.minY + 78),
                 size: 15, weight: .semibold, color: ink)
        drawTagPill("Public · MIT", in: ctx, center: CGPoint(x: rect.minX + 244, y: rect.minY + 73), dark: !light)

        // Subtle GitHub file table rows
        let rows = [
            ("Sources/SnowCore", "Deterministic physics, ledges & floor snow", "2m ago"),
            ("Sources/SnowRender", "Single-draw Metal GPU & Quartz fallback", "4m ago"),
            ("Sources/SnowPet", "4-edge companion state machine & Codex loader", "12m ago"),
            ("Sources/QuietSnow", "macOS 26 Liquid Glass card & micro-pill", "18m ago"),
            ("Tests/", "42 unit & Metal parity tests passing", "just now")
        ]
        let tableX = rect.minX + 34
        let tableW = rect.width - 68
        for (i, r) in rows.enumerated() {
            let y = rect.minY + 110 + CGFloat(i) * 38
            ctx.setFillColor(hex(light ? 0xf8fafc : 0x1c2128, i % 2 == 0 ? 0.7 : 0.3))
            ctx.fill(CGRect(x: tableX, y: y, width: tableW, height: 37))
            ctx.setFillColor(border)
            ctx.fill(CGRect(x: tableX, y: y + 37, width: tableW, height: 0.6))
            drawSymbol("folder.fill", in: ctx, center: CGPoint(x: tableX + 16, y: y + 18.5),
                       size: 11, color: hex(0x58a6ff))
            drawMono(r.0, in: ctx, at: CGPoint(x: tableX + 32, y: y + 23), size: 11.5, color: ink)
            drawText(r.1, in: ctx, at: CGPoint(x: tableX + 225, y: y + 23), size: 11.5, weight: .regular, color: dim)
            drawText(r.2, in: ctx, at: CGPoint(x: tableX + tableW - 64, y: y + 23), size: 11, weight: .regular, color: dim)
        }
        ctx.restoreGState()
    }

    private static func drawIDEWindow(in ctx: CGContext, rect: CGRect, light: Bool) {
        let bg = light ? 0xfbfcfd : 0x131720
        let sideBg = light ? 0xf3f5f8 : 0x0f131b
        let barBg = light ? 0xf6f8fa : 0x10141c
        let ink = hex(light ? 0x1e293b : 0xe2e8f0)
        let dim = hex(light ? 0x94a3b8 : 0x64748b)
        let border = hex(light ? 0x0f172a : 0xffffff, 0.08)

        let kw = hex(light ? 0x7c3aed : 0xc084fc)
        let ty = hex(light ? 0x0369a1 : 0x7dd3fc)
        let fn = hex(light ? 0x2563eb : 0x60a5fa)
        let num = hex(light ? 0xd97706 : 0xfbbf24)
        let cmt = hex(light ? 0x64748b : 0x64748b)

        drawWindowShell(in: ctx, rect: rect, light: light, front: true, bgHex: bg)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.clip()

        // Titlebar + file tabs
        ctx.setFillColor(hex(barBg))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 38))
        ctx.setFillColor(border)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY + 38, width: rect.width, height: 0.7))
        drawTrafficLights(in: ctx, origin: CGPoint(x: rect.minX + 16, y: rect.minY + 13), active: true)

        let sideW: CGFloat = 186
        // Active tab
        let tab1 = CGRect(x: rect.minX + sideW, y: rect.minY, width: 158, height: 38)
        ctx.setFillColor(hex(bg))
        ctx.fill(tab1)
        ctx.setFillColor(hex(0x38bdf8))
        ctx.fill(CGRect(x: tab1.minX, y: tab1.maxY - 2, width: tab1.width, height: 2))
        drawMono("MetalSnow.swift", in: ctx, at: CGPoint(x: tab1.minX + 18, y: tab1.minY + 23), size: 11.5, color: ink)
        drawMono("SnowEngine.swift", in: ctx, at: CGPoint(x: tab1.maxX + 20, y: tab1.minY + 23), size: 11.5, color: dim)
        drawMono("PetController.swift", in: ctx, at: CGPoint(x: tab1.maxX + 158, y: tab1.minY + 23), size: 11.5, color: dim)

        // Left Explorer Sidebar
        ctx.setFillColor(hex(sideBg))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY + 38, width: sideW, height: rect.height - 62))
        ctx.setFillColor(border)
        ctx.fill(CGRect(x: rect.minX + sideW, y: rect.minY + 38, width: 0.7, height: rect.height - 62))

        let tree: [(String, Int, Bool)] = [
            ("QUIET-SNOW", 0, false),
            ("Sources", 0, false),
            ("SnowCore", 1, false),
            ("SnowEngine.swift", 2, false),
            ("Ledge.swift", 2, false),
            ("Snowfall.swift", 2, false),
            ("SnowRender", 1, false),
            ("MetalSnow.swift", 2, true),
            ("SnowPainter.swift", 2, false),
            ("SnowSurface.swift", 2, false),
            ("SnowPet", 1, false),
            ("PetController.swift", 2, false),
            ("PetPack.swift", 2, false),
            ("QuietSnow", 1, false),
            ("GlassChrome.swift", 2, false),
            ("SnowMenu.swift", 2, false),
            ("Package.swift", 0, false)
        ]
        for (i, item) in tree.enumerated() {
            let y = rect.minY + 56 + CGFloat(i) * 24
            if item.2 {
                ctx.setFillColor(hex(0x38bdf8, light ? 0.16 : 0.18))
                ctx.addPath(CGPath(roundedRect: CGRect(x: rect.minX + 8, y: y - 14, width: sideW - 16, height: 22),
                                   cornerWidth: 5, cornerHeight: 5, transform: nil))
                ctx.fillPath()
            }
            let x = rect.minX + 16 + CGFloat(item.1) * 14
            drawMono(item.0, in: ctx, at: CGPoint(x: x, y: y),
                     size: i == 0 ? 10 : 11.2,
                     color: item.2 ? ink : (i == 0 ? dim : (item.1 < 2 ? dim : ink)))
        }

        // Syntax-highlighted Swift/Metal code
        let codeX = rect.minX + sideW + 18
        let codeLines: [[(String, CGColor)]] = [
            [("import ", kw), ("CoreGraphics", ty)],
            [("import ", kw), ("Metal", ty)],
            [("import ", kw), ("SnowCore", ty)],
            [],
            [("// Single instanced draw call using a 3-slot shared ring buffer", cmt)],
            [("final class ", kw), ("MetalSnow", ty), (" {", ink)],
            [("    private let ", kw), ("queue: ", ink), ("MTLCommandQueue", ty)],
            [("    private let ", kw), ("pipeline: ", ink), ("MTLRenderPipelineState", ty)],
            [("    private var ", kw), ("quadBuffers: [", ink), ("MTLBuffer", ty), ("?] = [", ink), ("nil", kw), (", ", ink), ("nil", kw), (", ", ink), ("nil", kw), ("]", ink)],
            [],
            [("    func ", kw), ("encode", fn), ("(_ ", ink), ("frame: ", ink), ("SnowFrame", ty), (", ", ink), ("tone: ", ink), ("SnowTone", ty), (",", ink)],
            [("                into target: ", ink), ("MTLTexture", ty), (") -> ", ink), ("MTLCommandBuffer", ty), ("? {", ink)],
            [("        guard let ", kw), ("cmd = queue.", ink), ("makeCommandBuffer", fn), ("() ", ink), ("else ", kw), ("{ ", ink), ("return nil ", kw), ("}", ink)],
            [("        ", ink), ("prepare", fn), ("(frame, scale: ", ink), ("CGFloat", ty), ("(target.width) / screen.width)", ink)],
            [("        passDescriptor.colorAttachments[", ink), ("0", num), ("]?.texture = target", ink)],
            [("        guard let ", kw), ("enc = cmd.", ink), ("makeRenderCommandEncoder", fn), ("(descriptor: pass) ", ink), ("else ", kw), ("{ ", ink), ("return nil ", kw), ("}", ink)],
            [("        enc.", ink), ("setRenderPipelineState", fn), ("(pipeline)", ink)],
            [("        enc.", ink), ("setFragmentTexture", fn), ("(flake, index: ", ink), ("0", num), (")", ink)],
            [("        enc.", ink), ("drawPrimitives", fn), ("(type: .triangleStrip, vertexStart: ", ink), ("0", num), (",", ink)],
            [("                           vertexCount: ", ink), ("4", num), (", instanceCount: instances.count)", ink)],
            [("        enc.", ink), ("endEncoding", fn), ("()", ink)],
            [("        return ", kw), ("cmd", ink)],
            [("    }", ink)],
            [("}", ink)]
        ]

        // Highlight active line 19
        ctx.setFillColor(hex(0x38bdf8, light ? 0.08 : 0.08))
        ctx.fill(CGRect(x: rect.minX + sideW + 1, y: rect.minY + 56 + 18 * 21 - 15, width: rect.width - sideW - 1, height: 21))

        for (i, segments) in codeLines.enumerated() {
            let y = rect.minY + 62 + CGFloat(i) * 21
            drawMono(String(format: "%2d", i + 1), in: ctx, at: CGPoint(x: codeX, y: y), size: 11, color: dim)
            var x = codeX + 34
            for (seg, col) in segments {
                x += drawMonoMeasuring(seg, in: ctx, at: CGPoint(x: x, y: y), size: 11.8, color: col)
            }
        }

        // Bottom IDE status bar
        let statusY = rect.maxY - 24
        ctx.setFillColor(hex(barBg))
        ctx.fill(CGRect(x: rect.minX, y: statusY, width: rect.width, height: 24))
        ctx.setFillColor(border)
        ctx.fill(CGRect(x: rect.minX, y: statusY, width: rect.width, height: 0.7))
        drawMono("main   ·   Swift 6.0   ·   Metal 3", in: ctx, at: CGPoint(x: rect.minX + 16, y: statusY + 16), size: 10.5, color: dim)
        drawMono("Ln 19, Col 44   ·   UTF-8", in: ctx, at: CGPoint(x: rect.maxX - 178, y: statusY + 16), size: 10.5, color: dim)

        ctx.restoreGState()
    }

    private static func drawTerminalWindow(in ctx: CGContext, rect: CGRect, light: Bool) {
        let bg = light ? 0xffffff : 0x0d1118
        let bar = light ? 0xf5f7fa : 0x131823
        let ink = hex(light ? 0x1e293b : 0xe2e8f0)
        let dim = hex(light ? 0x64748b : 0x64748b)
        let green = hex(light ? 0x15803d : 0x4ade80)
        let cyan = hex(light ? 0x0284c7 : 0x38bdf8)
        let border = hex(light ? 0x0f172a : 0xffffff, 0.08)

        drawWindowShell(in: ctx, rect: rect, light: light, front: true, bgHex: bg)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.clip()

        ctx.setFillColor(hex(bar))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 34))
        ctx.setFillColor(border)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY + 34, width: rect.width, height: 0.7))
        drawTrafficLights(in: ctx, origin: CGPoint(x: rect.minX + 14, y: rect.minY + 11), active: true)
        drawMono("quiet-snow — zsh", in: ctx, at: CGPoint(x: rect.midX - 54, y: rect.minY + 21), size: 11.5, color: dim)

        let lines: [[(String, CGColor)]] = [
            [("~/dev/quiet-snow ", cyan), ("(main) ", dim), ("$ ", green), ("swift test -j 1", ink)],
            [("Building for debugging... Build complete! (1.36s)", dim)],
            [("  ✔ ", green), ("SnowCoreTests      ", ink), ("8 tests passed   (0.06s)", dim)],
            [("  ✔ ", green), ("SnowRenderTests    ", ink), ("8 tests passed   (0.09s · Metal parity)", dim)],
            [("  ✔ ", green), ("SnowPetTests       ", ink), ("5 tests passed   (0.06s · 4-edge + Codex)", dim)],
            [("  ✔ ", green), ("QuietSnowTests    ", ink), ("19 tests passed   (0.17s)", dim)],
            [],
            [("~/dev/quiet-snow ", cyan), ("(main) ", dim), ("$ ", green), ("./Scripts/package.sh && open QuietSnow.app", ink)],
            [("Building for production... Build complete! (3.66s)", dim)],
            [("QuietSnow.app: ", ink), ("valid on disk · satisfies Designated Requirement", green)],
            [],
            [("~/dev/quiet-snow ", cyan), ("(main) ", dim), ("$ ", green), ("swift run -c release SnowLab benchmark --mode metal", ink)],
            [("target=Metal(Apple M5)  fps=24  cpu=0.99%  rss=20.86MiB  dropped=0", cyan)],
            [],
            [("~/dev/quiet-snow ", cyan), ("(main) ", dim), ("$ ", green), ("▊", cyan)]
        ]

        for (i, segments) in lines.enumerated() {
            var x = rect.minX + 20
            let y = rect.minY + 60 + CGFloat(i) * 22
            for (seg, col) in segments {
                x += drawMonoMeasuring(seg, in: ctx, at: CGPoint(x: x, y: y), size: 11.5, color: col)
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Card 1 (P2): Gravity Collapse Physics & Liquid Glass Chrome (Clean Myon Gradient Border)

    @MainActor
    private static func renderPhysicsAndGlassCard(
        packs: [LoadedPetPack],
        activePet: LoadedPetPack,
        to url: URL
    ) throws {
        let pad: CGFloat = 42
        let gap: CGFloat = 24
        let simSize = CGSize(width: 720, height: 610)
        let glassPanelSize = CGSize(width: 680, height: 610)
        let size = CGSize(width: pad * 2 + simSize.width + gap + glassPanelSize.width,
                          height: pad * 2 + simSize.height)

        // Simulate real window-drag gravity collapse with SnowEngine!
        let simScreen = CGRect(origin: .zero, size: simSize)
        let topBefore = CGRect(x: 68, y: 120, width: 390, height: 220)
        let topAfter  = CGRect(x: 265, y: 142, width: 390, height: 220)
        let lowerWin  = CGRect(x: 56, y: 390, width: 410, height: 175)

        let engine = SnowEngine(screen: simScreen, seed: 2026)
        let beforeSnap = WindowSnapshot(windows: [
            SnowWindow(id: 1, frame: topBefore),
            SnowWindow(id: 2, frame: lowerWin)
        ], fullscreen: false)
        for _ in 0..<(24 * 95) {
            _ = engine.step(dt: 1.0 / 24, snapshot: beforeSnap, cursor: nil, density: .light)
        }
        let afterSnap = WindowSnapshot(windows: [
            SnowWindow(id: 1, frame: topAfter),
            SnowWindow(id: 2, frame: lowerWin)
        ], fullscreen: false)
        var collapseFrame = SnowFrame(particles: [], frost: [])
        for _ in 0..<14 {
            collapseFrame = engine.step(dt: 1.0 / 24, snapshot: afterSnap, cursor: nil, density: .light)
        }

        let physicsCanvas = try renderImage(size: simSize) { ctx in
            drawGradient(in: ctx, rect: simScreen, colors: [hex(0x142035), hex(0x1f3150), hex(0x121d30)],
                         start: .zero, end: CGPoint(x: 0, y: simSize.height))
            let ghostPath = CGPath(roundedRect: topBefore, cornerWidth: 12, cornerHeight: 12, transform: nil)
            ctx.saveGState()
            ctx.setStrokeColor(hex(0x93c5fd, 0.42))
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [6, 5])
            ctx.addPath(ghostPath)
            ctx.strokePath()
            ctx.restoreGState()
            drawMono("Previous position", in: ctx, at: CGPoint(x: topBefore.minX + 14, y: topBefore.minY + 24),
                     size: 11, color: hex(0x93c5fd, 0.78))

            let winContents: [(CGRect, String, [String])] = [
                (lowerWin, "README.md", [
                    "# QuietSnow",
                    "• Thin snow ledges settle only on exposed",
                    "  top edges of visible windows.",
                    "• Swiping Spaces keeps snow intact."
                ]),
                (topAfter, "SnowEngine.swift", [
                    "mutating func collapseOnMove(by dt: TimeInterval) {",
                    "    // Unsupported snow drops under gravity",
                    "    let fragments = ledge.releaseDetached()",
                    "    snowfall.spawn(fragments, gravity: 245)",
                    "}"
                ])
            ]
            for (rect, title, lines) in winContents {
                drawWindowShell(in: ctx, rect: rect, light: false, front: true, bgHex: 0x171d29)
                ctx.setFillColor(hex(0xffffff, 0.06))
                ctx.fill(CGRect(x: rect.minX, y: rect.minY + 34, width: rect.width, height: 0.7))
                drawTrafficLights(in: ctx, origin: CGPoint(x: rect.minX + 14, y: rect.minY + 11), active: true)
                drawMono(title, in: ctx, at: CGPoint(x: rect.midX - CGFloat(title.count) * 3.4, y: rect.minY + 21),
                         size: 11.5, color: hex(0x94a3b8))
                for (idx, line) in lines.enumerated() {
                    let isAccent = line.trimmingCharacters(in: .whitespaces).hasPrefix("//") || line.hasPrefix("#")
                    drawMono(line, in: ctx, at: CGPoint(x: rect.minX + 16, y: rect.minY + 60 + CGFloat(idx) * 23),
                             size: 11.2, color: isAccent ? hex(0x7dd3fc, 0.88) : hex(0xe2e8f0, 0.78))
                }
            }
            SnowPainter.draw(collapseFrame, in: ctx, screen: simScreen, opacity: 0.98, tone: .dark)
        }

        let glassBackdrop = try renderImage(size: glassPanelSize) { ctx in
            drawDevWallpaper(in: ctx, size: glassPanelSize, light: false)
            // Subtle warm horizon accent for rich frosted refraction
            guard let grad = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [hex(0x6366f1, 0.34), hex(0x38bdf8, 0.22), hex(0x0f172a, 0)] as CFArray,
                locations: [0, 0.45, 1]
            ) else { return }
            ctx.drawRadialGradient(grad, startCenter: CGPoint(x: glassPanelSize.width * 0.72, y: glassPanelSize.height * 0.28),
                                   startRadius: 20,
                                   endCenter: CGPoint(x: glassPanelSize.width * 0.72, y: glassPanelSize.height * 0.28),
                                   endRadius: 460, options: [])
        }

        let finalImage = try renderImage(size: size) { ctx in
            // Pure Myon-style soft studio gradient border (zero outer header/footer text!)
            drawGradient(
                in: ctx,
                rect: CGRect(origin: .zero, size: size),
                colors: [hex(0xdde9f8), hex(0xeff4fb), hex(0xd5e3f5)],
                start: .zero,
                end: CGPoint(x: size.width, y: size.height)
            )

            // Left panel: Gravity collapse
            let leftRect = CGRect(x: pad, y: pad, width: simSize.width, height: simSize.height)
            let leftPath = CGPath(roundedRect: leftRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: hex(0x0f172a, 0.18))
            ctx.setFillColor(hex(0x131d30))
            ctx.addPath(leftPath)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(leftPath)
            ctx.clip()
            drawImageFlipped(physicsCanvas, in: ctx, rect: leftRect)
            drawTagPill("Window dragged right → unsupported snow cascades down", in: ctx,
                        center: CGPoint(x: leftRect.midX, y: leftRect.minY + 34), dark: true)
            ctx.restoreGState()
            ctx.setStrokeColor(hex(0x0f172a, 0.12))
            ctx.setLineWidth(1)
            ctx.addPath(leftPath)
            ctx.strokePath()

            // Right panel: Liquid Glass Chrome Close-Up
            let rightRect = CGRect(x: leftRect.maxX + gap, y: pad, width: glassPanelSize.width, height: glassPanelSize.height)
            let rightPath = CGPath(roundedRect: rightRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: hex(0x0f172a, 0.18))
            ctx.setFillColor(hex(0x131e33))
            ctx.addPath(rightPath)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(rightPath)
            ctx.clip()
            drawImageFlipped(glassBackdrop, in: ctx, rect: rightRect)

            let menuRect = CGRect(x: rightRect.minX + 36, y: rightRect.minY + 128, width: 274, height: 356)
            drawLiquidGlassMenuCard(
                in: ctx,
                rect: menuRect,
                backdrop: glassBackdrop,
                backdropOrigin: rightRect.origin,
                packs: packs,
                selectedID: activePet.manifest.id,
                light: false
            )
            drawTagPill("Menu Bar Glass Card", in: ctx,
                        center: CGPoint(x: menuRect.midX, y: menuRect.minY - 24), dark: true)

            let compactPill = CGRect(x: rightRect.minX + 368, y: rightRect.minY + 180, width: 176, height: 44)
            drawLiquidGlassMicroPill(
                in: ctx,
                rect: compactPill,
                backdrop: glassBackdrop,
                backdropOrigin: rightRect.origin,
                packs: packs,
                selectedID: activePet.manifest.id,
                expanded: false,
                canClear: true,
                light: false
            )
            drawTagPill("4-Icon Micro-Pill", in: ctx,
                        center: CGPoint(x: compactPill.midX, y: compactPill.minY - 22), dark: true)

            let expandedPill = CGRect(x: rightRect.minX + 356, y: rightRect.minY + 316, width: 200, height: 102)
            drawLiquidGlassMicroPill(
                in: ctx,
                rect: expandedPill,
                backdrop: glassBackdrop,
                backdropOrigin: rightRect.origin,
                packs: packs,
                selectedID: activePet.manifest.id,
                expanded: true,
                canClear: false,
                light: false
            )
            drawTagPill("Dynamic-Island Pet Drawer", in: ctx,
                        center: CGPoint(x: expandedPill.midX, y: expandedPill.maxY + 24), dark: true)

            ctx.restoreGState()
            ctx.setStrokeColor(hex(0x0f172a, 0.12))
            ctx.setLineWidth(1)
            ctx.addPath(rightPath)
            ctx.strokePath()
        }
        try writePNG(finalImage, to: url)
    }

    // MARK: - Card 2 (P3): Four Built-in Companions & 4-Edge Stage (Clean Myon Gradient Border)

    @MainActor
    private static func renderCompanionsCard(
        whale: LoadedPetPack,
        oneko: LoadedPetPack,
        ferris: LoadedPetPack,
        capy: LoadedPetPack,
        to url: URL
    ) throws {
        let pad: CGFloat = 42
        let stageW: CGFloat = 1428
        let stageH: CGFloat = 468
        let cardGap: CGFloat = 18
        let cardH: CGFloat = 248
        let vGap: CGFloat = 22
        let size = CGSize(width: pad * 2 + stageW, height: pad * 2 + stageH + vGap + cardH)

        let img = try renderImage(size: size) { ctx in
            // Pure Myon-style soft icy-blue gradient border (zero outer header/footer text!)
            drawGradient(
                in: ctx,
                rect: CGRect(origin: .zero, size: size),
                colors: [hex(0xdcebf7), hex(0xf1f6fc), hex(0xd5e4f5)],
                start: .zero,
                end: CGPoint(x: size.width, y: size.height)
            )

            // Top: 4-Edge Interactive Desktop Stage
            let stageRect = CGRect(x: pad, y: pad, width: stageW, height: stageH)
            let stagePath = CGPath(roundedRect: stageRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: hex(0x0f172a, 0.18))
            ctx.setFillColor(hex(0x0f172a))
            ctx.addPath(stagePath)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(stagePath)
            ctx.clip()

            ctx.saveGState()
            ctx.translateBy(x: stageRect.minX, y: stageRect.minY)
            drawDevWallpaper(in: ctx, size: stageRect.size, light: false)
            ctx.restoreGState()

            // Subtle English Finder menu bar along top of stage
            ctx.setFillColor(hex(0xffffff, 0.08))
            ctx.fill(CGRect(x: stageRect.minX, y: stageRect.minY, width: stageRect.width, height: 28))
            drawText("", in: ctx, at: CGPoint(x: stageRect.minX + 18, y: stageRect.minY + 19),
                     size: 14.5, weight: .semibold, color: hex(0xe2e8f0, 0.90))
            drawText("Finder", in: ctx, at: CGPoint(x: stageRect.minX + 44, y: stageRect.minY + 18),
                     size: 12.5, weight: .semibold, color: hex(0xe2e8f0, 0.90))
            drawText("File    Edit    View    Go    Window    Help", in: ctx,
                     at: CGPoint(x: stageRect.minX + 102, y: stageRect.minY + 18), size: 12,
                     weight: .regular, color: hex(0xe2e8f0, 0.84))
            drawMenuBarSnowflake(in: ctx, x: stageRect.maxX - 66, y: stageRect.minY + 14, light: false, highlighted: false)
            drawText("11:42", in: ctx,
                     at: CGPoint(x: stageRect.maxX - 46, y: stageRect.minY + 18), size: 12,
                     weight: .medium, color: hex(0xe2e8f0, 0.85))

            // Center authentic Swift editor window with real snow settled on top
            let innerWin = CGRect(x: stageRect.midX - 300, y: stageRect.minY + 150, width: 600, height: 194)
            let stageSimScreen = CGRect(origin: .zero, size: stageRect.size)
            let stageEngine = SnowEngine(screen: stageSimScreen, seed: 99)
            let stageWinLocal = innerWin.offsetBy(dx: -stageRect.minX, dy: -stageRect.minY)
            let stageSnap = WindowSnapshot(windows: [SnowWindow(id: 1, frame: stageWinLocal)], fullscreen: false)
            var stageSim = SnowFrame(particles: [], frost: [])
            for _ in 0..<(24 * 85) {
                stageSim = stageEngine.step(dt: 1.0 / 24, snapshot: stageSnap, cursor: nil, density: .light)
            }

            drawWindowShell(in: ctx, rect: innerWin, light: false, front: true, bgHex: 0x151b26)
            ctx.setFillColor(hex(0xffffff, 0.06))
            ctx.fill(CGRect(x: innerWin.minX, y: innerWin.minY + 32, width: innerWin.width, height: 0.7))
            drawTrafficLights(in: ctx, origin: CGPoint(x: innerWin.minX + 15, y: innerWin.minY + 10.5), active: true)
            drawMono("PetController.swift", in: ctx, at: CGPoint(x: innerWin.midX - 62, y: innerWin.minY + 20),
                     size: 11.5, color: hex(0x94a3b8))

            let snippet: [(String, CGColor)] = [
                ("switch dockEdge {", hex(0xc084fc)),
                ("case .top:          state = .hanging   // damped bar pendulum", hex(0x7dd3fc)),
                ("case .left, .right: state = .peeking   // wooden ledge peek", hex(0xe2e8f0, 0.88)),
                ("case .bottom:       triggerClear()     // fast double-click sweep", hex(0x4ade80, 0.90)),
                ("}", hex(0xc084fc))
            ]
            for (idx, line) in snippet.enumerated() {
                drawMono(line.0, in: ctx, at: CGPoint(x: innerWin.minX + 24, y: innerWin.minY + 62 + CGFloat(idx) * 24),
                         size: 12, color: line.1)
            }

            // Real snow on window top & floor snowbank
            ctx.saveGState()
            ctx.translateBy(x: stageRect.minX, y: stageRect.minY)
            SnowPainter.draw(stageSim, in: ctx, screen: stageSimScreen, opacity: 0.94, tone: .dark)
            ctx.restoreGState()

            // 1) TOP EDGE: Capybara hanging + pendulum arc + pixel hearts
            let capyRect = CGRect(x: stageRect.midX - 52, y: stageRect.minY + 26, width: 104, height: 104)
            ctx.saveGState()
            ctx.setStrokeColor(hex(0x7dd3fc, 0.45))
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            ctx.addArc(center: CGPoint(x: capyRect.midX, y: capyRect.minY + 12), radius: 82,
                       startAngle: .pi * 0.38, endAngle: .pi * 0.62, clockwise: false)
            ctx.strokePath()
            ctx.restoreGState()
            if let sprite = capy.frame(for: .hang, index: 1) {
                drawPixelSprite(sprite, in: ctx, rect: capyRect, flipX: false)
            }
            drawPixelHeart(in: ctx, at: CGPoint(x: capyRect.maxX + 6, y: capyRect.midY - 8), size: 13)
            drawPixelSparkle(in: ctx, at: CGPoint(x: capyRect.minX - 10, y: capyRect.midY + 6), size: 12)
            drawTagPill("Top Bar Hang · Damped Pendulum", in: ctx,
                        center: CGPoint(x: capyRect.midX + 160, y: capyRect.midY - 8), dark: true)

            // 2) LEFT EDGE: Oneko peeking
            let onekoRect = CGRect(x: stageRect.minX - 2, y: stageRect.midY - 52, width: 104, height: 104)
            if let sprite = oneko.frame(for: .peek, index: 0) {
                drawPixelSprite(sprite, in: ctx, rect: onekoRect, flipX: false)
            }
            drawPixelSparkle(in: ctx, at: CGPoint(x: onekoRect.maxX + 8, y: onekoRect.minY + 24), size: 12)
            drawTagPill("Left Ledge Peek", in: ctx,
                        center: CGPoint(x: onekoRect.maxX + 78, y: onekoRect.midY + 18), dark: true)

            // 3) RIGHT EDGE: Ferris mirrored peeking
            let ferrisRect = CGRect(x: stageRect.maxX - 102, y: stageRect.midY - 52, width: 104, height: 104)
            if let sprite = ferris.frame(for: .peek, index: 0) {
                drawPixelSprite(sprite, in: ctx, rect: ferrisRect, flipX: true)
            }
            drawPixelHeart(in: ctx, at: CGPoint(x: ferrisRect.minX - 10, y: ferrisRect.minY + 26), size: 12)
            drawTagPill("Right Auto-Mirrored Peek", in: ctx,
                        center: CGPoint(x: ferrisRect.minX - 96, y: ferrisRect.midY + 18), dark: true)

            // 4) BOTTOM EDGE: Whale-chan sweeping bottom snowbank
            let whaleRect = CGRect(x: stageRect.minX + 150, y: stageRect.maxY - 106, width: 104, height: 104)
            if let sprite = whale.frame(for: .clear, index: 1) {
                drawPixelSprite(sprite, in: ctx, rect: whaleRect, flipX: false)
            }
            for (dx, dy, r): (CGFloat, CGFloat, CGFloat) in [(98, 76, 3.2), (112, 64, 2.4), (124, 72, 2.0), (108, 84, 2.6)] {
                ctx.setFillColor(hex(0xe0f2fe, 0.85))
                ctx.fillEllipse(in: CGRect(x: whaleRect.minX + dx, y: whaleRect.minY + dy, width: r * 2, height: r * 2))
            }
            drawTagPill("Bottom Edge · Fast Double-Click Sweep", in: ctx,
                        center: CGPoint(x: whaleRect.maxX + 166, y: stageRect.maxY - 46), dark: true)

            ctx.restoreGState()
            ctx.setStrokeColor(hex(0x0f172a, 0.14))
            ctx.setLineWidth(1)
            ctx.addPath(stagePath)
            ctx.strokePath()

            // Bottom: 4 Built-in Companion Cards
            let cardY = stageRect.maxY + vGap
            let cardW = (stageW - cardGap * 3) / 4.0

            let roster: [(LoadedPetPack, String, String, [PetAnimationKind])] = [
                (whale, "Whale-chan", "44 frames · 11 poses", [.idle, .read, .tea]),
                (oneko, "Oneko", "Public Domain · 1989 Neko tribute", [.idle, .sleep, .clear]),
                (ferris, "Ferris", "CC0 · Rust mascot tribute", [.idle, .puff, .clear]),
                (capy, "Capybara", "Winter companion · 24 frames", [.idle, .tea, .hang])
            ]

            for (i, item) in roster.enumerated() {
                let x = pad + CGFloat(i) * (cardW + cardGap)
                let rect = CGRect(x: x, y: cardY, width: cardW, height: cardH)
                let p = CGPath(roundedRect: rect, cornerWidth: 16, cornerHeight: 16, transform: nil)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 22, color: hex(0x0f172a, 0.08))
                ctx.setFillColor(hex(0xffffff, 0.95))
                ctx.addPath(p)
                ctx.fillPath()
                ctx.restoreGState()

                ctx.setStrokeColor(hex(0x0f172a, 0.08))
                ctx.setLineWidth(1)
                ctx.addPath(p)
                ctx.strokePath()

                let band = CGRect(x: rect.minX + 14, y: rect.minY + 14, width: rect.width - 28, height: 148)
                let bandPath = CGPath(roundedRect: band, cornerWidth: 12, cornerHeight: 12, transform: nil)
                ctx.setFillColor(hex(i == 0 ? 0xeef6ff : 0xf4f7fb))
                ctx.addPath(bandPath)
                ctx.fillPath()

                let spSize: CGFloat = 82
                let spStep = (band.width - spSize * 3) / 4.0
                for (j, anim) in item.3.enumerated() {
                    if let cg = item.0.frame(for: anim, index: j == 0 ? 0 : 1) {
                        let sr = CGRect(
                            x: band.minX + spStep + CGFloat(j) * (spSize + spStep),
                            y: band.midY - spSize * 0.5,
                            width: spSize, height: spSize
                        )
                        drawPixelSprite(cg, in: ctx, rect: sr, flipX: false)
                    }
                }

                drawText(item.1, in: ctx, at: CGPoint(x: rect.minX + 18, y: rect.minY + 190),
                         size: 15.5, weight: .semibold, color: hex(0x0f172a))
                drawText(item.2, in: ctx, at: CGPoint(x: rect.minX + 18, y: rect.minY + 212),
                         size: 12.2, weight: .regular, color: hex(0x64748b))
                drawText("All 4 edges · Pat & rub · Codex-compatible", in: ctx,
                         at: CGPoint(x: rect.minX + 18, y: rect.minY + 232),
                         size: 11.2, weight: .medium, color: hex(0x3b82f6, 0.85))
            }
        }
        try writePNG(img, to: url)
    }

    // MARK: - Authentic Frosted Liquid Glass Component Renderers

    private static func drawFrostedSurface(
        in ctx: CGContext,
        rect: CGRect,
        cornerRadius: CGFloat,
        backdrop: CGImage,
        backdropOrigin: CGPoint,
        light: Bool
    ) {
        let shape = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 32, color: hex(0x020617, light ? 0.18 : 0.44))
        ctx.setFillColor(hex(light ? 0xffffff : 0x0f172a, 0.01))
        ctx.addPath(shape)
        ctx.fillPath()
        ctx.restoreGState()

        let rel = CGRect(
            x: (rect.minX - backdropOrigin.x) * scale,
            y: (rect.minY - backdropOrigin.y) * scale,
            width: rect.width * scale,
            height: rect.height * scale
        ).intersection(CGRect(x: 0, y: 0, width: backdrop.width, height: backdrop.height))

        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()

        // Deterministic pure-CoreGraphics frosted blur (downsample -> high-quality bilinear upscale)
        if !rel.isEmpty, let cropped = backdrop.cropping(to: rel) {
            let smallW = max(8, Int((rel.width / 16).rounded()))
            let smallH = max(8, Int((rel.height / 16).rounded()))
            if let cs = CGColorSpace(name: CGColorSpace.sRGB),
               let tiny = CGContext(data: nil, width: smallW, height: smallH, bitsPerComponent: 8,
                                    bytesPerRow: smallW * 4, space: cs,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                tiny.interpolationQuality = .high
                tiny.draw(cropped, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
                if let frosted = tiny.makeImage() {
                    ctx.saveGState()
                    ctx.interpolationQuality = .high
                    drawImageFlipped(frosted, in: ctx, rect: rect)
                    ctx.restoreGState()
                }
            }
        }

        // Translucent frost wash
        ctx.setFillColor(hex(light ? 0xf8fafc : 0x151e2e, light ? 0.72 : 0.66))
        ctx.fill(rect)
        ctx.restoreGState()

        ctx.setStrokeColor(hex(0xffffff, light ? 0.72 : 0.24))
        ctx.setLineWidth(1.0)
        ctx.addPath(shape)
        ctx.strokePath()
    }

    private static func drawLiquidGlassMenuCard(
        in ctx: CGContext,
        rect: CGRect,
        backdrop: CGImage,
        backdropOrigin: CGPoint,
        packs: [LoadedPetPack],
        selectedID: String,
        light: Bool
    ) {
        drawFrostedSurface(in: ctx, rect: rect, cornerRadius: 18,
                           backdrop: backdrop, backdropOrigin: backdropOrigin, light: light)

        let ink = hex(light ? 0x0f172a : 0xf8fafc)
        let dim = hex(light ? 0x475569 : 0x94a3b8)
        let ice = hex(0x5eb8ff)
        let div = hex(light ? 0x0f172a : 0xffffff, 0.10)

        ctx.setFillColor(hex(0x5eb8ff, 0.18))
        ctx.fillEllipse(in: CGRect(x: rect.minX + 16, y: rect.minY + 14, width: 28, height: 28))
        drawSymbol("snowflake", in: ctx, center: CGPoint(x: rect.minX + 30, y: rect.minY + 28), size: 13, color: ice)
        drawText("微雪", in: ctx, at: CGPoint(x: rect.minX + 53, y: rect.minY + 26), size: 13.5, weight: .semibold, color: ink)
        drawText("静谧落雪中", in: ctx, at: CGPoint(x: rect.minX + 53, y: rect.minY + 41), size: 10.5, weight: .regular, color: dim)
        drawCapsuleSwitch(in: ctx, origin: CGPoint(x: rect.maxX - 44, y: rect.minY + 20), isOn: true, accent: ice)

        ctx.setFillColor(div)
        ctx.fill(CGRect(x: rect.minX + 14, y: rect.minY + 55, width: rect.width - 28, height: 0.7))

        let segRect = CGRect(x: rect.minX + 14, y: rect.minY + 67, width: rect.width - 28, height: 30)
        ctx.setFillColor(hex(light ? 0x0f172a : 0xffffff, 0.08))
        ctx.addPath(CGPath(roundedRect: segRect, cornerWidth: 9, cornerHeight: 9, transform: nil))
        ctx.fillPath()
        let segW = (segRect.width - 6) / 3
        let activeSeg = CGRect(x: segRect.minX + 3 + segW, y: segRect.minY + 3, width: segW, height: 24)
        ctx.setFillColor(hex(light ? 0xffffff : 0xffffff, light ? 0.85 : 0.18))
        ctx.addPath(CGPath(roundedRect: activeSeg, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.fillPath()
        for (i, label) in ["极微", "微", "轻"].enumerated() {
            drawText(label, in: ctx, at: CGPoint(x: segRect.minX + 3 + segW * (CGFloat(i) + 0.5), y: segRect.minY + 19),
                     size: 11.5, weight: i == 1 ? .semibold : .medium, color: i == 1 ? ink : dim, center: true)
        }

        drawText("雪意浓度", in: ctx, at: CGPoint(x: rect.minX + 16, y: rect.minY + 116), size: 11, weight: .medium, color: dim)
        drawText("85%", in: ctx, at: CGPoint(x: rect.maxX - 38, y: rect.minY + 116), size: 10.5, weight: .medium, color: dim)
        let track = CGRect(x: rect.minX + 16, y: rect.minY + 128, width: rect.width - 32, height: 4)
        ctx.setFillColor(hex(light ? 0x0f172a : 0xffffff, 0.14))
        ctx.addPath(CGPath(roundedRect: track, cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        let filledW = track.width * 0.84
        ctx.setFillColor(ice)
        ctx.addPath(CGPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: filledW, height: 4),
                           cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(hex(0xffffff))
        ctx.fillEllipse(in: CGRect(x: track.minX + filledW - 6.5, y: track.midY - 6.5, width: 13, height: 13))

        ctx.setFillColor(div)
        ctx.fill(CGRect(x: rect.minX + 14, y: rect.minY + 147, width: rect.width - 28, height: 0.7))

        drawText("清雪小宠", in: ctx, at: CGPoint(x: rect.minX + 16, y: rect.minY + 167), size: 11.5, weight: .medium, color: dim)
        drawSymbol("wind.snow", in: ctx, center: CGPoint(x: rect.maxX - 84, y: rect.minY + 164), size: 10.5, color: dim)
        drawSymbol("arrow.down.to.line", in: ctx, center: CGPoint(x: rect.maxX - 60, y: rect.minY + 164), size: 10.5, color: dim)
        drawCapsuleSwitch(in: ctx, origin: CGPoint(x: rect.maxX - 44, y: rect.minY + 156), isOn: true, accent: ice)

        let tileW: CGFloat = 55
        let tileH: CGFloat = 56
        let tileGap: CGFloat = 6
        let gridX = rect.minX + 14
        let gridY = rect.minY + 182
        let labels = ["鲸鱼娘", "Oneko", "Ferris", "卡皮巴拉"]
        for i in 0..<5 {
            let col = i % 4
            let row = i / 4
            let tr = CGRect(x: gridX + CGFloat(col) * (tileW + tileGap),
                            y: gridY + CGFloat(row) * (tileH + tileGap),
                            width: tileW, height: tileH)
            let tp = CGPath(roundedRect: tr, cornerWidth: 10, cornerHeight: 10, transform: nil)
            if i < packs.count {
                let pack = packs[i]
                let selected = pack.manifest.id == selectedID
                ctx.setFillColor(selected ? hex(0x5eb8ff, 0.22) : hex(light ? 0x0f172a : 0xffffff, 0.06))
                ctx.addPath(tp)
                ctx.fillPath()
                ctx.setStrokeColor(selected ? hex(0x5eb8ff, 0.85) : hex(light ? 0x0f172a : 0xffffff, 0.08))
                ctx.setLineWidth(selected ? 1.3 : 0.6)
                ctx.addPath(tp)
                ctx.strokePath()
                if let cg = pack.frame(for: .idle, index: 0) {
                    drawPixelSprite(cg, in: ctx, rect: CGRect(x: tr.midX - 15, y: tr.minY + 5, width: 30, height: 30), flipX: false)
                }
                drawText(labels[i], in: ctx, at: CGPoint(x: tr.midX, y: tr.maxY - 8),
                         size: 9.5, weight: selected ? .semibold : .regular, color: selected ? ink : dim, center: true)
            } else {
                ctx.saveGState()
                ctx.setStrokeColor(hex(light ? 0x0f172a : 0xffffff, 0.22))
                ctx.setLineWidth(0.9)
                ctx.setLineDash(phase: 0, lengths: [3, 2.5])
                ctx.addPath(tp)
                ctx.strokePath()
                ctx.restoreGState()
                drawSymbol("plus", in: ctx, center: CGPoint(x: tr.midX, y: tr.minY + 21), size: 13, color: dim)
                drawText("导入", in: ctx, at: CGPoint(x: tr.midX, y: tr.maxY - 8), size: 9.5, weight: .regular, color: dim, center: true)
            }
        }

        ctx.setFillColor(div)
        ctx.fill(CGRect(x: rect.minX + 14, y: rect.maxY - 40, width: rect.width - 28, height: 0.7))
        let footerItems = [("folder", "目录"), ("globe", "图库"), ("sunrise", "自启"), ("power", "退出")]
        let fw = (rect.width - 16) / 4
        for (i, item) in footerItems.enumerated() {
            let cx = rect.minX + 8 + fw * (CGFloat(i) + 0.5)
            drawSymbol(item.0, in: ctx, center: CGPoint(x: cx - 14, y: rect.maxY - 20), size: 10, color: dim)
            drawText(item.1, in: ctx, at: CGPoint(x: cx + 7, y: rect.maxY - 16), size: 10.5, weight: .medium, color: dim, center: true)
        }
    }

    private static func drawLiquidGlassMicroPill(
        in ctx: CGContext,
        rect: CGRect,
        backdrop: CGImage,
        backdropOrigin: CGPoint,
        packs: [LoadedPetPack],
        selectedID: String,
        expanded: Bool,
        canClear: Bool,
        light: Bool
    ) {
        drawFrostedSurface(in: ctx, rect: rect, cornerRadius: expanded ? 18 : 22,
                           backdrop: backdrop, backdropOrigin: backdropOrigin, light: light)

        let ink = hex(light ? 0x0f172a : 0xf8fafc, 0.88)
        let ice = hex(0x3898ff)
        let symbols = [canClear ? "wind.snow" : "arrow.down.to.line", "sparkles", "pawprint", "pause.fill"]
        let rowY = rect.minY + 22
        let spacing: CGFloat = 38
        let startX = rect.midX - spacing * 1.5
        for (i, sym) in symbols.enumerated() {
            let cx = startX + CGFloat(i) * spacing
            if expanded && i == 2 {
                ctx.setFillColor(hex(0x5eb8ff, 0.22))
                ctx.fillEllipse(in: CGRect(x: cx - 15, y: rowY - 15, width: 30, height: 30))
            }
            drawSymbol(sym, in: ctx, center: CGPoint(x: cx, y: rowY), size: 13.5,
                       color: (expanded && i == 2) ? ice : ink)
        }

        if expanded {
            ctx.setFillColor(hex(light ? 0x0f172a : 0xffffff, 0.12))
            ctx.fill(CGRect(x: rect.minX + 12, y: rect.minY + 44, width: rect.width - 24, height: 0.7))

            let avatarStep: CGFloat = 42
            let aStartX = rect.midX - avatarStep * 1.5
            let ay = rect.minY + 71
            for (i, pack) in packs.prefix(4).enumerated() {
                let cx = aStartX + CGFloat(i) * avatarStep
                let ar = CGRect(x: cx - 18, y: ay - 18, width: 36, height: 36)
                let ap = CGPath(roundedRect: ar, cornerWidth: 10, cornerHeight: 10, transform: nil)
                let selected = pack.manifest.id == selectedID
                if selected {
                    ctx.setFillColor(hex(0x5eb8ff, 0.22))
                    ctx.addPath(ap)
                    ctx.fillPath()
                    ctx.setStrokeColor(hex(0x5eb8ff, 0.85))
                    ctx.setLineWidth(1.3)
                    ctx.addPath(ap)
                    ctx.strokePath()
                }
                if let cg = pack.frame(for: .idle, index: 0) {
                    drawPixelSprite(cg, in: ctx, rect: CGRect(x: cx - 14, y: ay - 14, width: 28, height: 28), flipX: false)
                }
            }
        }
    }

    // MARK: - Helpers

    private static func drawMenuBarSnowflake(in ctx: CGContext, x: CGFloat, y: CGFloat, light: Bool, highlighted: Bool) {
        if highlighted {
            ctx.setFillColor(hex(0xffffff, 0.18))
            ctx.addPath(CGPath(roundedRect: CGRect(x: x - 13, y: y - 10, width: 26, height: 20),
                               cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.fillPath()
        }
        drawSymbol("snowflake", in: ctx, center: CGPoint(x: x, y: y), size: 12.5,
                   color: hex(light ? 0x0f172a : 0xf1f5f9))
    }

    private static func drawCapsuleSwitch(in ctx: CGContext, origin: CGPoint, isOn: Bool, accent: CGColor) {
        let r = CGRect(x: origin.x, y: origin.y, width: 28, height: 16)
        ctx.setFillColor(isOn ? accent : hex(0x94a3b8, 0.35))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(hex(0xffffff))
        ctx.fillEllipse(in: CGRect(x: isOn ? r.maxX - 14 : r.minX + 2, y: r.minY + 2, width: 12, height: 12))
    }

    private static func drawTagPill(_ title: String, in ctx: CGContext, center: CGPoint, dark: Bool) {
        let font = CTFontCreateWithName("SFProText-Medium" as CFString, 11.5, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): hex(dark ? 0xf1f5f9 : 0x0f172a)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: attrs))
        let width = ceil(CTLineGetTypographicBounds(line, nil, nil, nil)) + 22
        let pill = CGRect(x: center.x - width * 0.5, y: center.y - 13, width: width, height: 26)
        let path = CGPath(roundedRect: pill, cornerWidth: 13, cornerHeight: 13, transform: nil)
        ctx.setFillColor(hex(dark ? 0x0f172a : 0xffffff, dark ? 0.68 : 0.88))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(hex(dark ? 0xffffff : 0x0f172a, dark ? 0.18 : 0.10))
        ctx.setLineWidth(0.8)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: pill.minX + 11, y: pill.midY + 4)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawSymbol(_ name: String, in ctx: CGContext, center: CGPoint, size: CGFloat, color: CGColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        guard let nsImg = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let rep = NSImage(size: nsImg.size)
        rep.lockFocus()
        NSColor(cgColor: color)?.set()
        let r = NSRect(origin: .zero, size: nsImg.size)
        nsImg.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
        r.fill(using: .sourceAtop)
        rep.unlockFocus()
        guard let cg = rep.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let dest = CGRect(x: center.x - nsImg.size.width * 0.5, y: center.y - nsImg.size.height * 0.5,
                          width: nsImg.size.width, height: nsImg.size.height)
        drawImageFlipped(cg, in: ctx, rect: dest)
    }

    private static func drawPixelHeart(in ctx: CGContext, at center: CGPoint, size: CGFloat) {
        let grid = [
            ".........",
            ".RR...RR.",
            "RWRR.RRRR",
            "RWRRRRRRR",
            "RRRRRRRRR",
            ".RRRRRRR.",
            "..RRRRR..",
            "...RRR...",
            "....R...."
        ]
        drawPixelGrid(grid, palette: ["R": hex(0xff84a2), "W": hex(0xffe0ea)], in: ctx, center: center, size: size)
    }

    private static func drawPixelSparkle(in ctx: CGContext, at center: CGPoint, size: CGFloat) {
        let grid = [
            "....B....",
            "....B....",
            "...BWB...",
            "..BWWWB..",
            "BBWWWWWBB",
            "..BWWWB..",
            "...BWB...",
            "....B....",
            "....B...."
        ]
        drawPixelGrid(grid, palette: ["B": hex(0x8cd4ff), "W": hex(0xf4fbff)], in: ctx, center: center, size: size)
    }

    private static func drawPixelGrid(_ rows: [String], palette: [Character: CGColor], in ctx: CGContext, center: CGPoint, size: CGFloat) {
        let n = CGFloat(rows.count)
        let cell = size / n
        let ox = center.x - size * 0.5
        let oy = center.y - size * 0.5
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                guard let c = palette[ch] else { continue }
                ctx.setFillColor(c)
                ctx.fill(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell))
            }
        }
    }

    private static func drawPixelSprite(_ cg: CGImage, in ctx: CGContext, rect: CGRect, flipX: Bool) {
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: rect.minX + (flipX ? rect.width : 0), y: rect.maxY)
        ctx.scaleBy(x: flipX ? -1 : 1, y: -1)
        ctx.draw(cg, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func drawImageFlipped(_ cg: CGImage, in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func drawGradient(in ctx: CGContext, rect: CGRect, colors: [CGColor], start: CGPoint, end: CGPoint) {
        guard let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                    colors: colors as CFArray, locations: nil) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private enum FontWeight { case regular, medium, semibold }

    private static func drawText(
        _ string: String,
        in ctx: CGContext,
        at point: CGPoint,
        size: CGFloat,
        weight: FontWeight,
        color: CGColor,
        center: Bool = false
    ) {
        let name: String
        switch weight {
        case .regular:  name = "PingFangSC-Regular"
        case .medium:   name = "PingFangSC-Medium"
        case .semibold: name = "PingFangSC-Semibold"
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): CTFontCreateWithName(name as CFString, size, nil),
            .init(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attrs))
        let offset = center ? -CTLineGetTypographicBounds(line, nil, nil, nil) * 0.5 : 0
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: point.x + offset, y: point.y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawMono(_ string: String, in ctx: CGContext, at point: CGPoint, size: CGFloat, color: CGColor) {
        _ = drawMonoMeasuring(string, in: ctx, at: point, size: size, color: color)
    }

    @discardableResult
    private static func drawMonoMeasuring(_ string: String, in ctx: CGContext, at point: CGPoint, size: CGFloat, color: CGColor) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): CTFontCreateWithName("Menlo-Regular" as CFString, size, nil),
            .init(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attrs))
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        return w
    }

    private static func hex(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((value >> 16) & 255) / 255,
            green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255,
            alpha: alpha
        )
    }

    private static func renderImage(size: CGSize, customScale: CGFloat? = nil, draw: (CGContext) -> Void) throws -> CGImage {
        let s = customScale ?? scale
        let w = Int((size.width * s).rounded())
        let h = Int((size.height * s).rounded())
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw LabError("Failed to allocate CGContext")
        }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: s, y: -s)
        draw(ctx)
        guard let img = ctx.makeImage() else { throw LabError("Failed to make CGImage") }
        return img
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw LabError("Cannot create PNG destination at \(url.path)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw LabError("Failed writing PNG at \(url.path)")
        }
    }
}

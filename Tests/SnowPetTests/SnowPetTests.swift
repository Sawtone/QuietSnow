import CoreGraphics
import Foundation
import SnowPet
import XCTest

final class SnowPetTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testBuiltInFlagshipWhaleChanHasAllElevenUniversalAnimations() throws {
        let dir = repoRoot.appendingPathComponent("Resources/Pets/whale-chan", isDirectory: true)
        let pack = try PetPackLoader.load(from: dir, sourceTag: "built-in")
        XCTAssertEqual(pack.manifest.id, "whale-chan")
        XCTAssertEqual(pack.manifest.columns, 4)
        XCTAssertEqual(pack.manifest.rows, 11)
        XCTAssertEqual(pack.cellWidth, 192)
        XCTAssertEqual(pack.cellHeight, 192)
        let required: [PetAnimationKind] = [
            .idle, .stretch, .read, .puff, .rice, .sleep, .tea, .hang, .peek, .clear, .happy
        ]
        for kind in required {
            XCTAssertNotNil(pack.manifest.animations[kind], "Missing animation spec for \(kind)")
            XCTAssertNotNil(pack.frame(for: kind, index: 0), "Missing frame for \(kind)")
        }
    }

    func testWhaleChanSleepAndHangCellsHaveNoStrayRowBleed() throws {
        let dir = repoRoot.appendingPathComponent("Resources/Pets/whale-chan", isDirectory: true)
        let pack = try PetPackLoader.load(from: dir, sourceTag: "built-in")
        func opaqueCount(in image: CGImage, yRange: Range<Int>) throws -> Int {
            let w = image.width, h = image.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = try XCTUnwrap(CGContext(
                data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            var count = 0
            for y in yRange where y >= 0 && y < h {
                for x in 0..<w where bytes[(y * w + x) * 4 + 3] > 10 {
                    count += 1
                }
            }
            return count
        }

        for frameIdx in 0..<4 {
            let sleepImg = try XCTUnwrap(pack.frame(for: .sleep, index: frameIdx))
            XCTAssertEqual(try opaqueCount(in: sleepImg, yRange: 0..<20), 0,
                           "sleep frame \(frameIdx) should have no stray top row-bleed")
            let hangImg = try XCTUnwrap(pack.frame(for: .hang, index: frameIdx))
            XCTAssertEqual(try opaqueCount(in: hangImg, yRange: (hangImg.height - 16)..<hangImg.height), 0,
                           "hang frame \(frameIdx) should have no stray bottom row-bleed")
        }
    }

    func testAllFourBundledPetsLoadCleanlyAndDataWhaleRemoved() throws {
        let petsRoot = repoRoot.appendingPathComponent("Resources/Pets", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: petsRoot.appendingPathComponent("deepseek-whale").path))
        for slug in ["whale-chan", "oneko", "ferris", "capybara"] {
            let pack = try PetPackLoader.load(from: petsRoot.appendingPathComponent(slug), sourceTag: "built-in")
            XCTAssertEqual(pack.manifest.id, slug)
            for kind in [PetAnimationKind.idle, .clear, .hang, .peek, .happy] {
                XCTAssertNotNil(pack.frame(for: kind, index: 0), "\(slug) missing \(kind)")
            }
        }
    }

    func testCodexPetsCommunityFormatMapsCleanly() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CodexPetTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let json = """
        {
          "schemaVersion": "1.0",
          "slug": "boba-test",
          "displayName": "Boba",
          "spriteVersionNumber": 1,
          "spritesheet": "spritesheet.png",
          "animations": {
            "idle": { "row": 0, "frames": 6, "fps": 8 },
            "running-right": { "row": 1, "frames": 8, "fps": 12 },
            "running-left": { "row": 2, "frames": 8, "fps": 12 },
            "waving": { "row": 3, "frames": 4, "fps": 8 },
            "jumping": { "row": 4, "frames": 5, "fps": 10 },
            "waiting": { "row": 6, "frames": 6, "fps": 6 },
            "review": { "row": 8, "frames": 6, "fps": 8 }
          }
        }
        """
        try json.write(to: tmp.appendingPathComponent("pet.json"), atomically: true, encoding: .utf8)
        try writeDummyPNG(to: tmp.appendingPathComponent("spritesheet.png"), width: 80, height: 90)

        let loaded = try PetPackLoader.load(from: tmp, sourceTag: "diy")
        XCTAssertEqual(loaded.manifest.sourceTag, "codex")
        XCTAssertEqual(loaded.manifest.columns, 8)
        XCTAssertEqual(loaded.manifest.rows, 9)
        XCTAssertEqual(loaded.manifest.animation(for: .clear).row, 1)
        XCTAssertEqual(loaded.manifest.animation(for: .clearLeft).row, 2)
        XCTAssertEqual(loaded.manifest.animation(for: .read).row, 8)
        XCTAssertEqual(loaded.manifest.animation(for: .happy).row, 4)
    }

    func testOfficialCodexV2ImplicitManifestWithSpritesheetPath() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CodexV2Test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let json = """
        {
          "id": "awesome-codex-sample",
          "displayName": "Awesome Codex Sample",
          "spriteVersionNumber": 2,
          "spritesheetPath": "spritesheet.png"
        }
        """
        try json.write(to: tmp.appendingPathComponent("pet.json"), atomically: true, encoding: .utf8)
        try writeDummyPNG(to: tmp.appendingPathComponent("spritesheet.png"), width: 80, height: 110)

        let loaded = try PetPackLoader.load(from: tmp, sourceTag: "diy")
        XCTAssertEqual(loaded.manifest.sourceTag, "codex")
        XCTAssertEqual(loaded.manifest.columns, 8)
        XCTAssertEqual(loaded.manifest.rows, 11)
        XCTAssertEqual(loaded.manifest.animation(for: .idle).row, 0)
        XCTAssertEqual(loaded.manifest.animation(for: .clear).row, 1)
        XCTAssertEqual(loaded.manifest.animation(for: .clearLeft).row, 2)
        XCTAssertEqual(loaded.manifest.animation(for: .read).row, 8)
    }

    func testFourEdgeDockingPatAndBottomOnlyClear() throws {
        let dir = repoRoot.appendingPathComponent("Resources/Pets/whale-chan", isDirectory: true)
        let pack = try PetPackLoader.load(from: dir, sourceTag: "built-in")
        let panel = CGSize(width: 1400, height: 860)
        let size = pack.manifest.displaySize
        let controller = PetController(seed: 42)

        // 1. Default bottom docked -> gentle pat keeps cozy pose; 3rd consecutive pat escalates to patHappy
        controller.triggerPat()
        let firstPat = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(firstPat.lastReaction?.kind, .gentlePat)
        XCTAssertEqual(firstPat.lastReaction?.streak, 1)
        XCTAssertTrue(controller.canClearSnow)

        controller.triggerPat()
        controller.triggerPat()
        let escalated = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(escalated.state, .patHappy)
        XCTAssertEqual(escalated.lastReaction?.kind, .happyEscalation)
        XCTAssertEqual(escalated.lastReaction?.streak, 3)

        XCTAssertTrue(controller.triggerClear())
        var sweptCount = 0
        var sawRight = false, sawLeft = false, sawDone = false
        for _ in 0..<320 {
            let snap = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest) { _, _, _ in
                sweptCount += 1
            }
            if snap.state == .clearingRight { sawRight = true }
            if snap.state == .clearingLeft { sawLeft = true }
            if snap.state == .clearDoneHappy { sawDone = true }
        }
        XCTAssertTrue(sawRight && sawLeft && sawDone)
        XCTAssertGreaterThan(sweptCount, 40)

        // 2. Drag to TOP edge -> hangs on bar, cannot clear snow, pat/rub NEVER drops hanging bar!
        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: 400, y: panel.height - size.height - 6), panelSize: panel, petSize: size)
        controller.endDrag(panelSize: panel, petSize: size)
        let topSnap = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(topSnap.dockEdge, .top)
        XCTAssertEqual(topSnap.state, .hanging)
        XCTAssertEqual(topSnap.animationKind, .hang)
        XCTAssertFalse(controller.triggerClear())

        // Verify natural calm/active rhythm with gentle micro-breathing (frames 0..1 when resting)
        var sawCalm = false
        var sawMicroBreath = false
        var sawReawaken = false
        for _ in 0..<360 { // 36 seconds at 0.1s
            let s = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
            XCTAssertEqual(s.state, .hanging)
            if !s.isEdgeActive {
                sawCalm = true
                XCTAssertLessThanOrEqual(s.frameIndex, 1)
                if s.frameIndex == 1 { sawMicroBreath = true }
            } else if sawCalm {
                sawReawaken = true
            }
        }
        XCTAssertTrue(sawCalm, "Top hanging must rest calmly instead of looping nonstop")
        XCTAssertTrue(sawMicroBreath, "Top hanging should gently breathe during calm rest instead of freezing")
        XCTAssertTrue(sawReawaken, "Top hanging should periodically wake for a brief gentle sway")

        // Single-click pat & hover rub on top bar MUST keep .hanging and emit reaction
        let prevSeq = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest).lastReaction?.sequence ?? 0
        controller.triggerPat()
        let topPat = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(topPat.state, .hanging)
        XCTAssertEqual(topPat.animationKind, .hang)
        XCTAssertTrue(topPat.isEdgeActive)
        XCTAssertEqual(topPat.lastReaction?.dockEdge, .top)
        XCTAssertGreaterThan(topPat.lastReaction?.sequence ?? 0, prevSeq)

        controller.triggerRub()
        let topRub = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(topRub.state, .hanging)
        XCTAssertEqual(topRub.lastReaction?.kind, .rubPurr)

        // 3rd consecutive rub triggers delighted happy escalation while still preserving .hanging!
        controller.triggerRub()
        let topJoy = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(topJoy.state, .hanging)
        XCTAssertEqual(topJoy.lastReaction?.kind, .happyEscalation)

        // 3. Drag to RIGHT edge -> peeks mirrored facing left, pat/rub NEVER drops wooden ledge!
        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: panel.width - size.width - 5, y: 360), panelSize: panel, petSize: size)
        controller.endDrag(panelSize: panel, petSize: size)
        let rightSnap = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(rightSnap.dockEdge, .right)
        XCTAssertEqual(rightSnap.state, .peeking)
        XCTAssertTrue(rightSnap.facingLeft)
        XCTAssertFalse(controller.triggerClear())

        controller.triggerPat()
        let rightPat = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(rightPat.state, .peeking)
        XCTAssertEqual(rightPat.animationKind, .peek)
        XCTAssertEqual(rightPat.lastReaction?.dockEdge, .right)

        // 4. Drag to LEFT edge -> peeks facing right, pat/rub preserves .peeking!
        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: 4, y: 360), panelSize: panel, petSize: size)
        controller.endDrag(panelSize: panel, petSize: size)
        let leftSnap = controller.step(dt: 0.1, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(leftSnap.dockEdge, .left)
        XCTAssertEqual(leftSnap.state, .peeking)
        XCTAssertFalse(leftSnap.facingLeft)
        controller.triggerRub()
        let leftRub = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(leftRub.state, .peeking)
        XCTAssertEqual(leftRub.lastReaction?.kind, .rubPurr)

        // 5. Bottom-left & bottom-right corners MUST stay grounded (.bottom) or floating, NEVER side-peek!
        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: 2, y: 12), panelSize: panel, petSize: size)
        XCTAssertEqual(controller.currentDockEdge, .bottom)
        controller.endDrag(panelSize: panel, petSize: size)
        let bottomLeftSnap = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(bottomLeftSnap.dockEdge, .bottom)
        XCTAssertNotEqual(bottomLeftSnap.state, .peeking)

        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: panel.width - size.width - 2, y: 14), panelSize: panel, petSize: size)
        XCTAssertEqual(controller.currentDockEdge, .bottom)
        controller.endDrag(panelSize: panel, petSize: size)
        let bottomRightSnap = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(bottomRightSnap.dockEdge, .bottom)
        XCTAssertNotEqual(bottomRightSnap.state, .peeking)

        // Lower-left zone just above floor (y = 55 < bottomCornerExclusion 80) must NOT trigger side-peek either
        controller.beginDrag()
        controller.updateDrag(to: CGPoint(x: 3, y: 55), panelSize: panel, petSize: size)
        controller.endDrag(panelSize: panel, petSize: size)
        let nearCornerSnap = controller.step(dt: 0.05, panelSize: panel, pack: pack.manifest)
        XCTAssertEqual(nearCornerSnap.dockEdge, .floating)
        XCTAssertNotEqual(nearCornerSnap.state, .peeking)
    }

    private func writeDummyPNG(to url: URL, width: Int, height: Int) throws {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let img = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }
}

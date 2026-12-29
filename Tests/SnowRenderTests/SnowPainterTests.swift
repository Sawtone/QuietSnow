import CoreGraphics
import Metal
import SnowCore
@testable import SnowRender
import XCTest

final class SnowPainterTests: XCTestCase {
    private let screen = CGRect(x: -120, y: 80, width: 48, height: 24)

    private var frame: SnowFrame {
        SnowFrame(particles: [
            SnowParticle(x: -111.25, y: 85.25, radius: 1.25, opacity: 0.56),
            SnowParticle(x: -85.1, y: 87.4, radius: 0.52, opacity: 0.38)
        ], frost: [
            FrostStrip(points: [CGPoint(x: -117, y: 94.5), CGPoint(x: -112, y: 94),
                                CGPoint(x: -101, y: 94)], baseY: 96, opacity: 0.625),
            FrostStrip(points: [CGPoint(x: -94, y: 95), CGPoint(x: -80, y: 94.25)],
                       baseY: 96, opacity: 0.625)
        ])
    }

    // Fullscreen removes the ledges once, then the owner fades only these flakes.
    private var airOnly: SnowFrame { SnowFrame(particles: frame.particles, frost: []) }

    // 154 segments cross the Metal inline buffer boundary mid-strip.
    private var fractionalBand: SnowFrame {
        let points = (0...154).map { CGPoint(x: -117.75 + CGFloat($0) / 4, y: 98.75) }
        return SnowFrame(particles: [], frost: [FrostStrip(points: points, baseY: 100.25, opacity: 1)])
    }

    private func bitmap(scale: Int) throws -> CGContext {
        let w = Int(screen.width) * scale, h = Int(screen.height) * scale
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                              bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: info))
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        return context
    }

    private func pixels(_ frame: SnowFrame, scale: Int = 2, opacity: CGFloat = 0.8) throws -> [UInt8] {
        let context = try bitmap(scale: scale)
        let before = context.ctm
        SnowPainter.draw(frame, in: context, screen: screen, opacity: opacity)
        XCTAssertEqual(context.ctm, before)
        return withExtendedLifetime(context) {
            Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                      count: context.height * context.bytesPerRow))
        }
    }

    func testPartialRedrawMatchesFreshBitmap() throws {
        let moved = SnowFrame(particles: [
            SnowParticle(x: -110.37, y: 85.5, radius: 0.55, opacity: 0.44),
            SnowParticle(x: -72.2, y: 103.9, radius: 1, opacity: 0.5)
        ], frost: fractionalBand.frost)
        let empty = SnowFrame(particles: [], frost: [])
        for scale in [1, 2] {
            let context = try bitmap(scale: scale)
            defer { withExtendedLifetime(context) {} }
            var dirty = [CGRect]()
            var previous = [CGRect]()
            let frames = [frame, airOnly, moved, frame, fractionalBand, empty, moved, empty]
            for (index, scene) in frames.enumerated() {
                dirty += previous
                previous = SnowPainter.affectedRects(scene, screen: screen, scale: CGFloat(scale))
                dirty += previous
                if index == 3 { continue } // Multiple invalidations before one draw.
                context.saveGState()
                context.clip(to: dirty)
                context.clear(CGRect(origin: .zero, size: screen.size))
                SnowPainter.draw(scene, in: context, screen: screen)
                context.restoreGState()
                dirty.removeAll()
                let expected = try pixels(scene, scale: scale)
                let actual = UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                                 count: expected.count)
                XCTAssertTrue(actual.elementsEqual(expected), "Step \(index) at \(scale)x")
            }
        }
    }

    func testVisibleSpansAndBaseline() throws {
        let bytes = try pixels(frame)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[4 * (y * 96 + x) + 3] }
        XCTAssertEqual(Int(alpha(20, 28)), 128, accuracy: 1)
        XCTAssertGreaterThan(alpha(60, 30), 100)
        for y in 24..<48 {
            for x in 0..<96 where y >= 32 || x < 6 || (38..<52).contains(x) || x >= 80 {
                XCTAssertEqual(alpha(x, y), 0)
            }
        }
    }

    func testFractionalEdgesMeetWithoutSeams() throws {
        let bytes = try pixels(fractionalBand, opacity: 1)
        func alpha(_ x: Int, _ y: Int) -> Int { Int(bytes[4 * (y * 96 + x) + 3]) }
        XCTAssertEqual(alpha(3, 39), 0)
        XCTAssertEqual(alpha(4, 39), 128, accuracy: 1)
        for x in 5..<81 {
            XCTAssertEqual(alpha(x, 38), 255)
            XCTAssertEqual(alpha(x, 40), 128, accuracy: 1)
            XCTAssertEqual(alpha(x, 41), 0)
        }
        XCTAssertEqual(alpha(81, 39), 128, accuracy: 1)
        XCTAssertEqual(alpha(82, 39), 0)
    }

    func testContactTintStaysInsideLastPixel() throws {
        for scale in [1, 2] {
            let bytes = try pixels(frame, scale: scale)
            let row = 48 * scale * 4
            let contact = (16 * scale - 1) * row + 12 * scale * 4
            let above = contact - row
            XCTAssertEqual(bytes[above + 3], bytes[contact + 3])
            XCTAssertLessThan(bytes[contact + 2], bytes[above + 2])
            XCTAssertGreaterThan(bytes[contact], bytes[contact + 2])
            XCTAssertEqual(bytes[contact + row + 3], 0)
        }
    }

    func testSoftParticleAndGlobalFade() throws {
        let full = try pixels(frame, opacity: 1)
        let half = try pixels(frame, opacity: 0.5)
        let center = 4 * (10 * 96 + 17)
        let peak = Int(full[center + 3])
        XCTAssertTrue((90..<145).contains(peak))
        XCTAssertEqual(Int(half[center + 3]), peak / 2, accuracy: 2)
        // In premultiplied BGRA a cool, light tint stays visible on white as well.
        XCTAssertGreaterThan(full[center], full[center + 2])
        XCTAssertTrue((14...30).contains(peak - Int(full[center + 2])))
        XCTAssertLessThan(full[center + 4 + 3], full[center + 3])
        XCTAssertGreaterThan(full[center + 4 + 3], full[center + 8 + 3])
        XCTAssertEqual(full[center + 24 + 3], 0)
        XCTAssertTrue(try pixels(frame, opacity: 0).allSatisfy { $0 == 0 })
    }

    func testTinyParticleRetainsEnergyBetweenPixels() throws {
        var sums = [Int]()
        for i in 0...8 {
            let offset = CGFloat(i) / 8
            let p = SnowParticle(x: -110 + offset, y: 90 + offset, radius: 0.48, opacity: 0.4)
            let bytes = try pixels(SnowFrame(particles: [p], frost: []), scale: 1)
            sums.append(stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) })
        }
        XCTAssertGreaterThan(sums.min()!, 0)
        XCTAssertLessThanOrEqual(sums.max()! - sums.min()!, 5, "\(sums)")
    }

    func testMetalMatchesPainter() throws {
        for scale in [1, 2] {
            guard let target = try SnowMetalTarget(screen: screen, scale: CGFloat(scale))
            else { throw XCTSkip("No Metal device") }
            let texture = target.texture
            let w = texture.width, h = texture.height
            XCTAssertEqual(w, 48 * scale)
            XCTAssertEqual(h, 24 * scale)
            let empty = SnowFrame(particles: [], frost: [])
            let scenes: [(SnowFrame, CGFloat)] = [
                (frame, 0.8), (airOnly, 0.8), (fractionalBand, 1), (empty, 1), (frame, 0)
            ]
            for (scene, opacity) in scenes {
                let command = try target.draw(scene, opacity: opacity)
                command.waitUntilCompleted()
                XCTAssertEqual(command.status, .completed, "\(String(describing: command.error))")
                var gpu = [UInt8](repeating: 0, count: w * h * 4)
                texture.getBytes(&gpu, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                let cpu = try pixels(scene, scale: scale, opacity: opacity)
                let errors = zip(cpu, gpu).map { abs(Int($0) - Int($1)) }
                XCTAssertLessThanOrEqual(errors.max()!, 5, "scale \(scale), error \(errors.max()!)")
                if scene == airOnly {
                    XCTAssertTrue(gpu.prefix(w * 12 * scale * 4).contains { $0 != 0 })
                    XCTAssertTrue(gpu.dropFirst(w * 12 * scale * 4).allSatisfy { $0 == 0 })
                }
                if opacity == 0 || scene == empty { XCTAssertTrue(gpu.allSatisfy { $0 == 0 }) }
            }
        }
    }

    func testLightToneHasReadableContrastAndMetalParity() throws {
        let context = try bitmap(scale: 2)
        SnowPainter.draw(frame, in: context, screen: screen, opacity: 0.8, tone: .light)
        let cpu = withExtendedLifetime(context) {
            Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                      count: context.height * context.bytesPerRow))
        }
        let dark = try pixels(frame, scale: 2, opacity: 0.8)
        let flakeCenter = 4 * (10 * 96 + 17)
        // Light tone uses deeper cool-slate contrast and higher opacity than dark tone.
        XCTAssertGreaterThan(cpu[flakeCenter + 3], dark[flakeCenter + 3])
        XCTAssertGreaterThan(Int(cpu[flakeCenter]) - Int(cpu[flakeCenter + 2]),
                             Int(dark[flakeCenter]) - Int(dark[flakeCenter + 2]))

        guard let target = try SnowMetalTarget(screen: screen, scale: 2)
        else { throw XCTSkip("No Metal device") }
        let command = try target.draw(frame, opacity: 0.8, tone: .light)
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var gpu = [UInt8](repeating: 0, count: cpu.count)
        target.texture.getBytes(&gpu, bytesPerRow: 96 * 4, from: MTLRegionMake2D(0, 0, 96, 48), mipmapLevel: 0)
        let maxErr = zip(cpu, gpu).map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertLessThanOrEqual(maxErr, 5)
    }
}

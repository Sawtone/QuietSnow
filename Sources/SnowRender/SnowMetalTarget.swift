import CoreGraphics
import Metal
import SnowCore

/// Serial offscreen destination for SnowLab. Allocates one reusable premultiplied
/// BGRA8 texture. Wait for the command to complete before reading its pixels.
package final class SnowMetalTarget {
    package let texture: MTLTexture
    private let renderer: MetalSnow
    private let screen: CGRect
    private enum Failure: Error { case allocation, encoding }

    /// Returns nil when Metal is unavailable. Shader and allocation errors propagate.
    package init?(screen: CGRect, scale: CGFloat = 2) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        guard !screen.isEmpty,
              let width = Int(exactly: (screen.width * scale).rounded()),
              let height = Int(exactly: (screen.height * scale).rounded()),
              (1...16384).contains(width), (1...16384).contains(height),
              let renderer = try MetalSnow(device: device) else { throw Failure.allocation }
        self.renderer = renderer
        self.screen = screen
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw Failure.allocation }
        self.texture = texture
    }

    @discardableResult
    package func draw(_ snow: SnowFrame, opacity: CGFloat = 0.8,
                      tone: SnowTone = .dark) throws -> MTLCommandBuffer {
        guard let command = renderer.encode(snow, screen: screen, opacity: opacity, tone: tone,
                                            into: texture)
        else { throw Failure.encoding }
        if texture.storageMode == .managed {
            guard let blit = command.makeBlitCommandEncoder() else { throw Failure.encoding }
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        command.commit()
        return command
    }
}

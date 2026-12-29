import CoreGraphics
import Metal
import SnowCore

/// A serial encoder shared by display surfaces. Also accepts ordinary offscreen
/// textures, so tests exercise the whole pipeline without a view or a drawable.
final class MetalSnow {
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let flake: MTLTexture
    private let passDescriptor: MTLRenderPassDescriptor
    private var quadBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var bufferCursor = 0
    private static func makeTints(_ palette: SnowPainter.Palette) -> [SIMD4<Float>] {
        [palette.flakeTint, palette.frostTint, palette.contactTint].map { color in
            let rgb = color.components!
            return SIMD4(Float(rgb[0]), Float(rgb[1]), Float(rgb[2]), 1)
        }
    }
    private static let darkTints = makeTints(SnowPainter.darkPalette)
    private static let lightTints = makeTints(SnowPainter.lightPalette)
    private var instances: [Quad] = []
    var device: MTLDevice { queue.device }

    // Keep these two vectors in lockstep with Quad in the shader below.
    private struct Quad {
        let edge: SIMD4<Float> // strip endpoints or opposite corners of a sprite
        let mask: SIMD4<Float> // visible span, base and opacity. Empty span for sprites.
    }

    init?(device: MTLDevice) throws {
        guard let queue = device.makeCommandQueue(),
              let flake = Self.makeFlake(device) else { return nil }
        self.queue = queue
        self.flake = flake

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0]?.loadAction = .clear
        pass.colorAttachments[0]?.clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0]?.storeAction = .store
        self.passDescriptor = pass

        let library = try device.makeLibrary(source: Self.source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "snowVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "snow")
        let blend = descriptor.colorAttachments[0]!
        blend.pixelFormat = .bgra8Unorm
        blend.isBlendingEnabled = true
        blend.sourceRGBBlendFactor = .one
        blend.sourceAlphaBlendFactor = .one
        blend.destinationRGBBlendFactor = .oneMinusSourceAlpha
        blend.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func makeFlake(_ device: MTLDevice) -> MTLTexture? {
        let size = SnowPainter.side
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        SnowPainter.coverage.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!, bytesPerRow: size)
        }
        return texture
    }

    private func prepare(_ frame: SnowFrame, screen: CGRect, opacity: CGFloat, scale: CGFloat,
                         tone: SnowTone) {
        instances.removeAll(keepingCapacity: true)
        func x(_ value: CGFloat) -> Float { Float((value - screen.minX) * scale) }
        func y(_ value: CGFloat) -> Float { Float((value - screen.minY) * scale) }

        SnowPainter.visit(frame, scale: scale, opacity: opacity, tone: tone) { band, alpha in
            var left = band.points[0]
            let mask = SIMD4(x(left.x), x(band.points.last!.x), y(band.baseY), Float(alpha))
            for right in band.points.dropFirst() {
                if right.x > left.x && min(left.y, right.y) < band.baseY {
                    let edge = SIMD4(x(left.x), y(left.y), x(right.x), y(right.y))
                    instances.append(Quad(edge: edge, mask: mask))
                }
                left = right
            }
        } flake: { rect, alpha in
            let edge = SIMD4(x(rect.minX), y(rect.minY), x(rect.maxX), y(rect.maxY))
            instances.append(Quad(edge: edge, mask: SIMD4(0, 0, 0, Float(alpha))))
        }
    }

    /// The caller handles presentation and submission. No GPU wait on the display path.
    func encode(_ frame: SnowFrame, screen: CGRect, opacity: CGFloat, tone: SnowTone = .dark,
                into target: MTLTexture) -> MTLCommandBuffer? {
        guard !screen.isEmpty, let command = queue.makeCommandBuffer() else { return nil }
        prepare(frame, screen: screen, opacity: opacity, scale: CGFloat(target.width) / screen.width,
                tone: tone)

        passDescriptor.colorAttachments[0]?.texture = target
        guard let encoder = command.makeRenderCommandEncoder(descriptor: passDescriptor) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        var projection = SIMD2(2 / Float(target.width), -2 / Float(target.height))
        encoder.setVertexBytes(&projection, length: MemoryLayout.size(ofValue: projection), index: 1)
        let tints = tone == .dark ? Self.darkTints : Self.lightTints
        tints.withUnsafeBytes { bytes in
            encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 0)
        }
        encoder.setFragmentTexture(flake, index: 0)

        let count = instances.count
        if count > 0 {
            let byteLength = MemoryLayout<Quad>.stride * count
            if byteLength <= 4096 {
                instances.withUnsafeBufferPointer { buffer in
                    encoder.setVertexBytes(buffer.baseAddress!, length: byteLength, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                           instanceCount: count)
                }
            } else {
                // Single instanced draw call using a 3-slot reusable shared ring buffer.
                let slot = bufferCursor
                bufferCursor = (bufferCursor + 1) % quadBuffers.count
                if quadBuffers[slot] == nil || quadBuffers[slot]!.length < byteLength {
                    let capacity = max(byteLength, 32_768)
                    quadBuffers[slot] = queue.device.makeBuffer(length: capacity, options: .storageModeShared)
                }
                if let ring = quadBuffers[slot] {
                    instances.withUnsafeBytes { raw in
                        if let src = raw.baseAddress {
                            memcpy(ring.contents(), src, byteLength)
                        }
                    }
                    encoder.setVertexBuffer(ring, offset: 0, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                           instanceCount: count)
                }
            }
        }
        encoder.endEncoding()
        return command
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Quad { float4 edge, mask; };
    struct Vertex {
        float4 position [[position]];
        float2 uv;
        float4 edge [[flat]];
        float4 mask [[flat]];
    };

    vertex Vertex snowVertex(uint corner [[vertex_id]], uint index [[instance_id]],
                       constant Quad *instances [[buffer(0)]], constant float2 &projection [[buffer(1)]]) {
        float2 uv(corner & 1, corner >> 1);
        float4 edge = instances[index].edge, mask = instances[index].mask;
        float4 rect = edge;
        if (mask.x < mask.y) {
            // Only expand the exterior edges. Shared vertical edges meet exactly.
            rect.x -= edge.x == mask.x ? 0.5 : 0.0;
            rect.z += edge.z == mask.y ? 0.5 : 0.0;
            rect.y = min(edge.y, edge.w) - 0.5;
            rect.w = mask.z + 0.5;
        }
        float2 p = mix(rect.xy, rect.zw, uv) * projection + float2(-1, 1);
        return { float4(p, 0, 1), uv, edge, mask };
    }

    fragment float4 snow(Vertex v [[stage_in]], constant float4 *tints [[buffer(0)]],
                         texture2d<float> flake [[texture(0)]]) {
        float coverage;
        float4 tint;
        if (v.mask.x < v.mask.y) {
            float2 p = v.position.xy;
            float t = saturate((p.x - v.edge.x) / (v.edge.z - v.edge.x));
            float top = mix(v.edge.y, v.edge.w, t);
            // Pixel overlap with both the visible span and the vertical fill.
            float2 lo = max(p - 0.5, float2(v.mask.x, top));
            float2 hi = min(p + 0.5, v.mask.yz);
            float2 extent = saturate(hi - lo);
            coverage = extent.x * extent.y;
            tint = mix(tints[1], tints[2], saturate(1.0 - (v.mask.z - p.y)));
        } else {
            tint = tints[0];
            constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
            coverage = flake.sample(linearSampler, v.uv).r;
        }
        return tint * (v.mask.w * coverage);
    }
    """
}

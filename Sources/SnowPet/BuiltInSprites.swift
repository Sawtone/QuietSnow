import CoreGraphics
import Foundation

/// Minimal fallback pack used only if the app runs outside a packaged `.app` bundle
/// without `Contents/Resources/Pets`.
public enum BuiltInSprites {
    public static func makeFallbackPacks() -> [LoadedPetPack] {
        let cell = 32
        let w = cell * 4, h = cell * 6
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for row in 0..<6 {
            for col in 0..<4 {
                let cx = col * cell + 16, cy = row * cell + 18
                for y in (cy - 7)...(cy + 7) {
                    for x in (cx - 7)...(cx + 7) {
                        let dx = x - cx, dy = y - cy
                        if dx * dx + dy * dy <= 49 {
                            let i = (y * w + x) * 4
                            bytes[i] = 74; bytes[i + 1] = 138; bytes[i + 2] = 242; bytes[i + 3] = 255
                        }
                    }
                }
            }
        }
        let data = Data(bytes) as CFData
        guard let provider = CGDataProvider(data: data),
              let img = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return [] }
        let manifest = PetPackManifest(
            id: "whale-chan",
            displayName: "蓝色大肥鱼 · 鲸鱼娘",
            author: "QuietSnow",
            description: "Fallback sprite sheet.",
            spritesheetFile: "spritesheet.png",
            columns: 4, rows: 6,
            displaySize: CGSize(width: 60, height: 60),
            pixelated: true,
            facingLeftByDefault: false,
            animations: [
                .idle: PetAnimationSpec(row: 0, frames: 4, fps: 4),
                .stretch: PetAnimationSpec(row: 1, frames: 4, fps: 4),
                .read: PetAnimationSpec(row: 2, frames: 4, fps: 4),
                .puff: PetAnimationSpec(row: 3, frames: 4, fps: 4),
                .clear: PetAnimationSpec(row: 4, frames: 4, fps: 10),
                .happy: PetAnimationSpec(row: 5, frames: 4, fps: 6)
            ],
            sourceTag: "built-in"
        )
        return LoadedPetPack(manifest: manifest, sheet: img).map { [$0] } ?? []
    }
}

import CoreGraphics
import Foundation
import ImageIO
import SnowCore
import SnowRender

struct LabError: Error, CustomStringConvertible {
    let description: String
    init(_ reason: String) { description = reason }
}

func makeBitmap(for screen: CGRect = Scene.screen) throws -> CGContext {
    let width = Int(screen.width) * Scene.scale
    let height = Int(screen.height) * Scene.scale
    let bgra = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space, bitmapInfo: bgra) else {
        throw LabError("Unable to allocate the BGRA canvas")
    }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: CGFloat(Scene.scale), y: -CGFloat(Scene.scale))
    return context
}

@MainActor
enum Demo {
    private static let keys = [
        1.0: "01-falling", 2.7: "02-accumulated", 4.6: "03-brush", 5.8: "04-brushed",
        7.0: "05-moving", 7.8: "06-stopped", 9.09: "07-fade-out", 10.0: "08-fullscreen",
        11.16: "09-fade-in", 12.0: "10-resumed", 14.5: "11-light"
    ]

    static func savePNG(_ context: CGContext, to file: URL) throws {
        guard let image = context.makeImage(),
              let writer = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString,
                                                           1, nil) else {
            throw LabError("Cannot create \(file.path)")
        }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw LabError("Cannot write \(file.path)") }
    }

    static func run(directory: URL, video: Bool, shot: Bool) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let canvas = try makeBitmap(for: shot ? Shot.crop : Scene.screen)
        let draw = shot ? Shot.render : render
        if !video { return try draw(canvas, directory, nil) }

        let encoder = Process()
        let pipe = Pipe()
        let movie = directory.appendingPathComponent(shot ? "Shot.mp4" : "QuietSnow.mp4")
        let scale = shot ? "iw:ih" : "1920:-2:flags=lanczos"
        encoder.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        encoder.arguments = [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-nostdin",
            "-f", "rawvideo", "-pixel_format", "bgra", "-video_size", "\(canvas.width)x\(canvas.height)",
            "-framerate", "\(Scene.fps)", "-threads", "1", "-i", "pipe:0", "-an",
            "-filter_threads", "1", "-vf", "scale=\(scale):out_color_matrix=bt709",
            "-colorspace", "bt709", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-threads", "1",
            "-preset", "veryfast", "-crf", "9", "-movflags", "+faststart", movie.path
        ]
        encoder.standardInput = pipe
        try encoder.run()
        signal(SIGPIPE, SIG_IGN)
        do {
            defer {
                try? pipe.fileHandleForWriting.close()
                encoder.waitUntilExit()
            }
            try draw(canvas, directory, pipe.fileHandleForWriting)
        }
        guard encoder.terminationStatus == 0 else { throw LabError("FFmpeg failed") }
        print(movie.path)
    }

    private static func render(_ canvas: CGContext, _ directory: URL, stream: FileHandle?) throws {
        let engine = SnowEngine(screen: Scene.canvas, seed: Scene.seed)
        let provider = MockWindowProvider()
        let dt = 1 / Double(Scene.fps)
        let background = try makeBitmap()
        let bytes = canvas.height * canvas.bytesPerRow
        var previousWindows: [SnowWindow] = []
        var previousLight = false
        var visible = SnowFrame(particles: [], frost: [])
        var visibility: CGFloat = 0
        let keyframes = Dictionary(uniqueKeysWithValues: keys.map { (Int(($0.key / dt).rounded()), $0.value) })

        for tick in 0..<(15 * Scene.fps) {
            try autoreleasepool {
                let time = Double(tick) * dt
                let gesture = Gesture(time: time - 3, screen: Scene.screen)
                let light = time >= 13
                provider.drag = gesture.offset
                let wasFullscreen = provider.fullscreen
                provider.fullscreen = (9..<11).contains(time)
                let snapshot = provider.snapshot(for: Scene.screen)

                // Cut across 60 real simulated seconds. No seeded frost, retiming of motion
                // or adjustments to the painter, even for the light wallpaper.
                if tick == 2 * Scene.fps {
                    for _ in 0..<(60 * Scene.fps) {
                        _ = engine.step(dt: dt, snapshot: snapshot, cursor: nil, density: .fine)
                    }
                }
                // A forced Space change updates the snapshot without advancing time.
                let elapsed = wasFullscreen == snapshot.fullscreen ? dt : 0
                if snapshot.fullscreen {
                    if !wasFullscreen {
                        _ = engine.step(dt: 0, snapshot: snapshot, cursor: nil, density: .fine)
                        // The window edges are already gone. Fade only the suspended flakes.
                        visible = SnowFrame(particles: visible.particles, frost: [])
                    }
                    visibility = max(0, visibility - elapsed / 0.18)
                } else {
                    visible = engine.step(dt: elapsed, snapshot: snapshot, cursor: gesture.cursor, density: .fine)
                    visibility = min(1, visibility + elapsed / 0.32)
                }
                guard stream != nil || keyframes[tick] != nil else { return }

                if snapshot.windows != previousWindows || previousLight != light {
                    Desktop(context: background, light: light).draw(windows: snapshot.windows,
                                                                    fullscreen: snapshot.fullscreen)
                    previousWindows = snapshot.windows
                    previousLight = light
                }
                memcpy(canvas.data!, background.data!, bytes)
                let alpha = Scene.ease(visibility)
                if alpha > 0 {
                    canvas.saveGState()
                    canvas.translateBy(x: 0, y: Scene.menuHeight)
                    if alpha < 1 {
                        canvas.setAlpha(alpha)
                        canvas.beginTransparencyLayer(in: CGRect(origin: .zero, size: Scene.canvas.size), auxiliaryInfo: nil)
                    }
                    SnowPainter.draw(visible, in: canvas, screen: Scene.canvas, opacity: Scene.opacity)
                    if alpha < 1 { canvas.endTransparencyLayer() }
                    canvas.restoreGState()
                }
                if let cursor = gesture.cursor {
                    Desktop(context: canvas, light: light).drawCursor(cursor)
                }
                if let name = keyframes[tick] {
                    let file = directory.appendingPathComponent(name + ".png")
                    try savePNG(canvas, to: file)
                    print(String(format: "%5.2fs  α %.2f  ", time, alpha * Scene.opacity) + file.path)
                }
                if let stream {
                    try stream.write(contentsOf: Data(bytesNoCopy: canvas.data!, count: bytes, deallocator: .none))
                }
            }
        }
    }
}

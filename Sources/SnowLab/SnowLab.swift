import Foundation
import SnowCore

@main
enum SnowLab {
    private static let help = """
    SnowLab demo [--output tmp/demo] [--frames-only]
    SnowLab shot [--output tmp/shot] [--frames-only]
    SnowLab benchmark [--mode engine|metal|cg|cg-dirty|idle|stress] [--seconds 60] [--fps 24] [--density trace|fine|light]

    Demo exports 2x PNGs and a silent 15s MP4 via FFmpeg. At 2s it skips 60s of simulated settling.
    Mock overlay at 1512x982 pt, 2x. Default metal is stationary. Stress repeats a drag and sweep on Metal.
    cg clears the full overlay. cg-dirty redraws old and new damage (try --density light --fps 18).
    """

    @MainActor
    static func main() {
        do {
            var arguments = CommandLine.arguments.dropFirst()
            guard let command = arguments.popFirst(), command != "--help" else { return print(help) }
            var options: [String: String] = [:]
            var video = true
            while let key = arguments.popFirst() {
                if key == "--help" { return print(help) }
                if key == "--frames-only" && (command == "demo" || command == "shot") {
                    video = false
                    continue
                }
                guard let value = arguments.popFirst(), !value.hasPrefix("--"), options[key] == nil else {
                    throw LabError("Invalid option \(key)")
                }
                options[key] = value
            }
            switch command {
            case "demo", "shot":
                guard Set(options.keys).isSubset(of: ["--output"]) else { throw LabError(help) }
                let directory = URL(fileURLWithPath: options["--output"] ?? "tmp/\(command)", isDirectory: true)
                try Demo.run(directory: directory, video: video, shot: command == "shot")
            case "readme":
                guard Set(options.keys).isSubset(of: ["--output"]) else { throw LabError(help) }
                let directory = URL(fileURLWithPath: options["--output"] ?? ".github/assets", isDirectory: true)
                try ReadmeAssets.generate(outputDirectory: directory)
            case "readme-demo":
                guard Set(options.keys).isSubset(of: ["--output"]) else { throw LabError(help) }
                let directory = URL(fileURLWithPath: options["--output"] ?? "tmp/readme-demo", isDirectory: true)
                try ReadmeAssets.generateDemoFrames(outputDirectory: directory)
            case "benchmark" where Set(options.keys).isSubset(of: ["--seconds", "--mode", "--fps", "--density"]):
                let densities: [String: Density] = ["trace": .trace, "fine": .fine, "light": .light]
                guard let density = densities[options["--density"] ?? "fine"],
                      let seconds = Int(options["--seconds"] ?? "60"), (1...86_400).contains(seconds),
                      let fps = Int(options["--fps"] ?? String(Scene.fps)), (1...120).contains(fps),
                      let mode = Benchmark.Mode(rawValue: options["--mode"] ?? "metal") else {
                    throw LabError("Expected 1...86400 seconds, 1...120 fps, a valid mode and density")
                }
                try Benchmark(mode: mode, seconds: seconds, fps: fps, density: density).run()
            default:
                throw LabError(help)
            }
        } catch {
            FileHandle.standardError.write(Data("SnowLab: \(error)\n".utf8))
            exit(1)
        }
    }
}

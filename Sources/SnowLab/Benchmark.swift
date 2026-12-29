import CoreGraphics
import Darwin
import Foundation
import Metal
import SnowCore
import SnowRender

private func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

private struct Sample {
    let wall, cpu, rss, highWater: Double

    init() throws {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { throw LabError("task_info failed (\(status))") }
        rss = Double(info.resident_size) / 1_048_576
        highWater = Double(info.resident_size_max) / 1_048_576
        cpu = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9
        wall = now()
    }
}

private struct Counts {
    var frames = 0
    var dropped = 0
    var late = 0
    var probes = 0
    var changes = 0
    var maxWork = 0.0
}

private struct Interval {
    let start, end: Sample
    let peak: Double
    let counts: Counts

    func report(_ label: String) {
        let elapsed = end.wall - start.wall
        let cpu = end.cpu - start.cpu
        print(label + String(format: " wall_s=%.4f cpu_s=%.6f cpu_pct=%.4f", elapsed, cpu, 100 * cpu / elapsed)
              + String(format: " rss_start_mib=%.2f rss_end_mib=%.2f sampled_peak_mib=%.2f process_peak_mib=%.2f",
                       start.rss, end.rss, peak, end.highWater)
              + String(format: " rss_delta_mib=%+.2f actual_fps=%.2f max_work_ms=%.3f",
                       end.rss - start.rss, Double(counts.frames) / elapsed, counts.maxWork * 1000)
              + " frames=\(counts.frames) dropped=\(counts.dropped) late=\(counts.late)"
              + " probes=\(counts.probes) changes=\(counts.changes)")
    }
}

@MainActor
struct Benchmark {
    enum Mode: String {
        case engine, metal, cg, idle, stress
        case cgDirty = "cg-dirty"
    }

    let mode: Mode
    let seconds: Int
    let fps: Int
    let density: Density
    private let screen = CGRect(x: -1512, y: 0, width: 1512, height: 982)

    func run() throws {
        let provider = MockWindowProvider()
        let engine = SnowEngine(screen: screen, seed: Scene.seed)
        let requiresMetal = mode == .metal || mode == .stress
        let metal = requiresMetal || mode == .idle
            ? try SnowMetalTarget(screen: screen, scale: CGFloat(Scene.scale)) : nil
        if requiresMetal && metal == nil { throw LabError("No Metal device available") }
        let useCG = mode == .cg || mode == .cgDirty || (mode == .idle && metal == nil)
        let bitmap = useCG ? try makeBitmap(for: screen) : nil
        var previousRects = [CGRect]()
        var dirty = [CGRect]()
        var snapshot = provider.snapshot(for: screen)
        var cursor: CGPoint? = CGPoint(x: screen.midX, y: screen.midY)

        func draw(dt: Double) throws {
            try autoreleasepool {
                let frame = engine.step(dt: dt, snapshot: snapshot, cursor: cursor, density: density)
                if let metal {
                    let command = try metal.draw(frame, opacity: Scene.opacity)
                    command.waitUntilCompleted()
                    guard command.status == .completed else {
                        throw command.error ?? LabError("Metal command did not complete")
                    }
                } else if let bitmap {
                    if mode == .cgDirty {
                        // Simulate the union of SnowSurface's old and new invalidations on one backing store.
                        dirty.removeAll(keepingCapacity: true)
                        dirty += previousRects
                        previousRects = SnowPainter.affectedRects(frame, screen: screen, scale: CGFloat(Scene.scale))
                        dirty += previousRects
                        bitmap.saveGState()
                        bitmap.clip(to: dirty)
                    }
                    bitmap.clear(CGRect(origin: .zero, size: screen.size))
                    SnowPainter.draw(frame, in: bitmap, screen: screen, opacity: Scene.opacity)
                    if mode == .cgDirty { bitmap.restoreGState() }
                }
            }
        }

        // Keep the same physical overlay size and seed in all modes.
        for _ in 0..<(60 * Scene.fps) {
            _ = engine.step(dt: 1 / Double(Scene.fps), snapshot: snapshot, cursor: cursor, density: density)
        }
        for _ in 0..<fps { try draw(dt: 1 / Double(fps)) }
        let asleep = mode == .idle
        if asleep {
            provider.fullscreen = true
            snapshot = provider.snapshot(for: screen)
            _ = engine.step(dt: 0, snapshot: snapshot, cursor: nil, density: density)
        }
        let target = metal.map { "Metal(\($0.texture.device.name))" } ?? (bitmap == nil ? "none" : "CoreGraphics")
        print("mode=\(mode.rawValue) target=\(target) screen_pt=1512x982 scale=\(Scene.scale) density=\(density)"
              + " fps=\(asleep ? 0 : fps) seconds=\(seconds) seed=\(Scene.seed)")
        if mode == .cgDirty {
            print("Core Graphics clips to previous + current damage. Excludes AppKit invalidation and coalescing.")
        }
        if mode == .stress {
            print("6s passes, alternating directions. Sweep, drag, stop, raise editor. Changes count changed window snapshots.")
        }
        print("Mock only. Active includes engine and selected transparent pass through completion."
              + " Idle retains the warmed target and polls fullscreen every 1.5s."
              + " Excludes startup, desktop capture, presentation, compositor and file export.")
        print("CPU 100% = one core. RSS sampled every ~1s (idle on polls). Process peak includes warmup."
              + " Dropped = skipped slots. Late = completed after deadline.")
        fflush(stdout)

        // Absolute deadlines avoid adding the work duration to every frame period.
        let period = asleep ? 1.5 : 1 / Double(fps)
        let slots = asleep ? Int(ceil(Double(seconds) / period)) : seconds * fps
        // At most six intervals, even for day-long runs. Reporting and formatting stay outside the measurement.
        let segment = ceil(Double(seconds) / 6)
        var intervals: [Interval] = []
        intervals.reserveCapacity(6)
        var counts = Counts()
        var slot = 0
        let start = try Sample()
        let endTime = start.wall + Double(seconds)
        var last = start
        var peak = start.rss
        var nextSample = start.wall + 1
        var nextInterval = start.wall + segment
        var nextProbe = start.wall
        var previous = start.wall - period
        var lastDrag: CGPoint?

        while slot < slots {
            let due = start.wall + Double(slot) * period
            let delay = due - now()
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            let time = now()
            guard time < endTime else { break }
            if time >= nextSample {
                let sample = try Sample()
                peak = max(peak, sample.rss)
                nextSample = start.wall + floor(time - start.wall) + 1
                if time >= nextInterval {
                    intervals.append(Interval(start: last, end: sample, peak: peak, counts: counts))
                    last = sample
                    counts = Counts()
                    peak = sample.rss
                    nextInterval += segment
                }
            }
            let current = min(slots - 1, max(slot, Int((time - start.wall) / period)))
            if !asleep { counts.dropped += current - slot }
            slot = current + 1
            var drag: CGPoint?
            if mode == .stress {
                let cycle = (time - start.wall).truncatingRemainder(dividingBy: 12)
                let phase = cycle.truncatingRemainder(dividingBy: 6)
                let gesture = Gesture(time: phase, screen: screen, returning: cycle >= 6)
                provider.drag = gesture.offset
                provider.editorInFront = phase >= 5.5
                cursor = gesture.cursor
                if gesture.dragging { drag = cursor }
            }
            // Mirror FrameClock. Follow every changed drag point, then poll once more after motion.
            if time >= nextProbe || drag != lastDrag || asleep {
                let next = provider.snapshot(for: screen)
                let changed = next.windows != snapshot.windows
                if changed { counts.changes += 1 }
                snapshot = next
                nextProbe = changed ? time : time + 0.24
                counts.probes += 1
            }
            lastDrag = drag
            guard !snapshot.fullscreen else { continue }
            try draw(dt: min(1 / 12, time - previous))
            previous = time
            counts.frames += 1
            let completed = now()
            counts.maxWork = max(counts.maxWork, completed - time)
            if completed > start.wall + Double(slot) * period { counts.late += 1 }
        }
        if !asleep { counts.dropped += slots - slot }
        if endTime > now() { Thread.sleep(forTimeInterval: max(0, endTime - now())) }
        let end = try Sample()
        intervals.append(Interval(start: last, end: end, peak: max(peak, end.rss), counts: counts))
        withExtendedLifetime((engine, metal, bitmap)) {}
        var total = Counts()
        for (index, interval) in intervals.enumerated() {
            interval.report("segment=\(index + 1)")
            total.frames += interval.counts.frames
            total.dropped += interval.counts.dropped
            total.late += interval.counts.late
            total.probes += interval.counts.probes
            total.changes += interval.counts.changes
            total.maxWork = max(total.maxWork, interval.counts.maxWork)
        }
        Interval(start: start, end: end, peak: intervals.map(\.peak).max()!, counts: total).report("total")
    }
}

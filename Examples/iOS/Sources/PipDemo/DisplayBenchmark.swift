import Hive
import QuartzCore
import SwiftUI

/// Use the system display clock with a fixed-size, offscreen HiveView. A
/// callback is counted only after a complete frame has been rendered. This
/// does not measure screen presentation or require screen capture permissions.
@MainActor
final class DisplayBenchmark: NSObject {
    struct FrameTiming: Codable {
        let index: Int
        let completionGapMs: Double
        let callbackGapMs: Double
        let targetGapMs: Double
        let beforeRenderMs: Double
        let renderMs: Double
    }

    struct Report: Codable {
        let scene: String
        let width: Int
        let height: Int
        let maxDisplayHz: Int
        let frames: Int
        let elapsedSeconds: Double
        let fps: Double
        let p95FrameIntervalMs: Double
        let p95RenderMs: Double
        let slowestFrame: FrameTiming
        let passed: Bool
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private let player: HivePlayer
    private let image: () -> CGImage?
    private let scene: String
    private let width: Int
    private let height: Int
    private var previousTarget: Double?
    private var warmupStart: Double?
    private var started: Double?
    private var previousTime = 0.0
    private var previousCallback = 0.0
    private var slowestFrame: FrameTiming?
    private var intervals: [Double] = []
    private var durations: [Double] = []
    private var firstPixels: CFData?
    private var changed = false
    private var capacity = 0
    private var result: Result<Report, Error>?

    init(scene: String, project: Data, width: Int, height: Int) throws {
        self.scene = scene
        self.width = width
        self.height = height
        let player = try HivePlayer(data: project)
        self.player = player
        let content = HiveView(player: player).frame(width: CGFloat(width), height: CGFloat(height))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        image = { renderer.cgImage }
    }

    func run() async throws -> Report {
        let action = #selector(frame(_:))
        #if os(macOS)
        guard let display = NSScreen.main else { throw Failure("No active display.") }
        let link = display.displayLink(target: self, selector: action)
        #else
        guard let display = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else {
            throw Failure("No active display.")
        }
        let link = CADisplayLink(target: self, selector: action)
        #endif
        capacity = display.maximumFramesPerSecond
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let deadline = ContinuousClock.now + .seconds(15)
        while result == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        guard let result else { throw Failure("Timed out waiting for the display link.") }
        return try result.get()
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard result == nil else { return }
        let target = link.targetTimestamp
        defer { previousTarget = target }
        guard let previousTarget else { return }
        let now = CACurrentMediaTime()
        let elapsed = target - previousTarget
        if elapsed > 0 && elapsed <= 0.25 { player.advance(seconds: elapsed) }
        guard let frame = image(), frame.width == width, frame.height == height else {
            result = .failure(Failure("Unable to render \(scene) at the requested size."))
            return
        }
        let finished = CACurrentMediaTime()
        guard let warmupStart else { self.warmupStart = now; return }
        guard now - warmupStart >= 1 else { return }
        defer {
            previousCallback = now
            previousTime = finished
        }
        guard let started else {
            self.started = finished
            firstPixels = frame.dataProvider?.data
            return
        }
        let timing = FrameTiming(
            index: intervals.count + 1, completionGapMs: (finished - previousTime) * 1000,
            callbackGapMs: (now - previousCallback) * 1000, targetGapMs: elapsed * 1000,
            beforeRenderMs: (now - previousTime) * 1000, renderMs: (finished - now) * 1000)
        durations.append(timing.renderMs)
        intervals.append(timing.completionGapMs)
        if timing.completionGapMs > (slowestFrame?.completionGapMs ?? -1) { slowestFrame = timing }
        if !changed, let firstPixels, let pixels = frame.dataProvider?.data {
            changed = !CFEqual(firstPixels, pixels)
        }
        let seconds = finished - started
        guard seconds >= 5 else { return }
        guard changed, let slowestFrame else {
            result = .failure(Failure("All rendered frames were identical."))
            return
        }
        let index = Int(ceil(0.95 * Double(intervals.count))) - 1
        let fps = Double(intervals.count) / seconds
        let p95 = intervals.sorted()[index]
        result = .success(
            Report(
                scene: scene, width: width, height: height, maxDisplayHz: capacity, frames: intervals.count,
                elapsedSeconds: seconds, fps: fps, p95FrameIntervalMs: p95, p95RenderMs: durations.sorted()[index],
                slowestFrame: slowestFrame,
                passed: fps >= 30 && p95 < 40 && slowestFrame.completionGapMs <= 250))
    }
}

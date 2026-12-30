import CoreGraphics
import Darwin
import Foundation
import QuartzCore
import Testing

@testable import Hive

/// Read current process footprint rather than the high water mark. A peak
/// during fixture decoding would otherwise hide leaks during playback.
private func footprintMiB() throws -> Double {
    var info = task_vm_info_data_t()
    let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride
    var count = mach_msg_type_number_t(capacity)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    try #require(status == KERN_SUCCESS)
    return Double(info.phys_footprint) / 1_048_576
}

/// Run alone in release mode. This measures offscreen preview throughput,
/// including pose, scene, Core Graphics drawing and flush, before compositing.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_PERF"] == "1"))
func heavyPreview() throws {
    var board = try TestFixture.project("Chase").boards[0]
    let clip = board.clips[0]
    try #require(board.layers.count >= 280 && clip.tracks.count >= 170 && clip.duration == 192)
    // Overlay an animated field of lights on the gradient-heavy Chase scene.
    for i in 0..<128 {
        let light = Layer(
            id: "light-\(i)", name: "Light", type: .ellipse, x: Double(30 + (i % 16) * 60),
            y: Double(30 + (i / 16) * 64), width: 9, height: 9, opacity: 0.6, fill: "#FFE337",
            blur: i.isMultiple(of: 4) ? 6 : 0)
        board.layers.append(light)
        board.clips[0].tracks.append(
            Track(
                layerId: light.id, prop: .y,
                keys: [
                    Keyframe(frame: 0, value: light.y),
                    Keyframe(frame: 96, value: light.y + (i.isMultiple(of: 2) ? 20 : -20)),
                    Keyframe(frame: 192, value: light.y),
                ]))
    }
    try Project(boards: [board]).validate()
    let context = try #require(
        CGContext(
            data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.translateBy(x: 0, y: 540)
    context.scaleBy(x: 1, y: -1)
    let sampler = PoseSampler()
    let renderer = Renderer()
    func draw(_ frame: Int) {
        autoreleasepool {
            let pose = sampler.pose(board, clip: board.clips[0], frame: Double(frame))
            renderer.draw(context, board: board, scene: Scene(pose, board: board))
            context.flush()
        }
    }

    // Give caches one full animation cycle to settle before sampling.
    for i in 0..<clip.duration { draw(i) }
    var samples: [Double] = []
    samples.reserveCapacity(3 * clip.duration)
    let baseline = try footprintMiB()
    var peak = baseline
    for _ in 0..<3 {
        for i in 0..<clip.duration {
            let start = CACurrentMediaTime()
            draw(i)
            samples.append((CACurrentMediaTime() - start) * 1000)
        }
        peak = max(peak, try footprintMiB())
    }
    let mean = samples.reduce(0, +) / Double(samples.count)
    let fps = 1000 / mean
    let p95 = samples.sorted()[Int(ceil(Double(samples.count) * 0.95)) - 1]
    let growth = peak - baseline
    print(
        "HIVE_PERF \(samples.count) frames, \(board.layers.count) layers, \(board.clips[0].tracks.count) tracks, 960x540"
    )
    print(String(format: "mean %.3f ms, p95 %.3f ms, %.1f fps, footprint growth %.2f MiB", mean, p95, fps, growth))
    #expect(fps >= 30)
    #expect(p95 <= 1000.0 / 30.0)
    #expect(growth <= 32)
}

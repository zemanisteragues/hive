import Foundation
import Testing

@testable import Hive

/// SplitMix64 with stable bounded draws. A failing case can be replayed from its
/// reported seed without depending on Swift's random collection algorithms.
struct CaseGenerator {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(seed) }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var x = state
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return x ^ (x >> 31)
    }

    mutating func index(_ limit: Int) -> Int { Int(next() % UInt64(limit)) }
    mutating func scalar() -> Double { Double(next() >> 11) / 9_007_199_254_740_992 }
}

struct SamplingProperties {
    // Independent Bernstein evaluation at a known parameter. The C++ sampler
    // must invert the resulting x coordinate to recover the expected y.
    private func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }

    @Test(arguments: 0..<2048)
    func cubicInvertsTime(seed: Int) {
        var rng = CaseGenerator(seed)
        let handles = [(0.0, 0.0), (1.0, 1.0), (1.0, 0.0), (0.0, 1.0), (0.42, 0.58)]
        let family = seed % 8
        let (x1, x2) = family < handles.count ? handles[family] : (rng.scalar(), rng.scalar())
        let y1 = rng.scalar() * 4 - 1.5, y2 = rng.scalar() * 4 - 1.5
        let a = rng.scalar() * 1000 - 500, b = rng.scalar() * 1000 - 500
        let layer = Layer(id: "sample", name: "Sample", type: .rect)
        let keys = [
            Keyframe(frame: 0, value: a, easing: .cubic(x1, y1, x2, y2)),
            Keyframe(frame: 120, value: b),
        ]
        let clip = Clip(name: "Cubic", tracks: [Track(layerId: layer.id, prop: .x, keys: keys)])
        for t in [0.001, 0.499, rng.scalar(), 0.999] {
            let frame = 120 * bezier(t, x1, x2)
            let expected = a + (b - a) * bezier(t, y1, y2)
            let observed = AnimationEngine.sample(layer, clip: clip, frame: frame).x
            #expect(
                abs(observed - expected) < 0.00001, "t=\(t), frame=\(frame), expected \(expected), got \(observed)"
            )
        }
    }

    @Test(arguments: 0..<1024)
    func interpolatedSequencesRemainContinuous(seed: Int) {
        var rng = CaseGenerator(seed)
        let choices: [Easing] = [.linear, .ease, .easeIn, .easeOut, .easeInOut]
        let layer = Layer(id: "motion", name: "Motion", type: .ellipse)
        var frame = 0
        var keys: [Keyframe] = []
        for i in 0..<(3 + rng.index(12)) {
            frame += 1 + rng.index(120)
            keys.append(
                Keyframe(
                    frame: frame, value: rng.scalar() * 200 - 100,
                    easing: choices[(seed + i) % choices.count]))
        }
        let track = Track(layerId: layer.id, prop: .rotation, keys: keys.reversed())
        let clip = Clip(name: "Path", duration: frame, tracks: [track])
        var engine = AnimationEngine(layers: [layer], clip: clip)
        var pose = [layer]
        func sample(_ f: Double) -> Double {
            engine.apply(frame: f, to: &pose)
            return pose[0].rotation
        }
        #expect(sample(-10) == keys.first?.value)
        #expect(sample(Double(frame) + 10) == keys.last?.value)
        for (left, right) in zip(keys, keys.dropFirst()) {
            let start = Double(left.frame), end = Double(right.frame)
            let fraction = rng.scalar()
            let value = sample(start + fraction * (end - start))
            let bounds = min(left.value, right.value)...max(left.value, right.value)
            #expect(value.isFinite && bounds.contains(value))
            if left.easing == .linear {
                #expect(abs(value - (left.value + fraction * (right.value - left.value))) < 1e-9)
            }
            #expect(sample(end) == right.value)
            #expect(abs(sample(end + 1e-7) - sample(end - 1e-7)) < 0.0001)
        }
    }

    @Test(arguments: 0..<480)
    func springMatchesIntegratedEquation(seed: Int) throws {
        // Integrate x'' = 1 - x - 2ζx' in dimensionless time using RK4.
        let ratios = [0.0, 0.15, 0.5, 0.999999, 1, 1.000001, 1.5, 4]
        let ratio = ratios[seed % ratios.count]
        let frequency = 0.5 + Double(seed / ratios.count % 6) * 0.4
        let frame = (seed / 48 + 1) * 7
        let step = 2 * Double.pi * frequency * Double(frame) / 60 / 1024
        func acceleration(_ x: Double, _ v: Double) -> Double { 1 - x - 2 * ratio * v }
        var x = 0.0, v = 0.0
        for _ in 0..<1024 {
            let k1 = acceleration(x, v)
            let v2 = v + step * k1 / 2, k2 = acceleration(x + step * v / 2, v2)
            let v3 = v + step * k2 / 2, k3 = acceleration(x + step * v2 / 2, v3)
            let v4 = v + step * k3, k4 = acceleration(x + step * v3, v4)
            x += step * (v + 2 * v2 + 2 * v3 + v4) / 6
            v += step * (k1 + 2 * k2 + 2 * k3 + k4) / 6
        }
        let script = try MotionScript("x = spring(time, \(frequency), \(ratio))")
        var layer = Layer(name: "Spring", type: .rect)
        #expect(script.apply(to: &layer, frame: Double(frame), fps: 60, duration: 120, inputs: [:]))
        #expect(abs(layer.x - x) < 1e-7)
    }

    @Test func springHandlesInvalidParametersAndLegacyVariables() throws {
        var layer = Layer(name: "Spring", type: .rect)
        let valid = try MotionScript("let spring = 42\nx = spring + spring(0, 1, 1)")
        #expect(valid.apply(to: &layer, frame: 0, fps: 30, duration: 60, inputs: [:]))
        #expect(layer.x == 42)
        for source in ["x = spring(1, 0, 1)", "x = spring(1, 1, -1)"] {
            let code = try MotionScript(source)
            #expect(!code.apply(to: &layer, frame: 5, fps: 30, duration: 60, inputs: [:]))
            #expect(layer.x == 42)
        }
        #expect(Spring.displacement(seconds: 1000, frequency: 5, damping: 20) == 1)
    }
}

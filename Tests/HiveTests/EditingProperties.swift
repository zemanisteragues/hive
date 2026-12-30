import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct EditingProperties {
    @Test(arguments: 0..<1024)
    func worldSpaceMatchesNestedPointOperations(seed: Int) throws {
        var rng = CaseGenerator(seed)
        var layers = [Layer]()
        for i in 0...rng.index(7) {
            let parent = layers.last?.id
            layers.append(
                Layer(
                    id: "layer-\(i)", name: "Part", type: .group, parentId: parent,
                    x: rng.scalar() * 300 - 150, y: rng.scalar() * 300 - 150, rotation: rng.scalar() * 1080 - 540,
                    scaleX: (rng.index(2) == 1 ? 1 : -1) * (rng.scalar() + 0.5),
                    scaleY: (rng.index(2) == 1 ? 1 : -1) * (rng.scalar() + 0.5),
                    skewX: rng.scalar() * 80 - 40, pivotX: rng.scalar() * 60, pivotY: rng.scalar() * 60))
        }
        let scene = Scene(seed.isMultiple(of: 2) ? layers : Array(layers.reversed()))
        let child = try #require(layers.last)
        #expect(scene.lineage(child.id) == layers.reversed().map(\.id))
        let matrix = scene.world(child.id)
        for input in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 50, y: -80)] {
            var point = input
            for layer in layers.reversed() {
                let dy = (point.y - layer.pivotY) * layer.scaleY
                let dx = (point.x - layer.pivotX) * layer.scaleX + dy * tan(layer.skewX * .pi / 180)
                let angle = layer.rotation * .pi / 180
                point = CGPoint(
                    x: layer.x + layer.pivotX + cos(angle) * dx - sin(angle) * dy,
                    y: layer.y + layer.pivotY + sin(angle) * dx + cos(angle) * dy)
            }
            let actual = input.applying(matrix)
            #expect(hypot(actual.x - point.x, actual.y - point.y) < 1e-8)
            let restored = actual.applying(matrix.inverted())
            #expect(hypot(restored.x - input.x, restored.y - input.y) < 1e-8)
        }
    }

    @Test(arguments: 0..<1024)
    func timelineEditsMatchSparseFrameMap(seed: Int) throws {
        var rng = CaseGenerator(seed)
        let duration = 8 + rng.index(150)
        let property = AnimProp.allCases[seed % AnimProp.allCases.count]
        var clip = Clip(name: "Edit", duration: duration)
        var expected = [Int: Double]()
        for i in 0..<20 {
            let frame = rng.index(duration + 20) - 10
            let v = Double(i)
            AnimationEngine.setKey(&clip, layerId: "part", prop: property, frame: frame, value: v)
            expected[min(duration, max(0, frame))] = v
        }
        let before = try #require(clip.tracks.first)
        #expect(before.keys.map(\.frame) == expected.keys.sorted())
        let stride = 2 + rng.index(4)
        let selected = before.keys.enumerated().compactMap { $0.offset % stride == 0 ? $0.element : nil }
        let source = Set(selected.map(\.id))
        let offset = rng.index(2 * duration + 1) - duration
        let delta = max(-selected[0].frame, min(duration - selected[selected.count - 1].frame, offset))
        let copy = seed.isMultiple(of: 2)
        let changed = TimelineEditing.move(source, in: &clip, by: offset, copy: copy)
        if !copy { for k in selected { expected[k.frame] = nil } }
        for k in selected { expected[k.frame + delta] = k.value }
        #expect(changed.count == source.count)
        if copy && delta != 0 { #expect(changed.isDisjoint(with: source)) } else { #expect(changed == source) }
        let moved = try #require(clip.tracks.first)
        #expect(moved.keys.map(\.frame) == expected.keys.sorted())
        #expect(moved.keys.allSatisfy { expected[$0.frame] == $0.value })
        TimelineEditing.remove(changed, from: &clip)
        for k in selected { expected[k.frame + delta] = nil }
        #expect(clip.tracks.flatMap(\.keys).map(\.frame) == expected.keys.sorted())
        #expect(clip.tracks.isEmpty == expected.isEmpty)
    }

    @Test(arguments: 0..<512)
    func retimingUsesNearestFrameAndLatestKey(seed: Int) throws {
        var rng = CaseGenerator(seed)
        let old = 2 * (1 + rng.index(100))
        let new = 1 + rng.index(200)
        let ordered = (0...old).map { Keyframe(frame: $0, value: Double($0)) }
        let keys = seed.isMultiple(of: 2) ? ordered : Array(ordered.reversed())
        var clip = Clip(name: "Rescale", duration: old, tracks: [Track(layerId: "l", prop: .x, keys: keys)])
        TimelineEditing.retime(&clip, duration: new)
        var expected = [Int: Double]()
        for key in ordered { expected[(key.frame * new + old / 2) / old] = key.value }
        let actual = try #require(clip.tracks.first)
        #expect(actual.keys.map(\.frame) == expected.keys.sorted())
        #expect(actual.keys.allSatisfy { expected[$0.frame] == $0.value })
    }

    @Test(arguments: 1...240, Clip.Loop.allCases)
    func secondsFramesAndPlayheadAgree(fps: Int, mode: Clip.Loop) throws {
        let duration = 2 * fps + 17
        let clip = Clip(name: "Clock", fps: fps, duration: duration, loop: mode)
        let graph = createMachine([clip])
        let scale = TimelineScale(width: 850, duration: duration, start: 1.25, span: Double(duration) / 1.3)
        var player = startMachine(graph)
        // Half-frame ticks give an independent integer oracle including exact loop seams.
        for tick in [
            0, 1, duration, 2 * duration - 1, 2 * duration, 2 * duration + 1, 4 * duration, 10000 * duration + 7,
        ] {
            let local = tick % (2 * duration)
            let expectedTicks: Int
            switch mode {
            case .once: expectedTicks = min(tick, 2 * duration)
            case .loop: expectedTicks = local
            case .pingpong:
                expectedTicks = (tick / (2 * duration)).isMultiple(of: 2) ? local : 2 * duration - local
            }
            let seconds = Double(tick) / Double(2 * fps)
            player.elapsedMs = seconds * 1000
            let pose = try #require(machinePose(graph, player, [clip]))
            let expected = Double(expectedTicks) / 2
            #expect(abs(pose.frame - expected) < 1e-7)
            #expect(abs(AnimationEngine.playbackFrame(seconds * Double(fps), clip: clip) - expected) < 1e-7)
            let frame = Int(expected.rounded())
            #expect(scale.frame(at: scale.x(frame)) == frame)
        }
    }

    @Test func insertingUnorderedKeysResolvesDuplicates() throws {
        let keys = [5, 0, 5, 4, 2].enumerated().map { Keyframe(frame: $0.element, value: Double($0.offset)) }
        var clip = Clip(name: "Paste")
        let changed = TimelineEditing.insert(
            [Track(layerId: "a", prop: .x, keys: keys)], into: &clip, offset: 2, copy: true)
        let inserted = try #require(clip.tracks.first)
        #expect(inserted.keys.map(\.frame) == [2, 4, 6, 7])
        #expect(inserted.keys.last?.value == 2)
        #expect(changed == Set(inserted.keys.map(\.id)))
    }
}

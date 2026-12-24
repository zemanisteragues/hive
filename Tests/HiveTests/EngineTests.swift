import HiveEngine
import Testing

@testable import Hive

@Test func timingAndBoundaries() {
    let layer = Layer(name: "Test", type: .rect)
    var clip = Clip(name: "Main")
    for frame in [100, 0, 50, 50] {
        AnimationEngine.setKey(&clip, layerId: layer.id, prop: .x, frame: frame, value: Double(frame))
    }
    #expect(clip.tracks.count == 1)
    #expect(clip.tracks[0].keys.map(\.frame) == [0, 50, 100])
    #expect(AnimationEngine.sample(layer, clip: clip, frame: -1).x == 0)
    #expect(AnimationEngine.sample(layer, clip: clip, frame: 25).x == 25)
    #expect(AnimationEngine.sample(layer, clip: clip, frame: 101).x == 100)
    clip.tracks[0].keys[0].easing = .hold
    #expect(AnimationEngine.sample(layer, clip: clip, frame: 49.9).x == 0)
    #expect(AnimationEngine.sample(layer, clip: clip, frame: 50).x == 50)
    clip.loop = .pingpong
    #expect(AnimationEngine.playbackFrame(135, clip: clip) == 105)
    clip.loop = .once
    #expect(AnimationEngine.playbackFrame(135, clip: clip) == 120)
}

import Testing

@testable import Hive

@Test func keyMoveAndCopyPreserveTracksAndPreventFrameCollisions() {
    let key = Keyframe(frame: 12, value: 7, easing: .hold)
    let track = Track(layerId: "A", prop: .x, keys: [key, Keyframe(frame: 20, value: 9)])
    var clip = Clip(name: "Test", duration: 24, tracks: [track])
    let copies = TimelineEditing.move([key.id], in: &clip, by: 3, copy: true)
    #expect(clip.tracks[0].keys.map(\.frame) == [12, 15, 20])
    #expect(copies.count == 1 && !copies.contains(key.id))
    let moved = TimelineEditing.move(copies, in: &clip, by: 5, copy: false)
    #expect(moved == copies)
    #expect(clip.tracks[0].keys.map(\.frame) == [12, 20])
    #expect(clip.tracks[0].keys[1].value == 7)
    #expect(clip.tracks[0].keys[1].easing == .hold)
    TimelineEditing.remove(moved, from: &clip)
    #expect(clip.tracks[0].keys == [key])
    TimelineEditing.remove([key.id], from: &clip)
    #expect(clip.tracks.isEmpty)
}

@Test func timelineRetimeAndScale() {
    let keys = [0, 1, 20, 60, 120].map { Keyframe(frame: $0, value: Double($0)) }
    var clip = Clip(name: "Test", tracks: [Track(layerId: "A", prop: .x, keys: keys)])
    TimelineEditing.retime(&clip, duration: 30)
    #expect(clip.duration == 30)
    #expect(clip.tracks[0].keys.map(\.frame) == [0, 5, 15, 30])
    #expect(clip.tracks[0].keys[0].value == 1)
    let scale = TimelineScale(width: 810, duration: 30, start: 10, span: 15)
    for f in 10...25 { #expect(scale.frame(at: scale.x(f)) == f) }
    #expect(scale.frame(at: -4000) == 0)
    #expect(scale.frame(at: 4000) == 30)
}

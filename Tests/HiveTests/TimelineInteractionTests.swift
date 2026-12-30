import Foundation
import Testing

@testable import Hive

struct TimelineInteractionTests {
    // Include fractional pan offsets and both ends of the maximum duration.
    static let viewports = [
        (0.0, 1.0), (0, 24), (7.25, 30.5), (500.75, 240), (500_000, 1),
        (999_900, 100), (0, 1_000_000),
    ]

    @Test(
        "The visible ruler includes every major tick and maps pointer positions back to frames",
        arguments: viewports, [45.0, 47, 180, 512.5, 960, 2_560])
    func zoomAndPan(window: (Double, Double), width: Double) throws {
        let (start, span) = window
        let scale = TimelineScale(width: width, duration: 1_000_000, start: start, span: span)
        let step = scale.interval
        try #require(step > 0)
        #expect(scale.unit * Double(step) >= 57 - 1e-9)
        let ticks = Array(scale.ticks(every: step))
        #expect(ticks.allSatisfy { $0.isMultiple(of: step) && (0...scale.duration).contains($0) })
        let first = Int(ceil(start / Double(step))) * step
        let last = Int(floor((start + span) / Double(step))) * step
        #expect(ticks.filter { first <= $0 && $0 <= last } == Array(stride(from: first, through: last, by: step)))
        for frame in [0, Int(start), Int(start + span / 2), Int(start + span), scale.duration] {
            let center = scale.x(frame)
            #expect(scale.frame(at: center) == frame)
            #expect(scale.frame(at: center - 0.49 * scale.unit) == frame)
            #expect(scale.frame(at: center + 0.51 * scale.unit) == min(scale.duration, frame + 1))
        }
    }

    enum Visibility: CaseIterable { case collapsed, expanded, isolated, excluded }

    @Test(
        "Expanding or filtering a layer keeps keys in track order and excludes empty or orphan rows",
        arguments: Layer.Kind.allCases, Visibility.allCases)
    func visibleRows(kind: Layer.Kind, showing: Visibility) throws {
        let subject = Layer(id: "item", name: "動き", type: kind, locked: true)
        let other = Layer(id: "other", name: "Other", type: .rect)
        let board = Artboard(layers: [other, subject])
        func track(_ id: ID, _ prop: AnimProp) -> Track {
            Track(id: id + prop.rawValue, layerId: id, prop: prop, keys: [Keyframe(frame: 2, value: 0.5)])
        }
        let alpha = track(subject.id, .opacity), angle = track(subject.id, .rotation)
        let clip = Clip(
            name: "Action",
            tracks: [
                alpha, track("gone", .x), track(other.id, .x),
                Track(layerId: subject.id, prop: .y, keys: []), angle,
            ])
        let filter: Set<ID>? =
            switch showing {
            case .isolated: [subject.id]
            case .excluded: [other.id]
            default: nil
            }
        let rows = TimelineRow.build(
            board: board, clip: clip,
            expanded: showing == .collapsed ? [] : [subject.id], filter: filter)
        let ids: [ID] =
            switch showing {
            case .isolated: ["item", "item", "item"]
            case .excluded: ["other"]
            case .collapsed: ["item", "other"]
            case .expanded: ["item", "item", "item", "other"]
            }
        #expect(rows.map(\.layerId) == ids)
        #expect(Set(rows.map(\.id)).count == rows.count)
        #expect(rows.allSatisfy { $0.locked == ($0.layerId == subject.id) })
        guard showing != .excluded else { return }
        let root = try #require(rows.first)
        #expect(root.property == nil && root.name == subject.name)
        #expect(root.tracks == [alpha, angle])
        if showing != .collapsed {
            #expect(rows.compactMap(\.property) == [.opacity, .rotation])
            #expect(rows.filter { $0.property != nil }.flatMap(\.tracks) == [alpha, angle])
        }
    }

    @Test(
        "A collapsed diamond selects every keyed channel at that frame, while a property selects just its own key",
        arguments: AnimProp.allCases, [-7.0, -6.99, 0, 6.99, 7])
    func hitAndMove(prop: AnimProp, offset: Double) throws {
        let layer = Layer(id: "item", name: "Marker", type: .rect)
        let board = Artboard(layers: [layer])
        let key = Keyframe(id: "active", frame: 10, value: 0.5, easing: .hold)
        let twin = Keyframe(id: "twin", frame: 10, value: 0.625)
        let earlier = Keyframe(id: "before", frame: 8, value: 0.25)
        let other: AnimProp = prop == .x ? .y : .x
        var clip = Clip(
            name: "Move", duration: 20,
            tracks: [
                Track(layerId: layer.id, prop: prop, keys: [earlier, key]),
                Track(layerId: layer.id, prop: other, keys: [twin]),
            ])
        let rows = TimelineRow.build(board: board, clip: clip, expanded: [layer.id], filter: nil)
        let summary = try #require(rows.first)
        let detail = try #require(rows.first { $0.property == prop })
        let scale = TimelineScale(width: 446, duration: 20, start: 0, span: 20)
        let pointer = scale.x(10) + offset
        let hit = summary.hitTest(pointer, scale: scale)
        if abs(offset) == 7 {
            #expect(hit.isEmpty)
            #expect(detail.hitTest(pointer, scale: scale).isEmpty)
            return
        }
        #expect(hit == [key, twin])
        #expect(detail.hitTest(pointer, scale: scale) == [key])
        let original = clip
        let moved = TimelineEditing.move(Set(hit.map(\.id)), in: &clip, by: -2, copy: false)
        #expect(moved == ["active", "twin"])
        #expect(clip.tracks.flatMap(\.keys).map(\.frame) == [8, 8])
        #expect(clip.tracks.first?.keys.first?.easing == .hold)
        var single = original
        TimelineEditing.remove(Set(detail.hitTest(pointer, scale: scale).map(\.id)), from: &single)
        #expect(single.tracks.flatMap(\.keys) == [earlier, twin])
    }

    @Test(
        "Pasting clips only the keys beyond the boundary and preserves surviving values and easing",
        arguments: [Int.min, -21, -20, -19, -1, 0, 1, 19, 20, 21, Int.max], [false, true])
    func paste(offset: Int, copy: Bool) {
        let keys = [0, 1, 10, 19, 20].map {
            Keyframe(id: "key\($0)", frame: $0, value: Double($0), easing: .linear)
        }
        let track = Track(layerId: "sprite", prop: .x, keys: keys.reversed())
        var clip = Clip(name: "Target", duration: 20)
        let ids = TimelineEditing.insert([track], into: &clip, offset: offset, copy: copy)
        let expected = keys.filter { offset >= -$0.frame && offset <= 20 - $0.frame }
        let pasted = clip.tracks.flatMap(\.keys)
        #expect(clip.tracks.count == (expected.isEmpty ? 0 : 1))
        #expect(Set(pasted.map(\.id)) == ids)
        #expect(pasted.map(\.value) == expected.map(\.value))
        #expect(pasted.map(\.frame) == expected.map { $0.frame + offset })
        #expect(pasted.allSatisfy { $0.easing == .linear })
        let original = Set(expected.map(\.id))
        #expect(copy ? ids.isDisjoint(with: original) : ids == original)
    }
}

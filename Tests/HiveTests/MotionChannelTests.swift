import Foundation
import Testing

@testable import Hive

struct MotionChannelTests {
    // Deliberately spell out the key paths. Using AnimProp.keyPath for both
    // sides would let an accidental property swap pass every assertion.
    struct Channel: Sendable, CustomStringConvertible {
        let prop: AnimProp
        let field: WritableKeyPath<Layer, Double> & Sendable
        let limits: ClosedRange<Double>
        var description: String { prop.rawValue }

        init(
            _ prop: AnimProp, _ field: WritableKeyPath<Layer, Double> & Sendable,
            _ limits: ClosedRange<Double> = -1e9...1e9
        ) {
            self.prop = prop
            self.field = field
            self.limits = limits
        }
    }

    static let channels: [Channel] = [
        .init(.x, \.x), .init(.y, \.y), .init(.rotation, \.rotation),
        .init(.opacity, \.opacity, 0...1), .init(.scaleX, \.scaleX), .init(.scaleY, \.scaleY),
        .init(.width, \.width, 0...1e9), .init(.height, \.height, 0...1e9),
        .init(.strokeWidth, \.strokeWidth, 0...1e9), .init(.radius, \.radius, 0...1e9),
        .init(.blur, \.blur, 0...1e9), .init(.skewX, \.skewX),
        .init(.pivotX, \.pivotX), .init(.pivotY, \.pivotY),
    ]

    @Test func allAnimatableChannelsHaveAnIndependentOracle() {
        #expect(Set(Self.channels.map(\.prop)) == Set(AnimProp.allCases))
        #expect(Set(Self.channels.map(\.field)).count == AnimProp.allCases.count)
    }

    @Test(
        "A script changes only its declared output and respects the channel range",
        arguments: channels, [-1e9 - 1, -1e9, -0.25, 0, 0.625, 1, 1.25, 1e9, 1e9 + 1])
    func inputRange(channel: Channel, value: Double) throws {
        var pose = Layer(id: "chip", name: "Chip", type: .rect, x: 80, y: -51, rotation: 37)
        var expected = pose
        let code = try MotionScript("\(channel) = input(\"parameter\")")
        #expect(code.outputs == [channel.prop])
        #expect(code.inputs == ["parameter"])
        #expect(code.apply(to: &pose, frame: 4, fps: 24, duration: 48, inputs: ["parameter": value]))
        expected[keyPath: channel.field] = min(channel.limits.upperBound, max(channel.limits.lowerBound, value))
        #expect(pose == expected)
    }

    @Test(
        "An invalid intermediate cancels earlier writes and the next valid sample still works",
        arguments: channels,
        [
            "1 / factor", "7 % factor", "sqrt(factor - 1)",
            "spring(time, factor, 0.5)", "spring(time, 2, factor - 1)",
        ])
    func invalidFrame(channel: Channel, expression: String) throws {
        let original = Layer(id: "star", name: "Star", type: .star)
        let other: AnimProp = channel.prop == .y ? .x : .y
        let code = try MotionScript(
            """
            \(channel) = 0.375
            let factor = input("factor")
            \(other.rawValue) = \(expression)
            """)
        var pose = original
        #expect(!code.apply(to: &pose, frame: 6, fps: 30, duration: 90, inputs: ["factor": 0]))
        #expect(pose == original)
        #expect(code.apply(to: &pose, frame: 6, fps: 30, duration: 90, inputs: ["factor": 2]))
        #expect(pose[keyPath: channel.field] == 0.375)
        #expect(pose[other].isFinite)
    }

    @Test(
        "A reopened animation samples keys before script inputs, including a reverse seek and a repeated frame",
        arguments: channels, [1, 24, 30, 60, 240])
    func archivedPlayback(channel: Channel, fps: Int) throws {
        let source = Layer(
            id: "animated", name: "Animated", type: .rect,
            script: "\(channel) = \(channel) + input(\"Offset\") * time")
        let still = Layer(id: "still", name: "Still", type: .ellipse, x: 14, y: -6)
        let keys = [
            Keyframe(id: "start", frame: 0, value: 0.25, easing: .linear),
            Keyframe(id: "end", frame: 2 * fps, value: 0.5, easing: .linear),
        ]
        let track = Track(id: "motion", layerId: source.id, prop: channel.prop, keys: keys)
        let clip = Clip(id: "clip", name: "Fly", fps: fps, duration: 2 * fps, tracks: [track])
        var machine = createMachine([clip])
        machine.inputs = [MachineInput(id: "knob", name: "Offset", type: .number, initial: 0.125)]
        let board = Artboard(layers: [still, source], clips: [clip], machine: machine)
        let project = Project(boards: [board])
        let restored = try ProjectArchive.decode(ProjectArchive.encode(project))
        let saved = try #require(restored.boards.first)
        let timeline = try #require(saved.clips.first)
        var engine = AnimationEngine(layers: saved.layers, clip: timeline, inputs: saved.machine.inputs)
        var pose = saved.layers
        for (seconds, offset) in [(0.0, 0.125), (1.5, -0.125), (2.0, 0.125), (0.5, 0.25), (0.5, 0.125)] {
            let inputs = offset == 0.125 ? [:] : ["knob": offset]
            engine.apply(frame: seconds * Double(fps), to: &pose, inputs: inputs)
            var expected = source
            expected[keyPath: channel.field] = 0.25 + seconds * (0.125 + offset)
            #expect(pose == [still, expected])
        }
        #expect(restored == project)
    }
}

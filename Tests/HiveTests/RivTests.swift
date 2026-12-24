#if os(macOS)
import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct RivTests {
    // Third-party runtime fixtures stay outside the repository. See Docs/Riv.md.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_RIV_REFERENCE_DIR"] != nil))
    func publicGeometryFiles() throws {
        let base = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["HIVE_RIV_REFERENCE_DIR"]))
        func data(_ name: String) throws -> Data {
            try Data(contentsOf: base.appendingPathComponent(name + ".riv"))
        }
        let samples: [(String, [Int], Bool)] = [
            ("shapetest", [1], false), ("stroke_name_test", [2], false),
            ("circle_clips", [3], true), ("cubic_value_test", [2], true),
            ("fix_rectangle", [3], true), ("trim_path", [1, 10], true),
            ("trim_path_linear", [1], true),
        ]
        for (name, counts, lossy) in samples {
            let result = try RivCodec.decode(data(name))
            #expect(result.project.boards.map { $0.layers.count } == counts)
            #expect(!result.warnings.isEmpty == lossy)
            if name == "cubic_value_test" {
                let track = try #require(result.project.boards.first?.clips.first?.tracks.first)
                #expect(track.prop == .x)
                #expect(track.keys.count == 6)
                let key = track.keys[1]
                guard case .cubic(_, let y1, _, let y2) = key.easing else {
                    Issue.record("Expected a normalized value curve")
                    continue
                }
                #expect(abs(y1 - 2.446097) < 0.00001)
                #expect(abs(y2 - 1) < 0.001)
            }
        }
        for name in ["artboard_opacity_and_transform_test", "fill_trim_path"] {
            let file = try data(name)
            #expect(throws: RivError.self) { try RivCodec.decode(file) }
        }
    }

    // Optional local fixtures for Scripts/check-riv.mjs.
    private func fixture(_ data: Data, _ name: String) throws {
        if let dir = ProcessInfo.processInfo.environment["HIVE_RIV_FIXTURE_DIR"] {
            try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
    }

    @Test func editableCharacter() throws {
        let project = Pip.project()
        let file = try RivCodec.encode(project)
        #expect(file.data.starts(with: "RIVE".utf8))
        #expect(file.data.count < 25_000)
        #expect(try file.data == RivCodec.encode(project).data)
        let copy = try RivCodec.decode(file.data, name: "Imported Pip")
        let board = copy.project.boards[0]
        #expect(file.warnings.isEmpty)
        #expect(copy.warnings.isEmpty)
        #expect(copy.project.name == "Imported Pip")
        #expect(board.name == "Pip")
        #expect(board.clips.map(\.name) == project.boards[0].clips.map(\.name))
        #expect(board.clips.map { $0.tracks.count } == [19, 20, 9])
        #expect(
            board.layers.filter { $0.type == .path }.count
                == project.boards[0].layers.filter { $0.type == .path }.count)
        let hop = board.clips[1]
        let sampler = PoseSampler()
        let pose = Scene(sampler.pose(board, clip: hop, frame: 30))
        let pip = try #require(pose.layers.first { $0.name == "Pip" })
        let pivot = try #require(pose[pip.parentId])
        #expect(abs(pivot.y + pip.y - 272) < 0.01)
        let graph = board.machine
        #expect(graph.inputs.map(\.name) == ["Jump", "Hover"])
        #expect(graph.transitions.count == 6)
        #expect(graph.listeners.count == 3)
        let click = sendMachineEvent(graph, startMachine(graph), .click, [pivot.id])
        let jumping = stepMachine(graph, click, board.clips, 30)
        #expect(machinePose(graph, jumping, board.clips)?.clip.name == "Hop")
        try fixture(file.data, "Pip.riv")
        try fixture(RivCodec.encode(copy.project).data, "Pip-copy.riv")
    }

    @Test func multipleBoardsAndAnimatedGeometry() throws {
        let paint = PaintGradient(
            type: .radial, stops: [.init(offset: 0, color: "#12345680"), .init(offset: 1, color: "#ABCD00")])
        let rect = Layer(
            name: "Card", type: .rect, x: 36, y: 29, width: 60, height: 40, gradient: paint,
            stroke: "#EE994455", strokeWidth: 2, radius: 4, lineCap: "square", lineJoin: "bevel")
        let props: [AnimProp] = [.width, .height, .radius, .strokeWidth, .rotation, .x, .opacity]
        let tracks = props.map { prop in
            Track(
                layerId: rect.id, prop: prop,
                keys: [
                    Keyframe(frame: 0, value: 0, easing: .linear),
                    Keyframe(frame: 5, value: 1, easing: .hold),
                    Keyframe(frame: 12, value: 2, easing: .cubic(0.25, 0, 0.75, 1)),
                ])
        }
        let clip = Clip(name: "Grow", fps: 24, duration: 12, loop: .pingpong, tracks: tracks)
        let path = Layer(
            name: "Curves", type: .path, d: "M 0 0 Q 10 12 20 2 C 32 5 8 6 0 0 Z M 6 1 L 9 1 L 10 3 Z",
            evenOdd: true)
        let project = Project(boards: [
            Artboard(name: "A", background: "#ABCDEF44", layers: [rect], clips: [clip]),
            Artboard(
                name: "B — β",
                layers: [path, Layer(name: "Spark", type: .star), Layer(name: "Hex", type: .polygon, sides: 6)]),
        ])
        let file = try RivCodec.encode(project)
        try fixture(file.data, "Boards.riv")
        let decoded = try RivCodec.decode(file.data)
        #expect(file.warnings.isEmpty)
        #expect(decoded.warnings.isEmpty)
        let a = decoded.project.boards[0], b = decoded.project.boards[1]
        #expect(a.background == "#ABCDEF44")
        #expect(a.layers[0].gradient == paint)
        #expect(a.layers[0].stroke == rect.stroke)
        #expect(a.layers[0].lineCap == "square")
        #expect(a.layers[0].lineJoin == "bevel")
        #expect(a.clips[0].loop == .pingpong)
        #expect(a.clips[0].fps == 24)
        #expect(a.clips[0].tracks.map(\.prop) == props)
        for track in a.clips[0].tracks {
            #expect(track.keys.map(\.easing) == [.linear, .hold, .cubic(0.25, 0, 0.75, 1)])
            #expect(abs(track.keys[2].value - 2) < 0.0001)
        }
        #expect(b.name == "B — β")
        #expect(b.layers.map(\.type) == [.path, .star, .polygon])
        #expect(b.layers[0].evenOdd)
        #expect(abs(b.layers[0].shape.boundingBoxOfPath.width - path.shape.boundingBoxOfPath.width) < 0.001)
    }

    @Test func numericTransitionsAndLossWarnings() throws {
        var project = Pip.project()
        let input = MachineInput(name: "Height", type: .number, initial: 3.5)
        var graph = project.boards[0].machine
        graph.inputs.append(input)
        graph.transitions[0].conditions.append(MachineCondition(inputId: input.id, comparison: .atMost, value: 42))
        graph.listeners.append(MachineListener(event: .pointerDown, inputId: input.id, value: 17))
        project.boards[0].machine = graph
        let graphCopy = try RivCodec.decode(RivCodec.encode(project).data).project.boards[0].machine
        #expect(graphCopy.transitions.first?.conditions.last?.comparison == .atMost)
        #expect(graphCopy.transitions.first?.conditions.last?.value == 42)
        #expect(graphCopy.listeners.last?.value == 17)
        #expect(graphCopy.inputs.last?.initial == 3.5)
        project.boards[0].machine.transitions[0].conditions[0].comparison = .less
        let export = try RivCodec.encode(project)
        #expect(!export.warnings.isEmpty)
        #expect(try RivCodec.decode(export.data).project.boards[0].machine.states.isEmpty)
    }

    @Test func independentWireFixture() throws {
        // Hand-assembled using Rive's public IDs, with extension field 2000
        // (varint), forward reference to a parent and omitted defaults.
        let bytes: [UInt8] = [
            82, 73, 86, 69, 7, 1, 0, 208, 15, 0, 0, 0, 0, 0,
            23, 0, 1, 7, 0, 0, 200, 66, 8, 0, 0, 72, 66, 208, 15, 139, 1, 0,
            3, 5, 2, 0, 2, 4, 1, 65, 0, 4, 5, 1, 20, 0, 0, 32, 65, 21, 0, 0, 32, 65, 0,
            20, 5, 1, 0, 18, 5, 4, 37, 3, 2, 1, 255, 0,
        ]
        let decoded = try RivCodec.decode(Data([0] + bytes).dropFirst())
        let board = decoded.project.boards[0]
        #expect(!decoded.warnings.isEmpty)
        #expect(board.width == 100)
        #expect(board.height == 50)
        #expect(board.layers[0].name == "A")
        #expect(board.layers[1].parentId == board.layers[0].id)
        #expect(board.layers[1].type == .ellipse)
        #expect(board.layers[1].fill == "#010203")
    }

    @Test func rejectMalformedAndUnsupportedFiles() throws {
        let start: [UInt8] = [82, 73, 86, 69, 7, 0, 0, 0, 23, 0, 1, 7, 0, 0, 200, 66, 8, 0, 0, 72, 66, 0]
        let invalid: [[UInt8]] = [
            [], [82, 73, 86, 69, 8], [82, 73, 86, 69] + Array(repeating: 255, count: 10),
            start + [2, 5, 2, 0], start + [2, 5, 2, 0, 2, 5, 1, 0],
            start + [2, 4, 9, 1], start + [2, 13, 0, 0, 192, 127, 0], start + [2, 13, 0],
            start + [2, 4, 0, 4, 0, 0], start + [2, 255, 7, 0], start + [42, 0], start + [25, 0],
        ]
        for file in invalid { #expect(throws: (any Error).self) { try RivCodec.decode(Data(file)) } }
        let lossy = Project(boards: [Artboard(layers: [Layer(name: "Title", type: .text, text: "Text")])])
        #expect(try !RivCodec.encode(lossy).warnings.isEmpty)
    }
}
#endif

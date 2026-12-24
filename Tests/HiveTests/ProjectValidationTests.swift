import Foundation
import Testing

@testable import Hive

struct ProjectValidationTests {
    private func sample() -> Project {
        let layer = Layer(id: "box", name: "Box", type: .rect)
        let track = Track(layerId: layer.id, prop: .x, keys: [Keyframe(frame: 0, value: 10)])
        let clips = [Clip(name: "Idle", tracks: [track]), Clip(name: "Active")]
        let board = Artboard(layers: [layer], clips: clips, machine: sampleMachine(clips, layer.id))
        return Project(boards: [board])
    }

    private func rejects(_ modify: (inout Artboard) -> Void) {
        var project = sample()
        modify(&project.boards[0])
        #expect(throws: (any Error).self) { try project.validate() }
    }

    @Test func validDocuments() throws {
        try Project().validate()
        try Demo.project().validate()
        let bytes = try JSONEncoder().encode(sample())
        var project = try JSONDecoder().decode(Project.self, from: bytes)
        var board = project.boards[0]
        board.id = uid()
        var clip = board.clips[0]
        clip.id = uid()
        board.clips.append(clip)
        project.boards.append(board)
        try project.validate()
    }

    @Test func identityAndNesting() throws {
        #expect(throws: (any Error).self) { try Project(boards: []).validate() }
        let board = Artboard()
        #expect(throws: (any Error).self) { try Project(boards: [board, board]).validate() }
        rejects { $0.layers.append($0.layers[0]) }
        rejects { $0.layers[0].parentId = "missing" }
        rejects {
            $0.layers[0].parentId = "loop"
            $0.layers.append(Layer(id: "loop", name: "Parent", type: .group, parentId: "box"))
        }
        var project = sample()
        for i in 1..<128 {
            let parent = project.boards[0].layers.last?.id
            project.boards[0].layers.append(Layer(name: "Group \(i)", type: .group, parentId: parent))
        }
        try project.validate()
        let parent = project.boards[0].layers.last?.id
        project.boards[0].layers.append(Layer(name: "Too deep", type: .group, parentId: parent))
        #expect(throws: (any Error).self) { try project.validate() }
        project.boards[0].layers.reverse()
        #expect(throws: (any Error).self) { try project.validate() }
    }

    @Test func geometryAndPaint() {
        rejects { $0.width = 0 }
        rejects { $0.layers[0].width = -1 }
        rejects { $0.layers[0].scaleY = .infinity }
        rejects { $0.layers[0].opacity = 1.5 }
        rejects { $0.layers[0].stroke = "not a color" }
        let white = "#FFFFFF"
        rejects { $0.layers[0].gradient = PaintGradient(stops: []) }
        rejects {
            $0.layers[0].gradient = PaintGradient(stops: [
                .init(offset: 0.8, color: white), .init(offset: 0.2, color: white),
            ])
        }
        rejects {
            $0.layers[0].gradient = PaintGradient(stops: [
                .init(offset: 0, color: white), .init(offset: 1.1, color: white),
            ])
        }
    }

    @Test func clipRangesAndTrackIntegrity() {
        rejects { $0.clips.removeAll() }
        rejects { $0.clips[0].fps = 241 }
        rejects { $0.clips[0].fps = 0 }
        rejects { $0.clips[0].duration = 1_000_001 }
        rejects { $0.clips[0].tracks[0].layerId = "missing" }
        rejects { $0.clips[0].tracks[0].keys[0].frame = -1 }
        rejects { $0.clips[0].tracks[0].keys[0].frame = 121 }
        rejects { $0.clips[0].tracks[0].keys[0].easing = .cubic(-1, 0, 1, 1) }
        rejects { $0.clips[0].tracks[0].keys.append(Keyframe(frame: 0, value: 20)) }
        rejects { $0.clips[0].tracks.append(Track(layerId: "box", prop: .x, keys: [])) }
        rejects {
            let keys = $0.clips[0].tracks[0].keys
            $0.clips[0].tracks.append(Track(layerId: "box", prop: .y, keys: keys))
        }
    }

    @Test func stateMachineReferences() {
        rejects { $0.machine.entry = "missing" }
        rejects { $0.machine.inputs.append($0.machine.inputs[0]) }
        rejects { $0.machine.states[0].clipId = "missing" }
        rejects { $0.machine.listeners[0].layerId = "missing" }
        rejects { $0.machine.listeners[0].inputId = "missing" }
        rejects { $0.machine.transitions[0].to = "missing" }
        rejects { $0.machine.transitions[0].duration = -1 }
        rejects { $0.machine.transitions[0].conditions[0].inputId = "missing" }
    }

    @Test func bindingIntegrity() throws {
        var document = sample()
        let input = MachineInput(name: "Progress", type: .number)
        let link = MachineBinding(inputId: input.id, layerId: "box", prop: .rotation)
        document.boards[0].machine.inputs.append(input)
        document.boards[0].machine.bindings = [link]
        try document.validate()
        let pristine = document
        document.boards[0].machine.bindings[0].layerId = "missing"
        #expect(throws: (any Error).self) { try document.validate() }
        document = pristine
        document.boards[0].machine.bindings[0].inputId = "missing"
        #expect(throws: (any Error).self) { try document.validate() }
        document = pristine
        document.boards[0].machine.bindings[0].offset = .infinity
        #expect(throws: (any Error).self) { try document.validate() }
        document = pristine
        document.boards[0].machine.bindings[0].inputId = pristine.boards[0].machine.inputs[0].id
        #expect(throws: (any Error).self) { try document.validate() }
        document = pristine
        document.boards[0].machine.bindings.append(
            MachineBinding(inputId: input.id, layerId: "box", prop: .rotation))
        #expect(throws: (any Error).self) { try document.validate() }
    }
}

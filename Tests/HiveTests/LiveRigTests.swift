import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct LiveRigTests {
    private func fixture() -> Artboard {
        let layers = [
            Layer(id: "__hiveRig1", name: "Group", type: .group, x: 45, y: 15, rotation: 20, scaleY: 1.25),
            Layer(id: "flag", name: "Flag", type: .rect, parentId: "__hiveRig1", x: 4, width: 20, height: 10),
            Layer(
                id: "root", name: "Root", type: .bone, parentId: "__hiveRig1", x: -3, y: 2, rotation: 30,
                hidden: true, pivotX: 1, pivotY: 2, script: #"rotation = rotation - 2 * input("Turn")"#),
            Layer(id: "tip", name: "Tip", type: .bone, parentId: "root", x: 7, hidden: true),
        ]
        var clip = Clip(name: "Wave", duration: 12)
        AnimationEngine.setKey(&clip, layerId: "tip", prop: .rotation, frame: 0, value: 0)
        AnimationEngine.setKey(&clip, layerId: "tip", prop: .rotation, frame: 12, value: 42)
        var board = Artboard(layers: layers, clips: [clip])
        board.machine.inputs = [MachineInput(id: "turn", name: "Turn", type: .number, initial: 7)]
        let scene = Scene(layers, board: board)
        var mesh = MeshDeformation()
        mesh.bind(bone: "root", to: "flag", in: scene)
        mesh.bind(bone: "tip", to: "flag", in: scene)
        for i in mesh.offsets.indices {
            mesh.setWeight(0.25, for: "root", at: i)
            mesh.setWeight(0.75, for: "tip", at: i)
        }
        board.layers[1].mesh = mesh
        return board
    }

    @Test @MainActor
    func standaloneTimelineAcceptsInputsAndBindings() throws {
        var board = fixture()
        board.machine.inputs.append(MachineInput(id: "show", name: "Show", type: .boolean))
        board.machine.inputs.append(MachineInput(id: "flash", name: "Flash", type: .trigger))
        board.layers[1].script = #"y = input("Flash")"#
        board.machine.bindings = [MachineBinding(inputId: "show", layerId: "flag", prop: .opacity)]
        board.machine.listeners = [MachineListener(event: .click, layerId: "flag", inputId: "turn", value: 4)]
        for animation: String? in [nil, "Wave"] {
            if animation != nil {
                let graph = createMachine(board.clips)
                board.machine.states = graph.states
                board.machine.entry = graph.entry
                board.machine.states[0].name = "Graph"
            }
            let player = try HivePlayer(
                data: ProjectArchive.encode(Project(boards: [board])), animation: animation)
            #expect(player.stateName == "Wave")
            #expect(player.scene["root"]?.rotation == 16)
            #expect(!player.set("Turn", to: .infinity))
            #expect(!player.set("Other", to: 3))
            #expect(player.set("Turn", to: 12))
            #expect(player.scene["root"]?.rotation == 6)
            #expect(player.scene["flag"]?.opacity == 0)
            #expect(player.set("Show", to: 1))
            #expect(player.fire("Flash"))
            #expect(player.scene["flag"]?.y == 1)
            #expect(player.scene["flag"]?.opacity == 1)
            player.advance(seconds: 0.1)
            #expect(player.scene["flag"]?.y == 0)
            #expect(player.scene["flag"]?.opacity == 1)
            #expect(player.scene["root"]?.rotation == 6)
            player.send(.click, ids: ["flag"])
            #expect(player.scene["root"]?.rotation == 22)
            player.reset()
            #expect(player.scene["flag"]?.opacity == 0)
            #expect(player.scene["root"]?.rotation == 16)
        }
    }

    @Test func liveRotationAfterSkinningMatchesNativeSolve() throws {
        var board = fixture()
        AnimationEngine.setKey(&board.clips[0], layerId: "root", prop: .rotation, frame: 0, value: 30)
        AnimationEngine.setKey(&board.clips[0], layerId: "root", prop: .rotation, frame: 12, value: -42)
        let prepared = LiveRig.preparing(board)
        try Project(boards: [prepared]).validate()
        #expect(board.machine.bindings.isEmpty)
        #expect(prepared.layers.map(\.id) == ["__hiveRig1", "__hiveRig2", "flag", "root", "tip"])
        let binding = try #require(prepared.machine.bindings.first)
        #expect(binding.layerId == "__hiveRig2")
        #expect(binding.output(7) == 0)
        #expect(binding.output(12) == -10)
        let native = PoseSampler(), web = PoseSampler()
        for frame in [0.0, 5.5, 11] {
            let sampled = Scene(web.pose(prepared, clip: board.clips[0], frame: frame), board: prepared)
            let flag = try #require(sampled["flag"])
            let points = try #require(flag.mesh?.vertices(in: flag.bounds))
            for turn in [12.0, -5.5, 0, 7] {
                let inputs = setMachineInput(prepared.machine, startMachine(prepared.machine), "turn", turn)
                let pose = native.pose(board, clip: board.clips[0], frame: frame, inputs: inputs.inputs)
                let expected = Scene(pose, board: board)
                let target = try #require(expected["flag"]?.mesh?.vertices(in: flag.bounds))
                var layers = sampled.layers
                applyBindings(prepared.machine, inputs, &layers)
                let exportWorld = Scene(layers, solve: false).world("flag")
                let nativeWorld = expected.world("flag")
                for (a, b) in zip(points, target) {
                    let p = a.applying(exportWorld), q = b.applying(nativeWorld)
                    #expect(hypot(p.x - q.x, p.y - q.y) < 1e-8)
                }
            }
        }
        let module = try WebExport.data(board, clip: board.clips[0], format: .module)
        let source = String(decoding: module, as: UTF8.self)
        #expect(source.contains("data-binding"))
        #expect(source.contains("Live rig"))
        #expect(!source.contains("rotation = rotation"))
    }

    @Test func sharedRootDrivesSeveralSiblingMeshes() throws {
        var board = fixture()
        var second = board.layers[1]
        second.id = "second"
        board.layers.append(second)
        board.layers[2].script = #"rotation = rotation + input("Turn") * 0.5 // steer"#
        let result = LiveRig.preparing(board)
        try Project(boards: [result]).validate()
        #expect(result.machine.bindings.count == 2)
        #expect(result.machine.bindings.allSatisfy { $0.inputId == "turn" && $0.output(12) == 2.5 })
        #expect(result == LiveRig.preparing(board))
    }

    @Test func fallbackPreservesUnsupportedBoards() {
        let changes: [(inout Artboard) -> Void] = [
            { $0.layers[1].mesh?.setWeight(0.1, for: "tip", at: 0) },
            { $0.layers[3].parentId = "__hiveRig1" },
            { $0.layers[2].script = #"rotation = rotation + sin(input("Turn"))"# },
            { $0.layers[2].script = #"rotation = (rotation + input("Turn")) * 2"# },
            { $0.layers[3].script = #"x = input("Turn")"# },
            { $0.machine.inputs[0].type = .boolean },
            { $0.machine.bindings = [MachineBinding(inputId: "turn", layerId: "root", prop: .x)] },
            { AnimationEngine.setKey(&$0.clips[0], layerId: "root", prop: .pivotX, frame: 0, value: 5) },
            { AnimationEngine.setKey(&$0.clips[0], layerId: "flag", prop: .blur, frame: 1, value: 2) },
        ]
        for change in changes {
            var board = fixture()
            change(&board)
            #expect(LiveRig.preparing(board) == board)
        }
    }
}

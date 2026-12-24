#if os(macOS)
import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct RivInteractionTests {
    private func decode(_ records: [RivObject]) throws -> (Artboard, [String]) {
        var writer = RivWriter()
        try writer.write(RivObject(.artboard, [.boardWidth: 400, .boardHeight: 400]))
        for object in records { try writer.write(object) }
        let result = try RivCodec.decode(writer.data)
        return (result.project.boards[0], result.warnings)
    }

    @Test func guardedEntryAndButton() throws {
        let (board, warnings) = try decode([
            RivObject(.node), RivObject(.animation, name: "Off"), RivObject(.animation, name: "On"),
            RivObject(.stateMachine), RivObject(.boolInput, [.initialBool: 1], name: "Power"),
            RivObject(.stateLayer), RivObject(.entry),
            RivObject(.transition, [.destination: 1]), RivObject(.boolCondition, [.input: 0, .condition: 1]),
            RivObject(.transition, [.destination: 2]), RivObject(.boolCondition, [.input: 0]),
            RivObject(.animationState, [.animationID: 0]), RivObject(.transition, [.destination: 2]),
            RivObject(.boolCondition, [.input: 0]), RivObject(.animationState, [.animationID: 1]),
            RivObject(.transition, [.destination: 1, .transitionDuration: 200]),
            RivObject(.boolCondition, [.input: 0, .condition: 1]),
            RivObject(.listener, [.listenerType: 2, .listenerTarget: 1]),
            RivObject(.changeBool, [.actionInput: 0, .boolAction: 2]),
        ])
        #expect(warnings.contains { $0.contains("Conditional entry") })
        let graph = board.machine
        let player = startMachine(graph)
        #expect(machinePose(graph, player, board.clips)?.clip.name == "On")
        #expect(sendMachineEvent(graph, player, .pointerDown) == player)
        let pressed = sendMachineEvent(graph, player, .pointerDown, [board.layers[0].id])
        let off = stepMachine(graph, pressed, board.clips, 0)
        #expect(machinePose(graph, off, board.clips)?.clip.name == "Off")
        #expect(off.blend?.duration == 200)
    }

    @Test func idleAndRepeatedTriggers() throws {
        let (board, warnings) = try decode([
            RivObject(.animation, name: "Run"), RivObject(.stateMachine),
            RivObject(.trigger, name: "Go"), RivObject(.stateLayer), RivObject(.anyState),
            RivObject(.transition, [.destination: 2]), RivObject(.triggerCondition, [.input: 0]),
            RivObject(.transition, [.destination: 1]), RivObject(.triggerCondition, [.input: 0]),
            RivObject(.animationState, [.animationID: 0]), RivObject(.animationState, [.animationID: 0]),
            RivObject(.entry), RivObject(.exit), RivObject(.listener), RivObject(.fire, [.actionInput: 0]),
        ])
        #expect(warnings.contains { $0.contains("without a target") })
        let graph = board.machine
        #expect(graph.listeners.isEmpty)
        #expect(graph.transitions.count == 4)
        let trigger = try #require(graph.inputs.first)
        let idle = startMachine(graph)
        #expect(machinePose(graph, idle, board.clips)?.clip.name == "Entry")
        let fired = stepMachine(graph, setMachineInput(graph, idle, trigger.id, 1), board.clips, 1)
        #expect(fired.inputs[trigger.id] == 0)
        #expect(fired.stateId == graph.states[1].id)
        let midway = stepMachine(graph, fired, board.clips, 500)
        #expect(machinePose(graph, midway, board.clips)?.frame == 30)
        let restarted = stepMachine(graph, setMachineInput(graph, midway, trigger.id, 1), board.clips, 1)
        #expect(restarted.stateId == graph.states[0].id)
        #expect(restarted.elapsedMs == 0)
    }

    @Test func invalidGuardNeverBecomesUnconditional() throws {
        let (board, warnings) = try decode([
            RivObject(.animation), RivObject(.stateMachine), RivObject(.stateLayer), RivObject(.entry),
            RivObject(.transition, [.destination: 1]), RivObject(.boolCondition, [.input: 8]),
            RivObject(.animationState, [.animationID: 0]),
        ])
        #expect(!warnings.isEmpty)
        #expect(board.machine.states.isEmpty)
        #expect(board.clips.count == 1)
    }

    @Test func ikAndAnimatedJointCoordinates() throws {
        let (board, _) = try decode([
            RivObject(.node, [.x: 100, .y: 100], name: "Target"),
            RivObject(.rootBone, [.boneLength: 100, .rootX: 10], name: "Upper"),
            RivObject(.bone, [.boneLength: 100, .parent: 2], name: "Lower"),
            RivObject(.ikConstraint, [.parent: 3, .ikTarget: 1, .parentBoneCount: 1, .invertDirection: 1]),
            RivObject(.node, [.parent: 3, .x: 100], name: "Tip"),
            RivObject(.animation), RivObject(.keyedObject, [.target: 2]),
            RivObject(.keyedProperty, [.property: Double(RivField.rootX.rawValue)]),
            RivObject(.key, [.value: 20]),
        ])
        let scene = Scene(PoseSampler().pose(board, clip: board.clips[0], frame: 0))
        let upper = try #require(scene.layers.first { $0.name == "Upper" })
        let tip = try #require(scene.layers.first { $0.name == "Tip" })
        let root = CGPoint(x: -50, y: 0).applying(scene.world(upper.id))
        #expect(abs(root.x - 20) < 0.00001)
        let end = CGPoint.zero.applying(scene.world(tip.id))
        #expect(abs(end.x - 100) < 0.00001)
        #expect(abs(end.y - 100) < 0.00001)
    }

    @Test func elasticOvershootAndBound() throws {
        let records = [
            RivObject(.node), RivObject(.elastic, [.period: 0.5]),
            RivObject(.animation), RivObject(.keyedObject, [.target: 1]),
            RivObject(.keyedProperty, [.property: Double(RivField.x.rawValue)]),
            RivObject(.key, [.interpolation: 4, .interpolator: 2]),
        ]
        let (board, warnings) = try decode(records + [RivObject(.key, [.frame: 20, .value: 100])])
        #expect(warnings.contains { $0.contains("Elastic") })
        let track = try #require(board.clips[0].tracks.first)
        #expect(track.keys.count == 21)
        #expect(abs(track.keys[5].value - 117.6776695) < 0.0001)
        #expect(track.keys.last?.value == 100)
        #expect(throws: RivError.self) {
            try decode(records + [RivObject(.key, [.frame: Double(UInt32.max), .value: 100])])
        }
    }

    private func read(_ name: String) throws -> Artboard {
        let base = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["HIVE_RIV_EXTERNAL_DIR"]))
        let data = try Data(contentsOf: base.appendingPathComponent(name + ".riv"))
        return try RivCodec.decode(data).project.boards[0]
    }

    // The external benchmark fetches these files at a pinned upstream commit.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_RIV_EXTERNAL_DIR"] != nil))
    func externalInteractions() throws {
        let board = try read("light_switch")
        let graph = board.machine
        let button = try #require(board.layers.first { $0.name == "switch" })
        let lamp = try #require(board.layers.first { $0.name == "light" })
        let sampler = PoseSampler()
        var player = startMachine(graph)
        func opacity() throws -> Double {
            let pose = sampler.pose(board, player: player)
            return try #require(pose.first { $0.id == lamp.id }).opacity
        }
        #expect(try opacity() == 1)
        for target in [0.2, 1.0] {
            let down = sendMachineEvent(graph, player, .pointerDown, [button.id])
            player = stepMachine(graph, down, board.clips, 0)
            player = stepMachine(graph, player, board.clips, 100)
            #expect(try abs(opacity() - 0.6) < 0.0001)
            player = stepMachine(graph, player, board.clips, 100)
            #expect(try abs(opacity() - target) < 0.0001)
        }

        let motion = try read("state_machine_triggers")
        let input = try #require(motion.machine.inputs.first { $0.name == "Trigger 1" })
        var runner = startMachine(motion.machine)
        #expect(sampler.pose(motion, player: runner).first?.x == 187.5)
        for _ in 0..<3 {
            runner = setMachineInput(motion.machine, runner, input.id, 1)
            runner = stepMachine(motion.machine, runner, motion.clips, 0)
            #expect(sampler.pose(motion, player: runner).first?.x == 0)
            runner = stepMachine(motion.machine, runner, motion.clips, 500)
            #expect(sampler.pose(motion, player: runner).first?.x == 250)
        }
    }

    @Test func weightedPathUsesBindTransforms() throws {
        let base = [
            RivObject(.rootBone, [.boneLength: 80, .rootX: 120]),
            RivObject(.shape), RivObject(.path, [.parent: 2]),
            RivObject(.straight, [.parent: 3, .vertexX: -10, .vertexY: -10]),
            RivObject(.vertexWeight, [.parent: 4]),
            RivObject(.straight, [.parent: 3, .vertexX: 10, .vertexY: 10]),
            RivObject(.vertexWeight, [.parent: 6]),
            RivObject(.skin, [.parent: 3, .skinTX: 35]),
        ]
        let (board, warnings) = try decode(
            base + [
                RivObject(.tendon, [.parent: 8, .boneID: 1, .bindTX: 100])
            ])
        #expect(warnings.contains { $0.contains("skin weights") })
        let path = try #require(Scene(board.layers).layers.first { $0.type == .path })
        #expect(path.mesh?.bindings.count == 1)
        #expect(abs(path.shape.boundingBoxOfPath.midX - 55) < 0.00001)
        #expect(throws: RivError.self) {
            try decode(base + [RivObject(.tendon, [.parent: 8, .boneID: 2])])
        }
        #expect(throws: RivError.self) {
            try decode(base + [RivObject(.tendon, [.parent: 8, .boneID: 1, .bindXX: 0])])
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_RIV_EXTERNAL_DIR"] != nil))
    func externalLockAndRocket() throws {
        let lock = try read("lock_icon_demo")
        let sampler = PoseSampler()
        var player = startMachine(lock.machine)
        func pose() -> Scene { Scene(sampler.pose(lock, player: player)) }
        let start = pose()
        let target = try #require(start.hit(CGPoint(x: 250, y: 225), bones: false))
        #expect(start[target]?.name == "HitBox")
        let shackle = try #require(start.layers.first { $0.name == "Padlock_shackle" })
        #expect(shackle.mesh?.bindings.count == 2)
        for expected in ["Open", "Closed"] {
            player = sendMachineEvent(lock.machine, player, .pointerDown, [target])
            player = stepMachine(lock.machine, player, lock.clips, 0)
            #expect(machinePose(lock.machine, player, lock.clips)?.clip.name == expected)
            player = stepMachine(lock.machine, player, lock.clips, 500)
            if expected == "Open" {
                let open = try #require(pose()[shackle.id])
                #expect(open.shape.boundingBoxOfPath.minY < shackle.shape.boundingBoxOfPath.minY - 10)
            }
        }

        let rocket = try read("rocket")
        let graph = rocket.machine
        let hover = try #require(graph.inputs.first { $0.name == "Hover" })
        let press = try #require(graph.inputs.first { $0.name == "Press" })
        player = startMachine(graph)
        func timeline() -> String? { machinePose(graph, player, rocket.clips)?.clip.name }
        #expect(timeline() == "idle")
        player = stepMachine(graph, setMachineInput(graph, player, hover.id, 1), rocket.clips, 0)
        #expect(timeline() == "Roll_over")
        player = stepMachine(graph, setMachineInput(graph, player, press.id, 1), rocket.clips, 0)
        #expect(timeline() == "Press")
        player = stepMachine(graph, setMachineInput(graph, player, press.id, 0), rocket.clips, 1999)
        #expect(timeline() == "Press")
        player = stepMachine(graph, player, rocket.clips, 1)
        #expect(timeline() == "Roll_over")
    }
}
#endif

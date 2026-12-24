import Foundation
import Testing

@testable import Hive

struct MachineRuntimeTests {
    private let clips = [
        Clip(name: "Idle", fps: 24, duration: 48),
        Clip(name: "Wave", fps: 24, duration: 12, loop: .once),
        Clip(name: "Hover", fps: 24, duration: 24, loop: .pingpong),
    ]

    @Test func pointerTargetsAndBlend() throws {
        let data = sampleMachine(clips, "robot")
        let idle = startMachine(data)
        let miss = sendMachineEvent(data, idle, .click, ["sky"])
        #expect(miss == idle)
        let click = sendMachineEvent(data, idle, .click, ["hand", "robot"])
        let wave = stepMachine(data, click, clips, 10)
        #expect(wave.inputs[data.inputs[0].id] == 0)
        let halfway = stepMachine(data, wave, clips, 60)
        let pose = try #require(machinePose(data, halfway, clips))
        #expect(pose.previous?.clip == clips[0])
        #expect(pose.clip == clips[1])
        #expect(pose.mix == 0.5)
        let ended = stepMachine(data, halfway, clips, 440)
        #expect(ended.stateId == idle.stateId)
        #expect(stepMachine(data, ended, clips, 16).stateId == idle.stateId)
    }

    @Test func hoverAndClick() {
        let data = sampleMachine(clips, "robot")
        let hover = sendMachineEvent(data, startMachine(data), .pointerEnter, ["robot"])
        let active = stepMachine(data, hover, clips, 10)
        #expect(machinePose(data, active, clips)?.clip == clips[2])
        let leave = sendMachineEvent(data, active, .pointerLeave, ["robot"])
        #expect(stepMachine(data, leave, clips, 16).stateId == data.entry)
        let click = sendMachineEvent(data, active, .click, ["robot"])
        let wave = stepMachine(data, click, clips, 16)
        #expect(machinePose(data, wave, clips)?.clip == clips[1])
        #expect(stepMachine(data, wave, clips, 500).stateId == active.stateId)
    }

    @Test func numericAndBooleanConditionsAndExit() {
        let speed = MachineInput(name: "Speed", type: .number)
        let armed = MachineInput(name: "Armed", type: .boolean)
        var data = createMachine(clips)
        data.inputs = [speed, armed]
        let end = MachineState(name: "End", clipId: clips[1].id)
        data.states.append(end)
        data.transitions = [
            MachineTransition(
                from: data.entry, to: end.id,
                conditions: [
                    MachineCondition(inputId: speed.id, comparison: .greater, value: 20),
                    MachineCondition(inputId: armed.id),
                ], exit: 0.5, duration: 0)
        ]
        data.listeners = [MachineListener(event: .pointerDown, inputId: armed.id, toggle: true)]
        let fast = setMachineInput(data, startMachine(data), speed.id, 30)
        #expect(stepMachine(data, fast, clips, 1500).stateId == data.entry)
        let ready = sendMachineEvent(data, fast, .pointerDown)
        #expect(stepMachine(data, ready, clips, 999).stateId == data.entry)
        let done = stepMachine(data, ready, clips, 1000)
        #expect(done.stateId == end.id)
        #expect(done.blend == nil)
    }

    @Test func loopModesAndEmptyGraphs() {
        for (clip, frame) in zip(clips, [36.0, 12.0, 12.0]) {
            let data = createMachine([clip])
            let player = stepMachine(data, startMachine(data), clips, 1500)
            #expect(machinePose(data, player, clips)?.frame == frame)
        }
        let empty = MachineData()
        #expect(machinePose(empty, startMachine(empty), []) == nil)
    }

    @Test func cleanupAndRoundTrip() throws {
        let data = sampleMachine(clips, "robot")
        let encoded = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(MachineData.self, from: encoded) == data)
        let cleaned = reconcileMachine(data, [clips[1]], [])
        #expect(cleaned.states.count == 1)
        #expect(cleaned.entry == cleaned.states.first?.id)
        #expect(cleaned.listeners.isEmpty)
        #expect(cleaned.transitions.isEmpty)
    }

    @Test func liveBindingsMapNumericAndBooleanInputs() throws {
        let x = MachineInput(name: "Progress", type: .number, initial: 0.25)
        let visible = MachineInput(name: "Visible", type: .boolean)
        let base = Layer(name: "Bar", type: .rect, x: 25)
        var data = createMachine(clips)
        data.inputs = [x, visible]
        data.bindings = [
            MachineBinding(inputId: x.id, layerId: base.id, prop: .x, multiplier: 200, offset: -50),
            MachineBinding(inputId: visible.id, layerId: base.id, prop: .opacity, multiplier: 0.5, offset: 0.5),
            MachineBinding(inputId: x.id, layerId: base.id, prop: .width, multiplier: 100),
        ]
        var pose = [base]
        var player = startMachine(data)
        applyBindings(data, player, &pose)
        #expect(pose[0].x == 0 && pose[0].opacity == 0.5 && pose[0].width == 25)
        player = setMachineInput(data, player, x.id, -0.5)
        player = setMachineInput(data, player, visible.id, 1)
        applyBindings(data, player, &pose)
        #expect(pose[0].x == -150 && pose[0].opacity == 1 && pose[0].width == 0)
        #expect(base.x == 25 && base.width == 100)
        let encoded = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(MachineData.self, from: encoded) == data)
        #expect(reconcileMachine(data, clips, []).bindings.isEmpty)
        data.inputs.removeFirst()
        #expect(reconcileMachine(data, clips, [base]).bindings.count == 1)
    }

    @Test func oldMachineDataDecodesWithoutBindings() throws {
        let json = #"{"entry":"","states":[],"inputs":[],"listeners":[],"transitions":[]}"#
        let decoded = try JSONDecoder().decode(MachineData.self, from: Data(json.utf8))
        #expect(decoded == MachineData())
    }
}

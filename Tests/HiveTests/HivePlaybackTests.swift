import Foundation
import Testing

@testable import Hive

@MainActor
struct HivePlaybackTests {
    // A script and a binding expose both the sampled frame and retained input.
    private func ruler(_ loop: Clip.Loop, fps: Int = 60) throws -> HivePlayer {
        let mark = Layer(id: "mark", name: "Mark", type: .rect, script: "x = frame")
        let input = MachineInput(id: "lift", name: "Lift", type: .number, initial: 2)
        let binding = MachineBinding(inputId: input.id, layerId: mark.id, prop: .y, multiplier: 3)
        let clip = Clip(name: "Ruler", fps: fps, duration: fps, loop: loop)
        let board = Artboard(
            layers: [mark], clips: [clip], machine: MachineData(inputs: [input], bindings: [binding]))
        return try HivePlayer(data: JSONEncoder().encode(Project(boards: [board])))
    }

    @Test(
        "Seek to a subframe while paused, keeping the live binding and playback speed",
        arguments: Clip.Loop.allCases, [1, 24, 29, 60, 240])
    func seekAndResume(_ loop: Clip.Loop, fps: Int) throws {
        let p = try ruler(loop, fps: fps)
        #expect(p.duration == 1)
        #expect(p.currentTime == 0)
        #expect(p.playbackRate == 1)
        #expect(p.setPlaybackRate(0.5))
        #expect(p.set("Lift", to: 5))
        p.paused = true
        #expect(p.seek(to: 0.8125))
        #expect(p.seek(to: 0.125))
        p.advance(seconds: 0.25)
        #expect(p.paused && p.currentTime == 0.125)
        #expect(p.scene["mark"]?.x == 0.125 * Double(fps))
        #expect(p.scene["mark"]?.y == 15)
        p.paused = false
        p.advance(seconds: 0.5)
        #expect(p.currentTime == 0.375)
        #expect(p.scene["mark"]?.x == 0.375 * Double(fps))
        #expect(p.setPlaybackRate(2))
        #expect(p.currentTime == 0.375)
        p.advance(seconds: 0.125)
        #expect(p.currentTime == 0.625)
        p.paused = true
        p.reset()
        #expect(!p.paused)
        #expect(p.currentTime == 0)
        #expect(p.scene["mark"]?.y == 6)
        #expect(p.playbackRate == 2)
    }

    @Test(arguments: Clip.Loop.allCases)
    func endpointsRemainVisibleUntilTheClockAdvances(_ loop: Clip.Loop) throws {
        let p = try ruler(loop)
        #expect(p.seek(to: -1))
        #expect(p.currentTime == 0)
        #expect(p.seek(to: .greatestFiniteMagnitude))
        #expect(!p.paused)
        #expect(p.currentTime == 1)
        p.advance(seconds: 0)
        #expect(p.scene["mark"]?.x == 60)
        p.advance(seconds: 0.25)
        switch loop {
        case .loop:
            #expect(p.currentTime == 0.25)
        case .once:
            #expect(p.paused && p.currentTime == 1)
        case .pingpong:
            #expect(p.currentTime == 0.75)
            #expect(p.seek(to: 0.5))
            p.advance(seconds: 0.125)
            #expect(p.currentTime == 0.625)
        }
    }

    @Test(arguments: Clip.Loop.allCases)
    func longStepThenFineAdjustment(_ loop: Clip.Loop) throws {
        let p = try ruler(loop)
        p.advance(seconds: 1_000_001.25)
        p.advance(seconds: 0.125)
        let expected = loop == .pingpong ? 0.625 : loop == .loop ? 0.375 : 1
        #expect(p.currentTime == expected)
        #expect(p.scene["mark"]?.x == expected * 60)
    }

    @Test func invalidChangesLeavePlaybackUsable() throws {
        let p = try ruler(.loop)
        #expect(p.seek(to: 0.5))
        #expect(p.setPlaybackRate(2))
        for value in [Double.nan, .infinity, -.infinity] {
            #expect(!p.seek(to: value))
            #expect(!p.setPlaybackRate(value))
            p.advance(seconds: value)
        }
        #expect(!p.setPlaybackRate(-1))
        #expect(!p.setPlaybackRate(0))
        p.advance(seconds: -1)
        p.advance(seconds: .greatestFiniteMagnitude)
        #expect(p.currentTime == 0.5)
        #expect(p.playbackRate == 2)
        p.advance(seconds: 0.125)
        #expect(p.currentTime == 0.75)
    }

    @Test("A selected Pip timeline seeks without entering the state machine")
    func oneShotReplay() throws {
        let data = try Data(contentsOf: TestFixture.url("Projects/Pip.hivepack"))
        let p = try HivePlayer(data: data, animation: "Hop")
        #expect(p.duration == 1.1)
        p.advance(seconds: 1.1)
        #expect(p.currentTime == p.duration)
        #expect(p.paused)
        #expect(p.seek(to: 0.5))
        #expect(p.scene["pip"]?.y == 272)
        #expect(p.paused)
        #expect(p.seek(to: 0))
        p.paused = false
        p.advance(seconds: 0.5)
        #expect(p.scene["pip"]?.y == 272)
        #expect(p.stateName == "Hop")
    }

    @Test("A rejected seek and an overflow leave an interactive trigger pending")
    func scaledTransitionsAndCrossfades() throws {
        let data = try Data(contentsOf: TestFixture.url("Projects/Pip.hivepack"))
        let p = try HivePlayer(data: data)
        let reference = try HivePlayer(data: data)
        #expect(p.duration == nil && p.currentTime == nil)
        #expect(p.setPlaybackRate(2))
        #expect(p.fire("Jump"))
        #expect(!p.seek(to: 0.5))
        p.advance(seconds: .greatestFiniteMagnitude)
        #expect(p.stateName == "Hello")
        #expect(reference.fire("Jump"))
        for elapsed in [0, 0.04, 0.46, 0.59, 0.02] {
            p.advance(seconds: elapsed / 2)
            reference.advance(seconds: elapsed)
            #expect(p.stateName == reference.stateName)
            #expect(p.scene.layers == reference.scene.layers)
            if elapsed == 0.46 { #expect(p.scene["pip"]?.y == 272) }
            if elapsed == 0.59 { #expect(p.stateName == "Hop") }
        }
        #expect(p.stateName == "Hello")
        #expect(p.currentTime == nil)
    }
}

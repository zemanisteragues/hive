import Foundation
import Testing

@testable import Hive

@Test func displayTimingResetsAfterSuspension() throws {
    var timing = DisplayTiming()
    #expect(timing.step(to: 0) == nil)
    #expect(timing.step(to: 0) == nil)
    #expect(timing.step(to: .nan) == nil)
    #expect(timing.step(to: 1.0 / 120) == 1.0 / 120)
    let slow = timing.step(to: 1.0 / 120 + 1.0 / 10)
    #expect(slow == 0.1)
    #expect(timing.step(to: 4) == nil)
    let resumed = timing.step(to: 4.0 + 1.0 / 60)
    let delta = try #require(resumed)
    #expect(abs(delta - 1.0 / 60) < 1e-9)
}

@MainActor
@Test func highRefreshSamplesSubframesWithoutChangingDuration() throws {
    let project = Demo.project()
    let data = try JSONEncoder().encode(project)
    for rates in [[60, 60], [120, 120], [120, 60], [60, 120]] {
        let editor = Editor(project: project)
        editor.recoveryEnabled = false
        editor.play(true)
        let player = try HivePlayer(data: data, animation: "Idle")
        var timing = DisplayTiming()
        var now = 0.0
        _ = timing.step(to: now)
        for rate in rates {
            for _ in 0..<(rate / 4) {
                now += 1 / Double(rate)
                let step = timing.step(to: now)
                let delta = try #require(step)
                let previous = player.scene["bot"]?.y
                player.advance(seconds: delta)
                editor.tick(delta)
                let y = try #require(player.scene["bot"]?.y)
                #expect(y != previous)
                #expect(y == editor.scene["bot"]?.y)
            }
        }
        let finalY = try #require(player.scene["bot"]?.y)
        #expect(abs(finalY - 267) < 1e-9)
        #expect(abs(editor.frame - 30) < 1e-9)
        editor.stop()
    }
}

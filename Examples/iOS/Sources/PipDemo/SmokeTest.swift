import Hive
import SwiftUI

/// Exercise the published API independently of the on-screen view's playback clock.
@MainActor
enum SmokeTest {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func run() throws {
        let player = try HivePlayer(resource: "Pip")
        guard player.animationNames.contains("Hop"),
            player.inputDescriptors.contains(where: { $0.name == "Jump" && $0.type == .trigger })
        else { throw Failure("Expected a Hop timeline and a Jump trigger.") }
        func expect(_ state: String) throws {
            guard player.stateName == state else {
                throw Failure("Expected \(state), received \(player.stateName ?? "no state")")
            }
        }
        func render() throws -> Data {
            let view = HiveView(player: player).frame(width: 320, height: 320)
            let snapshot = ImageRenderer(content: view)
            guard let bytes = snapshot.uiImage?.pngData() else { throw Failure("Rendering Pip failed") }
            return bytes
        }
        try expect("Hello")
        let greeting = try render()
        guard player.set("Hover", to: 1) else { throw Failure("Missing Hover input") }
        player.advance(seconds: 0.03)
        try expect("Listen")
        guard player.fire("Jump") else { throw Failure("Missing Jump trigger") }
        player.advance(seconds: 0.03)
        try expect("Hop")
        player.advance(seconds: 0.5)
        guard try render() != greeting else { throw Failure("Jump left the rendered frame unchanged") }
        player.advance(seconds: 0.61)
        try expect("Listen")
        player.set("Hover", to: 0)
        player.advance(seconds: 0.03)
        try expect("Hello")

        let timeline = try HivePlayer(resource: "Pip", animation: "Hop")
        guard timeline.seek(to: 0.25), timeline.setPlaybackRate(0.5) else {
            throw Failure("Unable to position the Hop timeline.")
        }
        timeline.advance(seconds: 0.5)
        guard let time = timeline.currentTime, abs(time - 0.5) < 0.0001 else {
            throw Failure("Half-speed playback advanced to the wrong time.")
        }
    }

    static func report(_ result: String, name: String = "smoke.txt") throws {
        let file = URL.documentsDirectory.appending(path: name)
        try result.write(to: file, atomically: true, encoding: .utf8)
    }

    static func measureDisplay(_ pip: Data) async throws {
        guard let chase = Bundle.main.url(forResource: "Chase", withExtension: "hivepack") else {
            throw Failure("Display benchmark requires Chase.hivepack.")
        }
        let first = try DisplayBenchmark(scene: "Pip", project: pip, width: 640, height: 640)
        let second = try DisplayBenchmark(
            scene: "Chase", project: Data(contentsOf: chase), width: 960, height: 540)
        let pipResult = try await first.run()
        let chaseResult = try await second.run()
        let reports = [pipResult, chaseResult]
        let status = reports.allSatisfy(\.passed) ? "PASS" : "FAIL"
        let payload = String(decoding: try JSONEncoder().encode(reports), as: UTF8.self)
        let result = "\(status) \(payload)"
        print(result)
        try report(result, name: "display.txt")
    }
}

extension SmokeTest {
    // Run synchronously between display callbacks. Drive the actual buttons and
    // use only the public state and clock to move through every encounter.
    static let dash = """
        (() => {
            const game = window.hive;
            const root = document.querySelector("main").firstElementChild.shadowRoot;
            const button = name => root.querySelector('[data-action="' + name + '"]');
            const tap = name => button(name).dispatchEvent(new PointerEvent("pointerdown", {
                bubbles: true, cancelable: true, button: 0, pointerType: "touch"
            }));
            const check = (ok, what) => {
                if (!ok) throw Error(what + " " + JSON.stringify(game.state));
            };
            check(location.protocol === "file:" && game.state.phase === "title", "Local launch");
            button("play").click();
            tap("jump");
            game.advance(0.15);
            check(game.state.height > 50, "Jump");
            button("pause").click();
            const held = game.state.clock;
            game.advance(0.3);
            check(game.state.phase === "paused" && game.state.clock === held, "Pause");
            button("play").click();
            tap("slide");
            game.advance(0.2);
            check(game.state.slide > 0 && game.state.height === 0, "Slide");
            game.advance(10);
            game.advance(10);
            check(game.state.phase === "lost", "Lose");
            const stages = [];
            for (let i = 0; i < 3; i++) {
                button("play").click();
                check(game.state.phase === "running" && game.state.level === i, "Start stage");
                for (let n = 0; n < 1800 && game.state.phase === "running"; n++) {
                    const s = game.state;
                    if (["jump", "slide"].includes(s.next) && s.ahead / s.speed <= .39 &&
                        s.ahead / s.speed > .35) tap(s.next);
                    game.advance(1 / 30);
                }
                const { phase, lives, stars, score } = game.state;
                check(phase === (i === 2 ? "won" : "clear") && lives === 3 &&
                      stars === [10, 22, 36][i] && score === [2500, 5550, 9150][i], "Stage " + (i+1));
                stages.push({ phase, lives, stars, score });
            }
            return "PASS " + JSON.stringify({width: innerWidth, height: innerHeight, stages});
        })()
        """
}

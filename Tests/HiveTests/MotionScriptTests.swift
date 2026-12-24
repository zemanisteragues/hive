import Foundation
import Testing

@testable import Hive

struct MotionScriptTests {
    @Test func arithmeticAndBounds() throws {
        var layer = Layer(name: "Test", type: .ellipse, x: 10)
        let program = try MotionScript(
            """
            // Local names are available on subsequent lines.
            let wave = sin(tau * progress)
            x = x + wave * 5 + time
            y = choose(frame >= 30, max(-2, -x), 10)
            rotation = -2 * (3 + 5) + 3 % 2
            opacity = 100
            width = clamp(mix(0, 10, 0.5), 1, 4)
            """)
        #expect(program.apply(to: &layer, frame: 30, fps: 60, duration: 120, inputs: [:]))
        #expect(layer.x == 15.5)
        #expect(layer.y == -2)
        #expect(layer.rotation == -15)
        #expect(layer.opacity == 1)
        #expect(layer.width == 4)
        let original = layer
        let invalid = try MotionScript("x = 4\ny = 1 / (frame - 1)")
        #expect(!invalid.apply(to: &layer, frame: 1, fps: 60, duration: 120, inputs: [:]))
        #expect(layer == original)
    }

    @Test func invalidScriptsAreRejectedOnOpen() throws {
        for source in [
            "x=(", "x=notFound", "let x = 2", "y = input()", "x = 1 +", "let a = 1",
            "x = 3 / / 2", "x = sin(0,1)", "x = input(\"oops)", "x = 1; y = 2", "x = 6\nwhile true",
            "x = " + String(repeating: "-", count: 200), "x = 0" + String(repeating: "+2", count: 280),
            String(repeating: " ", count: 4097),
        ] {
            let layer = Layer(name: "Test", type: .rect, script: source)
            let json = try JSONEncoder().encode(Project(boards: [Artboard(layers: [layer])]))
            #expect(throws: (any Error).self) { try ProjectArchive.decode(json) }
        }
    }

    @MainActor
    @Test func scriptSamplesKeysAndMachineInputsWithoutAccumulation() throws {
        let layer = Layer(
            id: "dot", name: "Dot", type: .ellipse, y: 10,
            script: "x = x + input(\"Height\")\ny = y + frame")
        var clip = Clip(name: "Rise")
        AnimationEngine.setKey(&clip, layerId: layer.id, prop: .x, frame: 0, value: 30)
        let key = AnimationEngine.sample(layer, clip: clip, frame: 4)
        #expect(key.y == 10 && key.script == layer.script)
        #expect(try MotionScript("x = input(“Height”)").inputs == ["Height"])
        let input = MachineInput(id: "h", name: "Height", type: .number, initial: 6)
        var data = createMachine([clip])
        data.inputs = [input]
        let board = Artboard(layers: [layer], clips: [clip], machine: data)
        var engine = AnimationEngine(layers: board.layers, clip: clip, inputs: [input])
        var pose = board.layers
        for _ in 0..<3 { engine.apply(frame: 4, to: &pose) }
        #expect(pose[0].x == 36 && pose[0].y == 14)
        let player = try HivePlayer(data: ProjectArchive.encode(Project(boards: [board])))
        #expect(player.set("Height", to: 12))
        player.advance(seconds: 1)
        #expect(player.scene["dot"]?.x == 42)
        #expect(player.scene["dot"]?.y == 70)
        let svg = String(decoding: SVGExporter.animatedData(board, clip: clip), as: UTF8.self)
        #expect(svg.contains("0 130"))
        #expect(!svg.contains("input("))
    }

    @Test func webExportTreatsUserTextAsData() throws {
        var board = Pip.project().boards[0]
        board.clips[0].name = "</script><script>throw 1</script>"
        board.machine.inputs[0].name = "O’Reilly \n 🐾"
        board.machine.bindings = [MachineBinding(inputId: "over", layerId: "pip", prop: .rotation)]
        let data = try WebExport.data(board, clip: board.clips[0])
        let html = String(decoding: data, as: UTF8.self)
        #expect(html.components(separatedBy: "</script>").count == 3)
        #expect(html.contains("window.hive = createHivePlayer"))
        #expect(html.contains("data-binding"))
        #expect(html.contains("data-hive-index"))
        #expect(html.contains("\\u003c/script>"))
    }
    @Test func browserModuleHasNoGlobalStateAndSafelyEncodesNames() throws {
        var board = Pip.project().boards[0]
        let injection = "</script><script>throw 1</script>\n`$" + "{unexpected}`"
        board.clips[0].name = injection
        let data = try WebExport.data(board, clip: board.clips[0], format: .module)
        let source = String(decoding: data, as: UTF8.self)
        #expect(!source.contains("</script>"))
        #expect(!source.contains("window.hive"))
        #expect(!source.contains("getElementById"))
        #expect(source.contains("export default function mount("))
        let start = try #require(source.range(of: "const asset = ")?.upperBound)
        let end = try #require(source[start...].firstIndex(of: "\n"))
        let json = Data(source[start..<end].dropLast().utf8)
        let payload = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        let clips = try #require(payload["timelines"] as? [[String: Any]])
        #expect(clips.first?["name"] as? String == injection)
        #expect(clips.count == 3)
        #expect(ExportFormat.module.ext == "js")
    }
}

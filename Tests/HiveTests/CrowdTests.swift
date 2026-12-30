#if os(macOS)
import Foundation
import Testing

@testable import Hive

struct CrowdTests {
    @Test func sharedRenderingOnlyForCompatibleModules() throws {
        let pip = Pip.project().boards[0]
        func module(_ board: Artboard) throws -> String {
            String(decoding: try WebExport.data(board, clip: board.clips[0], format: .module), as: UTF8.self)
        }
        let source = try module(pip)
        #expect(source.contains("function createHiveCrowd()"))
        #expect(source.contains("renderer === \"svg\""))
        let standalone = try WebExport.data(pip, clip: pip.clips[0])
        #expect(!String(decoding: standalone, as: UTF8.self).contains("createHiveCrowd"))
        var bound = pip
        bound.machine.bindings = [MachineBinding(inputId: "over", layerId: "pip", prop: .rotation)]
        #expect(try !module(bound).contains("createHiveCrowd"))
        var clipped = pip
        clipped.layers[1].clip = true
        #expect(try !module(clipped).contains("createHiveCrowd"))
    }

    @Test func keepSVGForIncompatiblePaints() throws {
        func shares(_ layer: Layer) throws -> Bool {
            let board = Artboard(layers: [layer])
            let data = try WebExport.data(board, clip: board.clips[0], format: .module)
            return String(decoding: data, as: UTF8.self).contains("createHiveCrowd")
        }
        var panel = Layer(name: "Panel", type: .rect, width: 100, height: 20, radius: 10)
        #expect(try shares(panel))
        panel.radius = 24
        #expect(try !shares(panel))
        panel.radius = 10
        panel.stroke = "#334455"
        panel.strokeWidth = 2
        panel.lineJoin = "miter"
        #expect(try !shares(panel))
        panel.lineJoin = "round"
        panel.gradient = PaintGradient(stops: [
            .init(offset: 0, color: "#123456"), .init(offset: 1, color: "none"),
        ])
        #expect(try !shares(panel))
        panel.gradient?.stops[1].color = "#FEDCBA"
        #expect(try shares(panel))
        panel.gradient?.y2 = 0
        #expect(try !shares(panel))
    }

    @Test func animationOfFillOpacityCanShareCanvas() throws {
        let layer = Layer(name: "Light", type: .ellipse)
        let keys = [Keyframe(frame: 0, value: 0.2), Keyframe(frame: 60, value: 1)]
        var board = Artboard(layers: [layer])
        board.clips[0].tracks = [Track(layerId: layer.id, prop: .opacity, keys: keys)]
        func source() throws -> String {
            let data = try WebExport.data(board, clip: board.clips[0], format: .module)
            return String(decoding: data, as: UTF8.self)
        }
        #expect(try source().contains("createHiveCrowd"))
        #expect(try source().contains("renderer === \"canvas\""))
        let widths = [Keyframe(frame: 0, value: 10), Keyframe(frame: 60, value: 30)]
        board.clips[0].tracks.append(Track(layerId: layer.id, prop: .width, keys: widths))
        #expect(try !source().contains("createHiveCrowd"))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_WEB_EXAMPLES"] != nil)) func refreshWebPlayers()
        throws
    {
        let root = try #require(ProcessInfo.processInfo.environment["HIVE_WEB_EXAMPLES"])
        for name in ["Pip", "Kite", "Chase"] {
            let path = URL(fileURLWithPath: root).appending(path: name).appending(path: name)
            let pack = try Data(contentsOf: path.appendingPathExtension("hivepack"))
            let board = try ProjectArchive.decode(pack).boards[0]
            let js = try WebExport.data(board, clip: board.clips[0], format: .module)
            try js.write(to: path.appendingPathExtension("js"), options: .atomic)
            if name != "Kite" {
                let page = try WebExport.data(board, clip: board.clips[0])
                try page.write(to: path.appendingPathExtension("html"), options: .atomic)
            }
        }
    }
}
#endif

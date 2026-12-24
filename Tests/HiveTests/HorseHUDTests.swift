#if os(macOS)
import Foundation
import Testing

@testable import Hive

/// The game supplies these values at its existing HUD cadence. Keeping the
/// instrument in the same 200-unit square as the dial avoids layout reads.
private enum HorseTelemetry {
    static func board() -> Artboard {
        let readout = Clip(id: "live", name: "Live telemetry")
        var layers: [Layer] = []

        func shape(_ id: ID, _ name: String, _ d: String, _ color: String, parent: ID? = nil) {
            var layer = Layer.fromPath(SVGPath.parse(d), name: name, fill: color, stroke: "none", weight: 0)
            layer.id = id
            layer.parentId = parent
            layers.append(layer)
        }

        // Needle geometry is local to the centre of the dial. The long
        // orange point reaches the outer arc without covering the readout.
        layers.append(Layer(id: "pointer", name: "Revs", type: .group, x: 100, y: 100, rotation: -93.75))
        shape("edge", "Needle rim", "M-6 -98H6L2 -86L1 -57L-2 -57L-3 -86Z", "#1C1019", parent: "pointer")
        shape("hand", "Tach needle", "M-5 -97H5L1.7 -86L1 -58H-1L-2 -86Z", "#FF5530", parent: "pointer")
        shape("tip", "Reflector", "M-3 -96H3L0 -89Z", "#FFF6C5", parent: "pointer")

        // Scale the bar about its left edge, underneath fixed slanted
        // dividers. Partial cells show the actual amount of boost in reserve.
        layers.append(Layer(id: "tank", name: "Nitro", type: .group, x: 47, y: 167.5, skewX: -16))
        layers.append(
            Layer(
                id: "well", name: "Reservoir", type: .rect, parentId: "tank",
                x: 47, width: 98, height: 14, fill: "#0D1829", stroke: "#8EA8C978", strokeWidth: 0.9, radius: 2))
        layers.append(
            Layer(
                id: "empty", name: "Unfilled cells", type: .rect, parentId: "tank",
                x: 47, width: 94, height: 10, fill: "#555E73"))
        layers.append(Layer(id: "charge", name: "Fill from left", type: .group, parentId: "tank", scaleX: 0.6))
        layers.append(
            Layer(
                id: "energy", name: "Nitro charge", type: .rect, parentId: "charge", x: 47,
                width: 94, height: 10, fill: "#4AD8FF",
                gradient: PaintGradient(stops: [
                    .init(offset: 0, color: "#D9FFFF"), .init(offset: 0.5, color: "#42E6FF"),
                    .init(offset: 1, color: "#048CFC"),
                ])))
        for i in 1..<10 {
            layers.append(
                Layer(
                    id: "gap-\(i)", name: "Separator \(i)", type: .rect, parentId: "tank",
                    x: Double(i) * 9.4, width: 1.8, height: 10.1, fill: "#0D1829"))
        }
        shape("minimum", "15 percent threshold", "M11.1 7H17.1L14.1 10Z", "#FFC027", parent: "tank")
        layers.append(
            Layer(
                id: "ready", name: "Boost available", type: .rect, parentId: "tank",
                x: 47, width: 98, height: 14, opacity: 0, fill: "none", stroke: "#70EDFF", strokeWidth: 1.5,
                radius: 2))
        layers.append(Layer(id: "burn", name: "Boost engaged", type: .group, opacity: 0))
        shape("left", "Left jet", "M30 92L38 104L30 116H36L44 104L36 92Z", "#65EEFF", parent: "burn")
        shape("right", "Right jet", "M170 92L162 104L170 116H164L156 104L164 92Z", "#65EEFF", parent: "burn")
        shape(
            "kick", "Jet tips",
            "M41 96L46 104L41 112H45L50 104L45 96Z M159 96L154 104L159 112H155L150 104L155 96Z", "#FFFFFF",
            parent: "burn")

        let graph = MachineData(
            states: [MachineState(id: "race", name: "Race", clipId: readout.id)], entry: "race",
            inputs: [
                MachineInput(id: "rpm", name: "RPM", type: .number, initial: 1000),
                MachineInput(id: "fuel", name: "Charge", type: .number, initial: 0.6),
                MachineInput(id: "ready", name: "Ready", type: .boolean),
                MachineInput(id: "boost", name: "Boost", type: .boolean),
            ],
            bindings: [
                MachineBinding(
                    id: "needle-angle", inputId: "rpm", layerId: "pointer", prop: .rotation,
                    multiplier: 250.0 / 8000.0, offset: -125),
                MachineBinding(id: "fuel-width", inputId: "fuel", layerId: "charge", prop: .scaleX),
                MachineBinding(id: "ready-rim", inputId: "ready", layerId: "ready", prop: .opacity),
                MachineBinding(id: "jets", inputId: "boost", layerId: "burn", prop: .opacity),
            ])
        return Artboard(
            id: "telemetry", name: "Horse instruments", width: 200, height: 200,
            background: "none", layers: layers, clips: [readout], machine: graph)
    }
}

struct HorseHUDTests {
    @Test func instrumentLimits() throws {
        let graph = HorseTelemetry.board().machine
        let needle = try #require(graph.bindings.first { $0.inputId == "rpm" })
        #expect(needle.output(0) == -125)
        #expect(needle.output(4000) == 0)
        #expect(needle.output(8000) == 125)
        #expect(graph.bindings.first { $0.inputId == "fuel" }?.output(0.42) == 0.42)
        #expect(graph.bindings.first { $0.inputId == "boost" }?.output(1) == 1)
    }

    @Test func exportHorseInstruments() throws {
        let root = ProcessInfo.processInfo.environment["HIVE_HORSE_V2_DIR"].map { URL(fileURLWithPath: $0) }
        for (name, board) in [("Launch", HorseStart.board()), ("Telemetry", HorseTelemetry.board())] {
            let project = Project(name: "Horse " + board.name, boards: [board])
            let generated = try ProjectArchive.encode(project)
            let restored = try ProjectArchive.decode(generated)
            #expect(restored == project)
            // Existing .hivepacks are editable masters. Re-export rather than
            // overwrite the artist's version on subsequent builds.
            let file = root?.appending(path: "art/\(name).hivepack")
            let editable: Project
            if let file, FileManager.default.fileExists(atPath: file.path) {
                editable = try ProjectArchive.decode(Data(contentsOf: file))
            } else {
                editable = restored
                if let file { try generated.write(to: file, options: .atomic) }
            }
            let source = try #require(editable.boards.first)
            let clip = try #require(source.clips.first)
            try #require(source.width == board.width && source.height == board.height)
            if name == "Launch" {
                try #require(clip.loop == .once && clip.duration * 10 == clip.fps * 39)
            } else {
                for input in board.machine.inputs {
                    try #require(source.machine.inputs.contains { $0.name == input.name && $0.type == input.type })
                }
            }
            let js = try WebExport.data(source, clip: clip, format: .module)
            if let root { try js.write(to: root.appending(path: "src/hive/\(name).js"), options: .atomic) }
        }
    }
}
#endif

#if os(macOS)
import CoreGraphics
import Foundation

/// An editable demonstration of responsive anchoring, procedural motion and a skinned tail.
enum Kite {
    static func project() -> Project {
        let navy = "#233052", cream = "#FFF6D9", gold = "#FFC74A", mint = "#19BFB1"
        var board = Artboard(
            id: "sky", name: "Breezy", width: 520, height: 520, background: "#AADEFF", clips: [clip])
        var parent: ID?
        func add(_ layer: Layer) {
            var v = layer
            v.parentId = parent
            board.layers.append(v)
        }
        func path(
            _ id: ID, _ name: String, _ d: String, _ fill: String, edge: Double = 0, line: String = "#233052"
        ) {
            var p = Layer.fromPath(
                SVGPath.parse(d), name: name, fill: fill, stroke: edge == 0 ? "none" : line, weight: edge)
            p.id = id
            add(p)
        }
        func oval(_ id: ID, _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: String) {
            add(Layer(id: id, name: name, type: .ellipse, x: x, y: y, width: w, height: h, fill: fill))
        }

        let sky = PaintGradient(stops: [.init(offset: 0, color: "#82CBFC"), .init(offset: 1, color: "#E3FAFF")])
        add(
            Layer(
                id: "blue", name: "Blue sky", type: .rect, locked: true, fill: "#C2EFFF", gradient: sky,
                layoutItem: LayoutItem(width: .fill, height: .fill)))
        add(
            Layer(
                id: "sun", name: "Morning sun", type: .group, width: 150, height: 150,
                layoutItem: LayoutItem(horizontal: .start, vertical: .start, margin: .init(top: 10, left: 8))))
        parent = "sun"
        oval("halo", "Halo", 0, 0, 118, 118, "#FFF6D938")
        oval("light", "Glow", 0, 0, 90, 90, "#FFF6D967")
        oval("disc", "Sunshine", 0, 0, 72, 72, "#FFE483")
        path("shine", "Gleam", "M-24 -4Q-21 -20 -5 -24", "none", edge: 6, line: cream)
        for i in 0..<10 {
            let a = Double(i) * 2 * .pi / 10
            add(
                Layer(
                    id: "ray\(i)", name: "Ray", type: .rect, x: sin(a) * 53, y: -cos(a) * 53,
                    width: 5, height: 13, rotation: a * 180 / .pi, fill: "#FFF2AD", radius: 3))
        }
        func cloud(_ id: ID, at edge: LayoutAlignment, y: Double, scale: Double, drift: Double) {
            parent = nil
            add(
                Layer(
                    id: id, name: "Cloud anchor", type: .group, width: 98, height: 64,
                    layoutItem: LayoutItem(horizontal: edge, vertical: .start, margin: .init(top: y - 32))))
            parent = id
            add(
                Layer(
                    id: id + "wind", name: "Drift", type: .group, scaleX: scale, scaleY: scale,
                    script: "x = \(drift) * sin(progress * tau)"))
            parent = id + "wind"
            path(
                id + "puff", "Cloud",
                "M-79 23C-116 21 -103 -19 -74 -15C-62 -43 -32 -37 -28 -30C-2 -83 52 -49 49 -14C98 -30 112 23 72 23Z",
                "#FFFFFF")
            path(
                id + "mist", "Cloud shadow",
                "M-92 16 Q-61 4 -38 13 Q-4 -12 24 11 Q45 0 64 13 Q81 8 91 13 Q88 23 72 23 L-79 23 Q-88 22 -92 16Z",
                "#E8F5FF")
        }
        cloud("east", at: .end, y: 150, scale: 0.82, drift: -14)
        cloud("west", at: .start, y: 331, scale: 1.19, drift: 16)
        cloud("south", at: .end, y: 447, scale: 1.16, drift: -22)

        parent = nil
        add(
            Layer(
                id: "center", name: "Center anchor", type: .group, width: 420, height: 490,
                layoutItem: LayoutItem()))
        parent = "center"
        for (i, p) in [(125.0, -195.0), (-163.0, -42.0), (118.0, 68.0), (-119.0, 168.0)].enumerated() {
            add(
                Layer(
                    id: "spark\(i)", name: "Twinkle", type: .star, x: p.0, y: p.1, width: 22, height: 30,
                    fill: i.isMultiple(of: 2) ? cream : gold, sides: 4, innerRadius: 0.27,
                    script: "scaleX = 0.8 + 0.35 * cos(progress * tau * 2 + \(i))\nscaleY = scaleX"))
            oval("dot\(i)", "Dew", p.0 + 15, p.1 - 12, 6, 6, "#FFFFFF")
        }
        add(
            Layer(
                id: "kite", name: "Breezy · flight", type: .group, x: 4, y: -92, width: 280, height: 286,
                rotation: 12,
                script:
                    "rotation = 12 + 8 * sin(progress * tau)\nx = 4 + 22 * sin(progress * tau)\ny = -84 - 8 * cos(progress * tau * 2)"
            ))
        parent = "kite"
        add(
            Layer(
                id: "ribbon", name: "Silk ribbon", type: .path, y: 218, width: 36, height: 178, fill: mint,
                stroke: navy, strokeWidth: 5, d: "M-10 -89 L10 -89 L18 89 L0 76 L-18 89 Z"))
        add(
            Layer(
                id: "stripe", name: "Silk highlight", type: .path, y: 218, width: 36, height: 178, fill: "#76F3DB",
                d: "M-7 -89 L-3 -89 L-7 72 L-13 77 Z"))
        for (i, id) in joints.enumerated() {
            add(
                Layer(
                    id: id, name: "Wind \(i+1)", type: .bone, y: 175 + Double(i) * 62, width: 38, height: 12,
                    hidden: true, fill: "#FFA647"))
        }

        for (id, side) in [("left", -1.0), ("right", 1.0)] {
            parent = "kite"
            add(
                Layer(
                    id: id, name: "Wing tie", type: .group, x: side * 118, y: -12, width: 50, height: 70,
                    scaleX: side, script: "rotation = \(side) * 10 * sin(progress * tau * 2)"))
            parent = id
            path(id + "tie", "Streamer", "M0 0Q23 4 33 31L21 27L18 40Q6 14 -4 6Z", mint, edge: 4)
            path(id + "fold", "Fold", "M0 0 Q10 19 -4 48 L-11 36 L-23 41 Q-11 22 -8 -2Z", gold, edge: 4)
        }
        parent = "kite"
        let outline = "M0 -110 Q78 -79 126 -14 Q83 63 0 135 Q-83 63 -126 -14 Q-78 -79 0 -110Z"
        path("sail", "Silk", outline, "#FF734D")
        path("sunny", "Golden panel", "M0 -110Q78 -79 126 -14Q62 -36 0 -30Z", gold)
        path("rose", "Rose panel", "M-126 -14Q-83 63 0 135L0 -30 Q-62 -36 -126 -14Z", "#F64B73")
        path(
            "shade", "Folded edge", "M-126 -14Q-83 63 0 135Q83 63 126 -14Q67 61 0 111Q-67 61 -126 -14Z",
            "#AF2B604C")
        path(
            "spar", "Cross seam", "M-126 -14Q-65 -35 0 -30 Q65 -35 126 -14 M0 -110 L0 -31 M0 75 L0 135",
            "none", edge: 3, line: "#B734485C")
        path("rim", "Piping", outline, "none", edge: 7)
        path("gloss", "Gleam", "M-89 -39 Q-66 -64 -31 -81 M-20 -86L-17 -87", "none", edge: 6, line: "#FFD4A5")
        path("mouth", "Smile", "M-19 25Q0 31 19 25C16 55 -16 55 -19 25Z", navy, edge: 4)
        path("tongue", "Tongue", "M-11 40Q-1 31 11 40Q0 51 -11 40Z", "#FF9BBA")
        oval("cheekL", "Blush", -51, 25, 27, 14, "#FFB590")
        oval("cheekR", "Blush", 51, 25, 27, 14, "#FFB590")
        add(Layer(id: "eyes", name: "Blink", type: .group, y: 5, width: 100, height: 36))
        parent = "eyes"
        for (id, x) in [("L", -39.0), ("R", 39.0)] {
            oval("eye" + id, "Eye", x, 0, 21, 30, navy)
            oval("pupil" + id, "Catchlight", x - 3, -6, 7, 8, "#FFFFFF")
            oval("gleam" + id, "Catchlight", x + 4, 6, 4, 4, "#83DDFF")
        }
        parent = "kite"
        path("bow", "Bow", "M-1 133 Q-32 103 -33 132 Q-35 160 0 139 Q35 160 33 132 Q32 103 -1 133Z", gold, edge: 5)
        path("knot", "Knot", "M-9 128Q0 124 9 128L10 141Q0 145 -10 141Z", "#FF934B", edge: 4)
        rig(&board)
        return Project(name: "Breezy the Kite", boards: [board])
    }

    private static let joints = ["flutter", "wave", "tip"]
    private static func rig(_ board: inout Artboard) {
        let scene = Scene(board.layers, board: board)
        let curve = [0.0, 3, 14, 31, 39, 37, 26, 14, 6]
        let weights = [
            [0.0, 0.4, 0.86, 0.82, 0.38, 0.08, 0, 0, 0],
            [0.0, 0, 0.09, 0.18, 0.62, 0.85, 0.65, 0.24, 0],
            [0.0, 0, 0, 0, 0, 0.07, 0.35, 0.76, 1],
        ]
        for index in board.layers.indices where ["ribbon", "stripe"].contains(board.layers[index].id) {
            var mesh = MeshDeformation(columns: 1, rows: 8)
            for (i, bone) in joints.enumerated() {
                mesh.bind(bone: bone, to: board.layers[index].id, in: scene)
                for v in mesh.offsets.indices {
                    mesh.offsets[v].x = curve[v / 2] / 36
                    mesh.setWeight(weights[i][v / 2], for: bone, at: v)
                }
            }
            board.layers[index].mesh = mesh
        }
    }

    private static var clip: Clip {
        func track(_ id: ID, _ prop: AnimProp, _ keys: [(Int, Double)]) -> Track {
            Track(
                id: id + "-track", layerId: id, prop: prop,
                keys: keys.map { Keyframe(id: id + "-\($0.0)", frame: $0.0, value: $0.1) })
        }
        return Clip(
            id: "breeze", name: "Sea breeze", fps: 30, duration: 90,
            tracks: [
                track("flutter", .x, [(0, -15), (15, 17), (30, -15), (45, 17), (60, -15), (75, 17), (90, -15)]),
                track(
                    "wave", .x, [(0, 0), (7, -27), (22, 24), (37, -27), (52, 24), (67, -27), (82, 24), (90, 0)]),
                track("tip", .x, [(0, 40), (15, -31), (30, 40), (45, -31), (60, 40), (75, -31), (90, 40)]),
                track("eyes", .scaleY, [(0, 1), (41, 1), (43, 0.09), (45, 1), (90, 1)]),
            ])
    }
}
#endif

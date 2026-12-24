#if os(macOS)
import Foundation
import Testing

@testable import Hive

/// Shared drawing tools for the two transparent illustrations on Piplo's tour.
private final class TourScene {
    var layers: [Layer] = []
    var idle = Clip(id: "idle", name: "Idle", duration: 240)
    var bounce = Clip(id: "bounce", name: "Bounce", duration: 60, loop: .once)

    func board(_ name: String) -> Artboard {
        Artboard(
            id: name.lowercased(), name: name, width: 400, height: 350, background: "none",
            layers: layers, clips: [idle, bounce],
            machine: MachineData(
                states: [
                    MachineState(id: "rest", name: "Idle", clipId: idle.id),
                    MachineState(id: "jump", name: "Bounce", clipId: bounce.id, x: 300),
                ], entry: "rest",
                inputs: [MachineInput(id: "tap", name: "Tap", type: .trigger)],
                transitions: [
                    MachineTransition(
                        id: "start", from: "rest", to: "jump",
                        conditions: [MachineCondition(id: "press", inputId: "tap")], exit: 0, duration: 80),
                    MachineTransition(id: "land", from: "jump", to: "rest", duration: 0),
                ],
                listeners: [MachineListener(id: "click", event: .click, inputId: "tap")]))
    }

    func add(_ layer: Layer, _ parent: ID?, id: ID? = nil, shade: String? = nil) {
        var item = layer
        item.id = id ?? "shape-\(layers.count)"
        item.parentId = parent
        if let shade {
            item.gradient = PaintGradient(stops: [
                .init(offset: 0, color: item.fill), .init(offset: 1, color: shade),
            ])
        }
        layers.append(item)
    }

    func group(_ id: ID, _ x: Double, _ y: Double, _ parent: ID? = nil, angle: Double = 0, scale: Double = 1) {
        add(
            Layer(
                name: id.capitalized, type: .group, x: x, y: y, rotation: angle, scaleX: scale, scaleY: abs(scale)),
            parent, id: id)
    }

    func path(
        _ name: String, _ d: String, _ color: String, _ parent: ID? = nil, shade: String? = nil, stroke: Double = 0
    ) {
        add(
            Layer.fromPath(
                SVGPath.parse(d), name: name, fill: stroke == 0 ? color : "none",
                stroke: stroke == 0 ? "none" : color, weight: stroke), parent, shade: shade)
    }

    func oval(
        _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String, _ parent: ID? = nil,
        shade: String? = nil, id: ID? = nil
    ) {
        add(
            Layer(name: name, type: .ellipse, x: x, y: y, width: w, height: h, fill: color), parent, id: id,
            shade: shade)
    }

    func box(
        _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ color: String,
        _ parent: ID, shade: String? = nil
    ) {
        add(
            Layer(name: name, type: .rect, x: x, y: y, width: w, height: h, fill: color, radius: r), parent,
            shade: shade)
    }

    // Each timeline starts and ends on the editing pose, including rotations and mirrored groups.
    func animate(_ id: ID, _ prop: AnimProp, idle rest: [(Int, Double)] = [], bounce tap: [(Int, Double)] = []) {
        guard let start = layers.first(where: { $0.id == id })?[prop] else {
            preconditionFailure("Unknown layer \(id)")
        }
        func append(_ points: [(Int, Double)], to clip: inout Clip) {
            guard !points.isEmpty else { return }
            let key = id + "." + prop.rawValue
            let frames = [(0, start)] + points + [(clip.duration, start)]
            clip.tracks.append(
                Track(
                    id: key, layerId: id, prop: prop,
                    keys: frames.map {
                        Keyframe(id: key + ".\($0.0)", frame: $0.0, value: $0.1)
                    }))
        }
        append(rest, to: &idle)
        append(tap, to: &bounce)
    }

    func glint(_ id: ID, _ x: Double, _ y: Double, _ size: Double, _ color: String, at t: Int) {
        group(id, x, y, scale: size)
        path(
            "Sparkle",
            "M-2 -17 Q0 -22 2 -17 Q5 -5 14 -3 Q19 0 14 3 Q5 5 2 17 Q0 22 -2 17 Q-5 5 -14 3 Q-19 0 -14 -3 Q-5 -5 -2 -17Z",
            color, id)
        for prop in [AnimProp.scaleX, .scaleY] {
            animate(
                id, prop, idle: [(t, size * 0.45), (t + 35, size * 1.2)],
                bounce: [(9, size * 0.45), (27, size * 1.4)])
        }
    }

    func face(_ x: Double, _ y: Double, _ scale: Double, _ parent: ID, ink: String, wink: Bool) {
        group("smile", x, y, parent, scale: scale)
        for (eye, side) in [("left", -1.0), ("right", 1.0)] {
            oval("Blush", side * 41, 11, 20, 10, "#FF857C", "smile")
            group(eye, side * 28, 0, "smile")
            oval("Eye", 0, 0, 17, 23, ink, eye)
            oval("Glint", -2.5, -4, 7, 7, "#FFFFFF", eye)
            oval("Reflection", 3, 4, 3.5, 3.5, "#FFF3D5", eye)
            let closes = !wink || eye == "left"
            animate(
                eye, .scaleY, idle: [(80, 1), (84, 0), (86, 0), (90, 1), (180, 1), (184, 0), (186, 0), (190, 1)],
                bounce: closes ? [(12, 1), (17, 0), (35, 0), (39, 1)] : [])
            let lid = eye + "-lid"
            add(
                Layer(
                    name: "Happy blink", type: .path, x: side * 28, width: 16, height: 6, scaleY: 0, fill: "none",
                    stroke: ink, strokeWidth: 5, d: "M-8 2 Q0 -7 8 2"), "smile", id: lid)
            animate(
                lid, .scaleY, idle: [(82, 0), (84, 1), (86, 1), (88, 0), (182, 0), (184, 1), (186, 1), (188, 0)],
                bounce: closes ? [(15, 0), (17, 1), (35, 1), (37, 0)] : [])
        }
        path("Laugh", "M-12 6 Q-13 3 -8 3 L8 3 Q13 3 12 6 C9 23 -9 23 -12 6Z", ink, "smile")
        path("Tongue", "M-8 14 Q0 6 8 14 Q0 22 -8 14Z", "#FF6590", "smile")
    }
}

extension TourScene {
    func travel() -> Artboard {
        for (id, x, y, size) in [
            ("cirrus", 104.0, 78.0, 0.78), ("cumulus", 296.0, 265.0, 1.04), ("mist", 215.0, 305.0, 0.49),
        ] {
            group(id, x, y, scale: size)
            path(
                "Cloud",
                "M-65 0 C-92 0 -89 -35 -62 -33 C-59 -62 -25 -62 -18 -51 C5 -92 50 -70 51 -36 C91 -39 95 0 65 0Z",
                "#DDF7FF", id, shade: "#BADDFB")
            path("Sunlit edge", "M-17 -50 C-1 -78 38 -74 45 -43 Q17 -66 -17 -50Z", "#EFFCFF", id)
            animate(id, .x, idle: [(110, x - 27 * size)], bounce: [(33, x - 33 * size)])
        }

        // A looping vapour trail, drawn as one path with rounded dash ends.
        path(
            "Flight path",
            "M18 271 Q21 277 27 280 M39 286 L50 290 M64 293 Q71 294 77 293 M91 289 Q97 284 97 277 M93 264 Q89 258 82 258 M69 263 Q65 268 66 276 M70 289 Q73 296 78 300 M89 309 Q95 313 102 314 M116 315 Q122 315 130 312 M142 306 L151 299 M161 289 L168 279",
            "#9383EA", stroke: 6)
        glint("sun", 369, 50, 0.89, "#FFB91A", at: 38)
        glint("gleam", 41, 214, 0.67, "#FFBD13", at: 137)
        glint("breeze", 367, 192, 0.47, "#7D61EB", at: 85)
        group("plane", 205, 149, angle: -11)
        animate("plane", .y, idle: [(62, 134), (126, 152), (181, 140)], bounce: [(9, 162), (27, 120), (45, 151)])
        animate("plane", .x, idle: [(58, 214), (128, 201), (184, 210)], bounce: [(9, 193), (28, 223), (46, 201)])
        animate(
            "plane", .rotation, idle: [(55, -14), (117, -7), (180, -12)], bounce: [(9, -5), (24, -20), (41, -4)])

        group("scarf", -37, -39, "plane", angle: 11)
        path(
            "Silk end", "M0 0 C-39 -53 -78 -7 -117 -37 L-112 -21 L-127 -12 C-85 19 -54 -25 -4 14Z", "#FF594E",
            "scarf", shade: "#E42457")
        path("Yellow stripe", "M-101 -29 Q-97 -26 -89 -25 L-99 -3 Q-106 -3 -111 -5Z", "#FFEC90", "scarf")
        path("Stitch", "M-77 -21 Q-60 -19 -46 -23", "#FFAD78", "scarf", stroke: 4)
        animate(
            "scarf", .rotation, idle: [(27, 19), (58, 6), (89, 19), (120, 6), (153, 17), (184, 5), (213, 19)],
            bounce: [(11, 21), (27, 6), (46, 17)])

        path(
            "Far wing", "M-8 -31 L-58 -83 Q-64 -95 -51 -96 L-23 -96 Q-14 -96 -5 -88 L56 -31Z", "#FFCC3E", "plane",
            shade: "#EF7934")
        path("Wing tip", "M-57 -81 Q-69 -96 -51 -96 L-23 -96 Q-16 -96 -5 -88 L1 -81Z", "#FF5752", "plane")
        path("Canopy", "M-74 -25 C-65 -84 8 -87 16 -32Z", "#2E70D9", "plane")
        path("Glass", "M-66 -29 C-57 -75 0 -78 8 -35Z", "#BDF6FA", "plane", shade: "#66DBFF")
        path("Sky reflection", "M-49 -47 Q-40 -59 -25 -59", "#FFFFFF", "plane", stroke: 7)
        path(
            "Rudder", "M-122 -7 L-149 -58 Q-154 -69 -142 -69 L-122 -69 Q-110 -68 -104 -59 L-71 -22Z", "#48C8FC",
            "plane", shade: "#3355D2")
        path(
            "Tail cap", "M-145 -51 L-150 -61 Q-153 -69 -142 -69 L-122 -69 Q-110 -68 -104 -59 L-98 -51Z", "#FF554B",
            "plane")
        path("Tail stripe", "M-142 -46 L-95 -46 L-89 -38 L-138 -38Z", "#FFDC50", "plane")
        path(
            "Fuselage",
            "M-132 -21 Q-131 -26 -119 -26 L-10 -40 C34 -45 80 -47 99 -20 L99 24 C58 68 -42 49 -127 -4 Q-137 -10 -132 -21Z",
            "#50D6FF", "plane", shade: "#3E70EF")
        path("Belly", "M-130 -6 Q-57 23 6 31 Q58 40 99 11 L99 24 C58 68 -42 49 -127 -4Z", "#2B5CC2", "plane")
        path("Reflective trim", "M-105 -19 L-22 -30 Q-3 -33 19 -33", "#94F0FF", "plane", stroke: 6)
        path(
            "Tailplane", "M-92 -11 L-68 -14 Q-58 -12 -68 -5 L-116 19 Q-126 23 -139 19 Q-149 15 -138 11Z",
            "#FF8151", "plane", shade: "#F33B4C")
        path("Tailplane edge", "M-136 17 Q-128 20 -118 17 L-68 -6", "#DF2D52", "plane", stroke: 4)
        oval("Knot", -45, -37, 24, 20, "#FF8560", "plane", shade: "#F23653")
        path(
            "Cowling", "M79 -33 Q94 -32 105 -22 L105 23 Q98 33 80 36 Q91 2 79 -33Z", "#FFDB4E", "plane",
            shade: "#FF992B")
        oval("Engine", 104, 0, 24, 51, "#314482", "plane")
        oval("Bearing", 106, 0, 15, 34, "#162B65", "plane")
        group("propeller", 116, 0, "plane", angle: 8)
        for (id, angle) in [("upper", 0.0), ("lower", 180.0)] {
            group(id, 0, 0, "propeller", angle: angle)
            path("Airfoil", "M-3 3 C-6 -13 -17 -49 -4 -59 C12 -68 12 -29 2 3Z", "#313478", id)
            path("Safety paint", "M-10 -43 Q-10 -62 0 -60 Q7 -60 8 -43Z", "#FF554C", id)
            path("Stripe", "M-10 -39 L8 -39 L8 -33 L-10 -33Z", "#FFF3D1", id)
        }
        animate(
            "propeller", .scaleY,
            idle: (1..<32).map { (Int(round(Double($0) * 7.5)), $0.isMultiple(of: 2) ? 1 : 0.40) },
            bounce: (1..<12).map { ($0 * 5, $0.isMultiple(of: 2) ? 1 : 0.32) })
        oval("Spinner", 119, 0, 29, 28, "#FF8B48", "plane", shade: "#F12952")
        oval("Glint", 121, -6, 10, 5, "#FFEB9D", "plane")
        face(33, -2, 0.81, "plane", ink: "#222F66", wink: true)
        path(
            "Near wing",
            "M-43 21 Q-36 16 -28 17 L12 20 Q25 22 16 32 L-70 95 Q-79 101 -92 97 L-120 87 Q-130 83 -125 73Z",
            "#D9345D", "plane")
        path(
            "Wing lacquer",
            "M-47 19 Q-39 14 -30 15 L11 18 Q21 19 16 25 L-72 88 Q-79 93 -90 90 L-120 81 Q-133 76 -121 69Z",
            "#FF8D46", "plane", shade: "#FF463F")
        path("Edge stripe", "M-107 60 L-52 74 L-64 83 L-118 68Z", "#FFDB47", "plane")
        path("Wing reflection", "M-76 45 L-40 22 L-19 23", "#FFC573", "plane", stroke: 5)
        return board("Travel")
    }
}

extension TourScene {
    func trophy() -> Artboard {
        oval("Shadow", 200, 310, 262, 37, "#EFEBFF")
        oval("Contact", 200, 311, 184, 22, "#DBD4F7", id: "shade")
        animate("shade", .scaleX, bounce: [(7, 1.07), (21, 0.48), (36, 1.04), (44, 0.94)])

        // The branches share one silhouette mirrored around the centre of the pedestal.
        for (id, side) in [("myrtle", 1.0), ("laurel", -1.0)] {
            group(id, 200 - side * 52, 295, scale: side)
            path("Stem", "M0 0 Q-86 -1 -105 -97", "#0BA984", id, stroke: 7)
            path(
                "Tip", "M-103 -78 Q-139 -116 -116 -144 Q-110 -149 -105 -142 Q-84 -117 -103 -78Z", "#73E69D", id,
                shade: "#0EC993")
            path(
                "Blade", "M-85 -43 Q-133 -48 -136 -83 Q-136 -91 -128 -89 Q-93 -81 -85 -43Z", "#65E4A8", id,
                shade: "#18BA89")
            path(
                "Blade", "M-78 -39 Q-97 -68 -80 -96 Q-75 -102 -71 -96 Q-54 -67 -78 -39Z", "#A0EB71", id,
                shade: "#1CCA85")
            path(
                "Blade", "M-51 -12 Q-97 3 -115 -31 Q-118 -40 -109 -40 Q-73 -44 -51 -12Z", "#38D79C", id,
                shade: "#05A989")
            path(
                "Blade", "M-45 -13 Q-77 -34 -57 -59 Q-53 -65 -49 -57 Q-34 -39 -45 -13Z", "#96E76A", id,
                shade: "#0ABD80")
            path("Blade", "M-8 -2 Q-37 24 -70 6 Q-77 1 -68 -3 Q-35 -19 -8 -2Z", "#6BDE83", id, shade: "#0CAA78")
            animate(
                id, .rotation, idle: [(121, -side * 2.5)],
                bounce: [(20, -side * 4), (34, side * 3), (44, -side * 3)])
        }

        group("prize", 200, 180)
        animate(
            "prize", .y, idle: [(60, 175), (120, 180), (180, 175)],
            bounce: [(7, 188), (22, 140), (35, 186), (44, 170), (52, 181)])
        animate(
            "prize", .scaleY, idle: [(60, 1.038), (120, 1), (180, 1.038)],
            bounce: [(7, 0.94), (13, 1.03), (22, 1), (35, 0.95), (44, 1.025), (52, 0.99)])
        animate("prize", .rotation, bounce: [(8, -2), (21, 7), (35, -2), (45, 2)])
        for (id, side) in [("violet", 1.0), ("iris", -1.0)] {
            group(id, -100 * side, -65, "prize", scale: side)
            let handle = "M31 -9 Q-38 -35 -20 17 Q-1 61 51 64"
            path("Handle shadow", "M31 -5 Q-38 -31 -20 21 Q-1 65 51 68", "#DB6F1A", id, stroke: 19)
            path("Scroll handle", handle, "#FFAC16", id, stroke: 18)
            path("Handle shine", "M27 -14 Q-34 -37 -19 11", "#FFEC8A", id, stroke: 6)
            let bow = id + "-bow"
            group(bow, -19, 19, id, scale: 0.81)
            path(
                "Streamers", "M-5 -3 C-29 23 5 59 -22 83 L-1 78 L12 96 C40 56 5 31 10 0Z", "#A372FF", bow,
                shade: "#5B36D6")
            path("Satin", "M-5 9 C-20 38 5 53 -9 74 Q10 60 -2 27Z", "#BC92FF", bow)
            path(
                "Bow", "M-6 -4 Q-39 -25 -39 -5 L-35 11 Q-32 24 -7 7 Q7 24 15 14 L20 1 Q19 -14 -6 -4Z", "#B278FF",
                bow, shade: "#6B31DF")
            oval("Loop", -8, 3, 18, 22, "#CE9DFF", bow, shade: "#8446ED")
            animate(
                bow, .rotation, idle: [(56, side * 4), (118, -side * 4), (179, side * 6)],
                bounce: [(9, -side * 4), (24, side * 13), (38, -side * 8)])
        }

        path("Stem", "M-31 15 L31 15 Q4 48 37 76 L-37 76 Q-4 48 -31 15Z", "#E47D14", "prize", shade: "#FFD632")
        path("Stem glint", "M-12 35 Q-13 58 -22 67", "#FFF19E", "prize", stroke: 7)
        box("Collar", 0, 30, 61, 13, 6.5, "#FFEF62", "prize", shade: "#FFB10C")
        path("Foot", "M-50 83 Q-46 59 0 59 Q46 59 50 83Z", "#FFE557", "prize", shade: "#F49B0B")
        box("Plinth", 0, 104, 141, 59, 15, "#5955BC", "prize", shade: "#28225F")
        box("Bevel", 0, 78, 126, 13, 6, "#8270DD", "prize", shade: "#5A44B0")
        box("Bottom rim", 0, 126, 153, 17, 8, "#5C54B5", "prize", shade: "#393278")
        box("Plate", 0, 102, 81, 29, 7, "#FFED79", "prize", shade: "#FFAE15")
        for x in [-24.0, 0, 24.0] {
            let size = x == 0 ? 24.0 : 16.0
            add(
                Layer(
                    name: "Star", type: .star, x: x, y: 102, width: size, height: size, fill: "#BE6320",
                    innerRadius: 0.52), "prize")
        }

        path(
            "Gold bowl", "M-86 -94 L86 -94 C84 -3 49 26 0 26 C-49 26 -84 -3 -86 -94Z", "#FFDF39", "prize",
            shade: "#FF9418")
        path("Polished edge", "M65 -94 Q79 8 -13 25 C58 34 84 -16 86 -94Z", "#F28C0A", "prize")
        path("Rim shadow", "M-85 -79 L85 -79 L84 -65 L-84 -65Z", "#FFB617", "prize")
        path("Reflection", "M-70 -56 Q-69 -34 -59 -17", "#FFF2A6", "prize", stroke: 10)
        oval("Polish", -51, -5, 8, 8, "#FFF3A4", "prize")
        box("Rim", 0, -89, 191, 31, 14, "#FFED68", "prize", shade: "#FFBA0A")
        path("Specular", "M-79 -96 L-44 -96 M-31 -96 L-27 -96", "#FFFAD2", "prize", stroke: 7)
        face(2, -32, 1.04, "prize", ink: "#552B35", wink: false)

        glint("gleam", 46, 56, 0.89, "#FFBC0B", at: 28)
        glint("shine", 368, 85, 0.69, "#FFB419", at: 138)
        glint("spark", 223, 25, 0.62, "#FFCA2B", at: 92)
        glint("glow", 150, 40, 0.40, "#8356F4", at: 175)
        animate("glow", .y, bounce: [(21, 16)])
        let confetti = [
            (19, 105, -30, "#6693FA"), (104, 32, 45, "#FF685A"), (185, 33, -16, "#29CE9C"),
            (278, 42, 31, "#FE6389"), (328, 46, -34, "#7D62FB"), (384, 131, 34, "#FF6768"),
            (30, 310, -62, "#FF9C37"), (361, 313, 48, "#5D8FFB"),
        ]
        for (i, piece) in confetti.enumerated() {
            let id = "confetti-\(i)"
            let (x, y, angle, color) = piece
            group(id, Double(x), Double(y), angle: Double(angle))
            box("Paper", 0, 0, 10, 21, 4, color, id)
            animate(
                id, .y, idle: [(67 + i * 13, Double(y + 10))],
                bounce: [(17 + i, Double(y - 13)), (41, Double(y + 18))])
            animate(id, .rotation, idle: [(110, Double(angle + 30))], bounce: [(28, Double(angle + 165))])
        }
        return board("Trophy")
    }
}

struct PiploTourTests {
    @Test func exportTour() throws {
        for board in [TourScene().travel(), TourScene().trophy()] {
            let project = Project(name: "Piplo " + board.name, boards: [board])
            try project.validate()
            let sampler = PoseSampler()
            for clip in board.clips {
                #expect(sampler.pose(board, clip: clip, frame: 0) == board.layers)
                #expect(sampler.pose(board, clip: clip, frame: Double(clip.duration)) == board.layers)
            }
            let generated = try ProjectArchive.encode(project)
            let restored = try ProjectArchive.decode(generated)
            #expect(restored == project)

            let root = ProcessInfo.processInfo.environment["HIVE_PIPLO_DIR"].map { URL(fileURLWithPath: $0) }
            let master = root?.appending(path: "art/\(board.name).hivepack")
            let editable: Project
            if let master, FileManager.default.fileExists(atPath: master.path) {
                editable = try ProjectArchive.decode(Data(contentsOf: master))
            } else {
                editable = restored
                if let master {
                    try FileManager.default.createDirectory(
                        at: master.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try generated.write(to: master, options: .atomic)
                }
            }
            let source = try #require(editable.boards.first)
            try #require(source.width == board.width && source.height == board.height)
            let idle = try #require(source.clips.first { $0.name == "Idle" })
            let bounce = try #require(source.clips.first { $0.name == "Bounce" })
            try #require(idle.loop == .loop && bounce.loop == .once)
            try #require(source.machine.inputs.contains { $0.name == "Tap" && $0.type == .trigger })
            let js = try WebExport.data(source, clip: idle, format: .sharedModule)
            if let module = root?.appending(path: "src/hive/\(board.name).js") {
                try FileManager.default.createDirectory(
                    at: module.deletingLastPathComponent(), withIntermediateDirectories: true)
                try js.write(to: module, options: .atomic)
            }
        }
    }
}
#endif

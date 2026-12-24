#if os(macOS)
import Foundation
import Testing

@testable import Hive

/// A latte taking a study break. All the artwork and both timelines are editable in Hive.
private enum PiploCafe {
    static func board() -> Artboard {
        var layers: [Layer] = []

        func add(_ layer: Layer, _ parent: ID? = nil, id: ID? = nil) {
            var item = layer
            item.id = id ?? "part-\(layers.count)"
            item.parentId = parent
            layers.append(item)
        }

        func path(
            _ name: String, _ d: String, _ color: String, _ parent: ID? = nil,
            shade: String? = nil, stroke: Double = 0
        ) {
            var piece = Layer.fromPath(
                SVGPath.parse(d), name: name, fill: stroke == 0 ? color : "none",
                stroke: stroke == 0 ? "none" : color, weight: stroke)
            if let shade {
                piece.gradient = PaintGradient(stops: [
                    .init(offset: 0, color: color), .init(offset: 1, color: shade),
                ])
            }
            add(piece, parent)
        }

        func oval(
            _ name: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: String,
            _ parent: ID? = nil, id: ID? = nil
        ) {
            add(
                Layer(name: name, type: .ellipse, x: x, y: y, width: width, height: height, fill: color), parent,
                id: id)
        }

        oval("Cast shadow", 150, 225, 254, 31, "#EDECFB")
        oval("Contact shadow", 155, 224, 202, 20, "#DCDDF7")
        for (id, x, y, scale) in [("mint", 78.0, 185.0, 1.0), ("basil", 226.0, 194.0, -0.86)] {
            add(Layer(name: id.capitalized, type: .group, x: x, y: y, scaleX: scale, scaleY: abs(scale)), id: id)
            path(
                "Tall leaf", "M-8 -7 Q-46 -17 -41 -72 Q-40 -83 -31 -78 Q8 -57 -8 -7Z", "#90E964", id,
                shade: "#2FBE77")
            path("Midrib", "M-25 -52 Q-9 -27 -6 -7", "#23AE77", id, stroke: 4)
            path(
                "Low leaf", "M-3 -2 Q-49 9 -62 -29 Q-65 -38 -55 -37 Q-17 -35 -3 -2Z", "#4ADD9C", id,
                shade: "#0FA987")
            path("Midrib", "M-41 -22 Q-16 -14 -6 -3", "#109975", id, stroke: 4)
        }

        // The books lie at different angles. The pale edges separate the two covers even at small sizes.
        path(
            "Indigo binding",
            "M55 187 L246 183 Q260 184 259 196 L258 209 Q258 218 248 220 L198 237 Q194 238 187 237 L59 223 Q46 222 46 210 L46 199 Q46 190 55 187Z",
            "#7779F6", shade: "#5251CC")
        path(
            "Lower pages", "M59 198 L193 211 L251 194 L251 212 L194 230 L59 216 Q53 216 53 207 Q53 199 59 198Z",
            "#D4D6FF", shade: "#FFF8F2")
        path("Fore edge", "M193 211 L251 194 L251 212 L193 230 Q187 221 193 211Z", "#ABAFF7")
        path("Page lines", "M65 207 L91 210 M163 219 L180 221", "#C1BDEE", stroke: 3)
        path(
            "Lower cover",
            "M53 189 L112 171 L252 184 Q263 187 255 194 L197 213 Q193 215 186 214 L54 200 Q44 197 53 189Z",
            "#858AFB")
        path(
            "Bookmark", "M142 214 L166 217 L161 245 Q160 249 157 247 L149 240 L139 245 Q136 246 137 242Z",
            "#995BFB", shade: "#7639DB")
        path("Ribbon fold", "M142 214 L166 217 L165 223 L141 220Z", "#7236CF")

        path(
            "Blue binding",
            "M54 169 L234 155 Q247 158 247 171 L247 181 Q246 191 234 193 L104 207 Q98 208 93 206 L51 187 Q42 181 54 169Z",
            "#3EBFFF", shade: "#2384EA")
        path(
            "Upper pages",
            "M56 164 L97 182 L230 166 Q238 166 238 175 Q238 184 232 185 L98 200 L56 182 Q51 174 56 164Z",
            "#CAE9FF", shade: "#FFFAF1")
        path("Shaded pages", "M56 164 L97 182 Q101 190 98 200 L56 182 Q51 174 56 164Z", "#ADCAFB")
        path("Page lines", "M113 190 L147 186 M207 180 L225 178", "#B5D4FA", stroke: 3)
        path(
            "Blue cover",
            "M52 156 L181 139 Q187 138 192 140 L241 155 Q250 159 242 165 L103 183 Q96 184 92 182 L50 165 Q42 161 52 156Z",
            "#63CFFF")
        path("Cover shine", "M69 165 L95 176 L115 174", "#99EAFF", stroke: 4)

        oval("Saucer shadow", 149, 163, 151, 25, "#35A6F0")
        path("Porcelain", "M61 153 C61 184 229 184 229 153Z", "#DDDCFF", shade: "#9CA9EA")
        oval("Lip", 145, 153, 168, 35, "#FFFDF7")
        oval("Well", 145, 154, 141, 25, "#DCE5FD")
        oval("Cup shadow", 145, 157, 90, 16, "#A8ACE4", id: "shadow")

        // Anchor the cup at the foot so both compression and the landing keep it on the saucer.
        add(Layer(name: "Café", type: .group, x: 145, y: 115, width: 164, height: 103, pivotY: 44), id: "cup")
        let ear = "M54 -15 C101 -49 105 24 46 19"
        path("Handle shadow", "M54 -11 C101 -45 105 28 46 23", "#EA7627", "cup", stroke: 15)
        path("Handle", ear, "#FFBA27", "cup", stroke: 15)
        path("Handle glint", "M67 -25 Q83 -29 86 -16", "#FFE992", "cup", stroke: 5)
        path("Foot", "M-37 27 L37 27 L35 39 C30 48 -30 48 -35 39Z", "#E56C27", "cup")
        path(
            "Golden glaze", "M-65 -36 C-65 16 -40 40 0 40 C40 40 65 16 65 -36Z", "#FFE360", "cup", shade: "#FF9D12"
        )
        path("Honey shade", "M55 -31 Q53 31 0 40 Q65 41 65 -36Z", "#FF9620", "cup")
        path("Reflection", "M-54 -18 Q-53 -9 -50 -4", "#FFF392", "cup", stroke: 6)
        oval("Rim", 0, -36, 130, 41, "#FFF198", "cup")
        oval("Interior", 0, -36, 113, 30, "#B35B31", "cup")
        oval("Coffee", 0, -34, 110, 26, "#843E2D", "cup")
        path(
            "Crema", "M-49 -34 C-50 -47 34 -50 47 -36 C25 -43 -29 -43 -30 -35 Q-32 -29 -16 -26 Q-46 -26 -49 -34Z",
            "#D98B52", "cup")
        path("Foam curl", "M23 -30 Q36 -31 39 -36 Q43 -29 23 -30Z", "#FFE7B6", "cup")
        path("Foam heart", "M4 -37 C-3 -46 -31 -40 -15 -33 L4 -26 L23 -33 C39 -40 11 -46 4 -37Z", "#FFF8DD", "cup")

        let plum = "#4E2638"
        for (id, x) in [("left", -26.0), ("right", 26.0)] {
            oval("Peach blush", x * 1.42, 12, 17, 9, "#FF8463", "cup")
            add(
                Layer(name: "\(id.capitalized) eye", type: .group, x: x, y: 2, width: 16, height: 22), "cup",
                id: id)
            oval("Eye", 0, 0, 15, 21, plum, id)
            oval("Catchlight", -2, -4, 6, 6, "#FFFFFF", id)
            oval("Spark", 3, 4, 3, 3, "#FFEFBC", id)
            add(
                Layer(
                    name: "Happy blink", type: .path, x: x, y: 2, width: 16, height: 5, opacity: 0,
                    fill: "none", stroke: plum, strokeWidth: 4, d: "M-7 2 Q0 -6 7 2"),
                "cup", id: id + "-lid")
        }
        path("Smile", "M-10 6 Q-12 3 -7 3 L7 3 Q12 3 10 7 Q8 17 0 17 Q-8 17 -10 6Z", plum, "cup")
        path("Tongue", "M-7 14 Q0 7 7 14 Q0 21 -7 14Z", "#FF7291", "cup")

        for (id, x, y) in [("steam", 130.0, 42.0), ("foam", 157.0, 36.0)] {
            add(Layer(name: "Steam", type: .group, x: x, y: y, width: 22, height: 36), id: id)
            path("Wisp", "M-3 10 C9 0 -12 -2 3 -17", "#C8C2E7", id, stroke: 7)
        }
        for (id, x, y, size) in [
            ("dawn", 61.0, 69.0, 15.0), ("noon", 232.0, 51.0, 18.0), ("dusk", 273.0, 102.0, 9.0),
        ] {
            add(Layer(name: "Glimmer", type: .group, x: x, y: y, width: size * 2, height: size * 2), id: id)
            add(
                Layer(
                    name: "Star", type: .path, width: 30, height: 36, scaleX: size / 15, scaleY: size / 15,
                    fill: "#FFC525",
                    d:
                        "M-2 -16 Q0 -20 2 -16 Q4 -5 13 -3 Q18 0 13 3 Q4 5 2 16 Q0 20 -2 16 Q-4 5 -13 3 Q-18 0 -13 -3 Q-4 -5 -2 -16Z"
                ), id)
        }
        return Artboard(
            id: "cafe", name: "Café", width: 300, height: 260, background: "none", layers: layers,
            clips: [idle, bounce],
            machine: MachineData(
                states: [
                    MachineState(id: "rest", name: "Idle", clipId: "idle"),
                    MachineState(id: "jump", name: "Bounce", clipId: "bounce", x: 300),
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

    private static func track(
        _ layer: ID, _ prop: AnimProp, _ points: [(Int, Double)], _ ease: Easing = .easeInOut
    ) -> Track {
        let key = layer + "." + prop.rawValue
        return Track(
            id: key, layerId: layer, prop: prop,
            keys: points.map {
                Keyframe(id: key + ".\($0.0)", frame: $0.0, value: $0.1, easing: ease)
            })
    }

    private static var idle: Clip {
        var clip = Clip(
            id: "idle", name: "Idle", fps: 60, duration: 240,
            tracks: [
                track("cup", .scaleY, [(0, 1), (57, 1.042), (120, 1), (177, 1.042), (240, 1)]),
                track("steam", .y, [(0, 42), (60, 32), (120, 42), (180, 32), (240, 42)]),
                track("foam", .y, [(0, 36), (60, 46), (120, 36), (180, 46), (240, 36)]),
                track("steam", .opacity, [(0, 1), (60, 0.38), (120, 1), (180, 0.38), (240, 1)]),
                track("foam", .opacity, [(0, 1), (60, 0.7), (120, 1), (180, 0.7), (240, 1)]),
                track("mint", .rotation, [(0, 0), (100, -6), (240, 0)]),
                track("basil", .rotation, [(0, 0), (130, 7), (240, 0)]),
            ])
        for eye in ["left", "right"] {
            clip.tracks.append(
                track(
                    eye, .scaleY,
                    [(0, 1), (78, 1), (82, 0), (84, 0), (89, 1), (195, 1), (199, 0), (201, 0), (206, 1), (240, 1)])
            )
            clip.tracks.append(
                track(
                    eye + "-lid", .opacity,
                    [(0, 0), (80, 0), (82, 1), (84, 1), (86, 0), (197, 0), (199, 1), (201, 1), (203, 0), (240, 0)])
            )
        }
        for (i, star) in ["dawn", "noon", "dusk"].enumerated() {
            let t = 30 + i * 70
            for prop in [AnimProp.scaleX, .scaleY] {
                clip.tracks.append(track(star, prop, [(0, 1), (t, 0.56), (t + 30, 1.16), (240, 1)]))
            }
        }
        return clip
    }

    private static var bounce: Clip {
        var clip = Clip(
            id: "bounce", name: "Bounce", fps: 60, duration: 60, loop: .once,
            tracks: [
                track("cup", .y, [(0, 115), (7, 115), (21, 81), (35, 115), (44, 108), (52, 115), (60, 115)]),
                track(
                    "cup", .scaleY,
                    [
                        (0, 1), (7, 0.85), (13, 1.08), (21, 1), (32, 1.05), (36, 0.89), (44, 1.04), (53, 0.97),
                        (60, 1),
                    ]),
                track("cup", .scaleX, [(0, 1), (7, 1.07), (13, 0.95), (21, 1), (36, 1.05), (44, 0.98), (60, 1)]),
                track("cup", .rotation, [(0, 0), (7, 2), (21, -9), (35, 0), (44, 4), (52, 0), (60, 0)]),
                track("shadow", .scaleX, [(0, 1), (7, 1.1), (21, 0.57), (35, 1.1), (44, 0.9), (52, 1), (60, 1)]),
                track("left", .scaleY, [(0, 1), (13, 1), (17, 0), (25, 0), (29, 1), (60, 1)]),
                track("left-lid", .opacity, [(0, 0), (15, 0), (17, 1), (25, 1), (27, 0), (60, 0)]),
                track("dawn", .x, [(0, 61), (7, 61), (20, 38), (41, 61), (60, 61)]),
                track("noon", .x, [(0, 232), (7, 232), (20, 266), (41, 232), (60, 232)]),
                track("mint", .rotation, [(0, 0), (35, 0), (41, -10), (51, 2), (60, 0)]),
                track("basil", .rotation, [(0, 0), (35, 0), (41, 9), (51, -3), (60, 0)]),
            ])
        for id in ["steam", "foam"] {
            clip.tracks.append(track(id, .opacity, [(0, 1), (10, 0), (37, 0), (60, 1)]))
        }
        for id in ["dawn", "noon", "dusk"] {
            for prop in [AnimProp.scaleX, .scaleY] {
                clip.tracks.append(track(id, prop, [(0, 1), (8, 0.42), (22, 1.32), (38, 0.78), (60, 1)]))
            }
        }
        return clip
    }
}

struct PiploCafeTests {
    @Test func exportCafe() throws {
        let board = PiploCafe.board()
        let project = Project(name: "Piplo Café", boards: [board])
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
        let master = root?.appending(path: "art/Cafe.hivepack")
        let editable: Project
        if let master, FileManager.default.fileExists(atPath: master.path) {
            // Always use the artist's saved poses and timelines on subsequent exports.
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
        if let module = root?.appending(path: "src/hive/Cafe.js") {
            try FileManager.default.createDirectory(
                at: module.deletingLastPathComponent(), withIntermediateDirectories: true)
            try js.write(to: module, options: .atomic)
        }
    }
}
#endif

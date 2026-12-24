#if os(macOS)
import CoreGraphics
import Foundation

/// Original artwork. Each element is an ordinary layer and is fully editable.
enum Demo {
    static func project() -> Project {
        var a: [Layer] = []
        let ink = "#241E48", white = "#FFFCF1", metal = "#A6A3D3", gold = "#FFAC42"
        var parent: ID?
        func add(_ l: Layer) { var l = l; l.parentId = parent; a.append(l) }
        func group(
            _ id: ID, _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
            rotation: Double = 0, locked: Bool = false, contents: () -> Void
        ) {
            add(
                Layer(
                    id: id, name: name, type: .group, x: x, y: y, width: w, height: h, rotation: rotation,
                    locked: locked))
            let previous = parent
            parent = id
            contents()
            parent = previous
        }
        func oval(
            _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
            _ color: String, _ border: Double = 0, rotation: Double = 0
        ) {
            add(
                Layer(
                    name: name, type: .ellipse, x: x, y: y, width: w, height: h, rotation: rotation,
                    fill: color, stroke: ink, strokeWidth: border))
        }
        func box(
            _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
            _ radius: Double, _ color: String, _ border: Double = 0, rotation: Double = 0
        ) {
            add(
                Layer(
                    name: name, type: .rect, x: x, y: y, width: w, height: h, rotation: rotation,
                    fill: color, stroke: ink, strokeWidth: border, radius: radius))
        }
        func path(_ name: String, _ d: String, _ fill: String, _ weight: Double = 0, _ stroke: String = "#241E48")
        {
            add(.fromPath(SVGPath.parse(d), name: name, fill: fill, stroke: stroke, weight: weight))
        }
        func stops(_ colors: [String]) -> PaintGradient {
            PaintGradient(
                stops: colors.indices.map {
                    .init(offset: Double($0) / Double(colors.count - 1), color: colors[$0])
                })
        }
        group("sky", "Sunset", 480, 300, 960, 600, locked: true) {
            add(
                Layer(
                    name: "Sky", type: .rect, width: 960, height: 600,
                    gradient: stops(["#5547BB", "#B376DC", "#FF9A9A", "#FFC974", "#FFB34D"])))
            for i in 0..<58 {
                let d = Double((i * 7) % 3 + 1)
                oval(
                    "Stardust", Double((i * 137 + i * i * 7) % 940) - 460, Double((i * 79) % 238) - 287, d, d,
                    "#FFF7D8A6")
            }
            for i in 0..<3 {
                let s = Double(290 - i * 52)
                oval("Sunlight", 243, -2, s, s, "#FFE6AA31")
            }
            add(
                Layer(
                    name: "Sun", type: .ellipse, x: 243, y: -2, width: 166, height: 166,
                    gradient: stops(["#FFF9D1", "#FFE291"])))
            path("Cirrus", "M-480 -130H-385Q-360 -165 -307 -127Q-245 -137 -214 -109L-480 -99Z", "#FFC4AD7D")
            path(
                "Clouds",
                "M-480 -4L-455 -7Q-410 -62 -359 -35Q-290 -82 -239 -40Q-222 -28 -215 -9Q-159 -19 -137 5L-480 14Z",
                "#FFD3A6")
            path(
                "Clouds", "M480 -96Q453 -105 433 -87Q399 -118 343 -80Q328 -68 324 -56Q263 -61 232 -39L480 -39Z",
                "#FFBEA3")
            path("Haze", "M480 26L414 23Q358 -21 303 24Q267 15 251 41H480Z", "#FFDA9A")
            box("Wisp", -226, -72, 142, 5, 3, "#FFCDAD")
            box("Wisp", 272, -16, 101, 4, 2, "#FFDDAD")
        }
        group("terrain", "Distant peaks", 480, 460, 960, 280, locked: true) {
            path(
                "Ridge",
                "M-480 140V-110L-414 -88L-356 -127L-221 -56L-129 -94L16 -28L119 -75L151 -65L250 -125L327 -82L397 -137L480 -99V140Z",
                "#DE738E")
            path("Ridge", "M-480 140V-138L-363 -42L-298 -79L-110 3L-26 -28L158 24L371 -96L480 -61V140Z", "#A9548B")
            path(
                "Valley",
                "M-480 140V-83Q-417 -66 -352 -14Q-227 -38 -169 30Q-29 3 68 48Q192 -15 274 -4Q359 -24 480 -102V140Z",
                "#633F89")
            path(
                "Foothills",
                "M-480 140V-38L-448 -26Q-355 37 -293 28Q-208 22 -117 82Q66 94 251 23Q359 26 480 -4V140Z", "#40306D"
            )
            for i in 0..<45 {
                let x = Double((i * 127) % 960) - 480
                let y = 107 - abs(x) * 0.25 + Double(i * 9 % 27)
                let s = 0.34 + Double(i % 7) * 0.09
                let d = "M0 -74L-13 -42H-8L-22 -19H-14L-29 0H29L14 -19H22L8 -42H13Z"
                add(
                    Layer(
                        name: "Fir", type: .path, x: x, y: y, width: 60, height: 74, scaleX: s, scaleY: s,
                        fill: "#302458", d: d))
            }
            path("Forest", "M-480 140V-4Q-237 42 -88 94Q75 85 258 44Q414 1 480 -4V140Z", "#302458")
            path("Landing", "M-480 140V77Q-295 104 -194 67Q-35 25 138 55Q380 87 480 63V140Z", "#201B47")
        }
        group("sparkles", "Starlight", 480, 232, 740, 340, locked: true) {
            for (x, y, s) in [
                (-302, -62, 1.0), (-193, -111, 0.57), (-240, 49, 0.64), (185, -140, 0.85), (336, -21, 0.62),
                (199, 91, 1.15), (-357, 64, 0.48),
            ] {
                add(
                    Layer(
                        name: "Twinkle", type: .path, x: Double(x), y: Double(y), width: 24, height: 40, scaleX: s,
                        scaleY: s, fill: "#FFF5C7",
                        d: "M0 -20Q1 -2 13 0Q1 1 0 20Q-1 1 -13 0Q-1 -2 0 -20Z"))
            }
        }
        add(
            Layer(
                id: "shadow", name: "Shadow", type: .ellipse, x: 480, y: 531, width: 205, height: 19,
                opacity: 0.65, locked: true, fill: "#0B0A26"))
        group("bot", "Orbit", 480, 280, 354, 422) {
            group("jet", "Thruster", 0, 152, 70, 85) {
                path("Flame", "M-33 -39Q-28 9 0 43Q28 8 33 -39Z", "#FF7C3E")
                path("Flame core", "M-18 -37Q-17 3 0 22Q17 -3 18 -37Z", "#FFE681")
                box("Nozzle", 0, -34, 72, 22, 10, ink)
                box("Light", 0, -31, 54, 7, 3, "#8AF9FF")
            }
            group("left", "Left arm", -111, 58, 62, 105, rotation: 30) {
                box("Joint", 0, -24, 37, 64, 18, ink)
                box("Glove", 0, 6, 55, 86, 27, metal, 7)
                box("Shell", -4, 1, 44, 70, 21, white)
                box("Stripe", 0, -16, 52, 10, 5, gold)
            }
            group("right", "Right arm", 111, 58, 62, 105, rotation: -30) {
                box("Joint", 0, -24, 37, 64, 18, ink)
                box("Glove", 0, 6, 55, 86, 27, metal, 7)
                box("Shell", 3, 1, 45, 70, 21, white)
                box("Stripe", 0, -16, 52, 10, 5, gold)
            }
            group("torso", "Body", 0, 59, 177, 126) {
                path("Suit", "M-83 -36Q-95 13 -47 50Q0 66 47 50Q95 13 83 -36L44 -58H-44Z", metal, 8)
                path("Porcelain", "M-79 -19Q-74 47 -7 45Q68 44 77 -19Z", white)
                path("Collar", "M-80 -31Q0 10 80 -31L75 -8Q0 25 -75 -8Z", ink)
                box("Badge", 0, 20, 53, 22, 11, ink)
                oval("Power", -11, 20, 10, 10, "#62F2FF")
                box("Signal", 6, 20, 13, 4, 2, metal)
            }
            group("head", "Head", 0, -56, 306, 191, rotation: -6) {
                group("antenna", "Antenna", 20, -112, 40, 68, rotation: 14) {
                    box("Stem", 0, 7, 12, 55, 6, ink)
                    oval("Beacon", 0, -18, 32, 32, gold, 6)
                    oval("Highlight", -4, -22, 11, 10, white)
                }
                for side in [-1.0, 1.0] {
                    box("Receiver", side * 135, 4, 46, 86, 22, "#ED693D", 7)
                    box("Earpiece", side * 135, -2, 40, 69, 19, gold)
                    box("Reflector", side * 146, -8, 6, 33, 3, "#FFE794")
                }
                box("Helmet", 0, 0, 270, 190, 76, metal, 8)
                box("Ceramic", 0, -6, 261, 169, 71, white)
                path("Sheen", "M-111 -43Q-92 -83 -44 -81", "none", 7, "#FFFFFF")
                box("Bezel", 0, 7, 225, 141, 62, "#7976AF")
                box("Visor", 0, 10, 222, 134, 59, ink, 5)
                box("Glass", 0, 7, 213, 120, 54, "#161831")
                path("Reflection", "M-99 -4Q-93 -45 -50 -47L7 -47L-72 55Q-97 44 -99 14Z", "#36365B83")
                group("eyes", "Eyes", 0, 4, 123, 50) {
                    for x in [-49.0, 49] {
                        box("Iris", x, 0, 24, 47, 12, "#43CDE8")
                        box("Cornea", x, -3, 22, 40, 11, "#88FFFD")
                        oval("Glint", x - 2, -13, 12, 13, "#E7FFFF")
                    }
                }
                path("Smile", "M-15 29Q0 47 15 29", "none", 6, "#86F7FC")
                for x in [-73.0, 73] { oval("Blush", x, 29, 23, 9, "#FF849B") }
            }
        }
        func track(_ id: ID, _ prop: AnimProp, _ frames: [(Int, Double)]) -> Track {
            Track(layerId: id, prop: prop, keys: frames.map { Keyframe(frame: $0.0, value: $0.1) })
        }
        let idle = Clip(
            name: "Idle",
            tracks: [
                track("bot", .y, [(0, 280), (30, 267), (60, 280), (90, 293), (120, 280)]),
                track("head", .rotation, [(0, -6), (60, 4), (120, -6)]),
                track("eyes", .scaleY, [(0, 1), (41, 1), (46, 0.08), (51, 1), (120, 1)]),
                track("left", .rotation, [(0, 30), (30, 20), (90, 39), (120, 30)]),
                track("right", .rotation, [(0, -30), (30, -20), (90, -39), (120, -30)]),
                track("jet", .scaleY, (0...10).map { ($0 * 12, $0 % 2 == 0 ? 1 : 0.78) }),
                track("shadow", .scaleX, [(0, 1), (30, 0.77), (90, 1.1), (120, 1)]),
                track("sparkles", .opacity, [(0, 1), (45, 0.35), (95, 0.65), (120, 1)]),
            ])
        let wave = Clip(
            name: "Wave", duration: 90, loop: .once,
            tracks: [
                track("right", .x, [(0, 111), (14, 159), (78, 159), (90, 111)]),
                track("right", .y, [(0, 58), (14, 17), (78, 17), (90, 58)]),
                track(
                    "right", .rotation,
                    [(0, -30), (15, -128), (30, -84), (45, -137), (60, -84), (75, -136), (90, -30)]),
                track("head", .rotation, [(0, -6), (40, -15), (90, -6)]),
            ])
        let hover = Clip(
            name: "Curious", duration: 80,
            tracks: [
                track("bot", .y, [(0, 265), (40, 255), (80, 265)]),
                track("head", .rotation, [(0, 9), (40, 13), (80, 9)]),
                track("eyes", .scaleX, [(0, 1.12), (80, 1.12)]),
            ])
        let clips = [idle, wave, hover]
        let board = Artboard(name: "Artboard 1", layers: a, clips: clips, machine: sampleMachine(clips, "bot"))
        return Project(name: "Orbit Buddy", boards: [board])
    }
}
#endif

#if os(macOS)
import Foundation
import Testing

@testable import Hive

private extension TourScene {
    convenience init(action: String) {
        self.init()
        idle = Clip(id: "idle", name: "Idle", fps: 120, duration: 480)
        bounce = Clip(id: action.lowercased(), name: action, fps: 120, duration: 312, loop: .once)
    }

    func size(_ id: ID, _ poses: [(Int, Double)]) {
        for prop in [AnimProp.scaleX, .scaleY] { animate(id, prop, bounce: poses) }
    }

    func sparkle(
        _ id: ID, _ x: Double, _ y: Double, _ radius: Double, _ time: Int, color: String = "#FFBF17",
        burst: Bool = false
    ) {
        group(id, x, y, scale: burst ? 0 : radius)
        path(
            "Twinkle",
            "M-2 -17 Q0 -22 2 -17 Q4 -5 14 -2 Q19 0 14 2 Q4 5 2 17 Q0 22 -2 17 Q-4 5 -14 2 Q-19 0 -14 -2 Q-4 -5 -2 -17Z",
            color, id)
        for prop in [AnimProp.scaleX, .scaleY] {
            let loop: [(Int, Double)] =
                burst
                ? []
                : [
                    (time, radius * 0.2), (time + 49, radius * 1.2), (time + 182, radius * 0.46),
                    (time + 241, radius),
                ]
            let hit: [(Int, Double)] =
                burst
                ? [(time, 0), (time + 26, radius), (time + 61, 0)]
                : [(time, radius * 0.4), (time + 48, radius * 1.22), (time + 90, radius * 0.58)]
            animate(id, prop, idle: loop, bounce: hit)
        }
        if burst {
            animate(id, .rotation, bounce: [(time, 0), (time + 61, 98)])
            animate(id, .y, bounce: [(time, y), (time + 61, y - 28)])
        }
    }

    func eyes(in parent: ID, gap: Double, on y: Double, ink: String) {
        for (eye, side) in [("west", -1.0), ("east", 1.0)] {
            let x = gap * side
            oval("Blush", x + 13 * side, y + 14, 18, 10, "#FF8D89", parent)
            group(eye, x, y, parent)
            oval("Eye", 0, 0, 18, 24, ink, eye)
            oval("Catchlight", -2.8, -4.5, 7, 7, "#FFFFFF", eye)
            oval("Reflection", 3.5, 4, 4, 4, "#D4EEFF", eye)
            animate(
                eye, .scaleY,
                idle: [(104, 1), (114, 0), (119, 0), (128, 1), (367, 1), (376, 0), (383, 0), (392, 1)],
                bounce: [(15, 1), (25, 0), (39, 0), (48, 1), (235, 1), (244, 0), (274, 0), (286, 1)])
            let lid = eye + "-lid"
            add(
                Layer(
                    name: "Closed eye", type: .path, x: x, y: y, width: 18, height: 5, scaleY: 0, fill: "none",
                    stroke: ink, strokeWidth: 5, d: "M-8 3 Q0 -7 8 3"), parent, id: lid)
            animate(
                lid, .scaleY,
                idle: [(110, 0), (114, 1), (119, 1), (124, 0), (372, 0), (376, 1), (383, 1), (388, 0)],
                bounce: [(20, 0), (25, 1), (39, 1), (44, 0), (240, 0), (244, 1), (274, 1), (280, 0)])
        }
    }
}

private extension TourScene {
    func book() {
        oval("Book shadow", 201, 297, 348, 43, "#EFEDFF")
        group("book", 200, 243)
        animate("book", .scaleY, bounce: [(27, 0.86), (52, 1.06), (73, 1), (234, 1), (257, 0.87), (275, 1.05)])
        animate("book", .y, bounce: [(27, 251), (52, 240), (73, 243), (234, 243), (257, 251), (275, 240)])
        path(
            "Binding",
            "M-137 -48 Q-146 -47 -148 -37 L-170 35 Q-174 48 -159 49 L-27 58 Q0 76 27 58 L159 49 Q174 48 170 35 L148 -37 Q146 -47 137 -48Z",
            "#7440D9", "book", shade: "#3D2AA1")
        path("Violet cover", "M-154 41 L-22 49 Q0 60 22 49 L154 41 L159 21 L-159 21Z", "#9672FF", "book")
        for (side, sign) in [("verso", -1.0), ("recto", 1.0)] {
            group(side, 0, 0, "book", scale: sign)
            path("Page block", "M0 -20 L122 -55 L155 9 L154 34 Q84 23 0 52Z", "#E5AB63", side, shade: "#FFE3A6")
            path("Gilded edge", "M10 41 Q76 17 147 27", "#FFF5CC", side, stroke: 4)
            path("Deckle", "M101 18 Q124 16 147 19", "#EA994C", side, stroke: 3)
            path("Paper", "M0 -28 Q42 -67 123 -58 L156 10 Q81 -3 0 36Z", "#FFF9E4", side, shade: "#FFDB98")
            let leaf = side + "-leaf"
            group(leaf, 0, 0, side)
            path("Lifted page", "M0 -30 Q44 -80 119 -69 L148 2 Q70 -10 0 31Z", "#FFE9BB", leaf, shade: "#FFFEF3")
            path("Illustration", "M66 -46 Q80 -51 110 -51 L116 -35 Q89 -37 71 -30Z", "#7CDCD6", leaf)
            path("Lines", "M76 -20 Q89 -24 120 -24 M66 -6 L104 -13", "#E9BD8C", leaf, stroke: 5)
            let start = sign < 0 ? 42 : 113
            animate(
                leaf, .rotation, idle: [(138, -3), (298, 1), (403, -4)],
                bounce: [(start, 0), (start + 32, -20), (start + 65, -3), (start + 93, 0)])
            animate(leaf, .scaleX, bounce: [(start, 1), (start + 37, 0.53), (start + 76, 1)])
            path(
                "Corner", "M144 41 L163 40 L160 28 L165 28 L170 40 Q170 49 157 49 L145 50Z", "#FFCF27", side,
                shade: "#FF8A1F")
        }
        group("bookmark", -85, 25, "book", angle: 5)
        path(
            "Bookmark", "M-14 0 L13 0 L13 53 Q12 60 8 56 L0 46 L-11 54 Q-16 57 -15 51Z", "#FF647D", "bookmark",
            shade: "#DC2669")
        path("Fold", "M-14 0 L13 0 L13 10 L-14 10Z", "#CD2366", "bookmark")
        animate(
            "bookmark", .rotation, idle: [(153, -4), (274, 8), (360, -1)],
            bounce: [(37, -10), (82, 15), (140, -5), (243, 5), (270, -12)])
        oval("Perch shadow", 0, -10, 122, 21, "#EDC596", "book", id: "perch")
        animate("perch", .scaleX, bounce: [(29, 1.05), (81, 0.5), (210, 0.48), (250, 1.06)])
    }

    func letter(_ id: ID, _ side: Double, _ start: Int, _ scale: Double) {
        group(id, 200, 208, scale: 0)
        box("Envelope", 0, 0, 64, 44, 6, "#FFF6DB", id, shade: "#FFD69B")
        path("Pocket", "M-29 18 L0 -4 L29 18Z", "#FFEBC1", id)
        path("Fold", "M-30 -17 L0 6 L30 -17", "#DF905B", id, stroke: 4)
        path("Paper", "M-28 -19 L0 2 L28 -19Z", "#FFFFFF", id)
        oval("Seal", 0, 3, 18, 17, "#FF6982", id, shade: "#F12F64")
        path("Heart", "M0 0 C4 -4 10 1 0 7 C-10 1 -4 -4 0 0Z", "#FFF5D3", id)
        size(id, [(start, 0), (start + 39, scale), (start + 94, scale), (start + 154, 0)])
        animate(
            id, .x,
            bounce: [
                (start, 200), (start + 60, 200 + 139 * side), (start + 91, 200 + 132 * side),
                (start + 154, 200 + 73 * side),
            ])
        animate(id, .y, bounce: [(start, 208), (start + 62, 49), (start + 93, 77), (start + 154, 224)])
        animate(
            id, .rotation,
            bounce: [
                (start, 0), (start + 43, side * 40), (start + 82, -side * 23), (start + 112, side * 17),
                (start + 154, -side * 32),
            ])
    }

    // The shoulder lifts before the primaries unfold. The wing tips trail each change in direction.
    func wings() {
        for (side, sign) in [("port", -1.0), ("starboard", 1.0)] {
            let arm = side + "-arm", hand = side + "-tip"
            group(side, sign * 41, 9, "courier", scale: sign)
            group(arm, 0, 0, side, angle: 45)
            group(hand, 38, 0, arm, angle: 10)
            path(
                "Primaries",
                "M-9 -18 C16 -22 38 -17 60 -26 Q76 -30 66 -12 Q63 -6 55 -1 Q68 3 54 14 Q43 21 31 18 Q39 23 26 29 Q2 35 -18 15Z",
                "#5668EF", hand, shade: "#3042BD")
            path("Feather tips", "M26 -12 Q44 -10 59 -17 M25 3 Q38 6 46 4", "#86C4FF", hand, stroke: 5)
            path(
                "Wing", "M-4 -17 Q23 -33 53 -18 Q70 -10 46 0 Q62 12 38 16 Q41 29 12 22 Q-17 13 -4 -17Z", "#3ADCF4",
                arm, shade: "#2A79DE")
            path("Covert", "M14 -8 Q27 -15 38 -10", "#A4F3FF", arm, stroke: 6)
            var lift = [(22, 76.0)], fan = [(22, 26.0)]
            for i in 0..<10 {
                let t = 42 + i * 21
                lift.append((t, i.isMultiple(of: 2) ? -31 : 36))
                fan.append((t + 9, i.isMultiple(of: 2) ? -11 : 24))
            }
            lift += [(247, -5), (266, 73), (283, 56)]
            fan += [(254, 5), (272, 31), (288, 12)]
            animate(arm, .rotation, idle: [(103, 41), (196, 47), (265, 28), (338, 49), (405, 40)], bounce: lift)
            animate(hand, .rotation, idle: [(112, 14), (213, 7), (280, 19), (362, 11)], bounce: fan)
            animate(
                arm, .scaleX, idle: [(213, 1.03), (307, 0.95)],
                bounce: [(22, 0.91), (42, 1.28), (227, 1.25), (263, 0.95)])
            let foot = side + "-foot"
            group(foot, sign * 23, 57, "courier", scale: sign)
            path("Ankle", "M0 -2 L-2 18", "#DB6B27", foot, stroke: 10)
            path(
                "Toes", "M-10 16 Q-10 8 -2 9 Q16 8 16 19 Q15 26 8 22 Q5 26 -1 22 Q-10 25 -10 16Z", "#FFDB52", foot,
                shade: "#FA8C24")
            animate(foot, .rotation, bounce: [(26, 0), (54, -21), (98, 35), (171, -21), (237, 14), (251, 0)])
        }
    }

    func courier() {
        group("courier", 200, 151)
        animate(
            "courier", .y, idle: [(112, 147), (220, 151), (290, 144), (371, 151)],
            bounce: [(25, 167), (67, 101), (102, 114), (143, 98), (185, 119), (219, 103), (254, 166), (274, 146)])
        animate("courier", .x, bounce: [(25, 200), (79, 151), (113, 166), (175, 255), (210, 242), (252, 200)])
        animate(
            "courier", .rotation, idle: [(121, -4), (222, 1), (297, 4), (390, -2)],
            bounce: [(22, 3), (58, -15), (108, 4), (155, 16), (197, -4), (224, -10), (253, 2)])
        animate(
            "courier", .scaleY, idle: [(112, 1.05), (220, 1), (290, 1.08), (371, 1)],
            bounce: [
                (25, 0.81), (46, 0.96), (76, 0.76), (185, 0.77), (217, 0.86), (245, 1.02), (254, 0.82),
                (274, 1.06),
            ])
        animate(
            "courier", .scaleX, bounce: [(25, 1.08), (56, 0.79), (215, 0.77), (248, 1), (254, 1.09), (275, 0.97)])
        wings()
        oval("Body", 0, 19, 112, 104, "#24CBF0", "courier", shade: "#2E64CF")
        oval("Belly", 0, 31, 84, 70, "#FFFEF0", "courier", shade: "#FFE2B7")
        path("Leather strap", "M-47 7 Q-28 40 36 49", "#A9522F", "courier", stroke: 11)
        group("satchel", 35, 40, "courier", angle: -12)
        box("Mailbag", 0, 9, 48, 35, 9, "#E98437", "satchel", shade: "#9B402A")
        box("Flap", 0, 1, 50, 20, 8, "#FFBB56", "satchel", shade: "#E87B26")
        box("Clasp", 0, 10, 13, 12, 4, "#FFF18B", "satchel", shade: "#FFBD23")
        animate(
            "satchel", .rotation, idle: [(122, -7), (241, -15), (333, -6)],
            bounce: [(29, -2), (64, 21), (120, -33), (177, 17), (219, -18), (261, 7)])
        group("head", 0, -19, "courier")
        animate(
            "head", .rotation, idle: [(83, -3), (165, 6), (238, 2), (286, -9), (379, 2)],
            bounce: [(25, -9), (68, 9), (141, -13), (215, 7), (257, 11), (279, -6)])
        oval("Crown", 0, -2, 132, 110, "#4EE5F3", "head", shade: "#2884DD")
        path(
            "Cream mask", "M0 -19 C-39 -50 -74 7 -45 35 Q0 73 45 35 C74 7 39 -50 0 -19Z", "#FFFFF7", "head",
            shade: "#FFF3CC")
        group("look", 0, 0, "head")
        animate(
            "look", .x, idle: [(56, 0), (85, -5), (159, -5), (187, 4), (290, 4), (324, 0)],
            bounce: [(39, -4), (91, 5), (188, 5), (213, -5), (250, 0)])
        eyes(in: "look", gap: 26, on: 7, ink: "#1E2A62")
        group("beak", 0, 20, "look")
        path("Chirp", "M-12 -3 Q0 20 12 -3Z", "#CD482F", "beak")
        path("Beak", "M-14 -3 Q0 -21 14 -3 Q16 0 0 4 Q-16 0 -14 -3Z", "#FFDC37", "beak", shade: "#FA8B1E")
        animate(
            "beak", .scaleY, idle: [(210, 1), (224, 1.48), (232, 1), (246, 1.32), (255, 1)],
            bounce: [(38, 1), (59, 1.55), (115, 1), (173, 1.48), (213, 1)])
        group("cap", -8, -44, "head", angle: -9)
        path("Post cap", "M-41 5 C-95 -37 61 -56 42 1Z", "#FF794F", "cap", shade: "#E52955")
        path("Highlight", "M-32 -15 Q-22 -22 -4 -23", "#FFB37C", "cap", stroke: 6)
        box("Hat band", 0, 2, 85, 16, 7, "#553893", "cap", shade: "#292566")
        path("Peak", "M-33 6 Q7 2 46 7 Q68 13 30 17 Q-10 19 -33 6Z", "#3C3478", "cap")
        box("Mail badge", 5, -4, 29, 20, 5, "#FFF592", "cap", shade: "#FFB714")
        path("Flap", "M-5 -9 L5 -2 L15 -9", "#D87219", "cap", stroke: 3)
        animate(
            "cap", .rotation, idle: [(154, -12), (295, -4), (341, -11)],
            bounce: [(25, -13), (49, -3), (109, -15), (193, 6), (246, -16), (277, -2)])
        animate(
            "cap", .y, bounce: [(28, -44), (51, -52), (76, -44), (225, -44), (244, -59), (263, -41), (276, -46)])
    }

    func library() -> Artboard {
        book()
        letter("outgoing", -1, 33, 0.91)
        letter("reply", 1, 72, 1.06)
        letter("postcard", -1, 138, 0.70)
        sparkle("dawn", 87, 85, 1.06, 26)
        sparkle("dusk", 303, 61, 0.71, 142)
        sparkle("star", 354, 152, 0.53, 73, color: "#855AED")
        sparkle("dust", 54, 157, 0.46, 189, color: "#2BC9CA")
        sparkle("flight", 181, 196, 0.95, 74, burst: true)
        sparkle("flutter", 240, 183, 0.62, 163, burst: true)
        courier()
        return board("Library")
    }
}

private extension TourScene {
    func crown(_ id: ID, _ x: Double, _ y: Double, color: String, shade: String, edge: String) {
        group(id, x, y, scale: 0)
        path(
            "Brilliant",
            "M-57 -13 L-30 -44 L30 -44 L57 -13 Q60 -9 56 -5 L6 48 Q0 54 -6 48 L-56 -5 Q-60 -9 -57 -13Z", color, id,
            shade: shade)
        path("Table", "M-57 -13 L-30 -44 L30 -44 L57 -13Z", edge, id)
        path("Facet", "M-57 -13 L-26 -13 L0 50Z", color, id)
        path("Facet", "M57 -13 L26 -13 L0 50Z", shade, id)
        path("Facet", "M-57 -13 L-30 -44 L-26 -13Z", "#FFFCDB", id)
        path("Facet", "M57 -13 L30 -44 L26 -13Z", color, id)
        path("Crown", "M-26 -13 L0 -44 L26 -13Z", "#FFFFFF", id)
        path("Refraction", "M-25 -10 L-1 38 L-9 -10Z", edge, id)
        path("Spark", "M29 -25 Q31 -10 43 -9 Q31 -7 29 6 Q27 -7 15 -9 Q27 -10 29 -25Z", "#FFFFFF", id)
    }

    func coin(_ id: ID, _ x: Double, _ y: Double, size: Double, angle: Double, parent: ID? = nil) {
        group(id, x, y, parent, angle: angle, scale: size)
        oval("Gold edge", 0, 3, 46, 46, "#D8710E", id)
        oval("Coin", 0, 0, 46, 46, "#FFF58E", id, shade: "#FFBB10")
        oval("Recess", 0, 0, 35, 35, "#F19800", id, shade: "#FFD533")
        add(Layer(name: "Star", type: .star, width: 29, height: 29, fill: "#FFF697", innerRadius: 0.52), id)
        path("Glint", "M-16 -11 Q-12 -17 -6 -18", "#FFFFFF", id, stroke: 3)
    }

    func rewards() {
        // Ribbons of light grow from the hinge before the first coins clear the rim.
        for i in -3...3 {
            let id = "ray-\(i)"
            group(id, 200, 183, angle: Double(i * 16), scale: 0)
            path(
                "Sunbeam", "M-3 0 L-9 -140 Q0 -146 9 -140 L3 0Z", i.isMultiple(of: 2) ? "#FFF5B8" : "#FFE595",
                id, shade: "#FFCB31")
            let reach = 1.06 + Double(abs(i)) * 0.085
            size(id, [(55, 0), (98, reach), (131, reach * 0.82), (161, reach), (202, 0)])
            animate(
                id, .rotation, bounce: [(53, Double(i * 15)), (160, Double(i * 17 + 4)), (197, Double(i * 13))])
        }

        // The coins fan out in two staggered waves, edge-on between rotations.
        for (index, launch) in [(59, -1), (71, 1), (96, -1), (118, 1), (141, -1), (158, 1)].enumerated() {
            let id = "medallion-\(index)"
            let t = launch.0, side = Double(launch.1)
            let reach = [158.0, 165, 112, 143, 165, 123][index]
            let apex = [78.0, 97, 38, 48, 121, 71][index]
            coin(id, 200, 198, size: 0, angle: 0)
            animate(id, .x, bounce: [(t, 200), (t + 50, 200 + side * reach), (t + 99, 200 + side * (reach - 43))])
            animate(id, .y, bounce: [(t, 198), (t + 42, apex), (t + 99, 210)])
            animate(id, .rotation, bounce: [(t, 0), (t + 46, 37 * side), (t + 98, -22 * side)])
            animate(id, .scaleY, bounce: [(t, 0), (t + 37, 0.95), (t + 60, 0.8), (t + 94, 0)])
            animate(
                id, .scaleX,
                bounce: [
                    (t, 0), (t + 19, 0.55), (t + 30, 0.16), (t + 44, 0.88), (t + 61, 0.1), (t + 73, 0.64),
                    (t + 94, 0),
                ])
        }
        crown("ruby", 200, 192, color: "#FF567D", shade: "#CC215F", edge: "#FFAFAB")
        crown("amethyst", 200, 192, color: "#AC64FF", shade: "#6E35D9", edge: "#DDB7FF")
        for (id, side, t) in [("ruby", -1.0, 68), ("amethyst", 1.0, 82)] {
            animate(
                id, .x,
                bounce: [
                    (t, 200), (t + 50, 200 + 97 * side), (t + 94, 200 + 143 * side), (t + 155, 200 + 72 * side),
                ])
            animate(id, .y, bounce: [(t, 192), (t + 48, 73), (t + 80, 116), (t + 102, 105), (t + 155, 201)])
            animate(
                id, .rotation, bounce: [(t, 0), (t + 55, 25 * side), (t + 94, -16 * side), (t + 150, 25 * side)])
            size(id, [(t, 0), (t + 54, 0.62), (t + 86, 0.48), (t + 109, 0.55), (t + 152, 0)])
        }
        crown("diamond", 200, 193, color: "#15D5EC", shade: "#0869E9", edge: "#8CFFF6")
        size("diamond", [(70, 0), (113, 1.24), (134, 1.04), (164, 1.15), (191, 1.04), (212, 1.19), (247, 0)])
        animate(
            "diamond", .y, bounce: [(69, 193), (111, 78), (139, 95), (168, 79), (192, 90), (208, 82), (247, 194)])
        animate("diamond", .rotation, bounce: [(69, 0), (112, -11), (149, 7), (180, -6), (208, 8), (247, -13)])
        sparkle("flash", 236, 70, 0.86, 104, color: "#FFFFFF", burst: true)
        sparkle("gleam", 157, 97, 0.69, 153, color: "#FFFFFF", burst: true)
        sparkle("gleam-left", 63, 88, 0.68, 94, burst: true)
        sparkle("gleam-right", 346, 62, 0.75, 134, burst: true)
        sparkle("gleam-high", 144, 61, 0.56, 182, burst: true)
        sparkle("gleam-low", 283, 134, 0.85, 170, burst: true)
    }

    func stud(_ x: Double, _ y: Double, _ parent: ID) {
        oval("Bolt", x, y, 12, 12, "#D67814", parent, shade: "#FFE34A")
        oval("Polish", x - 1, y - 1.5, 7, 6, "#FFF6A2", parent)
    }

    func lid() {
        // At the hinge line the painted outer face turns edge-on and reveals the velvet lining.
        let open: [(Int, Double)] = [
            (25, 190), (56, 133), (78, 117), (102, 124), (219, 123), (244, 129), (264, 185), (279, 172),
        ]
        let outer: [(Int, Double)] = [(26, 0.84), (58, 0), (245, 0), (264, 0.89), (280, 1.06)]
        let twitch: [(Int, Double)] = [
            (77, 174), (92, 165), (106, 175), (117, 168), (131, 175), (344, 175), (364, 166), (386, 175),
        ]
        group("shell", 200, 175)
        animate("shell", .y, idle: twitch, bounce: open)
        animate("shell", .scaleY, bounce: outer)
        path(
            "Curved lid", "M-129 0 L-129 -22 Q-129 -98 -49 -98 L49 -98 Q129 -98 129 -22 L129 0Z", "#FF9062",
            "shell", shade: "#DF3054")
        path("Rosewood", "M-111 -36 L111 -36 L111 -30 L-111 -30Z", "#CF2A4E", "shell")
        path("Grain", "M-68 -63 L63 -63 M-44 -18 L-6 -18 M49 -48 L66 -48", "#FFAB71", "shell", stroke: 6)
        for (side, sign) in [("port", -1.0), ("starboard", 1.0)] {
            group(side, 0, 0, "shell", scale: sign)
            path(
                "Brass band", "M50 -98 Q78 -98 78 -17 L78 0 L111 0 L111 -17 Q111 -98 58 -98Z", "#FFF458", side,
                shade: "#FFA21C")
            path("Band highlight", "M80 -81 Q89 -66 89 -47", "#FFFFB9", side, stroke: 7)
            stud(95, -22, side)
        }
        box("Upper trim", 0, -3, 271, 23, 9, "#FFEF65", "shell", shade: "#F28E11")

        group("lock", 0, 0, "shell")
        box("Shadow", 0, -1, 66, 60, 16, "#AB3730", "lock")
        box("Lock plate", 0, -6, 66, 59, 16, "#FFF575", "lock", shade: "#FDA216")
        box("Inset", 0, -6, 51, 44, 12, "#E98915", "lock", shade: "#FFD74B")
        oval("Key hole", 0, -11, 20, 20, "#68334D", "lock")
        path("Keyhole", "M-4 -9 L-9 8 L9 8 L4 -9Z", "#68334D", "lock")
        path("Shine", "M-23 -23 L-17 -28", "#FFFFFF", "lock", stroke: 5)
    }

    func lining() {
        path("Rim", "M81 149 Q83 126 105 126 L295 126 Q317 126 319 149 L331 190 L69 190Z", "#E6821C")
        path(
            "Interior", "M94 147 Q95 130 112 130 L288 130 Q305 130 306 147 L318 190 L82 190Z", "#5A304C",
            shade: "#A84343")
        group("lining", 200, 122)
        group("inside", 0, 0, "lining", scale: 0)
        animate("lining", .y, bounce: [(55, 134), (78, 117), (102, 124), (219, 123), (245, 131)])
        animate("inside", .scaleX, bounce: [(51, 0), (54, 1), (246, 1), (251, 0)])
        animate("inside", .scaleY, bounce: [(54, 0), (76, 1.13), (100, 1), (224, 1), (245, 0)])
        box("Gold lining", 0, -36, 251, 104, 31, "#FFDF46", "inside", shade: "#F79017")
        box("Velvet", 0, -36, 225, 81, 21, "#563785", "inside", shade: "#AF5393")
        path(
            "Quilting",
            "M-104 -61 L-49 1 M-69 -75 L-5 -2 M-27 -75 L37 -2 M17 -76 L80 -3 M60 -76 L111 -20 M104 -61 L49 1 M69 -75 L5 -2 M27 -75 L-37 -2 M-17 -76 L-80 -3 M-60 -76 L-111 -20",
            "#AA639D", "inside", stroke: 4)
    }

    func vault() -> Artboard {
        oval("Shadow", 200, 301, 340, 42, "#ECE9FC")
        oval("Contact shadow", 200, 297, 247, 31, "#D4CCF7")
        sparkle("shine", 68, 67, 1.08, 36)
        sparkle("flare", 317, 51, 0.73, 155, color: "#8F5EFF")
        sparkle("spark", 357, 121, 0.65, 91)
        sparkle("glow", 41, 137, 0.56, 126, color: "#22CFDE")
        // Only the closed lid overlaps the front panel. Gems rise in front of the lining.
        lining()
        rewards()
        group("base", 200, 174)
        animate("base", .scaleY, bounce: [(25, 0.88), (62, 1.035), (83, 1), (242, 1), (263, 0.92), (275, 1.036)])
        animate("base", .y, bounce: [(25, 189), (62, 170), (83, 174), (242, 174), (263, 184), (275, 170)])
        for (side, sign) in [("left", -1.0), ("right", 1.0)] {
            group(side, 0, 0, "base", scale: sign)
            box("Foot", 94, 115, 47, 23, 10, "#662443", side, shade: "#48284A")
            path("Carry handle", "M123 21 Q151 19 148 49 Q146 73 123 69", "#B45826", side, stroke: 17)
            path("Handle", "M123 18 Q151 16 148 46 Q146 70 123 66", "#FFD12D", side, stroke: 13)
        }
        path(
            "Chest", "M-130 -3 L130 -3 L122 94 Q121 117 101 117 L-101 117 Q-121 117 -122 94Z", "#663154", "base",
            shade: "#8C2540")
        path("Wood", "M-128 13 L128 13 L121 96 L-121 96Z", "#FE5D50", "base", shade: "#D8294A")
        path("Wood grain", "M-121 48 L-57 48 M57 48 L121 48 M-119 81 L119 81", "#BC2744", "base", stroke: 4)
        box("Foot rail", 0, 102, 251, 22, 10, "#FFD92E", "base", shade: "#EF8212")
        box("Lip", 0, 8, 265, 16, 7, "#FFA71B", "base", shade: "#E07913")
        for (id, side) in [("westband", -1.0), ("eastband", 1.0)] {
            group(id, 0, 0, "base", scale: side)
            path("Strap", "M78 11 L111 11 L107 104 L75 104Z", "#FFED58", id, shade: "#FFAE13")
            path("Trim glint", "M84 27 L82 67", "#FFFFA9", id, stroke: 5)
            stud(96, 32, id)
            stud(93, 88, id)
            path(
                "Lower corner", "M66 94 L123 94 L123 102 Q122 116 106 116 L66 116Z", "#FFEA5A", id,
                shade: "#FFA916")
            path("Line", "M73 100 L97 100", "#FFFBA0", id, stroke: 5)
        }

        lid()
        group("expression", 0, 56, "base")
        animate("expression", .x, idle: [(60, 0), (87, -6), (151, -6), (181, 5), (272, 5), (300, 0)])
        animate(
            "expression", .y, idle: [(85, 52), (142, 56), (360, 51), (392, 56)],
            bounce: [(24, 62), (61, 41), (90, 47), (223, 44), (266, 61)])
        eyes(in: "expression", gap: 36, on: -1, ink: "#462443")
        group("laugh", 0, 7, "expression")
        path("Smile", "M-13 -4 Q-16 -8 -9 -8 L9 -8 Q16 -8 13 -4 C10 16 -10 16 -13 -4Z", "#48223E", "laugh")
        path("Tongue", "M-8 7 Q0 -2 8 7 Q0 15 -8 7Z", "#FF7B97", "laugh")
        animate(
            "laugh", .scaleY, idle: [(151, 1.17), (302, 0.86)],
            bounce: [(28, 0.62), (67, 1.78), (126, 1.35), (170, 1.56), (250, 0.96)])
        coin("doubloon", 68, 285, size: 1, angle: -19)
        coin("token", 103, 302, size: 0.7, angle: 12)
        coin("piece", 325, 290, size: 0.95, angle: 18)
        for (i, pair) in [("doubloon", 285.0), ("token", 302.0), ("piece", 290.0)].enumerated() {
            let t = 29 + i * 9
            animate(
                pair.0, .y,
                bounce: [
                    (t, pair.1), (t + 27, pair.1 - 34), (t + 49, pair.1), (t + 65, pair.1 - 12), (t + 81, pair.1),
                    (252, pair.1), (271, pair.1 - 20), (290, pair.1),
                ])
        }
        return board("Vault")
    }
}

struct PiploJourneyTests {
    @Test func exportJourney() throws {
        for board in [TourScene(action: "Flight").library(), TourScene(action: "Treasure").vault()] {
            let project = Project(name: "Piplo " + board.name, boards: [board])
            try project.validate()
            let packed = try ProjectArchive.encode(project)
            let restored = try ProjectArchive.decode(packed)
            #expect(restored == project)
            try checkMotion(board)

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
                    try packed.write(to: master, options: .atomic)
                }
            }
            let source = try #require(editable.boards.first)
            try #require(source.width == board.width && source.height == board.height)
            let idle = try #require(source.clips.first { $0.name == "Idle" && $0.loop == .loop })
            try #require(source.clips.contains { $0.name == board.clips[1].name && $0.loop == .once })
            try #require(source.machine.inputs.contains { $0.name == "Tap" && $0.type == .trigger })
            let js = try WebExport.data(source, clip: idle, format: .sharedModule)
            if let module = root?.appending(path: "src/hive/\(board.name).js") {
                try FileManager.default.createDirectory(
                    at: module.deletingLastPathComponent(), withIntermediateDirectories: true)
                try js.write(to: module, options: .atomic)
            }
        }
    }

    private func checkMotion(_ board: Artboard) throws {
        let sampler = PoseSampler()
        for clip in board.clips {
            #expect(sampler.pose(board, clip: clip, frame: 0) == board.layers)
            #expect(sampler.pose(board, clip: clip, frame: Double(clip.duration)) == board.layers)
        }
        let graph = board.machine
        let start = startMachine(graph)
        let tapped = sendMachineEvent(graph, start, .click)
        let active = stepMachine(graph, tapped, board.clips, 0)
        let peak = stepMachine(graph, active, board.clips, 1000)
        #expect(machinePose(graph, peak, board.clips)?.clip.name == board.clips[1].name)
        let pose = sampler.pose(board, player: peak)
        let id = board.name == "Library" ? "courier" : "diamond"
        let actor = try #require(pose.first { $0.id == id })
        #expect(actor.y < 125)
        #expect(actor.scaleX > 0.5)
        #expect(stepMachine(graph, peak, board.clips, 1600) == start)
    }
}
#endif

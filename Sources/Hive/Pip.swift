#if os(macOS)
import CoreGraphics
import Foundation

/// Original red panda rig. All distances are local artboard units. Stable IDs make
/// the example reproducible and allow each clip to reuse the same vector shapes.
enum Pip {
    static func project() -> Project {
        let art = Artwork()
        art.draw()
        let board = Artboard(
            id: "forest", name: "Pip", width: 640, height: 640, background: "#E2F6ED",
            layers: art.layers, clips: [hello, hop, listen], machine: interactions)
        return Project(name: "Pip the Red Panda", boards: [board])
    }

    private final class Artwork {
        var layers: [Layer] = []
        private var parent: ID?
        private let ink = "#392239", cream = "#FFF1CC", cinnamon = "#B8362C", dark = "#583044"
        private let coral = "#FF7950", gold = "#FFB52C", pink = "#FF8480", jade = "#00A798"

        private func add(_ layer: Layer) {
            var l = layer
            if l.id.isEmpty { l.id = "v\(layers.count)" }
            l.parentId = parent
            layers.append(l)
        }

        private func group(
            _ id: ID, _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
            angle: Double = 0, pivotX: Double = 0, pivotY: Double = 0, mirror: Bool = false,
            draw: () -> Void
        ) {
            add(
                Layer(
                    id: id, name: name, type: .group, x: x, y: y, width: w, height: h, rotation: angle,
                    scaleX: mirror ? -1 : 1, pivotX: pivotX, pivotY: pivotY))
            let before = parent
            parent = id
            draw()
            parent = before
        }

        private func oval(
            _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: String,
            _ line: Double = 0, angle: Double = 0, id: ID = ""
        ) {
            add(
                Layer(
                    id: id, name: name, type: .ellipse, x: x, y: y, width: w, height: h, rotation: angle,
                    fill: color, stroke: line == 0 ? "none" : ink, strokeWidth: line))
        }

        // Round the editing origin to an integer, preserving the designer's curve coordinates exactly.
        private func path(
            _ name: String, _ d: String, _ fill: String, _ weight: Double = 0,
            stroke: String? = nil, shade: String? = nil
        ) {
            let geometry = SVGPath.parse(d)
            let r = geometry.boundingBoxOfPath
            let x = r.midX.rounded(), y = r.midY.rounded()
            var transform = CGAffineTransform(translationX: -x, y: -y)
            guard let centered = geometry.copy(using: &transform) else { return }
            let gradient = shade.map { bottom in
                PaintGradient(stops: [.init(offset: 0, color: fill), .init(offset: 1, color: bottom)])
            }
            add(
                Layer(
                    id: "", name: name, type: .path, x: x, y: y, width: max(1, ceil(r.width)),
                    height: max(1, ceil(r.height)),
                    fill: fill, gradient: gradient, stroke: weight == 0 ? "none" : stroke ?? ink,
                    strokeWidth: weight,
                    d: SVGPath.serialize(centered)))
        }

        func draw() {
            oval("Ground shadow", 317, 548, 362, 38, "#38685E29", id: "shadow")
            group("pip", "Pip", 342, 334, 492, 448, pivotY: 210) {
                tail()
                feet()
                group("body", "Breathing", 0, 75, 300, 245, pivotY: 96) {
                    scarfEnds()
                    group("arm", "Resting paw", -95, 33, 78, 133, angle: 16, pivotY: -40) {
                        path(
                            "Arm", "M-28 -25C-31 -64 19 -69 30 -31C44 -4 38 55 7 57C-27 61 -41 16 -28 -25Z", dark,
                            7, shade: ink)
                        path("Cuff", "M-30 -7Q0 -18 33 -5L29 -37Q-12 -67 -28 -28Z", cinnamon)
                        path("Toes", "M-21 40L-20 30M-8 50L-7 37", "none", 5, stroke: "#844356")
                    }
                    path(
                        "Coat", "M-75 -65Q-115 21 -88 72C-57 117 59 114 88 72Q115 21 75 -65Z", "#ED5130", 8,
                        shade: "#AB302C")
                    path(
                        "Belly", "M-57 78C-82 23 -37 -18 -4 -18C35 -18 78 14 59 77Q1 119 -57 78Z", "#FFD999",
                        shade: "#FFB665")
                    path(
                        "Bib",
                        "M-48 -12L-55 24L-39 19L-43 40L-24 31Q-13 49 3 53Q28 46 39 30L48 37L45 13L57 23L48 -22Z",
                        cream)
                    scarf()
                    group("head", "Head", 0, -136, 353, 298, angle: -5, pivotY: 93) { head() }
                    wavingPaw()
                }
            }
            twinkle("glint", 580, 144, 1)
            twinkle("glow", 92, 230, 0.72)
            twinkle("star", 590, 386, 0.56)
        }

        private func tail() {
            group("tail", "Ringed tail", -164, 92, 245, 204, angle: 2, pivotX: 108, pivotY: 63) {
                let tail =
                    "M99 6C44 30 11 31 -11 -17C-29 -58 -30 -91 -77 -91C-121 -92 -142 -49 -115 4C-71 97 43 116 113 62Z"
                path("Chestnut", tail, "#FF8140", shade: "#DE4027")
                path(
                    "Tip", "M-117 0C-142 -53 -117 -93 -77 -91C-35 -92 -27 -57 -14 -24Q-55 -48 -89 -7L-92 -18Z",
                    cream)
                path("Stripe 1", "M-98 33Q-77 -6 -11 -14Q-2 4 9 11Q-41 17 -60 67Q-84 53 -98 33Z", "#AB352F")
                path("Stripe 2", "M-24 81Q-9 36 34 22Q58 23 81 14Q38 39 31 91Z", "#A32E2F")
                path("Shade", "M-116 0Q-29 104 109 41L113 62C43 116 -71 97 -116 0Z", "#7F1E373B")
                path("Outline", tail, "none", 8)
                path("Shine", "M-108 -44Q-102 -71 -77 -73", "none", 9, stroke: "#FFFFFF")
            }
        }

        private func feet() {
            for direction in [-1.0, 1.0] {
                group(
                    direction < 0 ? "footL" : "footR", direction < 0 ? "Left foot" : "Right foot",
                    direction * 56, 178, 92, 74, pivotY: -20, mirror: direction < 0
                ) {
                    path(
                        "Boot", "M-32 -19Q-7 -48 23 -27Q39 -11 39 16Q41 36 15 36H-15Q-42 36 -32 -19Z", "#4C283A",
                        8, shade: ink)
                    path("Pads", "M31 21Q31 14 28 10M18 25Q18 17 16 15", "none", 5, stroke: "#875064")
                }
            }
        }

        private func scarfEnds() {
            group("ribbon", "Scarf ends", -133, -6, 137, 88, angle: -8, pivotX: 66, pivotY: -21) {
                path(
                    "Knot tail", "M67 -21C30 -1 -7 -31 -65 -25Q-47 -6 -45 4L-54 25Q-24 37 27 13L67 2Z", "#007675",
                    7)
                path("Ribbon", "M68 -24C42 -24 29 20 -51 12L-36 30L-38 48Q33 52 68 -11Z", "#16C4A6", 7)
                path("Stripe", "M-11 16L-8 41", "none", 8, stroke: "#82E9BE")
            }
        }

        private func scarf() {
            path(
                "Neckerchief", "M-96 -56Q-121 -31 -90 -6C-53 22 32 40 87 -10Q107 -28 88 -62Z", "#34DABD", 7,
                shade: "#008F89")
            path("Fold", "M-57 -15Q-6 11 51 -9", "none", 6, stroke: "#00736D")
            path("Seam", "M-44 -4L-50 7M-34 0L-39 11", "none", 5, stroke: "#99FFD3")
            oval("Brass clasp", 4, 13, 41, 41, gold, 6)
            path("Clasp star", "M4 -1Q6 11 17 13Q6 15 4 27Q2 15 -9 13Q2 11 4 -1Z", cream)
        }

        private func ear(_ left: Bool) {
            group(
                left ? "earL" : "earR", left ? "Left ear" : "Right ear", left ? -112 : 112, -85, 117, 124,
                pivotY: 44, mirror: !left
            ) {
                path(
                    "Tuft", "M-42 44C-67 21 -68 -46 -49 -57C-23 -72 41 -41 52 10L1 46Z", "#FF863E", 8,
                    shade: "#D63A27")
                path("Ruff", "M-37 27Q-62 -35 -43 -46Q-19 -55 30 2L-24 39Z", cream)
                path("Inside", "M-26 22Q-42 -15 -34 -30Q-15 -31 19 10Z", dark)
                path("Inner fluff", "M-19 16Q-31 -8 -24 -14Q-10 -11 2 13Z", pink)
            }
        }
        private func head() {
            ear(true); ear(false)
            let face =
                "M-146 -13C-131 -84 -68 -111 -6 -111Q-12 -122 -9 -129Q13 -124 28 -111Q28 -120 33 -122Q62 -114 68 -102Q137 -80 149 -13L169 5L155 8L177 27L162 30C149 81 75 112 0 112C-76 112 -147 84 -162 30L-176 27L-155 8L-169 5Z"
            path("Ginger fur", face, "#FF873C", shade: "#E83B25")
            path("Side light", "M-133 -25Q-110 -85 -41 -93Q-110 -67 -133 -25Z", "#FFB057")
            for sign in [-1.0, 1.0] {
                group(sign < 0 ? "maskL" : "maskR", "Cheek markings", sign * 93, 27, 135, 145, mirror: sign > 0) {
                    path(
                        "Cream cheek",
                        "M-68 3Q-51 -36 -27 -46C-10 -50 -7 -21 13 -10Q43 -5 71 23L70 83C-1 80 -54 49 -68 3Z", cream
                    )
                    path(
                        "Face stripe",
                        "M-9 27Q-20 3 -5 -18Q15 -44 53 -22L65 5Q54 28 43 31Q41 56 58 75Q18 66 -9 27Z", "#A82F2B")
                    oval("Blush", -15, 21, 37, 18, "#FF8C78", angle: 15)
                    oval("Freckle", -22, 21, 5, 5, "#C8433D")
                    oval("Freckle", -11, 24, 5, 5, "#C8433D")
                    path("Brow", "M5 -63C15 -84 48 -87 56 -63Q59 -50 36 -50Q4 -42 5 -63Z", cream)
                }
            }
            path("Chin", "M-102 79Q-72 88 -49 51Q-2 -15 49 51Q67 80 100 79Q60 111 0 112Q-63 110 -102 79Z", cream)
            path("Outline", face, "none", 8)
            group("eyes", "Blink", 0, 33, 182, 55) {
                for x in [-65.0, 65.0] {
                    oval("Eye", x, 0, 44, 51, ink)
                    oval("Iris", x + 1, 8, 34, 30, "#663045")
                    oval("Pupil", x, -4, 38, 39, "#24172C")
                    oval("Catchlight", x - 8, -11, 14, 14, "#FFFFFF")
                    oval("Spark", x + 8, 8, 6, 6, "#FFE4B5")
                }
            }
            oval("Muzzle", 0, 64, 111, 72, cream)
            group("smile", "Smile", 0, 72, 48, 32, pivotY: -12) {
                path("Laugh", "M-21 -10Q-16 17 0 17Q17 17 21 -10Z", ink, 4)
                path("Tongue", "M-12 7Q0 -3 12 7Q1 23 -12 7Z", pink)
            }
            path("Smile lines", "M-29 57Q-21 72 0 58Q19 72 29 57", cream, 6)
            path("Nose", "M-16 44C-17 32 17 32 16 44Q14 52 0 57Q-14 52 -16 44Z", ink)
            oval("Glint", -4, 41, 9, 4, "#A36665")
            group("sprout", "Leaf clip", 80, -85, 86, 68, pivotX: -10, pivotY: 13) {
                path("Mint leaf", "M-12 13Q-41 -2 -32 -38Q10 -28 -12 13Z", "#4BD597", 6)
                path("Fern leaf", "M-11 13Q2 -23 44 -14Q34 25 -11 13Z", "#00B993", 6)
                oval("Pin", -11, 11, 21, 21, "#FFCA38", 5)
            }
        }

        private func wavingPaw() {
            group("wave", "Waving paw", 127, 9, 178, 94, angle: -27, pivotX: -56) {
                path("Sleeve", "M-64 -23Q-37 -38 8 -30L19 31Q-28 40 -62 26Q-85 4 -64 -23Z", dark, 7)
                path("Cuff", "M-46 -27Q-56 0 -44 28L-60 23Q-77 4 -61 -20Z", cinnamon)
                group("paw", "Paw", 46, 0, 99, 94, pivotX: -24) {
                    path(
                        "Mitten",
                        "M-37 -25C-47 -47 -24 -59 -8 -40C3 -57 26 -49 25 -33C46 -37 54 -13 40 -2C60 8 44 33 25 31C-5 56 -44 31 -43 5Q-43 -16 -37 -25Z",
                        dark, 7, shade: "#442137")
                    path("Paw pad", "M-23 11C-28 -8 -3 -21 6 -4C13 5 24 8 12 20Q3 27 -6 23Q-21 24 -23 11Z", pink)
                    oval("Bean", -21, -27, 13, 16, coral, angle: -28)
                    oval("Bean", 7, -28, 14, 16, pink, angle: 19)
                    oval("Bean", 27, -14, 14, 16, pink, angle: 41)
                    oval("Bean", 31, 10, 13, 14, coral, angle: 68)
                }
            }
        }

        private func twinkle(_ id: ID, _ x: Double, _ y: Double, _ scale: Double) {
            add(
                Layer(
                    id: id, name: "Twinkle", type: .path, x: x, y: y, width: 48, height: 62, scaleX: scale,
                    scaleY: scale,
                    fill: "#FFCA39", stroke: "#CF6C25", strokeWidth: 4,
                    d: "M0 -31Q3 -3 24 0Q3 3 0 31Q-3 3 -24 0Q-3 -3 0 -31Z"))
        }
    }
}

extension Pip {
    private static func track(_ id: ID, _ prop: AnimProp, _ pairs: [(Int, Double)], ease: Easing = .easeInOut)
        -> Track
    {
        let name = id + "." + prop.rawValue
        return Track(
            id: name, layerId: id, prop: prop,
            keys: pairs.map {
                Keyframe(id: name + "." + String($0.0), frame: $0.0, value: $0.1, easing: ease)
            })
    }
    private static func sparkle(_ id: ID, times: [(Int, Double)]) -> [Track] {
        [.scaleX, .scaleY].map { track(id, $0, times) }
    }
    private static var hello: Clip {
        var tracks = [
            track(
                "head", .rotation,
                [(0, -5), (29, 1), (52, -10), (83, -8), (108, -12), (151, 5), (187, 3), (229, -5), (240, -5)]),
            track(
                "head", .y,
                [
                    (0, -136), (32, -131), (57, -140), (84, -136), (111, -138), (151, -131), (188, -137),
                    (213, -132), (240, -136),
                ]),
            track(
                "body", .scaleY,
                [
                    (0, 1), (32, 0.959), (61, 1.045), (82, 1.01), (110, 1.04), (149, 0.955), (184, 1.01),
                    (216, 0.97), (240, 1),
                ]),
            track(
                "tail", .rotation,
                [(0, 2), (40, -5), (77, 12), (111, 0), (138, 9), (181, -4), (217, 10), (240, 2)]),
            track(
                "wave", .rotation,
                [
                    (0, -27), (30, 17), (43, 21), (63, -36), (83, -15), (100, -36), (116, -12), (133, -34),
                    (161, 27), (200, 19), (215, 26), (240, -27),
                ]),
            track(
                "paw", .rotation,
                [
                    (0, -7), (35, 14), (62, -22), (82, 25), (99, -24), (117, 24), (132, -23), (158, 20), (200, 9),
                    (221, 18), (240, -7),
                ]),
            track("arm", .rotation, [(0, 16), (40, 8), (68, 27), (129, 20), (163, 6), (206, 23), (240, 16)]),
            track(
                "eyes", .scaleY,
                [
                    (0, 1), (27, 1), (31, 0.07), (36, 1), (136, 1), (140, 0.05), (145, 1), (198, 1), (201, 0.1),
                    (206, 1), (240, 1),
                ]),
            track(
                "smile", .scaleY,
                [(0, 1), (22, 0.08), (42, 0.08), (62, 1.16), (135, 1), (157, 0.12), (222, 0.12), (240, 1)]),
            track(
                "earL", .rotation,
                [(0, 0), (45, 0), (54, -15), (66, 6), (79, 0), (174, 0), (180, -13), (190, 0), (240, 0)]),
            track(
                "earR", .rotation,
                [(0, 0), (51, 0), (59, 14), (70, -6), (83, 0), (184, 0), (191, 16), (202, 0), (240, 0)]),
            track(
                "sprout", .rotation,
                [(0, 0), (40, 9), (62, -12), (96, 4), (128, -10), (168, 15), (199, -9), (240, 0)]),
            track("ribbon", .rotation, [(0, -8), (55, 9), (86, -5), (121, 7), (165, -10), (194, 4), (240, -8)]),
        ]
        tracks += sparkle(
            "glint",
            times: [(0, 1), (28, 0), (53, 0), (74, 1.18), (92, 0.7), (112, 1.12), (146, 0), (219, 0), (240, 1)])
        tracks += sparkle(
            "glow", times: [(0, 0.72), (21, 0), (92, 0), (119, 0.9), (152, 0), (205, 0), (240, 0.72)])
        tracks += sparkle(
            "star", times: [(0, 0.56), (14, 0), (58, 0), (85, 0.71), (121, 0), (225, 0), (240, 0.56)])
        return Clip(id: "hello", name: "Hello", duration: 240, tracks: tracks)
    }
    private static var hop: Clip {
        var lift = track("pip", .y, [(0, 334), (12, 334), (30, 272), (48, 334), (66, 334)])
        lift.keys[1].easing = .cubic(0.33, 0.67, 0.67, 1)
        lift.keys[2].easing = .cubic(0.33, 0, 0.67, 0.33)
        var tracks = [
            lift,
            track(
                "pip", .scaleY,
                [(0, 1), (10, 0.84), (17, 1.07), (31, 0.985), (45, 1.05), (51, 0.86), (60, 1.025), (66, 1)]),
            track(
                "pip", .scaleX,
                [(0, 1), (10, 1.09), (17, 0.92), (31, 1.025), (45, 0.94), (51, 1.09), (60, 0.985), (66, 1)]),
            track("shadow", .scaleX, [(0, 1), (10, 1.04), (30, 0.64), (49, 1.07), (66, 1)]),
            track("shadow", .opacity, [(0, 1), (11, 1), (30, 0.35), (48, 1), (66, 1)]),
            track("head", .rotation, [(0, -5), (11, 3), (29, -10), (49, 1), (66, -5)]),
            track("wave", .rotation, [(0, -27), (11, 24), (28, -44), (38, -41), (53, 21), (66, -27)]),
            track("arm", .rotation, [(0, 16), (12, 5), (29, 109), (39, 95), (52, 3), (66, 16)]),
            track("footR", .rotation, [(0, 0), (13, 0), (29, -41), (45, 0), (66, 0)]),
            track("footL", .rotation, [(0, 0), (13, 0), (29, 36), (45, 0), (66, 0)]),
            track("tail", .rotation, [(0, 2), (12, 4), (24, -14), (44, 12), (55, -2), (66, 2)]),
            track("earL", .rotation, [(0, 0), (17, -18), (34, 4), (53, -20), (66, 0)]),
            track("earR", .rotation, [(0, 0), (17, 18), (34, -4), (53, 20), (66, 0)]),
            track(
                "eyes", .scaleY,
                [(0, 1), (8, 0.07), (13, 0.07), (21, 1.07), (43, 1), (50, 0.08), (57, 1), (66, 1)]),
            track("ribbon", .rotation, [(0, -8), (22, -35), (44, 33), (66, -8)]),
            track("smile", .scaleY, [(0, 1), (10, 0.1), (23, 1.25), (45, 1.25), (52, 0.4), (66, 1)]),
        ]
        tracks += sparkle("glint", times: [(0, 0), (14, 0), (29, 1.3), (52, 0), (66, 0)])
        tracks += sparkle("glow", times: [(0, 0), (21, 0), (37, 1.1), (60, 0), (66, 0)])
        return Clip(id: "hop", name: "Hop", duration: 66, loop: .once, tracks: tracks)
    }

    private static var listen: Clip {
        Clip(
            id: "listen", name: "Listen", duration: 120,
            tracks: [
                track("head", .rotation, [(0, 9), (60, 13), (120, 9)]),
                track("eyes", .scaleY, [(0, 1.09), (77, 1.09), (82, 0.07), (87, 1.09), (120, 1.09)]),
                track("earL", .rotation, [(0, 2), (30, 2), (39, -14), (47, 4), (55, -10), (66, 2), (120, 2)]),
                track("earR", .rotation, [(0, -4), (45, -4), (53, 11), (61, -4), (120, -4)]),
                track("body", .scaleY, [(0, 1), (60, 1.04), (120, 1)]),
                track("wave", .rotation, [(0, 32), (63, 26), (120, 32)]),
                track("tail", .rotation, [(0, 11), (30, 0), (60, 11), (90, 0), (120, 11)]),
                track("smile", .scaleY, [(0, 0.1), (120, 0.1)]),
                track("glint", .opacity, [(0, 0.2), (65, 1), (120, 0.2)]),
            ])
    }

    private static var interactions: MachineData {
        let click = MachineCondition(id: "a", inputId: "jump")
        let inside = MachineCondition(id: "b", inputId: "over")
        let outside = MachineCondition(id: "c", inputId: "over", value: 0)
        return MachineData(
            states: [
                MachineState(id: "hi", name: "Hello", clipId: "hello"),
                MachineState(id: "up", name: "Hop", clipId: "hop", x: 328),
                MachineState(id: "ear", name: "Listen", clipId: "listen", x: -328),
            ], entry: "hi",
            inputs: [
                MachineInput(id: "jump", name: "Jump", type: .trigger),
                MachineInput(id: "over", name: "Hover", type: .boolean),
            ],
            transitions: [
                MachineTransition(id: "e1", from: "hi", to: "up", conditions: [click], exit: 0, duration: 90),
                MachineTransition(id: "e2", from: "hi", to: "ear", conditions: [inside], exit: 0, duration: 250),
                MachineTransition(id: "e3", from: "ear", to: "up", conditions: [click], exit: 0, duration: 90),
                MachineTransition(id: "e4", from: "ear", to: "hi", conditions: [outside], exit: 0, duration: 220),
                MachineTransition(id: "e5", from: "up", to: "ear", conditions: [inside], duration: 200),
                MachineTransition(id: "e6", from: "up", to: "hi", duration: 150),
            ],
            listeners: [
                MachineListener(id: "m1", event: .click, layerId: "pip", inputId: "jump"),
                MachineListener(id: "m2", event: .pointerEnter, layerId: "pip", inputId: "over"),
                MachineListener(id: "m3", event: .pointerLeave, layerId: "pip", inputId: "over", value: 0),
            ])
    }
}
#endif

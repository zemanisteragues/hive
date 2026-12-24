#if os(macOS)
import Foundation

extension Chase {
    func shadows() {
        group("contact", "Ground shadows", 0, 0, 960, 540) {
            oval("Nia", 0, 441, 169, 20, "#34204466", id: "r-shadow")
            oval("Moss", 0, 441, 180, 22, "#34204466", id: "z-shadow")
            oval("Pumpkin", 0, 441, 79, 13, "#34204466", id: "squash-shadow")
        }
        track("r-shadow", .x, [0, 108, 114, 120, 126, 130, 162].map { ($0, runnerX($0)) }, easing: .linear)
        track("r-shadow", .scaleX, [(0, 1), (78, 1), (88, 0.55), (98, 1)])
        track("r-shadow", .opacity, [(0, 1), (78, 1), (88, 0.4), (98, 1)])
        track(
            "z-shadow", .x,
            [(0, 250), (108, 382), (114, 405), (120, 466), (125, 509), (132, 555), (140, 560), (192, 550)],
            easing: .linear)
        track(
            "z-shadow", .scaleX,
            [
                (0, 1), (107, 1), (117, 0.8), (125, 1.85), (129, 1.55), (135, 2.05), (157, 2.05), (166, 1.8),
                (192, 1.8),
            ])
    }

    func drawPumpkin() {
        group("pumpkin", "The culprit", 0, 413, 65, 64) {
            path("Stem", "M-8 -19Q0 -30 -8 -38L3 -42Q12 -31 3 -17Z", "#63935B", 4)
            line("Sprout", "M6 -24Q20 -37 21 -27Q20 -20 15 -24", 2.8, "#436754")
            oval("Pumpkin", 0, 0, 66, 51, "#FB7625", 4)
            oval("Lobe", -8, 1, 31, 52, "#FF8A21", 2.6)
            oval("Lobe", 9, 1, 28, 51, "#FF9F22", 2.6)
            path("Front", "M-12 -21Q4 -30 15 -19L14 21Q0 30 -17 18Z", "#FF992A")
            path("Grin", "M-19 5L-6 9L-6 13L0 13L0 9L21 5Q5 29 -19 5Z", ink)
            path("Eyes", "M-24 0L-14 -13L-7 -1ZM5 -1L13 -13L21 0Z", ink)
            line("Highlight", "M-27 -7L-24 -12M-7 -17L-3 -19", 3, "#FFE57F")
        }
    }

    func pumpkin() {
        drawPumpkin()
        let roll: Points = [
            (0, 1751), (108, 455), (111, 435), (115, 389), (120, 330), (126, 278), (134, 241), (143, 220),
            (151, 212), (157, 210),
        ]
        for id in ["squash-shadow", "pumpkin"] { track(id, .x, roll, easing: .linear) }
        track(
            "pumpkin", .y,
            [
                (0, 413), (108, 413), (110, 421), (114, 382), (116, 379), (119, 391), (121, 410), (124, 395),
                (126, 395), (130, 412), (134, 401), (138, 411), (145, 413),
            ], easing: .linear)
        track(
            "pumpkin", .rotation,
            [
                (0, 0), (108, 0), (111, 18), (121, -118), (130, -248), (141, -339), (148, -368), (156, -351),
                (161, -356),
            ], easing: .linear)
        track(
            "pumpkin", .scaleY,
            [(0, 1), (107, 1), (110, 0.72), (113, 1.03), (121, 0.9), (125, 1), (131, 0.89), (134, 1)])
    }

    func effects() {
        group("fx", "Impact and stars", 0, 0, 960, 540) {
            // Three bright drops mark the glance over the runner's shoulder.
            for i in 0..<3 {
                let x = 610.0 - Double(i) * 14, y = 140.0 + Double(i) * 29
                let id = "drop\(i)", t = 27 + 2 * i
                path("Sweat", "M12 4Q-8 -11 -14 -3Q-16 8 12 4Z", "#9CFFFF", 2.5, id: id)
                track(id, .x, [(0, x), (t, x), (t + 12, x - 54)])
                track(id, .y, [(0, y), (t, y), (t + 12, y - 44 + Double(i) * 25)])
                track(id, .opacity, [(0, 0), (t, 0), (t + 2, 1), (t + 8, 1), (t + 13, 0)])
            }
            star("trip-hit", 430, 397, 52, "#FFF39C", points: 8, edge: 3)
            track("trip-hit", .opacity, [(0, 0), (106, 0), (107, 1), (110, 1), (114, 0)])
            for axis in [AnimProp.scaleX, .scaleY] {
                track("trip-hit", axis, [(0, 0.1), (106, 0.1), (108, 1), (113, 0.25)])
            }
            for i in 0..<7 {
                let a = (Double(i) + 0.5) * .pi / 7
                let x = 567.0 + cos(a) * 90
                let y = 427.0 - sin(a) * 45
                let id = "impact\(i)"
                line("Impact", "M0 0 L\(24*cos(a)) \(-24*sin(a))", 6, "#FFF7A3", id: id)
                track(id, .x, [(0, x), (124, x), (133, x + cos(a) * 78)])
                track(id, .y, [(0, y), (124, y), (133, y - sin(a) * 80)])
                track(id, .opacity, [(0, 0), (123, 0), (125, 1), (129, 1), (134, 0)])
            }
            for i in 0..<12 {
                let id = "dust\(i)", t = 124 + i % 4
                let x = 392.0 + Double(i) * 21
                let d = 19.0 + Double((i * 11) % 26)
                let dir = i < 6 ? -1.0 : 1.0
                oval("Dust", x, 430, d, d * 0.82, i.isMultiple(of: 2) ? "#FFE6C6" : "#FFCDAC", id: id)
                track(id, .opacity, [(0, 0), (t, 0), (t + 2, 0.97), (t + 9, 0.8), (t + 17, 0)])
                track(id, .scaleX, [(0, 0.05), (t, 0.05), (t + 6, 1.4), (t + 17, 0.5)])
                track(id, .scaleY, [(0, 0.05), (t, 0.05), (t + 6, 1.4), (t + 17, 0.5)])
                track(id, .x, [(0, x), (t, x), (t + 17, x + dir * (78 + Double(i % 5) * 11))], easing: .linear)
                track(
                    id, .y,
                    [
                        (0, 432), (t, 432), (t + 9, 405 - Double((i * 7) % 24)),
                        (t + 17, 381 - Double((i * 11) % 36)),
                    ])
            }
            group("dizzy", "Seeing stars", 646, 285, 166, 65) {
                let visibility: Points = [(0, 0), (126, 0), (130, 1), (184, 1), (192, 0)]
                line("Orbit", "M-66 0C-59 -28 69 -20 72 -1C72 16 -51 30 -68 6", 2.5, "#FFF398", id: "orbit")
                track("orbit", .opacity, visibility)
                for i in 0..<3 {
                    let id = "dizzy-\(i)"
                    star(id, 0, 0, 17, i == 0 ? "#FFF74E" : "#FFB934", points: 5, edge: 2.8)
                    track(id, .opacity, visibility)
                    let samples = stride(from: 126, through: 192, by: 2).map { t in
                        (t, Double(i) * 2 * Double.pi / 3 + Double(t - 126) * Double.pi / 15)
                    }
                    track(id, .x, samples.map { ($0.0, 71 * cos($0.1)) }, easing: .linear)
                    track(id, .y, samples.map { ($0.0, 17 * sin($0.1)) }, easing: .linear)
                    track(id, .rotation, [(0, 0), (126, 0), (192, 540)], easing: .linear)
                    for axis in [AnimProp.scaleX, .scaleY] {
                        track(id, axis, samples.map { ($0.0, 0.9 + 0.28 * sin($0.1)) }, easing: .linear)
                    }
                }
            }
            track("dizzy", .x, [(0, 605), (125, 605), (138, 650), (150, 650), (165, 621), (192, 621)])
            track(
                "dizzy", .y,
                [(0, 291), (125, 291), (132, 263), (145, 280), (151, 278), (165, 222), (179, 231), (192, 226)])
        }
    }
}
#endif

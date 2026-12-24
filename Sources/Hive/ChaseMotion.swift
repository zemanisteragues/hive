#if os(macOS)
import Foundation

extension Chase {
    private struct Limb {
        var thigh: Double
        var shin: Double
        var foot: Double
    }

    // One 18-frame stride, beginning at heel strike. During stance the ankle
    // travels back at the same speed as the paving. The heel then lifts first.
    private func step(_ phase: Int, speed: Double, hip: Double) -> Limb {
        let forward = [3.0, 2, 1, 0, -1, -2, -3, -4.6, -5.8, -6.4, -6.2, -5.3, -3.8, -1.8, 0.6, 2.9, 4.5, 4.15]
        let lift = [17.0, 15, 15, 15, 16, 20, 27, 40, 57, 73, 84, 89, 87, 78, 67, 59, 48, 31]
        let roll = [-9.0, -2, 0, 0, 2, 10, 23, 45, 66, 82, 86, 80, 64, 45, 29, 9, -5, -13]
        let x = speed * forward[phase]
        let y = 440 - lift[phase] - hip
        // Both leg segments are 56 units long. Choose the forward knee.
        let axis = atan2(-x, y) * 180 / .pi
        let bend = acos(min(1, hypot(x, y) / 112)) * 180 / .pi
        return Limb(thigh: axis - bend, shin: 2 * bend, foot: roll[phase] - axis - bend)
    }

    private func hip(_ t: Int) -> Double {
        328 + 9 * cos((Double(t % 9) - 3) * 2 * .pi / 9)
    }
    private func wave(_ t: Int) -> Double { cos(Double(t % 18) * .pi / 9) }

    private func verticalPosition(_ zombie: Bool, _ frame: Int) -> Double {
        if zombie { return hip(frame) }
        let normal = hip(frame + 6)
        if (79...97).contains(frame) {
            let u = Double(frame - 79) / 18
            return 321 - 4 * 99 * u * (1 - u)
        }
        if frame == 78 { return 333 }
        if (98...101).contains(frame) { return [333, 339, 334, 325][frame - 98] }
        return normal
    }

    func runnerX(_ t: Int) -> Double { 639 + 12.35 * Double(t) - Self.camera(t) }
    func zombieX(_ t: Int) -> Double { 235 + 1.2 * Double(t) }

    // The initial run keys are linear samples. The fall uses overlapping holds,
    // recovery and rebound keys, all relative to the corresponding parent joint.
    private func run(
        _ id: String, _ prop: AnimProp = .rotation, _ zombie: Bool,
        every: Int = 2, finish: Points = [], value: (Int) -> Double
    ) {
        let limit = zombie ? 108 : 162
        var samples = stride(from: 0, through: limit, by: every).map { ($0, value($0)) }
        samples += finish
        track(id, prop, samples, easing: .linear)
    }

    func animate() {
        let travel = [0, 108, 114, 120, 126, 130, 162]
        track("runner", .x, travel.map { ($0, runnerX($0)) }, easing: .linear)
        track(
            "zombie", .x,
            [
                (0, zombieX(0)), (108, zombieX(108)), (111, 367), (115, 381), (119, 410), (123, 448),
                (125, 470), (130, 505), (135, 519), (140, 523), (151, 523), (164, 514), (171, 516), (192, 516),
            ], easing: .linear)
        let landing: Points = [
            (110, 336), (112, 315), (115, 297), (118, 301), (121, 337), (123, 372), (125, 406),
            (127, 390), (129, 386), (131, 393), (134, 408), (137, 404), (141, 408), (151, 408), (165, 411),
            (171, 409), (192, 409),
        ]
        run("zombie", .y, true, every: 1, finish: landing) { verticalPosition(true, $0) }
        run("runner", .y, false, every: 1) { verticalPosition(false, $0) }

        for arm in ["r-back", "r-chest"] {
            run(arm, .rotation, false) { t in
                let leap = (79...97).contains(t) ? sin(.pi * Double(t - 79) / 18) : 0
                return 14 + 3 * self.wave(2 * t) - 17 * leap
            }
        }
        let spine: Points = [
            (110, 29), (114, 39), (118, 52), (122, 68), (125, 73), (128, 66), (130, 67),
            (134, 73), (137, 70), (141, 73), (151, 73), (156, 70), (164, 47), (168, 50), (172, 48), (184, 51),
            (192, 49),
        ]
        for arm in ["z-chest", "z-back"] {
            run(arm, .rotation, true, finish: spine) { 20 + 4 * self.wave(2 * $0) }
        }
        for near in [true, false] {
            animateLeg(near: near, zombie: false)
            animateLeg(near: near, zombie: true)
            animateArms(near: near)
        }
        run("ponytail", .rotation, false) { t in 8 + 22 * self.wave(2 * t - 3) }
        run("r-head", .rotation, false) { t in
            let look = (27...64).contains(t) ? sin(.pi * Double(t - 27) / 37) : 0
            return -12 + 3 * self.wave(2 * t - 3) - 13 * look
        }
        run(
            "z-head", .rotation, true,
            finish: [
                (111, -21), (118, -10), (123, 0), (125, 7), (129, -7), (134, 6),
                (141, 3), (151, 3), (157, -6), (165, -36), (172, -29), (182, -39), (192, -35),
            ]
        ) { -12 + 7 * self.wave($0 + 3) }
        run(
            "tie", .rotation, true,
            finish: [(111, 73), (118, 114), (125, -18), (132, -68), (143, -56), (165, -30), (192, -36)]
        ) {
            41 + 16 * self.wave(2 * $0)
        }
        for side in ["left", "right"] {
            let x = side == "left" ? 5.0 : 3.4
            track("r-look-" + side, .x, [(0, x), (24, x), (28, -x), (60, -x), (64, x), (162, x)])
            track("r-look-" + side, .y, [(0, 0), (60, 0), (68, 5), (79, 4), (85, -1), (113, -1), (118, 0)])
            track(
                "r-eye-" + side, .scaleY,
                [
                    (0, 1), (21, 1), (23, 0.06), (26, 1), (62, 1), (64, 0.1), (67, 1), (101, 1), (103, 0.08),
                    (105, 1),
                ])
            track(
                "z-eye-" + side, .scaleY,
                [
                    (0, 1), (50, 1), (52, 0.13), (54, 1), (109, 1.15), (121, 1.18), (125, 0.02), (153, 0.02),
                    (156, 1.09), (160, 1), (173, 1), (175, 0.05), (177, 1), (181, 1), (183, 0.05), (185, 1),
                ])
            track("z-x-" + side, .opacity, [(0, 0), (123, 0), (125, 1), (153, 1), (155, 0)])
        }
    }

    private func animateLeg(near: Bool, zombie: Bool) {
        let prefix = (zombie ? "z-" : "r-") + (near ? "n" : "f")
        let stride = (0...162).map { t -> Limb in
            let phase = (t + (zombie ? 0 : 6) + (near ? 0 : 9)) % 18
            // Bend the knees to absorb the landing without pushing the foot
            // through the road. While airborne the stride follows the hips.
            let groundHip = !zombie && (79...97).contains(t) ? hip(t + 6) : verticalPosition(zombie, t)
            let normal = step(phase, speed: zombie ? 13.2 : 12.35, hip: groundHip)
            guard !zombie, (80...96).contains(t) else { return normal }
            let amount = sin(Double(t - 79) * .pi / 18)
            let target = near ? Limb(thigh: -88, shin: 61, foot: 15) : Limb(thigh: 45, shin: 94, foot: -59)
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
            return Limb(
                thigh: mix(normal.thigh, target.thigh), shin: mix(normal.shin, target.shin),
                foot: mix(normal.foot, target.foot))
        }
        let thigh: Points =
            near
            ? [
                (110, -31), (112, 12), (115, 44), (118, 71), (121, 93), (125, 105), (129, 83), (134, 76),
                (138, 81), (143, 77), (160, 77), (170, 76), (192, 76),
            ]
            : [(111, 34), (114, 55), (118, 77), (123, 96), (125, 89), (130, 71), (134, 80), (141, 81), (192, 81)]
        let shin: Points =
            near
            ? [
                (110, 86), (112, 60), (115, 48), (121, 32), (125, 58), (129, 39), (134, 27), (138, 45), (143, 33),
                (148, 36), (160, 32), (170, 36), (192, 36),
            ]
            : [
                (111, 93), (117, 58), (121, 34), (125, 31), (129, 46), (134, 58), (139, 27), (143, 40), (150, 35),
                (192, 35),
            ]
        let foot: Points =
            near
            ? [
                (109, -25), (110, -40), (115, -25), (119, -35), (125, -65), (131, -36), (134, -32), (138, -38),
                (145, -43),
                (192, -43),
            ]
            : [(113, -47), (122, -63), (125, -35), (133, -56), (139, -40), (145, -47), (192, -47)]
        run(prefix + "-leg", .rotation, zombie, every: 1, finish: zombie ? thigh : []) { stride[$0].thigh }
        run(prefix + "-shin", .rotation, zombie, every: 1, finish: zombie ? shin : []) { stride[$0].shin }
        run(prefix + "-shoe", .rotation, zombie, every: 1, finish: zombie ? foot : []) { stride[$0].foot }
    }

    private func animateArms(near: Bool) {
        let side = near ? "n" : "f", phase = near ? 0 : 9
        run("r-" + side + "-arm", .rotation, false) { -6 + 62 * self.wave($0 + phase + 7) }
        run("r-" + side + "-elbow", .rotation, false) { -79 + 17 * self.wave($0 + phase + 7) }
        let shoulder: Points =
            near
            ? [
                (110, -78), (114, -34), (118, -73), (122, -105), (125, -103), (128, -107), (134, -106),
                (151, -106), (165, -85), (174, -82), (192, -82),
            ]
            : [
                (110, -132), (115, -172), (119, -184), (123, -164), (125, -138), (129, -148), (134, -137),
                (151, -137), (165, -107), (192, -108),
            ]
        let elbow: Points =
            near
            ? [
                (111, 8), (115, -30), (120, -50), (125, -56), (129, -37), (134, -55), (151, -55), (164, -44),
                (174, -49), (192, -49),
            ]
            : [
                (110, -30), (116, 5), (122, 16), (125, -25), (129, -11), (134, -27), (151, -27), (165, -24),
                (192, -28),
            ]
        run("z-" + side + "-arm", .rotation, true, finish: shoulder) {
            (near ? -85 : -111) + 9 * self.wave($0 + phase)
        }
        run("z-" + side + "-elbow", .rotation, true, finish: elbow) {
            (near ? -11 : -16) + 8 * self.wave($0 + phase + 4)
        }
        run(
            "z-" + side + "-hand", .rotation, true,
            finish: [
                (111, 19), (116, 62), (120, 18), (125, -7), (130, -12), (134, -5),
                (151, -5), (165, -16), (174, -10), (192, -10),
            ]
        ) { 25 + 17 * self.wave($0 + phase + 6) }
    }
}
#endif

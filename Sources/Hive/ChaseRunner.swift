#if os(macOS)
import Foundation

extension Chase {
    func drawRunner() {
        group("runner", "Nia · runner", 665, 329, 172, 290) {
            group("r-back", "Far shoulder", 0, 0, 64, 90) {
                runnerArm(near: false)
            }
            runnerLeg(near: false)
            runnerLeg(near: true)
            group("r-chest", "Track jacket", 0, 0, 85, 110) {
                path("Collar", "M-12 -69L-11 -103L15 -110L15 -67Z", "#CE674B", 5)
                path("Hood", "M-4 -86C-33 -98 -53 -80 -43 -55Q-36 -37 -9 -43L12 -76Z", "#FF6049", 5)
                path("Hood shadow", "M-42 -71Q-34 -52 -13 -71L-15 -48Q-40 -42 -42 -71", "#BC3350")
                let coat = "M-26 -6L-25 -47C-26 -78 -9 -92 12 -79Q30 -71 32 -52Q30 -29 28 -20L31 -4Q13 9 -26 -6Z"
                path("Saffron shell", coat, ochre, 5)
                path("Sunlit front", "M14 -74Q33 -66 27 -35L25 -17L22 -23Q15 -44 14 -74", "#FFED82")
                path("Side panel", "M-24 -13L-22 -59L-9 -63Q-14 -26 20 -13L-22 -7Z", "#F78028")
                line("Zipper", "M12 -75Q25 -50 20 -13", 3, "#B65432")
                path("Ribbing", "M-27 -14Q-5 -9 29 -14L31 -4Q16 4 -25 -3Z", "#F45A38", 4)
                path("Collar", "M-17 -85L14 -80L21 -89L24 -76L10 -65L-13 -70Z", "#FF5A38", 4)
                line("Drawstrings", "M10 -70L6 -52M17 -74L25 -59", 2.5, paper)
                runnerHead()
                runnerArm(near: true)
            }
        }
    }

    private func runnerLeg(near: Bool) {
        let id = near ? "r-n" : "r-f"
        let pants = near ? "#474480" : "#302C58"
        group(id + "-leg", near ? "Stride · near" : "Stride · far", near ? -6 : 6, 0, 38, 112) {
            path("Tights", "M-19 -3C-16 -22 17 -22 19 -4L13 54C12 74 -13 73 -14 55Z", pants, 5)
            if near {
                line("Piping", "M-11 4L-7 44", 4, "#A68DFF")
                path("Pocket", "M-7 7L11 6L9 18Q5 23 -5 18Z", "#615A9E")
            }
            group(id + "-shin", "Shin", 0, 56, 30, 56) {
                path("Tights", "M-13 -3C-6 -17 13 -12 13 0Q15 24 8 54L-8 54Q-19 12 -13 -3", pants, 5)
                oval("Knee", 0, -1, 22, 21, pants)
                path("Sock", "M-11 35L10 35L8 56L-8 57Z", near ? paper : "#CAB8D4", 3)
                line("Racing stripe", "M-8 42L8 42", 3, "#FF6449")
                group(id + "-shoe", "Trainer", 0, 56, 44, 32) {
                    path(
                        "Canvas", "M-14 9L-13 -8Q-10 -11 -5 -6Q4 0 8 -10Q12 -13 17 -5L32 2Q36 8 30 13L-8 14Z",
                        near ? "#FF533D" : "#B64053", 5)
                    path("Sole", "M-14 6Q8 10 33 3Q37 13 27 15L-9 15Q-16 15 -14 6Z", near ? paper : "#DAAAC0", 3.5)
                    line("Laces", "M11 1L16 -4M18 2L22 -2", 2.7, paper)
                    line("Heel", "M-10 -2L-6 -1", 3, "#FFBB48")
                }
            }
        }
    }

    private func runnerArm(near: Bool) {
        let id = near ? "r-n" : "r-f"
        let color = near ? ochre : "#E6822B"
        group(id + "-arm", "Swing", near ? -12 : 10, -67, 28, 46) {
            path("Sleeve", "M-14 -2Q-12 -16 2 -15Q16 -13 15 2L12 44Q10 58 -10 53Q-17 46 -14 -2Z", color, 5)
            if near {
                path("Shoulder", "M-11 1Q-11 -13 3 -11Q12 -9 11 0Q4 -7 -11 1Z", "#FFE877")
                line("Reflector", "M-10 17L11 15M-10 24L11 22", 3.2, paper)
            }
            group(id + "-elbow", "Elbow", 0, 44, 28, 53) {
                path("Cuff", "M-12 0Q-13 -12 0 -12Q14 -13 13 1L10 39L-9 39Z", color, 5)
                oval("Elbow", 0, 0, 21, 21, color)
                line("Seam", "M-8 6L-6 27", 4, near ? "#ED8325" : "#BF5C27")
                path(
                    "Fist", "M-9 38Q-14 48 -11 53Q-10 61 -4 61Q1 67 5 62Q14 65 15 53Q18 44 10 42L7 35Z",
                    near ? "#F79B6B" : "#C86652", 4.4)
                path("Thumb", "M-7 40Q0 34 7 46Q7 52 -1 51L-6 49", near ? "#FFB680" : "#D97753", 3.3)
                path("Wristband", "M-11 32L12 32L12 41L-12 40Z", "#FA5139", 3.5)
            }
        }
    }

    private func runnerHead() {
        let hair = "#392040", deep = "#301834", skin = "#FCAB77"
        group("r-head", "Nia · expression", 10, -125, 110, 112) {
            group("ponytail", "Ponytail", -37, -42, 120, 78) {
                path(
                    "Ponytail",
                    "M6 7C-13 -26 -46 -27 -65 -1C-79 14 -86 18 -100 12Q-98 23 -88 28Q-104 33 -112 25C-97 61 -55 47 -38 24Q-18 1 -2 19Z",
                    hair, 5)
                path("Inner curls", "M-2 13C-28 -14 -46 37 -77 40Q-57 42 -38 20Q-21 3 -2 19Z", deep)
                path("Hair sheen", "M-65 4Q-40 -30 -13 -5Q-34 -14 -51 5L-52 -1Z", "#7B3D59")
                path("Scrunchie", "M-15 13Q-25 6 -17 -4L-9 -11Q-4 -17 5 -9L11 2L-4 17Z", "#F84B48", 4)
                line("Shine", "M-13 0L-9 -5", 3, "#FFAF71")
            }
            path(
                "Hair", "M-29 39C-65 28 -70 -20 -48 -47Q-31 -67 -8 -64Q19 -75 43 -54Q69 -30 44 12L-9 44Z", hair, 5)
            path(
                "Face", "M-34 14Q-38 -38 -4 -44Q44 -55 51 -16L52 3Q68 14 53 20C50 42 25 55 2 50Q-18 47 -30 31Z",
                skin, 4.8)
            path("Cheek shadow", "M-28 29Q2 52 43 33Q21 56 -3 45Q-21 40 -28 29", "#E6775A")
            path(
                "Fringe",
                "M-41 5Q-61 -33 -23 -55Q6 -66 33 -54Q47 -45 54 -52Q58 -33 41 -28Q31 -24 11 -33Q9 -22 -11 -21L-9 -28Q-28 -20 -25 12L-37 19Z",
                hair, 4.4)
            path(
                "Sweep", "M-48 -24Q-38 -54 -3 -54L-16 -48Q11 -54 27 -43Q3 -49 -14 -41L-12 -46Q-35 -40 -48 -24",
                "#79405C")
            path("Flyaway", "M-29 -55Q-42 -76 -17 -70L-6 -62", hair, 4)
            oval("Ear", -31, 15, 24, 26, skin, 4.4, angle: -18)
            line("Ear fold", "M-36 16Q-34 9 -28 16", 3, "#BE5B4E")
            oval("Earring", -33, 27, 9, 9, "#FFE662", 2.5)
            for (side, x, w) in [("left", 0.0, 28.0), ("right", 36.0, 21.5)] {
                group("r-eye-" + side, "Eye", x, 0, w, 35) {
                    oval("White", 0, 0, w, 34, "#FFFCED", 3.4)
                    group("r-look-" + side, "Glance", 0, 0, w, 18) {
                        oval("Iris", 0, 0, 11.5, 18, ink)
                        oval("Catchlight", 1, -4, 4.6, 5, "#FFFFFF")
                    }
                }
            }
            line("Worried brows", "M-14 -19Q-7 -27 4 -26M30 -23Q40 -24 46 -16", 4.4, hair)
            line("Lashes", "M-12 -9L-17 -13", 3.3)
            oval("Flush", -7, 24, 19, 8, "#EF7159", angle: 7)
            path("Mouth", "M10 35C11 19 32 20 34 32Q35 39 26 35Q19 32 14 37Z", "#6D2645", 3.2)
            path("Teeth", "M14 29Q20 21 30 28L29 30Z", paper)
            path("Sweat", "M-34 -23C-37 -9 -43 -6 -48 -12Q-53 -18 -34 -23Z", "#87EDFF", 2.5)
        }
    }
}
#endif

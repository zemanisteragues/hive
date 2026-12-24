#if os(macOS)
import Foundation

extension Chase {
    func drawZombie() {
        group("zombie", "Moss · zombie", 250, 330, 210, 314) {
            group("z-back", "Far shoulder", 0, 0, 66, 96) { zombieArm(near: false) }
            zombieLeg(near: false)
            zombieLeg(near: true)
            group("z-chest", "Tattered blazer", 0, 0, 80, 104) {
                path("Neck", "M-10 -75L-10 -111L17 -111L15 -69Z", "#529579", 5)
                path(
                    "Flying coattail", "M-17 -50Q-32 -18 -64 -7L-47 -5L-54 5L-36 2L-39 12Q-9 9 5 -26Z", "#69446F",
                    4.5)
                path(
                    "Jacket",
                    "M-32 7L-27 -32C-44 -65 -26 -92 9 -88Q30 -88 30 -52L27 -16L34 6L16 2L10 12L-10 3L-18 13Z",
                    "#755088", 5)
                path("Shade", "M-29 3L-24 -39L-5 -42Q-17 -13 2 3L-10 -1L-18 8L-17 0Z", "#513968")
                path("Shirt", "M-12 -81L22 -79L17 -24Z", "#FFF2C8", 3.6)
                path("Lapel", "M-14 -87L-28 -64L-15 -60L-20 -51L12 -26L-1 -64Z", "#A276A2", 3.5)
                path("Tie", "M7 -74L18 -72L14 -62L6 -63Z", "#FB624A", 2.5)
                group("tie", "Loose tie", 10, -63, 57, 59) {
                    path("Tie tail", "M-3 -1L3 0Q5 30 -5 52L-17 58L-22 46Q-7 25 -3 -1Z", "#FF6348", 3.5)
                    line("Stripe", "M-11 35L-5 40M-15 42L-8 47", 2.8, "#FFCB61")
                }
                oval("Button", 15, -12, 7, 7, "#F9B04E", 2)
                zombieHead()
                zombieArm(near: true)
            }
        }
    }

    private func zombieLeg(near: Bool) {
        let id = near ? "z-n" : "z-f"
        let color = near ? "#4B4772" : "#353258"
        group(id + "-leg", near ? "Lurch · near" : "Lurch · far", near ? -7 : 7, 0, 41, 108) {
            path("Trousers", "M-18 -6Q-1 -22 17 -8L14 52Q13 72 -14 60Z", color, 5)
            line("Crease", "M-9 9L-7 27", 3, "#737398")
            group(id + "-shin", "Shin", 0, 56, 39, 55) {
                path("Ankle", "M-11 -1L11 0L7 55L-8 56Z", near ? "#72BE87" : "#49806D", 4)
                path("Shredded cuff", "M-14 -1C-14 -14 15 -17 15 -1L12 30L6 25L0 37L-6 28L-14 33Z", color, 4.5)
                oval("Knee", 0, -1, 23, 20, color)
                if near {
                    path("Patch", "M-8 1L3 -2L7 11L-5 13Z", "#A47991", 2.2)
                    line("Thread", "M-8 5L-3 4M2 9L8 8", 2.2, "#F7B792")
                }
                group(id + "-shoe", "Battered boot", 0, 56, 42, 35) {
                    path(
                        "Boot", "M-15 12L-14 -11Q-7 -7 10 -12L14 -4Q32 -10 34 4L32 12Z",
                        near ? "#624052" : "#3F3049", 5)
                    path("Tread", "M-15 6L34 5L33 15L4 15L0 12L-3 15L-15 15Z", "#322642", 3.5)
                    line("Stitches", "M-12 8L28 8", 2.3, "#BF795E")
                    line("Toe scuff", "M21 -1Q26 -3 28 1", 3, "#AD7160")
                }
            }
        }
    }

    private func zombieArm(near: Bool) {
        let id = near ? "z-n" : "z-f"
        let jacket = near ? "#84578F" : "#543962"
        let flesh = near ? mint : "#62A983"
        group(id + "-arm", "Reach", near ? -12 : 11, -62, 36, 54) {
            path("Sleeve", "M-15 0Q-15 -17 1 -16Q17 -16 16 1L12 47Q7 63 -12 51Z", jacket, 5)
            if near {
                line("Light", "M-10 5Q-12 -5 -4 -9", 3.7, "#BE8BB5")
                line("Rip", "M-10 29L-1 25L-6 34L5 29", 3)
            }
            group(id + "-elbow", "Forearm", 0, 49, 30, 54) {
                path("Arm", "M-11 2Q-3 -12 11 2L8 54L-8 54Z", flesh, 4.4)
                path("Cuff", "M-14 0C-14 -16 15 -15 14 0L14 23L5 17L-1 28L-4 18L-12 23Z", jacket, 4)
                oval("Joint", 0, 0, 22, 21, jacket)
                line("Scars", "M-5 38L6 33M-2 32L2 39", 2.2, "#397169")
                group(id + "-hand", "Clutch", 0, 50, 43, 38) {
                    path(
                        "Fingers",
                        "M-8 -3Q-15 3 -16 13L-15 23Q-14 29 -10 26L-9 15L-6 13L-5 31Q-3 38 2 33L3 15L6 17L7 29Q10 35 14 30L14 13L10 7Q24 13 24 5Q24 1 15 -2L7 -5Z",
                        flesh, 4)
                    if near { line("Knuckles", "M-9 6L-6 4M0 5L3 4", 2.4, "#CEF7A9") }
                }
            }
        }
    }

    private func zombieHead() {
        group("z-head", "Moss · expression", 7, -133, 138, 122) {
            let skull = "M-52 19C-85 -33 -42 -74 5 -62Q52 -65 61 -24Q68 0 54 25L50 40Q16 63 -23 47Q-46 43 -52 19Z"
            path("Skull", skull, mint, 5.5)
            path("Shade", "M-53 -27Q-53 24 4 27L-1 44L-28 43Q-61 38 -53 -27Z", "#52AD84")
            path(
                "Hair",
                "M-57 14Q-78 -1 -67 -21L-80 -20L-66 -34L-77 -41L-57 -43Q-62 -61 -46 -65L-42 -57L-32 -73L-15 -57L-25 -40L-31 -45L-36 -26L-41 -30L-44 -6Z",
                "#234554", 4.7)
            line("Cowlick", "M-4 -60Q-3 -80 -20 -81M-3 -61Q7 -78 14 -75", 4)
            line("Highlight", "M12 -54Q31 -54 42 -42", 5, "#C7F7A1")
            oval("Ear", -49, 13, 30, 31, "#75C88C", 4, angle: -24)
            line("Ear fold", "M-55 13Q-52 5 -45 15", 3.4, "#36746D")
            path("Temple patch", "M-30 -33Q-22 -52 7 -48L-3 -31Z", "#72C28A")
            line("Stitches", "M-30 -32L3 -45M-23 -40L-19 -31M-14 -44L-10 -35M-5 -48L-2 -39", 3.1, "#32575F")
            for (i, x, y, d) in [("a", -29.0, 20.0, 5.0), ("b", -22, 25, 8), ("c", 52, -25, 5), ("d", -31, 30, 3)]
            {
                oval("Freckle " + i, x, y, d, d, "#398778")
            }
            path(
                "Jaw", "M-21 24Q-17 20 -11 23Q25 32 50 15L53 26L50 48Q46 59 28 58L3 58Q-13 56 -15 43Z", "#6DBD89",
                4.5)
            path("Mouth", "M-12 29Q12 35 47 21Q50 47 28 48L7 48Q-6 47 -12 29Z", "#401F42", 3.4)
            path("Tongue", "M1 42Q13 33 25 44Q10 50 1 42", "#F47182")
            path(
                "Fangs", "M-7 30L4 31L3 40L-4 39Z M23 28L32 26L31 35L23 36Z M33 47L33 40L39 39L40 44Z", "#FFF8CB",
                2.1)
            line("Chin", "M12 53L24 53", 2.5, "#B6EB99")
            for (side, x, y, w) in [("left", -7.0, -3.0, 45.0), ("right", 39.0, -7.0, 34.0)] {
                oval("Socket", x - 2, y + 3, w + 9, w + 6, "#3A7668")
                group("z-eye-" + side, "Wild eyes", x, y, w, w) {
                    oval("Eye", 0, 0, w, w, "#FFF5A9", 4.5)
                    oval("Iris", 6, 0, 14, 18, "#FF9750")
                    oval("Pupil", 7, -1, 8, 12, ink)
                    oval("Gleam", 5, -5, 3.8, 4.5, "#FFFFFF")
                }
                line("Dizzy", "M\(x-8) \(y-8)L\(x+8) \(y+8)M\(x-8) \(y+8)L\(x+8) \(y-8)", 5.5, id: "z-x-" + side)
            }
            path("Nose", "M14 19L18 10L22 17L27 12L30 18Z", "#284956")
            line("Crow's feet", "M-30 6L-37 9M-28 11L-33 15", 2.7, "#397066")
        }
    }
}
#endif

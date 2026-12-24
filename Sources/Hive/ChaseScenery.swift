#if os(macOS)
import CoreGraphics
import Foundation

/// A twilight lane drawn in world coordinates. Each depth moves as a single
/// parent, keeping the illustrated details editable and the timeline short.
enum ChaseScenery {
    static func draw(_ board: inout Artboard) {
        let art = Artwork()
        art.sky()
        art.manor()
        art.valley()
        art.churchyard()
        art.lane()
        board.layers += art.layers
        board.clips[0].tracks += art.tracks
    }

    private final class Artwork {
        typealias Stamp = (x: Double, y: Double, scale: Double, degrees: Double)

        var layers: [Layer] = []
        var tracks: [Track] = []
        private var parent: ID?
        private var offset = CGPoint.zero

        private func plane(_ id: String, _ name: String, at depth: Double) {
            let width = 960 + ceil(Chase.camera(192) * depth)
            let center = width / 2
            let key = "bg-" + id
            parent = key
            offset = CGPoint(x: center, y: 270)
            layers.append(
                Layer(id: key, name: name, type: .group, x: center, y: 270, width: width, height: 540))
            let keys = [0, 108, 114, 120, 126, 130, 192].map { frame in
                Keyframe(
                    id: "\(key)-\(frame)", frame: frame, value: center - Chase.camera(frame) * depth,
                    easing: .linear)
            }
            tracks.append(Track(id: key + "-pan", layerId: key, prop: .x, keys: keys))
        }

        private func wash(_ pairs: (Double, String)...) -> PaintGradient {
            PaintGradient(stops: pairs.map { .init(offset: $0.0, color: $0.1) })
        }

        private func shape(
            _ id: String, _ name: String, _ shape: CGPath, _ fill: String, _ gradient: PaintGradient? = nil,
            stroke: String = "none", weight: Double = 0
        ) {
            let bounds = shape.boundingBoxOfPath
            let x = bounds.midX.rounded(), y = bounds.midY.rounded()
            var translation = CGAffineTransform(translationX: -x, y: -y)
            guard let d = shape.copy(using: &translation) else { return }
            layers.append(
                Layer(
                    id: "bg-" + id, name: name, type: .path, parentId: parent, x: x - offset.x, y: y - offset.y,
                    width: max(1, ceil(bounds.width)), height: max(1, ceil(bounds.height)), fill: fill,
                    gradient: gradient, stroke: stroke, strokeWidth: weight, d: SVGPath.serialize(d, compact: true)
                ))
        }

        private func path(
            _ id: String, _ name: String, _ d: String, _ fill: String, _ gradient: PaintGradient? = nil
        ) {
            shape(id, name, SVGPath.parse(d), fill, gradient)
        }

        private func repeatPath(_ d: String, _ stamps: [Stamp]) -> CGPath {
            let original = SVGPath.parse(d)
            let combined = CGMutablePath()
            for (x, y, size, degrees) in stamps {
                let t = CGAffineTransform(translationX: x, y: y)
                    .rotated(by: degrees * .pi / 180).scaledBy(x: size, y: abs(size))
                // Snap these distant silhouettes to whole world units. Carrying
                // subpixel rotation noise on every copy inflated the archive.
                original.applyWithBlock { element in
                    let e = element.pointee
                    func point(_ index: Int) -> CGPoint {
                        let p = e.points[index].applying(t)
                        return CGPoint(x: p.x.rounded(), y: p.y.rounded())
                    }
                    switch e.type {
                    case .moveToPoint: combined.move(to: point(0))
                    case .addLineToPoint: combined.addLine(to: point(0))
                    case .addQuadCurveToPoint: combined.addQuadCurve(to: point(1), control: point(0))
                    case .addCurveToPoint: combined.addCurve(to: point(2), control1: point(0), control2: point(1))
                    case .closeSubpath: combined.closeSubpath()
                    @unknown default: break
                    }
                }
            }
            return combined
        }

        private func spots(_ id: String, _ color: String, _ points: [(Int, Int, Int)]) {
            let dots = CGMutablePath()
            for (x, y, r) in points {
                dots.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
            shape(id, id.capitalized, dots, color)
        }

        func sky() {
            layers.append(
                Layer(
                    id: "bg-sky", name: "Blue hour", type: .rect, x: 480, y: 270, width: 960, height: 540,
                    fill: "#FCB6B0",
                    gradient: wash(
                        (0, "#484483"), (0.16, "#8770AF"), (0.32, "#D593BA"), (0.48, "#FFB7AB"),
                        (0.63, "#FFD1AD"), (1, "#F9A9B6"))))
            plane("nightfall", "Moonrise", at: 0.018)
            let star = "M0 -9Q1 -1 6 0Q1 1 0 9Q-1 1 -6 0Q-1 -1 0 -9Z"
            shape(
                "stars", "Starlight",
                repeatPath(
                    star,
                    [
                        (71, 39, 0.7, 0), (252, 78, 0.54, 0), (356, 31, 0.98, 0), (449, 112, 0.55, 0),
                        (552, 63, 0.68, 0), (662, 29, 0.46, 0), (916, 75, 0.9, 0), (957, 29, 0.39, 0),
                    ]), "#FFE4BC")
            spots(
                "constellations", "#FFF3DFBC",
                [
                    (24, 80, 1), (94, 60, 1), (143, 21, 2), (164, 51, 1), (218, 49, 1), (286, 27, 1),
                    (275, 94, 1), (301, 44, 2), (339, 63, 1), (388, 22, 1), (397, 96, 1), (436, 52, 2),
                    (477, 28, 1), (499, 69, 1), (542, 128, 1), (600, 39, 1), (631, 18, 2), (696, 56, 1),
                    (723, 37, 1), (894, 26, 2), (941, 127, 1), (967, 81, 1), (914, 99, 1),
                ])
            let glow = PaintGradient(
                type: .radial,
                stops: [
                    .init(offset: 0, color: "#FFE6AF96"), .init(offset: 0.46, color: "#FFD59754"),
                    .init(offset: 1, color: "#FFDF9B00"),
                ], y1: 0.5, x2: 1, y2: 0.5)
            for (id, diameter, color, light) in [
                ("Halo", 316.0, "#FFF1AB", glow as PaintGradient?),
                ("Moonglow", 143, "#FFE0A628", nil),
                ("Moon", 119, "#FFF3C1", wash((0, "#FFFADB"), (1, "#FFE3A2"))),
            ] {
                layers.append(
                    Layer(
                        id: "bg-" + id.lowercased(), name: id, type: .ellipse, parentId: parent,
                        x: 809 - offset.x, y: 95 - offset.y, width: diameter, height: diameter,
                        fill: color, gradient: light))
            }
            spots(
                "craters", "#ECB48157", [(842, 74, 10), (829, 60, 4), (848, 90, 3), (785, 120, 6), (797, 129, 3)])
            path(
                "cloud", "Pearl vapour",
                """
                M-36 116C42 113 29 93 76 99Q88 73 129 86C162 86 169 102 208 106Q170 114 -36 116Z
                M213 61Q246 59 276 47Q301 36 322 51C346 55 361 52 391 55Q334 58 213 61Z
                M390 164C474 158 462 137 511 144Q556 115 604 141Q646 137 681 151Q555 150 390 164Z
                M699 127Q760 124 778 113Q807 105 824 115Q833 112 867 112L916 116Q852 120 699 127Z
                M839 60Q882 59 906 50Q923 36 973 45L1020 46V53Z
                """, "#FFDBDB59")
            path(
                "ribbons", "Wind ribbons",
                """
                M0 129Q76 118 152 121Q103 126 0 129Z
                M283 123Q343 112 420 112Q372 118 283 123Z
                M420 74Q441 69 493 71L539 70Q494 75 420 74Z
                M535 162Q570 157 633 159Q597 163 535 162Z
                M821 152Q846 140 939 139L1010 133L1010 141Q887 143 821 152Z
                """, "#FFEBCD88")
            let bat = """
                M-3 0Q-13 -13 -29 -9Q-21 -7 -22 2Q-10 -1 -10 7Q-2 5 0 12Q3 5 11 7
                Q11 -1 22 2Q21 -7 30 -9Q13 -13 4 0L3 -5L0 -2L-3 -5Z
                """
            shape(
                "bats", "Night flight",
                repeatPath(
                    bat,
                    [
                        (640, 97, 0.65, 12), (690, 74, 0.4, -18), (740, 84, 0.53, -12), (207, 92, 0.35, -16),
                        (226, 78, 0.24, 20),
                    ]), "#51467A")
        }

        func manor() {
            plane("ridge", "The crooked manor", at: 0.056)
            offset.x += 29
            path(
                "far-hills", "Peach haze",
                """
                M-10 189Q94 186 166 229T384 263Q490 231 574 264T795 251Q943 172 1137 222V431H-10Z
                """, "#CE8EAF", wash((0, "#CE8EAF"), (0.55, "#FFBCAE"), (1, "#FFDBC1")))
            let spire = "M-8 0Q-12 -23 -6 -44L-4 -39Q-2 -55 0 -58Q7 -36 3 -20L8 -27Q11 -6 7 0Z"
            shape(
                "cypress", "Distant cypresses",
                repeatPath(
                    spire,
                    [
                        (48, 206, 0.85, -9), (71, 207, 1.09, 7), (230, 227, 1.22, -7), (247, 234, 0.8, -4),
                        (868, 237, 0.88, -6), (892, 231, 1.26, 6), (912, 233, 0.82, 2), (981, 218, 1.17, -1),
                        (1008, 219, 1.58, 8), (1024, 216, 0.87, 5),
                    ]), "#AF759F")
            path(
                "mansion", "House on the hill",
                """
                M86 213L92 161L85 157L102 128L112 141L118 99L149 94L151 142L177 141L189 120L209 150
                L203 159L208 220Z
                M163 147L159 104L172 102L174 147Z
                """, "#75558A", wash((0, "#654F85"), (1, "#A96990")))
            path(
                "gables", "Bent eaves",
                """
                M77 162Q95 149 100 119Q105 144 122 161Q101 158 77 162Z
                M102 112Q127 90 130 54Q135 84 157 103Q127 100 102 112Z
                M151 156L140 137L173 134L187 113Q197 137 216 152L195 150Z
                M126 67L129 43L131 67ZM152 105L151 99L174 96L176 103Z
                M114 113L121 110L119 201L108 208Z
                M150 156L155 208H174L169 155Z
                """, "#59467A")
            path(
                "attic", "Gable lights",
                """
                M93 178L94 170Q97 165 100 170L99 178ZM105 178L106 169H110V178Z
                M126 131V117Q129 109 133 116V130ZM139 128V115Q142 107 145 114V127Z
                M129 163L130 146L144 145L145 163Z
                M182 175V164Q185 159 189 163V175ZM194 175V164Q197 159 200 163V175Z
                M133 201V189Q138 179 143 189L144 202Z
                """, "#FFDF8B")
            shape(
                "mullions", "Window panes",
                SVGPath.parse(
                    """
                    M125 123L148 120M137 144L138 166M129 154L147 153M181 169H202M91 173H111
                    """), "none", stroke: "#765288", weight: 1.6)
            path(
                "bank", "Orchard ridge",
                """
                M-10 233C30 208 87 188 143 197C206 195 247 222 325 263Q455 333 630 286
                C794 281 857 184 1140 209V415H-10Z
                """, "#A46C9A", wash((0, "#A46C9A"), (0.65, "#DB91A6"), (1, "#FFD4AD")))
            path(
                "mist", "River of mist",
                """
                M-20 263Q78 222 179 240Q214 220 254 237C329 226 365 250 401 270Q281 250 -20 263Z
                M415 305Q615 271 676 276C777 243 796 266 869 258Q902 238 980 258Q1054 242 1120 255L1120 266
                Q880 275 697 299Z
                """, "#FFDCBB4F")
        }

        func valley() {
            plane("downs", "Velvet hills", at: 0.19)
            path(
                "hills", "Rolling hills",
                """
                M-15 267C83 212 194 265 338 290C475 320 527 263 655 275
                C804 296 862 348 1014 267Q1144 215 1266 242V417H-15Z
                """, "#AE78A6", wash((0, "#A26CA0"), (0.51, "#D98FB0"), (1, "#FBBBA6")))
            let shrub = """
                M-46 0Q-40 -8 -35 -8Q-39 -26 -17 -20C-12 -39 13 -40 16 -17Q32 -22 31 -9Q44 -10 48 0Z
                """
            shape(
                "hedges", "Far hedgerow",
                repeatPath(
                    shrub,
                    [
                        (87, 261, 0.76, 0), (117, 263, 0.6, 0), (246, 283, 0.42, 4), (557, 287, 0.5, -3),
                        (615, 284, 0.65, 0), (656, 287, 0.4, 2), (776, 315, 0.66, 0), (1122, 255, 0.7, -2),
                    ]), "#A76E9E")
            path(
                "fog", "Rose fog",
                """
                M-10 290Q70 297 153 283C199 264 272 286 327 299Q461 327 590 301
                C729 273 747 306 866 315Q985 318 1057 283Q1182 262 1270 268V390H-10Z
                """, "#F3AFAF", wash((0, "#FFCCAA90"), (1, "#FAB6BD00")))
            plane("grove", "Crooked grove", at: 0.41)
            let tree = """
                M-62 0Q-28 -8 -19 -47L-12 -100L-50 -134L-53 -148L-84 -154L-102 -179
                Q-87 -163 -81 -162L-54 -157L-60 -186Q-49 -168 -42 -141L-11 -126L-18 -185
                L-31 -197L-38 -225L-25 -201L-14 -195L-5 -215L-8 -250L2 -216L-5 -184
                L6 -139L34 -157L48 -181L39 -217L55 -185L84 -221Q65 -183 48 -156
                L81 -159L105 -186L87 -154L41 -143L6 -118L12 -83L43 -101L65 -131L55 -106
                L89 -116L51 -96L22 -68Q17 -13 55 0Z
                """
            let trees: [Stamp] = [
                (-26, 338, 1.2, -4), (486, 341, -0.43, 9), (1070, 343, -0.78, -5),
                (1262, 323, 0.51, 7), (1513, 340, -1.17, 4),
            ]
            shape(
                "trees", "Windblown branches", repeatPath(tree, trees), "#75528A",
                wash((0, "#5C5089"), (0.65, "#A0709B"), (1, "#AD77AB")))
            shape(
                "bark", "Bark and knots",
                repeatPath(
                    """
                    M-14 -29Q2 -56 -4 -110Q10 -60 -14 -29Z
                    M1 -126L-13 -179L-4 -156ZM9 -127L37 -149L28 -138Z
                    """, trees), "#5A448260")
            path(
                "embankment", "Periwinkle bank",
                """
                M-15 312Q89 297 162 319Q254 343 330 335Q437 312 498 312Q639 309 709 336
                Q784 360 908 315Q963 295 1037 310Q1118 334 1211 303Q1309 283 1425 310Q1547 315 1612 297V425H-15Z
                """, "#956EAA", wash((0, "#976BA8"), (0.7, "#BE8AB3"), (1, "#D9A1BA")))
            shape(
                "bushes", "Wild thickets",
                repeatPath(
                    shrub,
                    [
                        (26, 319, 1.38, 0), (88, 317, 0.85, 0), (113, 325, 0.97, 6), (202, 337, 0.64, 5),
                        (367, 334, 0.57, -6), (401, 328, 0.7, -3), (527, 320, 0.85, 0), (554, 320, 0.52, 0),
                        (789, 348, 0.94, 0), (906, 324, 0.8, -4), (944, 313, 1.03, 0), (1026, 323, 0.84, 3),
                        (1058, 330, 0.69, 2), (1205, 318, 0.94, 0), (1342, 308, 0.81, 2), (1368, 313, 0.74, 0),
                        (1453, 322, 1.5, 2), (1530, 320, 1.09, -2),
                    ]), "#946BA7")
            path(
                "tendrils", "Drifting ground mist",
                """
                M-15 352Q46 330 113 344Q159 322 236 335Q308 331 379 344
                Q478 338 536 323Q587 316 693 338Q802 371 889 338Q1001 309 1078 344
                Q1159 349 1200 333Q1265 305 1330 330Q1402 345 1581 332V377H-15Z
                """, "#F3BCBE", wash((0, "#FFB8BC72"), (1, "#F7C6BD00")))
        }

        func churchyard() {
            plane("chapel", "Churchyard", at: 0.66)
            let markers: [Stamp] = [
                (120, 380, 0.96, -13), (475, 380, 0.82, 8), (812, 376, 1.06, -6),
                (1114, 376, 0.78, 10), (1354, 386, 0.89, -12), (1515, 380, 1.12, 12), (1806, 376, 0.92, -8),
            ]
            shape(
                "gravestones", "Old sandstone",
                repeatPath(
                    """
                    M-25 0V-10H-21V-46C-21 -75 21 -75 21 -46V-11H25V0Z
                    """, markers), "#756099")
            shape(
                "rims", "Sandstone rims",
                repeatPath(
                    """
                    M-20 -12V-46C-20 -71 13 -74 19 -52C12 -65 -14 -65 -14 -43V-12Z
                    """, markers), "#B292BE")
            shape(
                "stone-carving", "Weathered carvings",
                repeatPath(
                    """
                    M-3 -50H3V-44H9V-39H3V-28H-3V-39H-9V-44H-3ZM-11 -20H12V-18H-11Z
                    """, markers), "#594E83")
            shape(
                "crosses", "Leaning crosses",
                repeatPath(
                    """
                    M-13 0V-8H-6V-40H-19V-51H-6V-64H6V-51H19V-40H6V-8H13V0Z
                    """,
                    [
                        (46, 375, 0.72, 8), (374, 373, 0.73, -8), (852, 376, 0.73, 12),
                        (1018, 374, 0.96, -9), (1443, 373, 0.64, -16), (1864, 379, 1.1, 11),
                    ]), "#80669F")
            path(
                "meadow", "Heather",
                """
                M-16 361Q146 382 268 364T527 368Q644 350 805 363T1049 360
                Q1125 353 1233 367T1487 365Q1592 381 1718 359T1951 368V410H-16Z
                """, "#6D548D", wash((0, "#7E6099"), (1, "#554B80")))
            let grass = """
                M-33 4Q-39 -9 -46 -10Q-30 -12 -22 -5Q-20 -16 -26 -23Q-12 -19 -7 -5
                Q-4 -26 8 -32Q3 -17 7 -8Q17 -20 31 -16Q19 -11 17 -3Q23 -6 38 -4L25 5Z
                """
            var blades = [Stamp](), lavender = [Stamp]()
            for i in 0..<27 {
                let x = 14.0 + Double(i * 76 + (i * 17) % 29)
                blades.append((x, 388, i % 3 == 0 ? 1.02 : -0.57, 0))
                if i % 3 != 0 { lavender.append((x + 36, 392, i % 4 == 0 ? -0.72 : 0.4, 0)) }
            }
            shape("tufts", "Grass tufts", repeatPath(grass, blades), "#66538A")
            shape("lavender", "Lavender", repeatPath(grass, lavender), "#AF83B8")
            spots(
                "fireflies", "#FFEBA1",
                [
                    (51, 339, 2), (79, 325, 1), (174, 361, 2), (544, 328, 2), (522, 343, 1),
                    (691, 350, 1), (746, 343, 2), (927, 340, 2), (979, 321, 1), (1079, 333, 2),
                    (1146, 354, 1), (1405, 330, 2), (1427, 316, 1), (1582, 341, 2), (1610, 350, 1),
                    (1834, 308, 2), (1870, 325, 1),
                ])
        }

        func lane() {
            plane("ground", "Cobblestone lane", at: 1)
            path(
                "path", "Dusty flagstones", "M-18 392H2420V550H-18Z", "#C4A1CE",
                wash((0, "#CDAED8"), (0.31, "#E2B9D4"), (0.73, "#B194CA"), (1, "#8C77B8")))
            path("lip", "Back edge", "M-18 392H2420V397H-18Z", "#AF89B8")
            // Short, shallow seams leave the silhouettes clear along the run line.
            let joins = CGMutablePath(), glints = CGMutablePath()
            let widths = [142, 88, 127, 151, 104, 94, 122]
            for row in 0..<3 {
                let y = [407, 454, 483][row]
                var x = [-39, -108, -4][row], block = 2 * row
                while x < 2410 {
                    let w = widths[block % widths.count] + row * 13
                    let y = y + (block * 5) % 8
                    let d: String
                    switch block % 4 {
                    case 0:
                        d = "M\(x) \(y)l22 -1l13 -6l-7 6h\(w - 69)l13 3h\(-w + 54)Z"
                    case 1:
                        d = "M\(x) \(y)l-16 -12l23 10h\(w - 33)l13 2l\(-w + 36) 2l-12 3Z"
                    case 2:
                        d = "M\(x + 12) \(y)l16 -2h\(w - 76)l9 3h\(-w + 71)Z"
                    default:
                        d = "M\(x) \(y)l10 -3l10 -8l-4 8h\(w - 47)l19 3h\(-w + 30)l-13 7l6 -7Z"
                    }
                    joins.addPath(SVGPath.parse(d))
                    if block % 3 != 0 {
                        glints.addPath(SVGPath.parse("M\(x + 4) \(y + 4)l15 -1h\(w / 3)l-7 2h\(-w / 3)Z"))
                    }
                    x += w
                    block += 1
                }
            }
            shape("seams", "Weathered seams", joins, "#7159984C")
            shape("glints", "Paving highlights", glints, "#FFE0DB77")
            var cobbles = [Stamp](), dust = [Stamp]()
            for i in 0..<18 {
                let x = Double(i * 141 + (i * 43) % 61)
                let size = [0.65, -0.7, 1.2, 0.85, -0.55][i % 5]
                let y = Double(420 + i * 23 % 62)
                cobbles.append((x, y, size, 0))
                dust.append((x + 64, Double(402 + i * 17 % 76), size, 0))
            }
            shape(
                "stones", "Loose chips",
                repeatPath(
                    """
                    M-10 0L-4 -4L10 -3L14 1L6 3H-9ZM-26 2L-23 -1L-17 1L-20 3Z
                    """, cobbles), "#72549971")
            shape(
                "flecks", "Dust motes",
                repeatPath(
                    """
                    M-25 0L-20 -2H14L19 0L5 1ZM20 -3L26 -5H33L28 -2Z
                    """, dust), "#FFE4D682")

            path(
                "verge", "Near verge",
                """
                M-12 499Q106 510 260 503T551 507Q686 496 815 500T1151 504
                Q1288 493 1433 502T1785 502Q1887 513 2047 503T2420 504V550H-12Z
                """, "#584885", wash((0, "#63518F"), (1, "#423568")))
            let tuft = """
                M-49 8Q-55 -2 -66 -6Q-50 -8 -37 -3Q-39 -16 -51 -22Q-32 -22 -22 -9Q-23 -30 -32 -38
                Q-10 -32 -5 -15Q-3 -29 10 -36Q5 -26 12 -10Q16 -20 33 -25Q22 -15 24 -5
                Q37 -14 54 -10Q43 -5 43 7Z
                """
            var shrubs = [Stamp]()
            let sizes = [0.87, -0.44, -0.65, 0.49, -1.09, 0.49, 0.63]
            for i in 0..<30 {
                shrubs.append((Double(13 + i * 84 + (i * 29) % 41), Double(509 + i % 4), sizes[i % 7], 0))
            }
            shape("grass", "Bluegrass", repeatPath(tuft, shrubs), "#5D4B88")
            let mushrooms: [Stamp] = [
                (127, 526, 0.86, -12), (151, 527, 0.49, 14), (727, 529, -0.74, 10),
                (1080, 526, 0.67, -7), (1102, 526, 0.4, 15), (1511, 525, -0.88, -12),
                (1532, 525, 0.48, 11), (2046, 528, -0.59, -8), (2246, 526, 0.79, 9),
            ]
            shape(
                "stems", "Toadstool stems",
                repeatPath(
                    """
                    M-6 3Q-7 -9 -4 -25L3 -27Q2 -9 7 3Z
                    """, mushrooms), "#E1A6C2", stroke: "#433161", weight: 2)
            shape(
                "caps", "Toadstool caps",
                repeatPath(
                    """
                    M-18 -25Q-14 -40 -2 -41Q11 -43 18 -25C19 -18 -19 -18 -18 -25Z
                    """, mushrooms), "#CB668E", stroke: "#433161", weight: 2)
            shape(
                "spots", "Cream spots",
                repeatPath(
                    """
                    M-10 -32Q-6 -38 -4 -35Q-3 -32 -8 -30Q-11 -29 -10 -32ZM6 -30Q10 -32 11 -28Q11 -25 6 -27Z
                    """, mushrooms), "#FFE7BA")
            let weeds = """
                M-42 5Q-50 -8 -68 -11Q-46 -16 -32 -6Q-35 -21 -52 -28Q-21 -25 -13 -11
                Q-12 -34 4 -41Q-2 -28 5 -17Q12 -29 32 -31Q19 -23 21 -8Q30 -18 53 -17Q40 -12 38 7Z
                """
            var fringe = [Stamp]()
            for i in 0..<27 {
                let x = Double(62 + i * 92 + (i * 43) % 35)
                fringe.append((x, 540, sizes[(i + 2) % 7], 0))
            }
            shape("fringe", "Night grass", repeatPath(weeds, fringe), "#382D60")
            shape(
                "leaves", "Periwinkle tips",
                repeatPath(
                    """
                    M-23 -6Q-41 -22 -44 -21Q-22 -17 -23 -6ZM2 -5Q8 -18 21 -23Q16 -11 2 -5Z
                    """, shrubs), "#9073B3")
        }
    }
}
#endif

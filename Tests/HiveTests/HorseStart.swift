#if os(macOS)
import Foundation
import Testing

@testable import Hive

/// Horse drives this one-shot timeline from its race clock. The four display
/// intervals start at 0, 1, 2 and 3 seconds, including a late join at any time.
enum HorseStart {
    static func board() -> Artboard {
        var layers: [Layer] = []
        var clip = Clip(id: "launch", name: "Launch", fps: 60, duration: 234, loop: .once)

        func add(_ layer: Layer, _ parent: ID? = nil, id: ID? = nil) {
            var item = layer
            item.id = id ?? "piece-\(layers.count)"
            item.parentId = parent
            layers.append(item)
        }

        func track(_ id: ID, _ prop: AnimProp, _ points: [(Int, Double)], _ easing: Easing = .easeOut) {
            let key = id + "." + prop.rawValue
            // Keep the unanimated editing pose aligned with the first frame.
            if let first = points.first, let index = layers.firstIndex(where: { $0.id == id }) {
                layers[index][prop] = first.1
            }
            clip.tracks.append(
                Track(
                    id: key, layerId: id, prop: prop,
                    keys: points.map {
                        Keyframe(id: key + ".\($0.0)", frame: $0.0, value: $0.1, easing: easing)
                    }))
        }

        func show(_ id: ID, from start: Int, until end: Int) {
            var points: [(Int, Double)] = start > 0 ? [(0, 0)] : []
            points.append((start, 1))
            if end < clip.duration { points.append((end, 0)) }
            track(id, .opacity, points, .hold)
        }

        func shade(_ top: String, _ bottom: String) -> PaintGradient {
            PaintGradient(stops: [.init(offset: 0, color: top), .init(offset: 1, color: bottom)])
        }

        func path(
            _ name: String, _ d: String, _ color: String, _ parent: ID? = nil, tint: String? = nil,
            edge: String = "none", weight: Double = 0
        ) {
            var layer = Layer.fromPath(
                SVGPath.parse(d), name: name, fill: color, stroke: edge, weight: weight)
            if let tint { layer.gradient = shade(color, tint) }
            add(layer, parent)
        }

        let ink = "#080B16", gold = "#FFBF25", mint = "#73FFE3"
        // Brushed-metal bevel around an inset black housing.
        path(
            "Bridge", "M134 7H386L405 28L390 68L372 80H148L130 68L115 28Z",
            "#5B657A", tint: "#141927", edge: ink, weight: 5)
        path(
            "Light wells", "M138 13H382L397 30L385 63L369 73H151L135 63L123 30Z",
            "#080A14", tint: "#202433")
        path("Cap", "M138 7H382L390 15L381 11H139L130 15Z", "#E3EDFF")
        path("Lower reflector", "M154 75H366L358 79H162Z", gold)

        for (side, sign) in [("Left", 1.0), ("Right", -1.0)] {
            let mount = "fin-\(side)"
            add(
                Layer(
                    name: "\(side) end plate", type: .group, x: sign > 0 ? 119 : 401,
                    y: 40, width: 94, height: 48, scaleX: sign), id: mount)
            path("Wing", "M-68 -15H-4L10 19H-36Z", ink, mount)
            path("Hazard stripe", "M-61 -11H-49L-25 14H-37ZM-42 -11H-30L-6 14H-18Z", gold, mount)
            path("Registration", "M-97 -11H-70L-67 -8H-87ZM-76 0H-60L-57 3H-70Z", "#FFFFFFD4", mount)

            let thrust = "chevron-\(side)"
            add(
                Layer(
                    name: "\(side) speed marks", type: .group, x: sign > 0 ? 189 : 331,
                    y: 149, width: 94, height: 66, scaleX: sign), id: thrust)
            path("Streaks", "M-86 -10H-52L-45 -2ZM-71 9H-49L-57 16Z", "#FFFFFFBF", thrust)
            path("Outer arrow", "M-61 -24H-44L-24 0L-44 24H-61L-41 0Z", "#FFAC19", thrust, edge: ink, weight: 4)
            path(
                "Inner arrow", "M-38 -29H-19L4 0L-19 29H-38L-15 0Z", "#FFF6A3", thrust, tint: gold, edge: ink,
                weight: 4)
            var moves: [(Int, Double)] = []
            for beat in [0, 60, 120] {
                moves += [(beat, 260 - sign * 88), (beat + 10, 260 - sign * 68), (beat + 52, 260 - sign * 78)]
            }
            moves += [
                (179, 260 - sign * 87), (180, 260 - sign * 136), (192, 260 - sign * 166),
                (220, 260 - sign * 148), (234, 260 - sign * 171),
            ]
            track(thrust, .x, moves)
        }

        // Each lens has its own keyed red filament. At the start signal the
        // entire bank changes together, with a short white reflection.
        for index in 0..<3 {
            let id = "lamp-\(index)"
            add(
                Layer(
                    name: "Lamp \(index + 1)", type: .group, x: 260 + Double(index - 1) * 76, y: 43, width: 62,
                    height: 62), id: id)
            func disc(
                _ name: String, _ diameter: Double, _ top: String, _ bottom: String, edge: String, key: ID? = nil
            ) {
                add(
                    Layer(
                        name: name, type: .ellipse, width: diameter, height: diameter, fill: top,
                        gradient: shade(top, bottom), stroke: edge, strokeWidth: 2), id, id: key)
            }
            disc("Bezel", 57, "#121623", "#69768A", edge: "#050710")
            disc("Lens", 47, "#302C38", "#121622", edge: "#080914")
            disc("Stop", 47, "#FF7051", "#DE1025", edge: "#FFB38A", key: id + "-red")
            show(id + "-red", from: index * 60, until: 180)
            disc("Launch", 47, "#BDFFF1", "#00D79F", edge: "#B1FFF5", key: id + "-green")
            show(id + "-green", from: 180, until: clip.duration)
            path("Reflected sky", "M-18 -7Q0 -30 18 -7Q0 -17 -18 -7Z", "#FFFFFF9C", id)
            path("Lens seam", "M-16 10Q0 26 16 10Q0 31 -16 10Z", "#08091855", id)
            var halo = Layer(name: "Ignition", type: .ellipse, width: 78, height: 78, fill: "#FFFFFF")
            halo.gradient = PaintGradient(
                type: .radial,
                stops: [
                    .init(offset: 0, color: "#FFFFFFE0"), .init(offset: 0.43, color: "#FFF1A770"),
                    .init(offset: 1, color: "#FFF7A100"),
                ], x1: 0.5, y1: 0.5, x2: 1, y2: 0.5)
            add(halo, id, id: id + "-glint")
            let on = index * 60
            var gleam: [(Int, Double)] = on > 0 ? [(0, 0), (on - 1, 0)] : []
            gleam += [(on, 1), (on + 13, 0), (179, 0), (180, 1), (197, 0)]
            track(id + "-glint", .opacity, gleam)
        }

        // Original cut-corner glyphs. Their outlines stay sharp offline
        // without relying on an installed typeface or web font loading.
        let glyphs = [
            "M-39 -40L-24 -55H25L39 -41V-10L29 0L39 10V41L25 55H-25L-39 41V20H-11V31H11V11H-13V-11H11V-31H-11V-20H-39Z",
            "M-39 -39L-23 -55H25L39 -41V-4L-11 23V31H39V55H-39V10L11 -17V-31H-11V-19H-39Z",
            "M-29 -38L-5 -55H18V31H33V55H-35V31H-12V-15L-29 -6Z",
            """
            M-112 -39L-96 -55H-50L-36 -41V-19H-62V-31H-84V31H-62V10H-74V-11H-36V41L-50 55H-98L-112 41Z
            M-22 -40L-7 -55H41L55 -41V41L41 55H-8L-22 41Z
            M6 -31V31H27V-31Z
            M70 -55H103L98 18H75ZM73 28H100V55H73Z
            """,
        ]
        for (i, d) in glyphs.enumerated() {
            let id = "beat-\(i)"
            let launch = i == 3
            let name = launch ? "GO!" : String(3 - i)
            let start = i * 60
            add(
                Layer(name: name, type: .group, x: 260, y: 149, width: launch ? 218 : 82, height: 110, skewX: -10),
                id: id)
            show(id, from: start, until: launch ? clip.duration : start + 60)
            let shape = SVGPath.parse(d)
            var shadow = Layer.fromPath(shape, name: "Depth", fill: ink, stroke: ink, weight: 10)
            shadow.y += 5
            shadow.evenOdd = true
            add(shadow, id)
            var face = Layer.fromPath(shape, name: "Face", fill: "#FFFFFF", stroke: ink, weight: 3)
            face.gradient = shade(launch ? "#DFFFF7" : "#FFFFFF", launch ? mint : "#E6ECFF")
            face.evenOdd = true
            add(face, id)
            let punch: [(Int, Double)] = [
                (start, 0.79), (start + 5, 1.06), (start + 11, 1), (start + 43, 1),
                (start + (launch ? 54 : 59), 0.93),
            ]
            for axis in [AnimProp.scaleX, .scaleY] { track(id, axis, punch) }
        }
        return Artboard(
            id: "horse-start", name: "Starting lights", width: 520, height: 228, background: "none",
            layers: layers, clips: [clip])
    }
}

@Test func horseStartingGridTiming() throws {
    let board = HorseStart.board()
    try Project(boards: [board]).validate()
    let clip = board.clips[0]
    var pose = board.layers
    var engine = AnimationEngine(layers: pose, clip: clip)
    for frame in [0, 59, 60, 119, 120, 179, 180, 233] {
        engine.apply(frame: Double(frame), to: &pose)
        let beat = frame / 60
        let visible = pose.filter { $0.opacity > 0 && $0.id.hasPrefix("beat-") }
        #expect(visible.map(\.id) == ["beat-\(beat)"])
        let lit = pose.filter { $0.opacity > 0 && $0.id.hasSuffix("-red") }
        #expect(lit.count == (beat == 3 ? 0 : beat + 1))
        let green = pose.filter { $0.opacity > 0 && $0.id.hasSuffix("-green") }
        #expect(green.count == (beat == 3 ? 3 : 0))
    }
}
#endif

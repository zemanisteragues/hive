#if os(macOS)
import CoreGraphics
import Foundation

/// Midnight Sprint. Each joint, shape and drawing is editable. All movement is
/// compiled to ordinary tracks, so the player has no special handling for this scene.
final class Chase {
    var board = Artboard(
        id: "midnight", name: "Midnight Sprint", width: 960, height: 540, background: "#A889BE",
        clips: [Clip(id: "sprint", name: "The chase", fps: 30, duration: 192)])
    let ink = "#231C41", paper = "#FFF5DB", mint = "#8ADC9A", ochre = "#FFBD32"
    private var parent: ID?
    private var sequence = 0

    static func camera(_ frame: Int) -> Double {
        let t = Double(min(22, max(0, frame - 108)))
        return 12 * Double(min(108, frame)) + 12 * t - 6 * t * t / 22
    }

    static func project() -> Project {
        let art = Chase()
        ChaseScenery.draw(&art.board)
        art.shadows()
        art.drawZombie()
        art.pumpkin()
        art.drawRunner()
        art.effects()
        art.animate()
        return Project(name: "Midnight Sprint", boards: [art.board])
    }

    private func put(_ layer: Layer) {
        var layer = layer
        if layer.id.isEmpty {
            layer.id = "v\(sequence)"
            sequence += 1
        }
        layer.parentId = parent
        board.layers.append(layer)
    }

    func group(
        _ id: ID, _ label: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ body: () -> Void
    ) {
        put(Layer(id: id, name: label, type: .group, x: x, y: y, width: width, height: height))
        let outer = parent
        parent = id
        body()
        parent = outer
    }

    func path(
        _ label: String, _ d: String, _ fill: String, _ stroke: Double = 0, _ color: String? = nil, id: ID = ""
    ) {
        var layer = Layer.fromPath(
            SVGPath.parse(d), name: label, fill: fill,
            stroke: stroke == 0 ? "none" : color ?? ink, weight: stroke)
        layer.id = id
        put(layer)
    }

    func line(_ label: String, _ d: String, _ weight: Double, _ color: String? = nil, id: ID = "") {
        path(label, d, "none", weight, color, id: id)
    }

    func oval(
        _ name: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ fill: String,
        _ edge: Double = 0, angle: Double = 0, id: ID = ""
    ) {
        put(
            Layer(
                id: id, name: name, type: .ellipse, x: x, y: y, width: width, height: height,
                rotation: angle, fill: fill, stroke: edge > 0 ? ink : "none", strokeWidth: edge))
    }

    func star(
        _ id: String, _ x: Double, _ y: Double, _ radius: Double, _ color: String, points: Int = 4,
        edge: Double = 0
    ) {
        put(
            Layer(
                id: id, name: "Spark", type: .star, x: x, y: y, width: 2 * radius, height: 2 * radius,
                fill: color, stroke: edge > 0 ? ink : "none", strokeWidth: edge, sides: points,
                innerRadius: points == 4 ? 0.29 : 0.53))
    }

    typealias Points = [(Int, Double)]
    func track(_ id: ID, _ prop: AnimProp, _ values: Points, easing: Easing = .easeInOut) {
        guard let i = board.layers.firstIndex(where: { $0.id == id }), let first = values.first else {
            preconditionFailure("Missing chase part \(id)")
        }
        board.layers[i][prop] = first.1
        let name = id + "-" + prop.rawValue
        let keys = values.enumerated().map { index, sample in
            Keyframe(
                id: name + "-\(index)", frame: sample.0, value: (sample.1 * 100).rounded() / 100, easing: easing)
        }
        board.clips[0].tracks.append(Track(id: name, layerId: id, prop: prop, keys: keys))
    }
}
#endif

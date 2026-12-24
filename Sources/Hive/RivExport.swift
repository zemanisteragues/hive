#if os(macOS)
import CoreGraphics
import Foundation

extension RivCodec {
    static func encode(_ project: Project) throws -> (data: Data, warnings: [String]) {
        try project.validate()
        var encoder = RivExport()
        for board in project.boards {
            try encoder.write(board)
        }
        return (encoder.writer.data, encoder.warnings.sorted())
    }
}

private struct RivExport {
    var writer = RivWriter()
    var warnings = Set<String>()
    private var slot = 0
    private var transforms: [ID: Int] = [:]
    private var shapes: [ID: Int] = [:]
    private var paths: [ID: Int] = [:]
    private var strokes: [ID: Int] = [:]
    private var curves: [Easing: Int] = [:]

    @discardableResult
    private mutating func component(
        _ kind: RivKind, parent: Int, _ values: [RivField: Double] = [:], name: String = ""
    ) throws -> Int {
        var record = RivObject(kind, values, name: name)
        if parent != 0 { record.numbers[.parent] = Double(parent) }
        try writer.write(record)
        slot += 1
        return slot
    }

    mutating func write(_ board: Artboard) throws {
        if board.game != nil { warnings.insert("Runner rules and gameplay are omitted. Use web export to play.") }
        slot = 0
        transforms.removeAll()
        shapes.removeAll()
        paths.removeAll()
        strokes.removeAll()
        curves.removeAll()
        let scene = Scene(board.layers, board: board)
        if board.layers.contains(where: { $0.mesh != nil || $0.layout != nil || $0.layoutItem != nil }) {
            warnings.insert("Mesh deformation and layouts are baked into the static pose.")
        }
        if board.layers.contains(where: { $0.script != nil }) {
            warnings.insert("Layer scripts are omitted.")
        }

        // Rive draws in reverse object order. Allocate all layer IDs first so
        // even a child drawn above a parent can reference its later slot.
        var order = [Layer]()
        func visit(_ parent: ID?) {
            for i in scene.children[parent] ?? [] {
                let layer = scene.layers[i]
                order.append(layer)
                visit(layer.id)
            }
        }
        visit(nil)
        order.reverse()
        var next = 1
        for layer in order {
            transforms[layer.id] = next
            if layer.pivotX != 0 || layer.pivotY != 0 { next += 1 }
            shapes[layer.id] = next
            next += 1
        }
        let machine = RivMachine.encode(board, targets: transforms, warnings: &warnings)
        var header = RivObject(
            .artboard, [.boardWidth: board.width, .boardHeight: board.height, .clip: 1], name: board.name)
        if !machine.isEmpty { header.numbers[.defaultMachine] = 0 }
        try writer.write(header)
        for layer in order { try writeTransform(layer, scene: scene) }
        if board.background != "none" {
            let paint = try component(.fill, parent: 0)
            try component(.color, parent: paint, [.color: RivCodec.argb(board.background)])
        }
        for layer in order {
            if let shape = shapes[layer.id], let kind = layer.rivGeometry {
                try geometry(kind, layer: layer, parent: shape)
                try paint(layer, parent: shape)
            }
        }
        for clip in board.clips {
            for track in clip.tracks {
                for key in track.keys where curves[key.easing] == nil {
                    guard let (x1, y1, x2, y2) = key.easing.rivCurve else { continue }
                    curves[key.easing] = try component(.ease, parent: 0, [.x1: x1, .y1: y1, .x2: x2, .y2: y2])
                }
            }
        }
        for clip in board.clips { try timeline(clip, scene: scene) }
        for record in machine { try writer.write(record) }
    }

    private mutating func writeTransform(_ layer: Layer, scene: Scene) throws {
        let kind: RivKind = layer.rivGeometry == nil ? .node : .shape
        if layer.type == .text || layer.type == .image {
            warnings.insert("Text and image layers export as empty transform groups.")
        }
        if layer.constraint != nil || layer.type == .bone {
            warnings.insert("Bone transforms and constraints use the static pose.")
        }
        if layer.blur != 0 || layer.clip || layer.skewX != 0 {
            warnings.insert("Layer clipping, blur and skew are omitted.")
        }
        if (layer.blend != "Normal" || layer.opacity != 1) && scene.children[layer.id] != nil {
            warnings.insert("Group opacity and blending can differ in the Rive renderer.")
        }
        let parent = layer.parentId.flatMap { shapes[$0] } ?? 0
        var transform: [RivField: Double] = [:]
        if layer.x + layer.pivotX != 0 { transform[.x] = layer.x + layer.pivotX }
        if layer.y + layer.pivotY != 0 { transform[.y] = layer.y + layer.pivotY }
        if layer.rotation != 0 { transform[.rotation] = layer.rotation * .pi / 180 }
        if layer.scaleX != 1 { transform[.scaleX] = layer.scaleX }
        if layer.scaleY != 1 { transform[.scaleY] = layer.scaleY }
        if layer.opacity != 1 || layer.hidden { transform[.opacity] = layer.hidden ? 0 : layer.opacity }
        var parentSlot = parent
        if layer.pivotX != 0 || layer.pivotY != 0 {
            // T(x + p) * R * S * T(-p) retains the pivot for all rotations.
            parentSlot = try component(.node, parent: parent, transform, name: layer.name + " pivot")
            transform = [.x: -layer.pivotX, .y: -layer.pivotY]
        }
        if layer.blend != "Normal", kind == .shape {
            if let blend = RivCodec.blends.first(where: { $0.value == layer.blend }) {
                transform[.blend] = Double(blend.key)
            } else {
                warnings.insert("Unsupported blend modes export as Normal.")
            }
        }
        try component(kind, parent: parentSlot, transform, name: layer.name)
    }

    private mutating func geometry(_ kind: RivKind, layer: Layer, parent: Int) throws {
        if kind == .path {
            var emitted = false
            for contour in try RivContour.parse(layer.shape) where !contour.vertices.isEmpty {
                let path = try component(.path, parent: parent, [.closed: contour.closed ? 1 : 0])
                for vertex in contour.vertices {
                    try component(vertex.isCurve ? .detached : .straight, parent: path, vertex.fields)
                }
                emitted = true
            }
            if !emitted { throw RivError("“\(layer.name)” has no exportable path.") }
        } else {
            var numbers: [RivField: Double] = [.width: layer.width, .height: layer.height]
            if kind == .rectangle && layer.radius != 0 { numbers[.radius] = layer.radius }
            if kind == .polygon || kind == .star { numbers[.sides] = Double(layer.sides) }
            if kind == .star { numbers[.innerRadius] = layer.innerRadius }
            paths[layer.id] = try component(kind, parent: parent, numbers)
        }
    }

    private mutating func paint(_ layer: Layer, parent: Int) throws {
        if layer.fill != "none" || layer.gradient != nil {
            let fill = try component(.fill, parent: parent, layer.evenOdd ? [.fillRule: 1] : [:])
            if let g = layer.gradient {
                let gradient = try component(
                    g.type == .linear ? .linear : .radial, parent: fill,
                    [
                        .startX: (g.x1 - 0.5) * layer.width, .startY: (g.y1 - 0.5) * layer.height,
                        .endX: (g.x2 - 0.5) * layer.width, .endY: (g.y2 - 0.5) * layer.height,
                    ])
                for stop in g.stops {
                    try component(
                        .stop, parent: gradient, [.stopColor: RivCodec.argb(stop.color), .position: stop.offset])
                }
            } else {
                try component(.color, parent: fill, [.color: RivCodec.argb(layer.fill)])
            }
        }
        if layer.stroke != "none" {
            let stroke = try component(
                .stroke, parent: parent,
                [
                    .thickness: layer.strokeWidth,
                    .cap: Double(RivCodec.caps.firstIndex(of: layer.lineCap) ?? 1),
                    .join: Double(RivCodec.joins.firstIndex(of: layer.lineJoin) ?? 1),
                ])
            strokes[layer.id] = stroke
            try component(.color, parent: stroke, [.color: RivCodec.argb(layer.stroke)])
        }
    }

    private mutating func timeline(_ clip: Clip, scene: Scene) throws {
        let mode: Double =
            switch clip.loop {
            case .once: 0;
            case .loop: 1;
            case .pingpong: 2
            }
        try writer.write(
            RivObject(
                .animation, [.duration: Double(clip.duration), .fps: Double(clip.fps), .loopMode: mode],
                name: clip.name))
        for track in clip.tracks where !track.keys.isEmpty {
            guard let layer = scene[track.layerId] else { throw RivError("Missing animation target.") }
            let id: Int? =
                switch track.prop {
                case .width, .height: paths[track.layerId]
                case .radius: layer.type == .rect ? paths[track.layerId] : nil
                case .strokeWidth: strokes[track.layerId]
                case .opacity: layer.hidden ? nil : transforms[track.layerId]
                default: transforms[track.layerId]
                }
            guard let id, let field = RivField.animation[track.prop] else {
                warnings.insert(
                    "Some \(track.prop.label.lowercased()) tracks cannot be represented and were omitted.")
                continue
            }
            try writer.write(RivObject(.keyedObject, [.target: Double(id)]))
            try writer.write(RivObject(.keyedProperty, [.property: Double(field.rawValue)]))
            for key in track.keys.sorted(by: { $0.frame < $1.frame }) {
                let value =
                    switch track.prop {
                    case .x: key.value + layer.pivotX
                    case .y: key.value + layer.pivotY
                    case .rotation: key.value * Double.pi / 180
                    default: key.value
                    }
                var numbers: [RivField: Double] = [.frame: Double(key.frame), .value: value]
                if let curve = curves[key.easing] {
                    numbers[.interpolation] = 2
                    numbers[.interpolator] = Double(curve)
                } else if key.easing == .linear {
                    numbers[.interpolation] = 1
                }
                try writer.write(RivObject(.key, numbers))
            }
        }
    }
}

private extension Layer {
    var rivGeometry: RivKind? {
        if mesh?.isDeformed == true && type != .image { return .path }
        return switch type {
        case .rect: .rectangle
        case .ellipse: .ellipse
        case .star: .star
        case .polygon: .polygon
        case .path: .path
        default: nil
        }
    }
}

private extension Easing {
    var rivCurve: (Double, Double, Double, Double)? {
        switch self {
        case .hold, .linear: nil
        case .ease: (0.25, 0.1, 0.25, 1)
        case .easeIn: (0.42, 0, 1, 1)
        case .easeOut: (0, 0, 0.58, 1)
        case .easeInOut: (0.42, 0, 0.58, 1)
        case let .cubic(a, b, c, d): (a, b, c, d)
        }
    }
}

// A Rive vertex holds both adjacent handles as polar offsets. Convert
// quadratic handles exactly, and keep separate contours under one shape.
private struct RivContour {
    struct Vertex {
        let point: CGPoint
        var incoming: CGPoint?
        var outgoing: CGPoint?
        var isCurve: Bool { incoming != nil || outgoing != nil }
        var fields: [RivField: Double] {
            var fields: [RivField: Double] = [.vertexX: point.x, .vertexY: point.y]
            if let incoming {
                fields[.inAngle] = atan2(incoming.y - point.y, incoming.x - point.x)
                fields[.inDistance] = hypot(incoming.x - point.x, incoming.y - point.y)
            }
            if let outgoing {
                fields[.outAngle] = atan2(outgoing.y - point.y, outgoing.x - point.x)
                fields[.outDistance] = hypot(outgoing.x - point.x, outgoing.y - point.y)
            }
            return fields
        }
    }
    var vertices = [Vertex]()
    var closed = false

    static func parse(_ path: CGPath) throws -> [Self] {
        var result = [Self]()
        var current = Self()
        var count = 0
        func handle(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
            CGPoint(x: (p.x + 2 * q.x) / 3, y: (p.y + 2 * q.y) / 3)
        }
        path.applyWithBlock { element in
            count += 1
            guard count <= RivCodec.objectLimit else { return }
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                if !current.vertices.isEmpty { result.append(current) }
                current = Self(vertices: [Vertex(point: points[0])])
            case .addLineToPoint:
                current.vertices.append(Vertex(point: points[0]))
            case .addQuadCurveToPoint:
                if let last = current.vertices.last {
                    current.vertices[current.vertices.count - 1].outgoing = handle(last.point, points[0])
                }
                current.vertices.append(Vertex(point: points[1], incoming: handle(points[1], points[0])))
            case .addCurveToPoint:
                if !current.vertices.isEmpty { current.vertices[current.vertices.count - 1].outgoing = points[0] }
                current.vertices.append(Vertex(point: points[2], incoming: points[1]))
            case .closeSubpath:
                current.closed = true
                if current.vertices.count > 1 && current.vertices.first?.point == current.vertices.last?.point {
                    let end = current.vertices.removeLast()
                    current.vertices[0].incoming = end.incoming
                }
            @unknown default: break
            }
        }
        guard count <= RivCodec.objectLimit else { throw RivError("Too many Rive vertices.") }
        if !current.vertices.isEmpty { result.append(current) }
        return result
    }
}
#endif

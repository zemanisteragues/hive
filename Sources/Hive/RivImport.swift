#if os(macOS)
import CoreGraphics
import Foundation

extension RivCodec {
    static func decode(_ data: Data, name: String = "Imported Rive") throws -> (
        project: Project, warnings: [String]
    ) {
        var reader = try RivReader(data)
        guard try reader.next()?.kind == .backboard else { throw RivError("Missing Rive backboard.") }
        var project = Project(name: name, boards: [])
        var warnings = Set<String>()
        var remainingSamples = objectLimit
        var next = try reader.next()
        while let header = next {
            guard header.kind == .artboard else { throw RivError("Expected a Rive artboard.") }
            var board = RivImport(header)
            next = try reader.next()
            while let record = next, record.kind != .artboard {
                try board.add(record)
                next = try reader.next()
            }
            project.boards.append(try board.makeBoard(remainingSamples: &remainingSamples))
            warnings.formUnion(board.warnings)
        }
        if reader.ignoredFields { warnings.insert("Unrecognized Rive extension fields were skipped.") }
        try project.validate()
        return (project, warnings.sorted())
    }
}

private struct RivImport {
    // An artboard is component zero. Timeline records and machine objects
    // belong to separate streams and never consume component IDs.
    private var objects: [RivObject]
    private var timeline: [RivObject] = []
    private var machine: [RivObject] = []
    private var children: [Int: [Int]] = [:]
    private var ids: [Int: ID] = [:]
    private var parametric = Set<Int>()
    private var strokes = Set<Int>()
    private var origin = CGPoint.zero
    var warnings = Set<String>()

    init(_ header: RivObject) {
        objects = [header]
        origin = CGPoint(x: header[.originX] * header[.boardWidth], y: header[.originY] * header[.boardHeight])
    }

    mutating func add(_ object: RivObject) throws {
        switch object.kind {
        case .backboard, .artboard: throw RivError("Unexpected Rive header.")
        case .animation, .keyedObject, .keyedProperty, .key: timeline.append(object)
        case .idKey: warnings.insert("Animated component references were omitted.")
        case .colorKey: warnings.insert("Animated colors were omitted. Static paints are retained.")
        case _ where object.kind.isStateMachine:
            machine.append(object)
        default:
            let slot = objects.count
            if object.kind.isLayer { ids[slot] = uid() }
            children[object.parent, default: []].append(slot)
            objects.append(object)
        }
    }

    mutating func makeBoard(remainingSamples: inout Int) throws -> Artboard {
        let header = objects[0]
        var board = Artboard(
            name: header.name.isEmpty ? "Artboard" : header.name, width: header[.boardWidth],
            height: header[.boardHeight], background: "#00000000")
        for slot in objects.indices.dropFirst() {
            let object = objects[slot]
            guard objects.indices.contains(object.parent), object.parent != slot else {
                throw RivError("Missing or circular Rive parent.")
            }
            let parent = objects[object.parent].kind
            let valid =
                switch object.kind {
                case .node, .shape, .rootBone: parent == .artboard || parent.isLayer
                case .bone: parent.isBone
                case .skin: parent == .path
                case .tendon: parent == .skin
                case .vertexWeight: parent == .straight
                case .ikConstraint: parent.isBone && ids[Int(object[.ikTarget, -1])] != nil
                case .drawRules: parent.isLayer
                case .drawTarget: parent == .drawRules && ids[Int(object[.drawableID, -1])] != nil
                case .rectangle, .ellipse, .star, .polygon, .path: parent == .shape
                case .straight, .asymmetric, .mirrored, .detached: parent == .path
                case .fill, .stroke: parent == .artboard || parent == .shape
                case .color, .linear, .radial: parent == .fill || parent == .stroke
                case .stop: parent == .linear || parent == .radial
                case .ease, .valueCurve, .elastic, .layoutStyle: parent == .artboard
                case .legacyShapeSlot:
                    // Older 7.0 files include type 9 with just a shape parent.
                    // The current runtime reserves its index as a null component.
                    parent == .shape && object.numbers.count == 1 && object.name.isEmpty
                case .trim: parent == .fill || parent == .stroke
                case .clippingShape:
                    parent.isLayer && ids[Int(object[.clipSource, -1])] != nil
                default: false
                }
            guard valid else { throw RivError("Invalid Rive component hierarchy.") }
            if object.kind == .drawRules { warnings.insert("Draw rules were omitted. Layer order is static.") }
            if object.kind == .trim { warnings.insert("Trim effects were omitted. The full paths are editable.") }
            if object.kind == .layoutStyle { warnings.insert("Artboard layout styles were omitted.") }
            if object.kind == .clippingShape {
                warnings.insert("Clipping shapes were imported without their mask effect.")
            }
        }
        for slot in children[0] ?? [] {
            if objects[slot].kind == .fill, objects[slot][.visible, 1] == 1 {
                if let color = children[slot]?.first, objects[color].kind == .color {
                    if board.background != "#00000000" { warnings.insert("Only one artboard fill was imported.") }
                    board.background = RivCodec.hex(objects[color][.color, 0xFF74_7474])
                } else {
                    warnings.insert("The non-solid artboard fill was omitted.")
                }
            }
            if objects[slot].kind == .stroke { warnings.insert("The artboard stroke was omitted.") }
        }
        let listenerTargets = Set(
            machine.compactMap { record -> Int? in
                guard record.kind == .listener else { return nil }
                return Int(record[.listenerTarget, -1])
            })
        for slot in objects.indices.reversed() where objects[slot].kind.isLayer {
            var result = try layer(slot)
            // Preserve hit testing for invisible buttons without making their
            // paint visible or intercepting events on unrelated empty shapes.
            if listenerTargets.contains(slot), objects[slot].kind == .shape,
                result.fill == "none", result.stroke == "none",
                children[slot]?.contains(where: { objects[$0].kind == .fill && objects[$0][.visible, 1] == 0 })
                    == true
            {
                result.fill = "#00000000"
            }
            board.layers.append(result)
        }
        if !timeline.isEmpty { board.clips = try clips(remainingSamples: &remainingSamples) }
        if !machine.isEmpty {
            do {
                board.machine = try RivMachine.decode(
                    machine, clips: &board.clips, targets: ids, warnings: &warnings)
            } catch {
                warnings.insert(error.localizedDescription)
            }
        }
        return board
    }

    // Rive's bone frame starts at the joint. Hive centers a bone's local
    // coordinate system and places its pivot at the left endpoint. Apply the
    // same change of origin to static positions and keyed translations.
    private func translation(_ object: RivObject) -> CGPoint {
        let base = object.parent == 0 ? origin : .zero
        let parent = objects[object.parent]
        let parentHalf = parent.kind.isBone ? parent[.boneLength] / 2 : 0
        let half = object.kind.isBone ? object[.boneLength] / 2 : 0
        return CGPoint(x: base.x + half + (object.kind == .bone ? parentHalf : -parentHalf), y: base.y)
    }

    private mutating func layer(_ slot: Int) throws -> Layer {
        let object = objects[slot]
        guard let id = ids[slot] else { throw RivError("Missing layer identifier.") }
        let name = object.name.isEmpty ? "Layer \(slot)" : object.name
        let offset = translation(object)
        var layer = Layer(
            id: id, name: name, type: .group, parentId: ids[object.parent],
            x: object[object.kind == .rootBone ? .rootX : .x] + offset.x,
            y: object[object.kind == .rootBone ? .rootY : .y] + offset.y,
            rotation: object[.rotation] * 180 / .pi,
            scaleX: object[.scaleX, 1], scaleY: object[.scaleY, 1], opacity: object[.opacity, 1], fill: "none")
        if object.kind.isBone {
            guard object[.boneLength] > 0 else { throw RivError("Expected a positive bone length.") }
            layer.type = .bone
            layer.width = object[.boneLength]
            layer.height = 8
            layer.pivotX = -layer.width / 2
            for child in children[slot] ?? [] where objects[child].kind == .ikConstraint {
                let rule = objects[child]
                guard layer.constraint == nil, let target = ids[Int(rule[.ikTarget, -1])],
                    rule[.parentBoneCount] == 0 || (rule[.parentBoneCount] == 1 && object.kind == .bone)
                else { throw RivError("Only a single one- or two-bone IK constraint is supported.") }
                layer.constraint = LayerConstraint(
                    targetId: target, kind: rule[.parentBoneCount] == 0 ? .aim : .ik,
                    strength: rule[.strength, 1], flip: rule[.invertDirection] == 0)
            }
        }
        guard object.kind == .shape else { return layer }
        if let blend = RivCodec.blends[Int(object[.blend, 3])] {
            layer.blend = blend
        } else {
            warnings.insert("Unsupported blend modes were set to Normal.")
        }
        if object[.drawableFlags] != 0 { warnings.insert("Special Rive drawable flags were omitted.") }
        let parts = children[slot] ?? []
        let paths = parts.filter { objects[$0].kind.isGeometry }
        guard !paths.isEmpty else {
            warnings.insert("Empty shapes were converted to groups.")
            return layer
        }
        try geometry(paths, layer: &layer)
        for path in paths where objects[path].kind == .path {
            let parts = children[path] ?? []
            let skins = parts.filter { objects[$0].kind == .skin }
            let vertices = parts.filter { objects[$0].kind != .skin }
            if let skin = skins.first {
                guard skins.count == 1, paths.count == 1 else {
                    throw RivError("A skin requires a single path.")
                }
                try applySkin(skin, path: path, vertices: vertices, to: &layer)
            } else if vertices.contains(where: { children[$0] != nil }) {
                throw RivError("Missing Rive skin for weighted vertices.")
            }
        }
        var paints = Set<RivKind>()
        for part in parts where [.fill, .stroke].contains(objects[part].kind) && objects[part][.visible, 1] == 1 {
            if paints.insert(objects[part].kind).inserted {
                try paint(part, layer: &layer)
            } else {
                warnings.insert("Only the first visible fill and stroke were retained per shape.")
            }
        }
        return layer
    }

    private mutating func paint(_ slot: Int, layer: inout Layer) throws {
        let paint = objects[slot]
        guard let brush = children[slot]?.first(where: { objects[$0].kind != .trim }) else {
            throw RivError("Missing Rive paint source.")
        }
        let source = objects[brush]
        if paint[.paintBlend, 127] != 127 { warnings.insert("Individual paint blend modes were omitted.") }
        if paint.kind == .stroke {
            guard source.kind == .color else { warnings.insert("Gradient strokes were omitted."); return }
            let cap = Int(paint[.cap]), join = Int(paint[.join])
            guard RivCodec.caps.indices.contains(cap), RivCodec.joins.indices.contains(join) else {
                throw RivError("Invalid stroke cap or join.")
            }
            layer.stroke = RivCodec.hex(source[.color, 0xFF74_7474])
            layer.strokeWidth = paint[.thickness, 1]
            layer.lineCap = RivCodec.caps[cap]
            layer.lineJoin = RivCodec.joins[join]
            strokes.insert(slot)
            if paint[.strokePosition, 1] != 1 || paint[.scaleStroke, 1] != 1 {
                warnings.insert("Strokes use centered, scaling outlines.")
            }
            return
        }
        layer.evenOdd = paint[.fillRule] == 1
        if paint[.fillRule] > 1 { warnings.insert("Unsupported fill rules were set to nonzero.") }
        if source.kind == .color {
            layer.fill = RivCodec.hex(source[.color, 0xFF74_7474])
            return
        }
        let stops = (children[brush] ?? []).map { index in
            let stop = objects[index]
            return PaintGradient.Stop(
                offset: stop[.position],
                color: RivCodec.hex(stop[.stopColor, 0xFFFF_FFFF], alpha: source[.alpha, 1]))
        }.sorted { $0.offset < $1.offset }
        guard stops.count >= 2, layer.width > 0, layer.height > 0 else { throw RivError("Invalid Rive gradient.") }
        layer.fill = stops[0].color
        layer.gradient = PaintGradient(
            type: source.kind == .radial ? .radial : .linear, stops: stops,
            x1: 0.5 + source[.startX] / layer.width, y1: 0.5 + source[.startY] / layer.height,
            x2: 0.5 + source[.endX] / layer.width, y2: 0.5 + source[.endY] / layer.height)
    }

    private mutating func geometry(_ paths: [Int], layer: inout Layer) throws {
        let path = CGMutablePath()
        for index in paths {
            let shape = objects[index]
            let type: Layer.Kind =
                switch shape.kind {
                case .rectangle: .rect
                case .ellipse: .ellipse
                case .star: .star
                case .polygon: .polygon
                default: .path
                }
            if shape[.linked, 1] == 0 || shape[.rounding] != 0 {
                warnings.insert("Independent corner radii and polygon rounding were simplified.")
            }
            if shape[.hole] != 0 || shape[.pathFlags] != 0 {
                warnings.insert("Special path flags and hole overrides were omitted.")
            }
            let w = shape[.width], h = shape[.height]
            let transform = CGAffineTransform(translationX: shape[.x], y: shape[.y])
                .rotated(by: shape[.rotation]).scaledBy(x: shape[.scaleX, 1], y: shape[.scaleY, 1])
                .translatedBy(x: (0.5 - shape[.anchorX, 0.5]) * w, y: (0.5 - shape[.anchorY, 0.5]) * h)
            if type == .path {
                path.addPath(try contour(index), transform: transform)
            } else {
                let sides = Int(shape[.sides, 5])
                guard (3...256).contains(sides), w >= 0, h >= 0 else { throw RivError("Invalid Rive primitive.") }
                if paths.count == 1 && transform.isIdentity {
                    layer.type = type
                    layer.width = w
                    layer.height = h
                    layer.radius = shape[.radius]
                    layer.sides = sides
                    layer.innerRadius = shape[.innerRadius, 0.5]
                    parametric.insert(index)
                    return
                }
                let primitive = Layer(
                    name: "", type: type, width: w, height: h, radius: shape[.radius], sides: sides,
                    innerRadius: shape[.innerRadius, 0.5])
                path.addPath(primitive.shape, transform: transform)
                warnings.insert("Compound and transformed primitives were converted to editable paths.")
            }
        }
        let bounds = path.boundingBoxOfPath
        guard !bounds.isNull, bounds.isFiniteForRiv else { throw RivError("Invalid Rive contour bounds.") }
        // Preserve the original local origin so rotations and animated
        // translations continue to operate about the same point.
        layer.type = .path
        layer.width = max(bounds.width, 1)
        layer.height = max(bounds.height, 1)
        layer.d = SVGPath.serialize(path)
    }

    private mutating func contour(_ index: Int) throws -> CGPath {
        let points = (children[index] ?? []).filter { objects[$0].kind != .skin }
        guard let first = points.first else { throw RivError("Missing Rive vertices.") }
        let path = CGMutablePath()
        var previous = objects[first]
        path.move(to: previous.point)
        func connect(_ vertex: RivObject) {
            let from = previous.handle(incoming: false)
            let to = vertex.handle(incoming: true)
            if previous.point == from && vertex.point == to {
                path.addLine(to: vertex.point)
            } else {
                path.addCurve(to: vertex.point, control1: from, control2: to)
            }
            previous = vertex
        }
        for slot in points.dropFirst() { connect(objects[slot]) }
        if objects[index][.closed] == 1 {
            if previous.kind != .straight || objects[first].kind != .straight { connect(objects[first]) }
            path.closeSubpath()
        }
        if points.contains(where: { objects[$0][.vertexRadius] != 0 }) {
            warnings.insert("Rounded straight vertices were converted to sharp corners.")
        }
        return path
    }
}

private extension RivImport {
    // Each Rive vertex has up to four bone indices and weights packed into
    // byte lanes. Project those weights onto Hive's regular triangular mesh.
    mutating func applySkin(_ skin: Int, path: Int, vertices: [Int], to layer: inout Layer) throws {
        let source = objects[path]
        let tendons = children[skin] ?? []
        guard !tendons.isEmpty, tendons.count <= MeshDeformation.maxBones, vertices.count >= 2,
            vertices.allSatisfy({ objects[$0].kind == .straight }),
            source[.x] == 0, source[.y] == 0, source[.rotation] == 0,
            source[.scaleX, 1] == 1, source[.scaleY, 1] == 1
        else { throw RivError("Only straight, untransformed skinned paths with up to 16 bones are supported.") }

        let weights = try vertices.map { vertex -> [Double] in
            guard let parts = children[vertex], parts.count == 1 else {
                throw RivError("Expected one set of weights per vertex.")
            }
            let record = objects[parts[0]]
            let amounts = Int(record[.weights, 255]), indices = Int(record[.indices, 1])
            var values = [Double](repeating: 0, count: tendons.count)
            var total = 0
            for shift in [0, 8, 16, 24] {
                let amount = (amounts >> shift) & 255
                guard amount != 0 else { continue }
                let index = ((indices >> shift) & 255) - 1
                guard values.indices.contains(index) else { throw RivError("Unsupported skin bone index.") }
                values[index] += Double(amount) / 255
                total += amount
            }
            guard total == 255 else { throw RivError("Rive skin weights must sum to 255.") }
            return values
        }

        // Keep the original local origin, expanding the grid to enclose
        // off-center contours. Each lattice point follows the nearest edge.
        let points = vertices.map { objects[$0].point }
        for point in points {
            layer.width = max(layer.width, 2 * abs(Double(point.x)))
            layer.height = max(layer.height, 2 * abs(Double(point.y)))
        }
        var mesh = MeshDeformation(columns: 4, rows: 4)
        let samples = mesh.vertices(in: layer.bounds).map { point in
            var best = Double.infinity
            var result = (0, 0, 0.0)
            for i in points.indices {
                let j = (i + 1) % points.count
                if j == 0, source[.closed] == 0 { break }
                let dx = points[j].x - points[i].x, dy = points[j].y - points[i].y
                let x = point.x - points[i].x, y = point.y - points[i].y
                let lengthSquared = dx * dx + dy * dy
                let t = lengthSquared == 0 ? 0 : min(1, max(0, (x * dx + y * dy) / lengthSquared))
                let distance = hypot(x - t * dx, y - t * dy)
                if distance < best {
                    best = distance
                    result = (i, j, t)
                }
            }
            return result
        }
        let rest = objects[skin]
        let world = CGAffineTransform(
            a: rest[.skinXX, 1], b: rest[.skinXY], c: rest[.skinYX],
            d: rest[.skinYY, 1], tx: rest[.skinTX], ty: rest[.skinTY])
        for (index, slot) in tendons.enumerated() {
            let tendon = objects[slot]
            let bone = Int(tendon[.boneID, -1])
            let bind = CGAffineTransform(
                a: tendon[.bindXX, 1], b: tendon[.bindXY], c: tendon[.bindYX],
                d: tendon[.bindYY, 1], tx: tendon[.bindTX], ty: tendon[.bindTY])
            guard let id = ids[bone], objects[bone].kind.isBone, abs(bind.a * bind.d - bind.b * bind.c) > 1e-12
            else { throw RivError("Missing bone or invalid skin bind transform.") }
            // Convert joint-relative bone coordinates to Hive's centered frame.
            let center = CGAffineTransform(translationX: -objects[bone][.boneLength] / 2, y: 0)
            let transform = world.concatenating(bind.inverted()).concatenating(center)
            let values = samples.map { i, j, t in
                min(1, max(0, weights[i][index] * (1 - t) + weights[j][index] * t))
            }
            mesh.bindings.append(.init(bone: id, layerToBone: transform, weights: values))
        }
        layer.mesh = mesh
        warnings.insert("Straight-path skin weights were approximated on a 4 × 4 mesh.")
    }
}

private extension CGRect {
    var isFiniteForRiv: Bool {
        [minX, minY, maxX, maxY].allSatisfy { $0.isFinite && abs($0) <= 1_000_000_000 }
    }
}

private extension RivObject {
    var point: CGPoint { CGPoint(x: self[.vertexX], y: self[.vertexY]) }

    func handle(incoming: Bool) -> CGPoint {
        let angle, distance: Double
        switch kind {
        case .detached:
            angle = self[incoming ? .inAngle : .outAngle]
            distance = self[incoming ? .inDistance : .outDistance]
        case .asymmetric:
            angle = self[.angle]
            distance = incoming ? -self[.inLength] : self[.outLength]
        case .mirrored:
            angle = self[.mirrorAngle]
            distance = incoming ? -self[.mirrorLength] : self[.mirrorLength]
        default: return point
        }
        return CGPoint(x: point.x + cos(angle) * distance, y: point.y + sin(angle) * distance)
    }
}

private extension RivImport {
    mutating func clips(remainingSamples: inout Int) throws -> [Clip] {
        var result = [Clip]()
        var target: Int?
        var hasProperty = false
        var track: Track?
        func finishTrack() throws {
            if let current = track {
                guard !current.keys.isEmpty else { throw RivError("A Rive property has no keyframes.") }
                result[result.count - 1].tracks.append(current)
            }
            track = nil
        }
        for (index, record) in timeline.enumerated() {
            if record.kind != .key { try finishTrack() }
            switch record.kind {
            case .animation:
                let mode: Clip.Loop =
                    switch record[.loopMode] {
                    case 0: .once
                    case 1: .loop
                    case 2: .pingpong
                    default: throw RivError("Invalid Rive loop mode.")
                    }
                if record[.speed, 1] != 1 || record[.workArea] != 0 || record[.quantize] != 0 {
                    warnings.insert("Timelines use normal speed, full duration and continuous sampling.")
                }
                let name = record.name.isEmpty ? "Timeline \(result.count + 1)" : record.name
                result.append(
                    Clip(name: name, fps: Int(record[.fps, 60]), duration: Int(record[.duration, 60]), loop: mode))
                target = nil
                hasProperty = false
            case .keyedObject:
                let index = Int(record[.target])
                guard !result.isEmpty, objects.indices.contains(index) else {
                    throw RivError("Missing animation target.")
                }
                target = index
                hasProperty = false
            case .keyedProperty:
                guard let target else { throw RivError("Missing keyed Rive object.") }
                let key = Int(record[.property])
                hasProperty = true
                let object = objects[target]
                let field = RivField(rawValue: key)
                let property: AnimProp?
                switch (object.kind, field) {
                case (.rootBone, .rootX): property = .x
                case (.rootBone, .rootY): property = .y
                default: property = RivField.animation.first(where: { $0.value == field })?.key
                }
                guard let prop = property,
                    supports(prop, target: target),
                    let layerID = ids[object.kind.isLayer ? target : object.parent]
                else {
                    warnings.insert("Unsupported animated properties were omitted.")
                    continue
                }
                track = Track(layerId: layerID, prop: prop, keys: [])
            case .key:
                guard let target, hasProperty else { throw RivError("Missing animated property.") }
                guard let prop = track?.prop else { continue }
                let offset = translation(objects[target])
                func converted(_ value: Double) -> Double {
                    switch prop {
                    case .rotation: value * 180 / .pi
                    case .x: value + offset.x
                    case .y: value + offset.y
                    default: value
                    }
                }
                let next = index + 1 < timeline.count ? timeline[index + 1] : nil
                let start = Int(record[.frame])
                let value = converted(record[.value])
                let curveID = Int(record[.interpolator, -1])
                if record[.interpolation] != 0, objects.indices.contains(curveID),
                    objects[curveID].kind == .elastic
                {
                    guard let next, next.kind == .key else { throw RivError("Missing elastic endpoint.") }
                    let count = Int(next[.frame]) - start
                    guard count > 0, count - 1 <= remainingSamples else {
                        throw RivError("Invalid or oversized elastic keyframe interval.")
                    }
                    remainingSamples -= count - 1
                    let curve = try RivElastic(objects[curveID])
                    let delta = converted(next[.value]) - value
                    for step in 0..<count {
                        let sample = step == 0 ? value : value + delta * curve.sample(Double(step) / Double(count))
                        track?.keys.append(Keyframe(frame: start + step, value: sample, easing: .linear))
                    }
                    warnings.insert("Elastic easing was sampled at whole frames with linear interpolation.")
                } else {
                    let frame = Keyframe(frame: start, value: value, easing: try easing(record, next: next))
                    track?.keys.append(frame)
                }
            default: throw RivError("Invalid Rive timeline record.")
            }
        }
        try finishTrack()
        return result
    }

    func supports(_ prop: AnimProp, target: Int) -> Bool {
        switch prop {
        case .width, .height: parametric.contains(target)
        case .radius: parametric.contains(target) && objects[target].kind == .rectangle
        case .strokeWidth: strokes.contains(target)
        default: objects[target].kind.isLayer
        }
    }

    mutating func easing(_ key: RivObject, next: RivObject?) throws -> Easing {
        if key[.interpolation] == 0 { return .hold }
        guard let id = key.numbers[.interpolator], id != Double(UInt32.max) else { return .linear }
        let slot = Int(id)
        guard objects.indices.contains(slot), [.ease, .valueCurve].contains(objects[slot].kind) else {
            throw RivError("Invalid Rive easing reference.")
        }
        let curve = objects[slot]
        if curve.kind == .valueCurve {
            // Value interpolators store y controls in property units. Hive
            // applies a normalized easing curve to the interval instead.
            guard let next, next.kind == .key else { return .linear }
            let start = key[.value], delta = next[.value] - start
            guard delta != 0 else {
                warnings.insert("Cubic excursions between equal values were flattened.")
                return .linear
            }
            return .cubic(
                curve[.x1, 0.42], (curve[.y1] - start) / delta, curve[.x2, 0.58], (curve[.y2, 1] - start) / delta)
        }
        return .cubic(curve[.x1, 0.42], curve[.y1], curve[.x2, 0.58], curve[.y2, 1])
    }
}
// Equivalent to the damped sine used by Rive's ElasticEase. Hive has no
// native elastic keys, so only whole frames can be reproduced exactly.
private struct RivElastic {
    let mode: Int
    let amplitude: Double
    let frequency: Double
    let shift: Double

    init(_ record: RivObject) throws {
        mode = Int(record[.elasticMode, 1])
        amplitude = record[.amplitude, 1]
        let period = record[.period, 1] == 0 ? 0.5 : record[.period, 1]
        guard (0...2).contains(mode), amplitude >= 0, period > 0 else {
            throw RivError("Invalid elastic easing parameters.")
        }
        frequency = 2 * .pi / period
        shift = amplitude < 1 ? period / 4 : asin(1 / amplitude) / frequency
    }

    func sample(_ fraction: Double) -> Double {
        func wave(_ time: Double) -> Double {
            let scale = amplitude < 1 && time < shift ? 1 + (amplitude - 1) * time / shift : amplitude
            return scale * exp2(-10 * time) * sin((time - shift) * frequency)
        }
        switch mode {
        case 0: return -wave(1 - fraction)
        case 1: return 1 + wave(fraction)
        default: return fraction < 0.5 ? -wave(1 - 2 * fraction) / 2 : 1 + wave(2 * fraction - 1) / 2
        }
    }
}
#endif

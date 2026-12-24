import CoreGraphics
import Foundation

extension Layer {
    var bounds: CGRect {
        CGRect(x: -width / 2, y: -height / 2, width: width, height: height).standardized
    }

    var transform: CGAffineTransform {
        let affine = CGAffineTransform(translationX: x + pivotX, y: y + pivotY)
            .rotated(by: rotation * .pi / 180)
        return CGAffineTransform(a: 1, b: 0, c: tan(skewX * .pi / 180), d: 1, tx: 0, ty: 0).concatenating(affine)
            .scaledBy(x: scaleX, y: scaleY)
            .translatedBy(x: -pivotX, y: -pivotY)
    }

    var shape: CGPath {
        let path = unwarpedShape
        return mesh?.warp(path, in: bounds) ?? path
    }

    var unwarpedShape: CGPath {
        let path = CGMutablePath()
        switch type {
        case .path: return SVGPath.parse(d)
        case .rect:
            let r = max(0, min(radius, min(bounds.width, bounds.height) / 2))
            path.addRoundedRect(in: bounds, cornerWidth: r, cornerHeight: r)
        case .ellipse: path.addEllipse(in: bounds)
        case .star, .polygon:
            let n = min(max(sides, 3), 256) * (type == .star ? 2 : 1)
            for i in 0..<n {
                let r = type == .star && !i.isMultiple(of: 2) ? innerRadius : 1
                let a = Double(i) * 2 * Double.pi / Double(n)
                let p = CGPoint(x: sin(a) * r * width / 2, y: -cos(a) * r * height / 2)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        case .bone:
            path.addLines(between: [
                CGPoint(x: -width / 2, y: 0), CGPoint(x: -width / 2 + 10, y: -8),
                CGPoint(x: width / 2, y: 0), CGPoint(x: -width / 2 + 10, y: 8),
            ])
            path.closeSubpath()
        default: path.addRect(bounds)
        }
        return path
    }

    /// Normalize a path to its local bounding box so its transform handles align with the artwork.
    static func fromPath(_ path: CGPath, name: String, fill: String, stroke: String = "none", weight: Double = 0)
        -> Layer
    {
        let rect = path.boundingBoxOfPath
        var matrix = CGAffineTransform(translationX: -rect.midX, y: -rect.midY)
        return Layer(
            name: name, type: .path, x: rect.midX, y: rect.midY, width: max(rect.width, 1),
            height: max(rect.height, 1), fill: fill, stroke: stroke, strokeWidth: weight,
            d: SVGPath.serialize(path.copy(using: &matrix) ?? path))
    }
}

struct Scene {
    let layers: [Layer]
    let index: [ID: Int]
    let children: [ID?: [Int]]
    init(_ source: [Layer], board: Artboard? = nil, solve: Bool = true) {
        var layers = source
        if solve {
            if layers.contains(where: { $0.layout != nil || $0.layoutItem != nil }) {
                LayoutSolver.solve(&layers, width: board?.width ?? 960, height: board?.height ?? 600)
            }
            if layers.contains(where: { $0.constraint != nil }) { ConstraintSolver.solve(&layers) }
        }
        // Skinning changes vertex positions only. Reuse the pose's index and
        // avoid an additional Scene retaining all layers during deformation.
        let index = Dictionary(layers.indices.map { (layers[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        if solve { MeshSolver.solve(&layers, index: index) }
        self.layers = layers
        self.index = index
        self.children = Dictionary(grouping: layers.indices, by: { layers[$0].parentId })
    }
    subscript(id: ID?) -> Layer? { id.flatMap { index[$0] }.map { layers[$0] } }
    func lineage(_ id: ID?) -> [ID] {
        var result: [ID] = []
        var cursor = id
        while let layer = self[cursor], !result.contains(layer.id) {
            result.append(layer.id)
            cursor = layer.parentId
        }
        return result
    }
    func subtree(_ ids: [ID]) -> Set<ID> {
        var result = Set(ids)
        var stack = ids
        while let id = stack.popLast() {
            for index in children[id] ?? [] where result.insert(layers[index].id).inserted {
                stack.append(layers[index].id)
            }
        }
        return result
    }
    func world(_ id: ID?) -> CGAffineTransform {
        lineage(id).reduce(CGAffineTransform.identity) { matrix, id in
            matrix.concatenating(self[id]?.transform ?? .identity)
        }
    }

    func hit(_ point: CGPoint, parent: ID? = nil, includeLocked: Bool = false, bones: Bool = true) -> ID? {
        guard let list = children[parent] else { return nil }
        for i in list.reversed() {
            let l = layers[i]
            if l.hidden || (!includeLocked && l.locked) || l.opacity <= 0 || abs(l.scaleX * l.scaleY) < 1e-10 {
                continue
            }
            let p = point.applying(l.transform.inverted())
            if l.clip && !l.bounds.contains(p) { continue }
            if let hit = hit(p, parent: l.id, includeLocked: includeLocked, bones: bones) { return hit }
            if l.type == .group || (!bones && l.type == .bone) { continue }
            let outline = l.shape
            if l.fill != "none" && outline.contains(p, using: l.evenOdd ? .evenOdd : .winding) { return l.id }
            if l.strokeWidth > 0,
                outline.copy(
                    strokingWithWidth: max(8, l.strokeWidth), lineCap: .round, lineJoin: .round, miterLimit: 10
                ).contains(p)
            {
                return l.id
            }
        }
        return nil
    }
}

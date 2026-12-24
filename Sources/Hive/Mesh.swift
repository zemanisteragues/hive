import CoreGraphics
import Foundation

/// A regular source lattice, split from top left to bottom right in each cell.
/// Offsets use fractions of the artwork size, so resizing a layer keeps its warp.
struct MeshDeformation: Codable, Hashable, Sendable {
    struct Binding: Codable, Hashable, Sendable {
        var bone: ID
        var layerToBone: CGAffineTransform
        var weights: [Double]
    }

    static let cells = 1...8
    static let maxBones = 16
    let columns: Int
    let rows: Int
    var offsets: [CGPoint]
    var bindings: [Binding] = []

    // Scene-local skinning result. Only the rest pose belongs in the document.
    fileprivate var posed: [CGPoint]?
    private enum CodingKeys: CodingKey { case columns, rows, offsets, bindings }

    init(columns: Int = 2, rows: Int = 2) {
        self.columns = min(Self.cells.upperBound, max(1, columns))
        self.rows = min(Self.cells.upperBound, max(1, rows))
        offsets = Array(repeating: .zero, count: (self.columns + 1) * (self.rows + 1))
    }

    static func supports(_ layer: Layer) -> Bool {
        switch layer.type {
        case .image, .path, .rect, .ellipse, .star, .polygon: true
        default: false
        }
    }

    var stride: Int { columns + 1 }
    var isDeformed: Bool { posed != nil || offsets.contains { $0 != .zero } }

    var validGrid: Bool {
        Self.cells.contains(columns) && Self.cells.contains(rows) && offsets.count == stride * (rows + 1)
            && offsets.allSatisfy { abs($0.x) <= 1e9 && abs($0.y) <= 1e9 }
    }

    func vertices(in bounds: CGRect) -> [CGPoint] {
        if let posed { return posed }
        return offsets.indices.map { i in
            let x = CGFloat(i % stride) / CGFloat(columns) + offsets[i].x
            let y = CGFloat(i / stride) / CGFloat(rows) + offsets[i].y
            return CGPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + y * bounds.height)
        }
    }

    @discardableResult
    mutating func bind(bone: ID, to layer: ID, in scene: Scene) -> Bool {
        guard scene[bone]?.type == .bone, let target = scene[layer], Self.supports(target) else { return false }
        let boneWorld = scene.world(bone)
        guard boneWorld.canBind else { return false }
        let bind = scene.world(layer).concatenating(boneWorld.inverted())
        guard bind.canBind else { return false }
        if let i = bindings.firstIndex(where: { $0.bone == bone }) {
            bindings[i].layerToBone = bind
        } else {
            guard bindings.count < Self.maxBones else { return false }
            bindings.append(Binding(bone: bone, layerToBone: bind, weights: offsets.map { _ in 0 }))
        }
        return true
    }

    mutating func remapBones(_ map: [ID: ID]) {
        for i in bindings.indices {
            if let id = map[bindings[i].bone] { bindings[i].bone = id }
        }
    }

    /// Freeze a solved layer for a static snapshot without retaining its rig.
    mutating func bake(in bounds: CGRect) {
        if let posed, bounds.width > 1e-8, bounds.height > 1e-8 {
            for i in offsets.indices {
                offsets[i].x = (posed[i].x - bounds.minX) / bounds.width - CGFloat(i % stride) / CGFloat(columns)
                offsets[i].y = (posed[i].y - bounds.minY) / bounds.height - CGFloat(i / stride) / CGFloat(rows)
            }
        }
        posed = nil
        bindings.removeAll()
    }

    /// The remainder belongs to the layer. Reduce other weights proportionally
    /// only when the new value would push the total above 100%.
    mutating func setWeight(_ value: Double, for bone: ID, at index: Int) {
        guard offsets.indices.contains(index), let i = bindings.firstIndex(where: { $0.bone == bone }),
            value.isFinite
        else { return }
        let weight = min(1, max(0, value))
        let others = bindings.reduce(0.0) { $0 + ($1.bone == bone ? 0 : $1.weights[index]) }
        if others > 1 - weight {
            for j in bindings.indices where j != i {
                bindings[j].weights[index] *= (1 - weight) / others
            }
        }
        bindings[i].weights[index] = weight
    }

    /// Interpolate offsets and weights on the same triangles the renderer uses.
    func resized(columns: Int, rows: Int) -> Self {
        var result = Self(columns: columns, rows: rows)
        let samples = result.vertices(in: CGRect(x: 0, y: 0, width: self.columns, height: self.rows))
            .map { sample($0) }
        result.offsets = samples.map { $0.point(offsets) }
        result.bindings = bindings.map { binding in
            Binding(
                bone: binding.bone, layerToBone: binding.layerToBone,
                weights: samples.map { min(1, max(0, $0.number(binding.weights))) })
        }
        return result
    }

    /// The three vertex indices and barycentric weights for one source point.
    fileprivate struct Sample {
        let a: Int, b: Int, c: Int
        let u: CGFloat, v: CGFloat, w: CGFloat

        func point(_ p: [CGPoint]) -> CGPoint {
            CGPoint(x: p[a].x * u + p[b].x * v + p[c].x * w, y: p[a].y * u + p[b].y * v + p[c].y * w)
        }
        func number(_ p: [Double]) -> Double { p[a] * u + p[b] * v + p[c] * w }
    }

    private func sample(_ p: CGPoint) -> Sample {
        let x = Int(max(0, min(CGFloat(columns - 1), p.x)))
        let y = Int(max(0, min(CGFloat(rows - 1), p.y)))
        let a = y * stride + x
        let s = p.x - CGFloat(x), t = p.y - CGFloat(y)
        return Sample(
            a: a, b: a + (s >= t ? 1 : stride), c: a + stride + 1,
            u: 1 - max(s, t), v: abs(s - t), w: min(s, t))
    }

    /// Grid crossings and barycentric weights depend on the source outline
    /// and lattice dimensions. Each draw still uses the current posed points.
    struct Outline {
        fileprivate enum Command {
            case move(Sample), line(Sample), close

            func append(to path: CGMutablePath, points: [CGPoint]) {
                switch self {
                case .move(let sample): path.move(to: sample.point(points))
                case .line(let sample): path.addLine(to: sample.point(points))
                case .close: path.closeSubpath()
                }
            }
        }
        fileprivate let commands: [Command]
        var byteCount: Int { commands.capacity * MemoryLayout<Command>.stride }

        func path(points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            for command in commands { command.append(to: path, points: points) }
            return path
        }
    }

    /// Split at every crossing with a horizontal, vertical or diagonal mesh
    /// edge. A long, perfectly straight source line can bend at any of them.
    func warp(_ source: CGPath, in bounds: CGRect, remember: ((Outline) -> Void)? = nil) -> CGPath {
        guard validGrid, isDeformed, bounds.width > 1e-8, bounds.height > 1e-8 else { return source }
        let points = vertices(in: bounds)
        let path = CGMutablePath()
        var commands: [Outline.Command]? = remember == nil ? nil : []
        func emit(_ command: Outline.Command) {
            command.append(to: path, points: points)
            // Large shapes can stream directly to the path with bounded scratch space.
            if commands?.count == 8192 { commands = nil }
            commands?.append(command)
        }
        let dx = CGFloat(columns) / bounds.width, dy = CGFloat(rows) / bounds.height
        func grid(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - bounds.minX) * dx, y: (p.y - bounds.minY) * dy)
        }
        var current = CGPoint.zero, start = CGPoint.zero
        var cuts: [CGFloat] = []
        func segment(to end: CGPoint) {
            cuts.removeAll(keepingCapacity: true)
            func cross(_ a: CGFloat, _ b: CGFloat, gridLines: Range<Int>) {
                guard abs(b - a) > 1e-10 else { return }
                for i in gridLines {
                    let f = (CGFloat(i) - a) / (b - a)
                    if f > 1e-9 && f < 1 - 1e-9 { cuts.append(f) }
                }
            }
            cross(current.x, end.x, gridLines: 1..<columns)
            cross(current.y, end.y, gridLines: 1..<rows)
            cross(current.x - current.y, end.x - end.y, gridLines: (1 - rows)..<columns)
            cuts.sort()
            var last: CGFloat = 0
            for f in cuts where f - last > 1e-9 {
                let p = CGPoint(x: current.x + (end.x - current.x) * f, y: current.y + (end.y - current.y) * f)
                emit(.line(sample(p)))
                last = f
            }
            emit(.line(sample(end)))
            current = end
        }
        let threshold = max(0.01, max(bounds.width, bounds.height) / 2048)
        source.flattened(threshold: threshold).applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                start = grid(e.points[0])
                current = start
                emit(.move(sample(start)))
            case .addLineToPoint: segment(to: grid(e.points[0]))
            case .closeSubpath:
                if current != start { segment(to: start) }
                emit(.close)
            default: break
            }
        }
        if let commands { remember?(Outline(commands: commands)) }
        return path
    }
}

private extension CGAffineTransform {
    var canBind: Bool {
        [a, b, c, d, tx, ty].allSatisfy { abs($0) <= 1e12 } && abs(a * d - b * c) > 1e-12
    }
}

enum MeshSolver {
    static func valid(_ layers: [Layer]) -> Bool {
        let bones = Set(layers.lazy.filter { $0.type == .bone }.map(\.id))
        for layer in layers {
            guard let mesh = layer.mesh else { continue }
            guard MeshDeformation.supports(layer), mesh.validGrid,
                mesh.bindings.count <= MeshDeformation.maxBones
            else { return false }
            var seen: Set<ID> = []
            var total = [Double](repeating: 0, count: mesh.offsets.count)
            for binding in mesh.bindings {
                guard bones.contains(binding.bone), seen.insert(binding.bone).inserted,
                    binding.layerToBone.canBind, binding.weights.count == total.count
                else { return false }
                for i in total.indices {
                    guard (0...1).contains(binding.weights[i]) else { return false }
                    total[i] += binding.weights[i]
                    if total[i] > 1.00000001 { return false }
                }
            }
        }
        return true
    }

    static func reconcile(_ layers: inout [Layer]) {
        let bones = Set(layers.lazy.filter { $0.type == .bone }.map(\.id))
        for i in layers.indices where layers[i].mesh != nil {
            layers[i].mesh?.bindings.removeAll { !bones.contains($0.bone) }
        }
    }

    /// Lazy and local to this pose. A bone may be shared by several meshes,
    /// and its ancestors may appear anywhere in the layer array.
    private struct WorldTransforms {
        let index: [ID: Int]
        var matrices: [CGAffineTransform?]
        var chain: [Int] = []

        init(index: [ID: Int], count: Int) {
            self.index = index
            matrices = Array(repeating: nil, count: count)
        }

        mutating func world(_ layer: Int, in layers: [Layer]) -> CGAffineTransform {
            if let matrix = matrices[layer] { return matrix }
            chain.removeAll(keepingCapacity: true)
            var parent: Int? = layer
            var matrix = CGAffineTransform.identity
            while let i = parent {
                if let cached = matrices[i] {
                    matrix = cached
                    break
                }
                // Mark visited so an invalid cycle cannot loop while editing.
                matrices[i] = .identity
                chain.append(i)
                parent = layers[i].parentId.flatMap { index[$0] }
            }
            for i in chain.reversed() {
                matrix = layers[i].transform.concatenating(matrix)
                matrices[i] = matrix
            }
            return matrix
        }
    }

    /// Run after constraints. Map each rest vertex to bone space and back
    /// through the posed hierarchy, then blend displacements in layer space.
    static func solve(_ layers: inout [Layer], index: [ID: Int]) {
        guard layers.contains(where: { $0.mesh?.bindings.isEmpty == false }) else { return }
        var transforms = WorldTransforms(index: index, count: layers.count)
        for i in layers.indices {
            guard var mesh = layers[i].mesh, !mesh.bindings.isEmpty, mesh.validGrid else { continue }
            let world = transforms.world(i, in: layers)
            mesh.posed = nil
            if world.canBind {
                let inverse = world.inverted()
                let rest = mesh.vertices(in: layers[i].bounds)
                var points = rest
                for binding in mesh.bindings where binding.weights.count == rest.count {
                    guard let bone = index[binding.bone], layers[bone].type == .bone else { continue }
                    let pose = binding.layerToBone.concatenating(transforms.world(bone, in: layers))
                        .concatenating(inverse)
                    for j in rest.indices where binding.weights[j] > 0 {
                        let p = rest[j].applying(pose)
                        let weight = binding.weights[j]
                        points[j].x += (p.x - rest[j].x) * weight
                        points[j].y += (p.y - rest[j].y) * weight
                    }
                }
                if points.allSatisfy({ abs($0.x) < 1e12 && abs($0.y) < 1e12 }),
                    rest.indices.contains(where: {
                        abs(points[$0].x - rest[$0].x) + abs(points[$0].y - rest[$0].y) > 1e-8
                    })
                {
                    mesh.posed = points
                }
            }
            layers[i].mesh = mesh
        }
    }
}

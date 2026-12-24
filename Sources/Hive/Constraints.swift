import SwiftUI

struct LayerConstraint: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case follow = "Follow position"
        case copyRotation = "Copy rotation"
        case aim = "Aim"
        case ik = "Two-bone IK"
    }
    var targetId: ID
    var kind: Kind
    var strength: Double = 1
    var flip = false
}

enum ConstraintSolver {
    /// Both parenting and constraints affect evaluation order. An IK constraint
    /// is stored on the lower bone but needs its target before either bone moves.
    private struct Plan {
        var indices: [ID: Int] = [:]
        var outgoing: [ID: [ID]] = [:]
        var affected = Set<ID>()
        var drivers: [ID: Int] = [:]
        var order: [Int] = []

        init?(_ layers: [Layer], ignoring: ID? = nil) {
            for i in layers.indices {
                guard indices.updateValue(i, forKey: layers[i].id) == nil else { return nil }
            }
            var degree = Array(repeating: 0, count: layers.count)
            for (i, layer) in layers.enumerated() {
                if let parent = layer.parentId {
                    guard indices[parent] != nil else { return nil }
                    outgoing[parent, default: []].append(layer.id)
                    degree[i] += 1
                }
                guard layer.id != ignoring, let rule = layer.constraint else { continue }
                guard (0...1).contains(rule.strength), indices[rule.targetId] != nil,
                    let source = owner(layer, rule.kind, layers), let first = indices[source],
                    !affected.contains(layer.id), !affected.contains(source)
                else { return nil }
                affected.insert(source)
                affected.insert(layer.id)
                drivers[source] = i
                outgoing[rule.targetId, default: []].append(source)
                degree[first] += 1
            }
            order = layers.indices.filter { degree[$0] == 0 }
            var cursor = 0
            while cursor < order.count {
                let id = layers[order[cursor]].id
                cursor += 1
                for destination in outgoing[id] ?? [] {
                    guard let j = indices[destination] else { return nil }
                    degree[j] -= 1
                    if degree[j] == 0 { order.append(j) }
                }
            }
            guard order.count == layers.count else { return nil }
        }

        func owner(_ layer: Layer, _ kind: LayerConstraint.Kind, _ layers: [Layer]) -> ID? {
            guard kind == .ik else { return layer.id }
            guard layer.type == .bone, let parent = layer.parentId, let i = indices[parent],
                layers[i].type == .bone
            else { return nil }
            return parent
        }
    }

    static func valid(_ layers: [Layer]) -> Bool { Plan(layers) != nil }

    static func targets(_ layer: Layer, _ kind: LayerConstraint.Kind, _ layers: [Layer]) -> [Layer] {
        guard let plan = Plan(layers, ignoring: layer.id), let id = plan.owner(layer, kind, layers),
            !plan.affected.contains(id), !plan.affected.contains(layer.id)
        else { return [] }
        var forbidden: Set<ID> = [id]
        var stack = [id]
        while let current = stack.popLast() {
            for child in plan.outgoing[current] ?? [] where forbidden.insert(child).inserted {
                stack.append(child)
            }
        }
        return layers.filter { !forbidden.contains($0.id) }
    }

    static func solve(_ layers: inout [Layer]) {
        guard layers.contains(where: { $0.constraint != nil }), let plan = Plan(layers) else { return }
        var matrices: [ID: CGAffineTransform] = [:]
        for i in plan.order {
            let layer = layers[i]
            let parent = layer.parentId.flatMap { matrices[$0] } ?? .identity
            if let driver = plan.drivers[layer.id], let rule = layers[driver].constraint, rule.strength > 0,
                let targetIndex = plan.indices[rule.targetId], let world = matrices[rule.targetId],
                abs(parent.a * parent.d - parent.b * parent.c) > 1e-12
            {
                let target = layers[targetIndex]
                let local = world.concatenating(parent.inverted())
                let goal = CGPoint(x: target.pivotX, y: target.pivotY).applying(local)
                let dx = goal.x - (layer.x + layer.pivotX), dy = goal.y - (layer.y + layer.pivotY)
                if dx.isFinite && dy.isFinite {
                    switch rule.kind {
                    case .follow:
                        layers[i].x += dx * rule.strength
                        layers[i].y += dy * rule.strength
                    case .copyRotation, .aim:
                        let a = rule.kind == .aim ? dx : local.a
                        let b = rule.kind == .aim ? dy : local.b
                        if hypot(a, b) > 1e-10 {
                            let angle = atan2(b, a) + (layer.scaleX < 0 ? .pi : 0)
                            layers[i].rotation = turn(layer.rotation, angle, rule.strength)
                        }
                    case .ik:
                        let pair = ik(upper: layer, lower: layers[driver], goal: goal, rule: rule)
                        layers[i] = pair.0
                        layers[driver] = pair.1
                    }
                }
            }
            matrices[layer.id] = layers[i].transform.concatenating(parent)
        }
    }

    /// Interpolate over the shortest arc. Stored layer angles are degrees.
    private static func turn(_ current: Double, _ radians: Double, _ strength: Double) -> Double {
        let delta = radians - current * .pi / 180
        return current + atan2(sin(delta), cos(delta)) * 180 / .pi * strength
    }

    private static func ik(upper: Layer, lower: Layer, goal: CGPoint, rule: LayerConstraint) -> (Layer, Layer) {
        let root = CGPoint(x: -upper.width / 2, y: 0).applying(upper.transform)
        let dx = goal.x - root.x, dy = goal.y - root.y
        let reach = hypot(dx, dy)
        let a = upper.width, b = lower.width * abs(lower.scaleX)
        guard reach.isFinite, a > 1e-8, b > 1e-8, abs(upper.scaleX * upper.scaleY) > 1e-10 else {
            return (upper, lower)
        }
        var first = upper, second = lower
        first.rotation = 0
        let matrix = first.transform
        let direction = (rule.flip ? -1.0 : 1.0) * (matrix.a * matrix.d < 0 ? -1.0 : 1.0)
        // Solve for the elbow in the upper bone's local space. Account for
        // nonuniform scale and shear before rotating the whole pair toward goal.
        func tip(_ bend: Double) -> CGPoint {
            let x = a + b * cos(bend), y = direction * b * sin(bend)
            return CGPoint(x: matrix.a * x + matrix.c * y, y: matrix.b * x + matrix.d * y)
        }
        var bend: Double
        if abs(abs(matrix.a) - abs(matrix.d)) < 1e-9 && abs(matrix.c) < 1e-9 {
            let distance = reach / abs(matrix.a)
            let cosine = (distance * distance - a * a - b * b) / (2 * a * b)
            bend = acos(min(1, max(-1, cosine)))
        } else {
            func error(_ angle: Double) -> Double {
                let p = tip(angle)
                return abs(hypot(p.x, p.y) - reach)
            }
            // Bracket a minimum over the chosen half-turn, then refine.
            let step = Double.pi / 32
            var best = 0.0
            for i in 1...32 {
                let angle = Double(i) * step
                if error(angle) < error(best) { best = angle }
            }
            var lo = max(0, best - step), hi = min(.pi, best + step)
            for _ in 0..<40 {
                let u = (lo * 2 + hi) / 3, v = (lo + hi * 2) / 3
                if error(u) < error(v) { hi = v } else { lo = u }
            }
            bend = (lo + hi) / 2
        }
        let p = tip(bend)
        let shoulder = atan2(dy, dx) - atan2(p.y, p.x)
        let elbow = direction * bend + (lower.scaleX < 0 ? .pi : 0)
        let t = rule.strength
        first.rotation = turn(upper.rotation, shoulder, t)
        first.pivotX = -a / 2
        first.pivotY = 0
        first.x = root.x + a / 2
        first.y = root.y
        // A newly parented bone may still have a gap. At full strength its
        // base coincides with the upper tip, independent of the original pivot.
        let joint = CGPoint(x: -lower.width / 2, y: 0).applying(lower.transform)
        second.pivotX = -lower.width / 2
        second.pivotY = 0
        second.x = joint.x + (a / 2 - joint.x) * t + lower.width / 2
        second.y = joint.y * (1 - t)
        second.rotation = turn(lower.rotation, elbow, t)
        return (first, second)
    }
}

#if os(macOS)
struct ConstraintSection: View {
    let editor: Editor
    let layer: Layer

    private func update<T>(_ key: WritableKeyPath<LayerConstraint, T>, _ value: T) {
        editor.updateLayer(layer.id) { $0.constraint?[keyPath: key] = value }
    }

    private func select(_ kind: LayerConstraint.Kind?) {
        guard let kind else { editor.updateLayer(layer.id) { $0.constraint = nil }; return }
        let choices = ConstraintSolver.targets(layer, kind, editor.board.layers)
        guard let first = choices.first(where: { $0.id == layer.constraint?.targetId }) ?? choices.last else {
            editor.notify("No independent target is available")
            return
        }
        editor.updateLayer(layer.id) {
            $0.constraint = LayerConstraint(
                targetId: first.id, kind: kind, strength: layer.constraint?.strength ?? 1)
        }
    }

    var body: some View {
        let parentBone =
            layer.type == .bone && editor.board.layers.contains { $0.id == layer.parentId && $0.type == .bone }
        VStack(alignment: .leading, spacing: 10) {
            Text("Constraint").font(.system(size: 12, weight: .semibold))
            Picker(
                "Constraint",
                selection: Binding(
                    get: { layer.constraint?.kind.rawValue ?? "" },
                    set: { select(LayerConstraint.Kind(rawValue: $0)) })
            ) {
                Text("None").tag("")
                ForEach(LayerConstraint.Kind.allCases, id: \.self) { kind in
                    Text(kind.rawValue).tag(kind.rawValue).disabled(kind == .ik && !parentBone)
                }
            }
            .labelsHidden().frame(maxWidth: .infinity)
            if let rule = layer.constraint {
                let choices = ConstraintSolver.targets(layer, rule.kind, editor.board.layers)
                Picker("Target", selection: Binding(get: { rule.targetId }, set: { update(\.targetId, $0) })) {
                    ForEach(choices.reversed()) { target in Text(target.name).tag(target.id) }
                }
                HStack(spacing: 7) {
                    Text("Strength").foregroundStyle(UI.muted)
                    Slider(value: Binding(get: { rule.strength }, set: { update(\.strength, $0) }), in: 0...1) {
                        Text("Strength")
                    } onEditingChanged: { editing in
                        if editing { editor.beginGesture() } else { editor.endGesture() }
                    }.labelsHidden()
                    Text(rule.strength.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit().frame(width: 38, alignment: .trailing)
                }
                if rule.kind == .ik {
                    Toggle("Reverse bend", isOn: Binding(get: { rule.flip }, set: { update(\.flip, $0) }))
                }
            } else if layer.type == .bone && !parentBone {
                Text("Parent this bone to another bone to enable two-bone IK.")
                    .font(.caption).foregroundStyle(UI.muted)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { UI.line.frame(height: 1) }
    }
}
#endif

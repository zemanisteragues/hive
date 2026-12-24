import Foundation

private struct ProjectIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@discardableResult
private func uniqueIds<T: Identifiable>(_ items: [T], _ kind: String) throws -> Set<ID> where T.ID == ID {
    var ids = Set<ID>()
    for item in items {
        guard !item.id.isEmpty, ids.insert(item.id).inserted else {
            throw ProjectIssue("A \(kind) has a missing or duplicate identifier.")
        }
    }
    return ids
}

private func coordinate(_ x: Double) -> Bool { x.isFinite && abs(x) <= 1_000_000_000 }
private func colorValue(_ value: String) -> Bool {
    if value == "none" { return true }
    let digits = value.first == "#" ? value.dropFirst() : value[...]
    return (digits.count == 6 || digits.count == 8) && digits.allSatisfy(\.isHexDigit)
}

extension Project {
    /// Check decoded references before the editor indexes boards and builds a scene.
    func validate() throws {
        guard version == 1 else {
            throw ProjectIssue("This version of Hive cannot read project version \(version).")
        }
        guard !boards.isEmpty else { throw ProjectIssue("This project has no artboards.") }
        try uniqueIds(boards, "board")
        for board in boards {
            guard (1...1_000_000).contains(board.width), (1...1_000_000).contains(board.height),
                colorValue(board.background)
            else {
                throw ProjectIssue("“\(board.name)” has an invalid size or background.")
            }
            guard !board.clips.isEmpty else { throw ProjectIssue("“\(board.name)” needs at least one timeline.") }
            if let game = board.game, !game.isValid {
                throw ProjectIssue("“\(board.name)” has invalid runner rules or courses.")
            }
            let layerIds = try uniqueIds(board.layers, "layer")
            let clipIds = try uniqueIds(board.clips, "timeline")
            try board.checkLayers()
            try LayoutSolver.validate(board.layers)
            guard MeshSolver.valid(board.layers) else {
                throw ProjectIssue("A layer has an invalid deformation mesh or bone binding.")
            }
            if board.layers.contains(where: { $0.constraint != nil }), !ConstraintSolver.valid(board.layers) {
                throw ProjectIssue(
                    "“\(board.name)” has a missing constraint target, conflicting bones or a dependency cycle.")
            }
            for clip in board.clips { try clip.checkTracks(layerIds) }
            try board.machine.checkGraph(clipIds: clipIds, layerIds: layerIds)
        }
    }
}

private extension Artboard {
    func checkLayers() throws {
        let index = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })
        // Resolve depths iteratively. A cyclic or deeply nested import never
        // gets to recursive painting, even if children precede their parents.
        var resolved: [ID: Int] = [:]
        for layer in layers {
            try layer.checkAppearance()
            if let source = layer.script {
                do { _ = try MotionScript(source) } catch {
                    throw ProjectIssue("“\(layer.name)” · \(error.localizedDescription)")
                }
            }
            var chain: [ID] = []
            var visited: Set<ID> = []
            var cursor: ID? = layer.id
            while let id = cursor, resolved[id] == nil {
                guard let node = index[id] else { throw ProjectIssue("“\(layer.name)” has a missing parent.") }
                guard visited.insert(id).inserted else {
                    throw ProjectIssue("“\(layer.name)” has a circular parent reference.")
                }
                chain.append(id)
                guard chain.count <= 128 else { throw ProjectIssue("This project exceeds 128 nested layers.") }
                cursor = node.parentId
            }
            var depth = cursor.flatMap { resolved[$0] } ?? 0
            guard depth + chain.count <= 128 else { throw ProjectIssue("This project exceeds 128 nested layers.") }
            for id in chain.reversed() {
                depth += 1
                resolved[id] = depth
            }
        }
    }
}

private extension Layer {
    func checkAppearance() throws {
        guard AnimProp.allCases.allSatisfy({ coordinate(self[$0]) }),
            width >= 0, height >= 0, strokeWidth >= 0, radius >= 0, blur >= 0, (0...1).contains(opacity),
            (3...256).contains(sides), (0...1).contains(innerRadius),
            (0...1_000_000).contains(fontSize), coordinate(fontWeight),
            colorValue(fill), colorValue(stroke)
        else {
            throw ProjectIssue("“\(name)” has invalid geometry or paint.")
        }
        guard let gradient else { return }
        // SVG user-space gradients may have endpoints outside the object bounds.
        guard [gradient.x1, gradient.y1, gradient.x2, gradient.y2].allSatisfy(coordinate),
            gradient.stops.count >= 2
        else {
            throw ProjectIssue("“\(name)” needs a valid gradient with at least two stops.")
        }
        var last = 0.0
        for stop in gradient.stops {
            guard (last...1).contains(stop.offset), colorValue(stop.color) else {
                throw ProjectIssue("“\(name)” has invalid or unordered gradient stops.")
            }
            last = stop.offset
        }
    }
}

private extension Clip {
    func checkTracks(_ layerIds: Set<ID>) throws {
        guard (1...240).contains(fps), (1...1_000_000).contains(duration) else {
            throw ProjectIssue("“\(name)” must have 1–1,000,000 frames and a frame rate of 1–240 fps.")
        }
        try uniqueIds(tracks, "track")
        var keyed: [ID: Set<AnimProp>] = [:]
        var keys = Set<ID>()
        for track in tracks {
            guard layerIds.contains(track.layerId), keyed[track.layerId, default: []].insert(track.prop).inserted
            else {
                throw ProjectIssue("“\(name)” has a duplicate track or references a missing layer.")
            }
            var frames = Set<Int>()
            for key in track.keys {
                guard !key.id.isEmpty, keys.insert(key.id).inserted, (0...duration).contains(key.frame),
                    frames.insert(key.frame).inserted, coordinate(key.value)
                else {
                    throw ProjectIssue("“\(name)” has an invalid or duplicate keyframe.")
                }
                if case let .cubic(x1, y1, x2, y2) = key.easing {
                    guard (0...1).contains(x1), (0...1).contains(x2), coordinate(y1), coordinate(y2) else {
                        throw ProjectIssue("“\(name)” has an invalid easing curve.")
                    }
                }
            }
        }
    }
}

private extension MachineData {
    func checkGraph(clipIds: Set<ID>, layerIds: Set<ID>) throws {
        let stateIds = try uniqueIds(states, "state")
        try uniqueIds(inputs, "machine input")
        try uniqueIds(transitions, "transition")
        try uniqueIds(listeners, "listener")
        try uniqueIds(bindings, "property binding")
        guard states.isEmpty ? entry.isEmpty : stateIds.contains(entry) else {
            throw ProjectIssue("The state machine has an invalid entry state.")
        }
        for state in states {
            guard clipIds.contains(state.clipId), coordinate(state.x), coordinate(state.y) else {
                throw ProjectIssue("“\(state.name)” has an invalid timeline or graph position.")
            }
        }
        let kinds = Dictionary(uniqueKeysWithValues: inputs.map { ($0.id, $0.type) })
        func accepts(_ id: ID, value: Double) -> Bool {
            guard let kind = kinds[id], value.isFinite else { return false }
            return kind == .number || value == 0 || value == 1
        }
        for input in inputs where !accepts(input.id, value: input.initial) {
            throw ProjectIssue("“\(input.name)” has an invalid initial value.")
        }
        for listener in listeners {
            guard listener.layerId.map({ layerIds.contains($0) }) ?? true,
                accepts(listener.inputId, value: listener.value),
                !listener.toggle || kinds[listener.inputId] == .boolean
            else {
                throw ProjectIssue("A listener has an invalid layer or input action.")
            }
        }
        var targets: [ID: Set<AnimProp>] = [:]
        for binding in bindings {
            guard let kind = kinds[binding.inputId], kind != .trigger, layerIds.contains(binding.layerId),
                binding.multiplier.isFinite, binding.offset.isFinite,
                targets[binding.layerId, default: []].insert(binding.prop).inserted
            else {
                throw ProjectIssue("A property binding has an invalid source, mapping or duplicate target.")
            }
        }
        for edge in transitions {
            try uniqueIds(edge.conditions, "condition")
            guard stateIds.contains(edge.from), stateIds.contains(edge.to),
                edge.exit.isFinite, edge.exit >= 0, edge.duration.isFinite, edge.duration >= 0,
                edge.conditions.allSatisfy({ accepts($0.inputId, value: $0.value) })
            else {
                throw ProjectIssue("A transition has an invalid state, condition or timing.")
            }
        }
    }
}

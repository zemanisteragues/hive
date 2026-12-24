#if os(macOS)
/// Compile one rigid component of an otherwise deforming rig to a web binding.
/// A shared rotation commutes with a weighted sum when the weights total one.
/// Apply its change *after* skinning, leaving the sampled joint motion intact.
enum LiveRig {
    static func preparing(_ board: Artboard) -> Artboard {
        guard board.machine.inputs.contains(where: { $0.type == .number }),
            board.layers.contains(where: { $0.mesh?.bindings.isEmpty == false }),
            !board.layers.contains(where: { $0.constraint != nil })
        else { return board }

        let scene = Scene(board.layers, solve: false)
        let bound = Set(board.machine.bindings.map(\.layerId))
        var movingOrigins = Set<ID>()
        var animatedBlur = Set<ID>()
        for clip in board.clips {
            for track in clip.tracks {
                switch track.prop {
                case .x, .y, .pivotX, .pivotY: movingOrigins.insert(track.layerId)
                case .blur: animatedBlur.insert(track.layerId)
                default: continue
                }
            }
        }

        // Both the artwork and the driver must be in the same coordinate system.
        // A shared, animated ancestor above that coordinate system is fine.
        func driver(_ mesh: MeshDeformation, of layer: Layer) -> Layer? {
            guard layer.type != .image, layer.gradient == nil, !layer.clip, layer.blur == 0,
                layer.script == nil, !bound.contains(layer.id), layer.layoutItem == nil,
                !animatedBlur.contains(layer.id),
                scene.children[layer.id] == nil, scene[layer.parentId]?.layout == nil,
                scene.lineage(layer.id).count < 128
            else { return nil }
            var totals = [Double](repeating: 0, count: mesh.offsets.count)
            var root: Layer?
            for binding in mesh.bindings where binding.weights.contains(where: { $0 > 0 }) {
                guard var bone = scene[binding.bone], !bound.contains(bone.id),
                    binding.weights.count == totals.count
                else { return nil }
                while bone.parentId != layer.parentId {
                    guard bone.script == nil, let parent = scene[bone.parentId], !bound.contains(parent.id)
                    else { return nil }
                    bone = parent
                }
                guard bone.type == .bone, bone.layoutItem == nil, !movingOrigins.contains(bone.id),
                    abs(bone.x + bone.pivotX) <= 1e9, abs(bone.y + bone.pivotY) <= 1e9,
                    root == nil || root?.id == bone.id
                else { return nil }
                root = bone
                for i in totals.indices { totals[i] += binding.weights[i] }
            }
            guard totals.allSatisfy({ abs($0 - 1) < 1e-10 }) else { return nil }
            return root
        }

        var ids = Set(scene.index.keys).union(board.machine.bindings.map(\.id))
        var serial = 0
        func nextID() -> ID {
            while true {
                serial += 1
                let id = "__hiveRig\(serial)"
                if ids.insert(id).inserted { return id }
            }
        }
        var result = board
        result.layers = []
        for var layer in board.layers {
            if let mesh = layer.mesh, let root = driver(mesh, of: layer),
                let source = root.script, let script = try? MotionScript(source),
                let offset = script.additiveRotation, offset.multiplier != 0,
                let input = board.machine.inputs.first(where: { $0.name == offset.name }),
                input.type == .number, abs(offset.multiplier * input.initial) <= 1e9
            {
                // MeshSVG already samples the initial input. The wrapper is the
                // identity at that value and is present only in this export copy.
                let wrapper = Layer(
                    id: nextID(), name: "Live rig", type: .group, parentId: layer.parentId,
                    pivotX: root.x + root.pivotX, pivotY: root.y + root.pivotY)
                result.layers.append(wrapper)
                layer.parentId = wrapper.id
                result.machine.bindings.append(
                    MachineBinding(
                        id: nextID(), inputId: input.id, layerId: wrapper.id, prop: .rotation,
                        multiplier: offset.multiplier, offset: -offset.multiplier * input.initial))
            }
            result.layers.append(layer)
        }
        return result
    }
}
#endif

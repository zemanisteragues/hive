#if os(macOS)
import AppKit

extension Editor {
    func select(_ ids: [ID]) {
        selection = ids
        let graph = Scene(board.layers, solve: false)
        for id in ids { expanded.formUnion(graph.lineage(id).dropFirst()) }
    }

    func toggleSelection(_ id: ID, extending: Bool) {
        if !extending {
            select([id])
        } else if selection.contains(id) {
            selection.removeAll { $0 == id }
        } else {
            select(selection + [id])
        }
    }

    func updateLayer(_ id: ID, _ body: (inout Layer) -> Void) {
        guard let i = board.layers.firstIndex(where: { $0.id == id }) else { return }
        mutateBoard { body(&$0.layers[i]) }
    }

    func setProperties(_ changes: [ID: [AnimProp: Double]]) {
        let c = clipIndex
        let current = currentFrame
        let animated = isAnimating
        mutateBoard { b in
            for i in b.layers.indices {
                let l = b.layers[i]
                guard let props = changes[l.id], !l.locked else { continue }
                for (prop, value) in props where value.isFinite {
                    if animated {
                        if current > 0,
                            !b.clips[c].tracks.contains(where: { $0.layerId == l.id && $0.prop == prop })
                        {
                            AnimationEngine.setKey(
                                &b.clips[c], layerId: l.id, prop: prop, frame: 0, value: l[prop])
                        }
                        AnimationEngine.setKey(
                            &b.clips[c], layerId: l.id, prop: prop, frame: current, value: value)
                    } else {
                        b.layers[i][prop] = value
                    }
                }
            }
        }
    }
    func hasKey(_ id: ID, _ prop: AnimProp) -> Bool {
        clip.tracks.contains {
            $0.layerId == id && $0.prop == prop && $0.keys.contains { $0.frame == currentFrame }
        }
    }
    func toggleKey(_ layer: Layer, _ prop: AnimProp) {
        let c = clipIndex
        let f = currentFrame
        mutateBoard { b in
            if let i = b.clips[c].tracks.firstIndex(where: { $0.layerId == layer.id && $0.prop == prop }),
                let j = b.clips[c].tracks[i].keys.firstIndex(where: { $0.frame == f })
            {
                b.clips[c].tracks[i].keys.remove(at: j)
                if b.clips[c].tracks[i].keys.isEmpty { b.clips[c].tracks.remove(at: i) }
            } else {
                AnimationEngine.setKey(&b.clips[c], layerId: layer.id, prop: prop, frame: f, value: layer[prop])
            }
        }
    }
    func insert(_ layers: [Layer]) {
        guard let first = layers.first else { return }
        mutateBoard { $0.layers.append(contentsOf: layers) }
        select([first.id])
        tool = .select
    }

    func nudge(_ dx: Double, _ dy: Double) {
        let graph = scene
        var changes: [ID: [AnimProp: Double]] = [:]
        for id in selection {
            guard let layer = graph[id] else { continue }
            changes[id] = [.x: layer.x + dx, .y: layer.y + dy]
        }
        setProperties(changes)
    }

    func deleteLayers() {
        let targets = selection.filter { id in !board.layers.contains { $0.id == id && $0.locked } }
        let ids = Scene(board.layers).subtree(targets)
        mutateBoard { b in
            b.layers.removeAll { ids.contains($0.id) }
            for i in b.clips.indices { b.clips[i].tracks.removeAll { ids.contains($0.layerId) } }
        }
    }

    private static let pasteType = NSPasteboard.PasteboardType("app.hive.layers")
    private struct Fragment: Codable { var layers: [Layer]; var clips: [Clip] }

    private func fragment() -> Fragment {
        let ids = Scene(board.layers).subtree(selection)
        return Fragment(
            layers: board.layers.filter { ids.contains($0.id) },
            clips: board.clips.map { clip in
                var copy = clip
                copy.tracks.removeAll { !ids.contains($0.layerId) }
                return copy
            })
    }
    func copyLayers() {
        guard !selection.isEmpty, let data = try? JSONEncoder().encode(fragment()) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: Self.pasteType)
    }
    func pasteLayers() {
        guard let data = NSPasteboard.general.data(forType: Self.pasteType),
            let f = try? JSONDecoder().decode(Fragment.self, from: data)
        else { return }
        duplicate(f)
    }
    func duplicateLayers() { duplicate(fragment()) }
    private func duplicate(_ content: Fragment) {
        var map: [ID: ID] = [:]
        for l in content.layers { map[l.id] = uid() }
        let offsetIds = Set(content.layers.filter { $0.parentId.flatMap { map[$0] } == nil }.map(\.id))
        guard !offsetIds.isEmpty, map.count == content.layers.count else { return }
        let existing = Set(board.layers.map(\.id))
        let layers = content.layers.map { l in
            var new = l
            guard let copyId = map[l.id] else { return l }
            new.id = copyId
            new.mesh?.remapBones(map)
            if let target = l.constraint?.targetId {
                if let mapped = map[target] {
                    new.constraint?.targetId = mapped
                } else if !existing.contains(target) {
                    new.constraint = nil
                }
            }
            new.parentId = l.parentId.flatMap { map[$0] ?? (existing.contains($0) ? $0 : nil) }
            if offsetIds.contains(l.id) {
                new.name += " copy"
                new.x += 18
                new.y += 18
            }
            return new
        }
        var proof = board
        proof.layers += layers
        MeshSolver.reconcile(&proof.layers)
        do { try Project(boards: [proof]).validate() } catch { problem = error.localizedDescription; return }
        mutateBoard { b in
            b.layers += layers
            for c in b.clips.indices {
                guard let clip = content.clips.first(where: { $0.id == b.clips[c].id }) else { continue }
                for track in clip.tracks {
                    guard let id = map[track.layerId] else { continue }
                    let delta = offsetIds.contains(track.layerId) && [.x, .y].contains(track.prop) ? 18.0 : 0
                    let keys = track.keys.filter { $0.frame <= b.clips[c].duration }.map {
                        Keyframe(frame: $0.frame, value: $0.value + delta, easing: $0.easing)
                    }
                    if !keys.isEmpty { b.clips[c].tracks.append(Track(layerId: id, prop: track.prop, keys: keys)) }
                }
            }
        }
        select(offsetIds.compactMap { map[$0] })
    }
    func reorder(_ id: ID, direction: Int) {
        guard let i = board.layers.firstIndex(where: { $0.id == id }) else { return }
        let siblings = board.layers.indices.filter { board.layers[$0].parentId == board.layers[i].parentId }
        guard let pos = siblings.firstIndex(of: i), siblings.indices.contains(pos + direction) else { return }
        mutateBoard { $0.layers.swapAt(i, siblings[pos + direction]) }
    }
    func groupSelection() {
        let layers = board.layers.filter { selection.contains($0.id) }
        guard let first = layers.first, layers.allSatisfy({ $0.parentId == first.parentId && !$0.locked }) else {
            notify("Select unlocked layers under the same parent")
            return
        }
        let bounds = layers.reduce(CGRect.null) { $0.union($1.bounds.applying($1.transform)) }
        let group = Layer(
            name: "Group", type: .group, parentId: first.parentId, x: bounds.midX, y: bounds.midY,
            width: bounds.width, height: bounds.height)
        let selected = Set(selection)
        mutateBoard { b in
            let position = b.layers.lastIndex { selected.contains($0.id) } ?? 0
            b.layers.insert(group, at: position)
            for i in b.layers.indices where selected.contains(b.layers[i].id) {
                b.layers[i].parentId = group.id
                b.layers[i].x -= group.x
                b.layers[i].y -= group.y
            }
            b.offsetKeys(selected, x: -group.x, y: -group.y)
        }
        if board.layers.contains(where: { $0.id == group.id }) {
            expanded.insert(group.id)
            select([group.id])
        }
    }

    /// Bind layers to a group or bone while retaining their design-space transforms.
    func reparent(_ id: ID, to parent: ID?) {
        let graph = Scene(board.layers, solve: false)
        guard let l = graph[id], !l.locked, !graph.lineage(parent).contains(id), l.parentId != parent else {
            return
        }
        let m = graph.world(id).concatenating(graph.world(parent).inverted())
        let scale = hypot(m.a, m.b)
        guard scale > 0.00001 else { return }
        let x = m.tx + (m.a - 1) * l.pivotX + m.c * l.pivotY
        let y = m.ty + m.b * l.pivotX + (m.d - 1) * l.pivotY
        let sy = (m.a * m.d - m.b * m.c) / scale
        guard abs(sy) > 0.00001, let i = graph.index[id] else { return }
        mutateBoard { b in
            if l.constraint?.kind == .ik && graph[parent]?.type != .bone { b.layers[i].constraint = nil }
            b.layers[i].parentId = parent
            b.layers[i].x = x
            b.layers[i].y = y
            b.layers[i].scaleX = scale
            b.layers[i].scaleY = sy
            b.layers[i].rotation = atan2(m.b, m.a) * 180 / .pi
            b.layers[i].skewX = atan((m.a * m.c + m.b * m.d) / (scale * sy)) * 180 / .pi
            b.offsetKeys([id], x: x - l.x, y: y - l.y)
        }
        select([id])
    }
}

extension Artboard {
    mutating func offsetKeys(_ ids: Set<ID>, x: Double, y: Double) {
        for c in clips.indices {
            for i in clips[c].tracks.indices where ids.contains(clips[c].tracks[i].layerId) {
                let prop = clips[c].tracks[i].prop
                guard [.x, .y].contains(prop) else { continue }
                for j in clips[c].tracks[i].keys.indices { clips[c].tracks[i].keys[j].value += prop == .x ? x : y }
            }
        }
    }
}
#endif

import CoreGraphics
import Foundation

/// One line of a lint report. `path` runs from the artboard to the layer or track.
struct LintFinding: Hashable, Sendable {
    enum Severity: String, Sendable { case error, warning, note }
    var severity: Severity
    var path: [String]
    var message: String

    var line: String {
        let label = severity.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0)
        return "\(label)  \(path.joined(separator: " › ")): \(message)"
    }
}

/// Checks a decoded project and says what is wrong and where. Errors are
/// problems Hive refuses to open. Warnings are artwork or motion that can
/// never be seen. Notes list features Hive Studio cannot edit.
enum ProjectLint {
    /// Hive Studio's limits, from Studio/model.js.
    private enum Studio {
        static let layers = 500
        static let keys = 20_000
        static let dimension = 4096.0
        static let bytes = 8 * 1024 * 1024
    }
    private static let samples = 200
    private static let repeats = 6

    static func findings(in project: Project, bytes: Int = 0) -> [LintFinding] {
        var found: [LintFinding] = []
        if project.version != 1 {
            found.append(
                .init(
                    severity: .error, path: [project.name],
                    message: "project version \(project.version) is not supported. This Hive reads version 1."))
        }
        if project.boards.isEmpty {
            found.append(.init(severity: .error, path: [project.name], message: "the project has no artboards."))
        }
        for id in duplicates(project.boards.map(\.id)) {
            found.append(
                .init(
                    severity: .error, path: [project.name], message: "two artboards share the identifier “\(id)”.")
            )
        }
        for board in project.boards { found += structure(board) }
        guard !found.contains(where: { $0.severity == .error }) else { return found }
        do {
            try project.validate()
        } catch {
            return found + [.init(severity: .error, path: [project.name], message: error.localizedDescription)]
        }
        for board in project.boards {
            found += motion(board)
            found += studio(board)
        }
        if bytes > Studio.bytes {
            found.append(
                .init(
                    severity: .note, path: [project.name],
                    message: "Hive Studio opens projects up to 8 MiB. This one is \(megabytes(bytes))."))
        }
        return found
    }

    // MARK: Errors

    private static func structure(_ board: Artboard) -> [LintFinding] {
        var found: [LintFinding] = []
        func fail(_ path: [String], _ message: String) {
            found.append(.init(severity: .error, path: [board.name] + path, message: message))
        }
        if !(1...1_000_000).contains(board.width) || !(1...1_000_000).contains(board.height) {
            fail([], "size \(number(board.width)) × \(number(board.height)) must be 1–1,000,000 on each side.")
        }
        if !colorValue(board.background) { fail([], "background \(colorHint(board.background))") }
        if board.clips.isEmpty { fail([], "the artboard needs at least one timeline.") }

        let names = labels(board)
        let above = Dictionary(board.layers.map { ($0.id, $0.parentId) }, uniquingKeysWith: { first, _ in first })
        for id in duplicates(board.layers.map(\.id)) {
            fail(
                [names[id] ?? quoted(id)],
                id.isEmpty ? "a layer has no identifier." : "two layers share the identifier “\(id)”.")
        }
        for layer in board.layers {
            let path = [names[layer.id] ?? quoted(layer.name)]
            for prop in AnimProp.allCases {
                let value = layer[prop]
                if !value.isFinite {
                    fail(path, "\(prop.rawValue) is not a finite number.")
                } else if abs(value) > 1_000_000_000 {
                    fail(path, "\(prop.rawValue) \(number(value)) is outside ±1,000,000,000.")
                }
            }
            for prop in [AnimProp.width, .height, .strokeWidth, .radius, .blur] where layer[prop] < 0 {
                fail(path, "\(prop.rawValue) \(number(layer[prop])) must not be negative.")
            }
            if layer.opacity.isFinite, !(0...1).contains(layer.opacity) {
                fail(path, "opacity \(number(layer.opacity)) must be from 0 to 1.")
            }
            if !(3...256).contains(layer.sides) { fail(path, "sides \(layer.sides) must be from 3 to 256.") }
            if !(0...1).contains(layer.innerRadius) {
                fail(path, "innerRadius \(number(layer.innerRadius)) must be from 0 to 1.")
            }
            if !(0...1_000_000).contains(layer.fontSize) {
                fail(path, "fontSize \(number(layer.fontSize)) must be from 0 to 1,000,000.")
            }
            if !colorValue(layer.fill) { fail(path, "fill \(colorHint(layer.fill))") }
            if !colorValue(layer.stroke) { fail(path, "stroke \(colorHint(layer.stroke))") }
            if let gradient = layer.gradient {
                if gradient.stops.count < 2 { fail(path, "the gradient needs at least two stops.") }
                var last = 0.0
                for (index, stop) in gradient.stops.enumerated() {
                    if !colorValue(stop.color) {
                        fail(path, "gradient stop \(index + 1) \(colorHint(stop.color))")
                    }
                    if !(last...1).contains(stop.offset) {
                        fail(
                            path,
                            "gradient stop \(index + 1) has offset \(number(stop.offset)). Offsets run from 0 to 1 in order."
                        )
                    }
                    last = max(last, stop.offset)
                }
            }
            if let parent = layer.parentId {
                if names[parent] == nil {
                    fail(path, "the parent “\(parent)” does not exist.")
                } else {
                    var seen: Set<ID> = [layer.id]
                    var cursor: ID? = parent
                    while let id = cursor {
                        guard seen.insert(id).inserted else {
                            fail(path, "the layer is its own ancestor. Break the parent loop.")
                            break
                        }
                        cursor = above[id] ?? nil
                    }
                }
            }
        }

        for id in duplicates(board.clips.map(\.id)) { fail([], "two timelines share the identifier “\(id)”.") }
        for clip in board.clips {
            if !(1...240).contains(clip.fps) { fail([clip.name], "\(clip.fps) fps must be from 1 to 240.") }
            if !(1...1_000_000).contains(clip.duration) {
                fail([clip.name], "a duration of \(clip.duration) frames must be from 1 to 1,000,000.")
            }
            var targets = Set<String>()
            for track in clip.tracks {
                guard let name = names[track.layerId] else {
                    fail(
                        [clip.name, "track “\(track.id)”"],
                        "the track animates a missing layer “\(track.layerId)”.")
                    continue
                }
                let path = [clip.name, "\(name) \(track.prop.rawValue)"]
                if !targets.insert(track.layerId + "/" + track.prop.rawValue).inserted {
                    fail(path, "two tracks animate this property. Merge their keys.")
                }
                var frames = Set<Int>()
                for key in track.keys {
                    if !(0...clip.duration).contains(key.frame) {
                        fail(path, "the key at frame \(key.frame) is outside the timeline (0–\(clip.duration)).")
                    } else if !frames.insert(key.frame).inserted {
                        fail(path, "two keys sit on frame \(key.frame).")
                    }
                    if !key.value.isFinite || abs(key.value) > 1_000_000_000 {
                        fail(path, "the key at frame \(key.frame) has an unusable value.")
                    }
                    if case let .cubic(x1, _, x2, _) = key.easing, !(0...1).contains(x1) || !(0...1).contains(x2) {
                        fail(path, "the easing curve at frame \(key.frame) has an x control point outside 0–1.")
                    }
                }
            }
        }
        return found
    }

    // MARK: Warnings

    private static func motion(_ board: Artboard) -> [LintFinding] {
        var found: [LintFinding] = []
        func warn(_ path: [String], _ message: String) {
            found.append(.init(severity: .warning, path: [board.name] + path, message: message))
        }
        let names = labels(board)

        var flat: [(path: [String], message: String)] = []
        for clip in board.clips {
            for track in clip.tracks where track.keys.count > 1 {
                let first = track.keys[0].value
                guard track.keys.allSatisfy({ $0.value == first }) else { continue }
                flat.append(
                    (
                        [clip.name, "\(names[track.layerId] ?? quoted(track.layerId)) \(track.prop.rawValue)"],
                        "all \(track.keys.count) keys hold \(number(first)), so the track never changes."
                    ))
            }
        }
        for item in flat.prefix(repeats) { warn(item.path, item.message) }
        if flat.count > repeats { warn([], "\(flat.count - repeats) more tracks never change.") }

        // Hidden layers are deliberate, so they and their children are left alone.
        let index = Dictionary(
            board.layers.indices.map { (board.layers[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        var skipped = [Bool](repeating: false, count: board.layers.count)
        for (i, layer) in board.layers.enumerated() {
            var cursor: ID? = layer.id
            while let id = cursor, let at = index[id] {
                if board.layers[at].hidden { skipped[i] = true }
                cursor = board.layers[at].parentId
            }
        }
        let parents = Set(board.layers.compactMap(\.parentId))
        let keyed = Set(board.clips.flatMap { $0.tracks.map { $0.layerId + "/" + $0.prop.rawValue } })

        var extents: [CGRect?] = board.layers.map(extent)
        var lit = [Bool](repeating: false, count: board.layers.count)
        var shown = [Bool](repeating: false, count: board.layers.count)
        let frame = CGRect(x: 0, y: 0, width: board.width, height: board.height)
        for clip in board.clips {
            var engine = AnimationEngine(layers: board.layers, clip: clip, inputs: board.machine.inputs)
            var layers = board.layers
            for sample in sampleFrames(clip) {
                engine.apply(frame: Double(sample), to: &layers)
                let scene = Scene(layers, board: board)
                var world = [(CGAffineTransform, Double)?](repeating: nil, count: scene.layers.count)
                func resolve(_ at: Int, depth: Int = 0) -> (CGAffineTransform, Double) {
                    if let known = world[at] { return known }
                    let layer = scene.layers[at]
                    var matrix = layer.transform
                    var alpha = layer.opacity
                    if depth < 128, let parent = layer.parentId.flatMap({ scene.index[$0] }) {
                        let above = resolve(parent, depth: depth + 1)
                        matrix = matrix.concatenating(above.0)
                        alpha *= above.1
                    }
                    world[at] = (matrix, alpha)
                    return (matrix, alpha)
                }
                for at in scene.layers.indices where !skipped[at] {
                    let layer = scene.layers[at]
                    if layer.opacity > 0 { lit[at] = true }
                    guard !shown[at] else { continue }
                    // Sizes can be keyed, so shapes are measured at every sample.
                    if layer.type != .path, layer.type != .text { extents[at] = extent(layer) }
                    guard let box = extents[at] else { continue }
                    let (matrix, alpha) = resolve(at)
                    if alpha > 0, box.applying(matrix).intersects(frame) { shown[at] = true }
                }
            }
        }

        var dark: Set<ID> = []
        var unseen: [(path: [String], message: String)] = []
        for (at, layer) in board.layers.enumerated() where !skipped[at] {
            let path = [names[layer.id] ?? quoted(layer.name)]
            if layer.type == .group {
                if !parents.contains(layer.id) { warn(path, "the group has no layers.") }
            }
            if !lit[at] {
                dark.insert(layer.id)
                warn(path, "opacity stays at 0 in every timeline, so the layer is never visible.")
                continue
            }
            guard layer.type != .group, layer.type != .bone else { continue }
            if let reason = blank(layer, keyed: keyed) {
                warn(path, reason)
                continue
            }
            if !shown[at] {
                // A child of a layer that is never visible has already been explained.
                var cursor = layer.parentId
                var covered = false
                while let id = cursor, let parent = index[id] {
                    if dark.contains(id) { covered = true }
                    cursor = board.layers[parent].parentId
                }
                if !covered {
                    unseen.append(
                        (
                            path,
                            "the layer never overlaps the artboard (\(number(board.width)) × \(number(board.height))) in any timeline."
                        ))
                }
            }
        }
        for item in unseen.prefix(repeats) { warn(item.path, item.message) }
        if unseen.count > repeats { warn([], "\(unseen.count - repeats) more layers never overlap the artboard.") }
        return found
    }

    /// Why a visible shape paints nothing, if it does.
    private static func blank(_ layer: Layer, keyed: Set<String>) -> String? {
        func animated(_ prop: AnimProp) -> Bool { keyed.contains(layer.id + "/" + prop.rawValue) }
        switch layer.type {
        case .path where layer.d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            return "the path has no outline (d is empty)."
        case .text where layer.text.isEmpty:
            return "the text layer has no text."
        case .rect, .ellipse, .polygon, .star, .image:
            if layer.width == 0, !animated(.width) { return "width is 0, so the shape draws nothing." }
            if layer.height == 0, !animated(.height) { return "height is 0, so the shape draws nothing." }
        default: break
        }
        guard layer.type != .image else { return nil }
        let filled = layer.gradient != nil || !transparent(layer.fill)
        let stroked = !transparent(layer.stroke) && (layer.strokeWidth > 0 || animated(.strokeWidth))
        return filled || stroked ? nil : "the layer has no visible fill or stroke, so it draws nothing."
    }

    private static func transparent(_ color: String) -> Bool {
        if color == "none" { return true }
        let digits = color.first == "#" ? color.dropFirst() : color[...]
        return digits.count == 8 && digits.hasSuffix("00")
    }

    /// Local bounds of what a layer paints, padded for its stroke and glow.
    private static func extent(_ layer: Layer) -> CGRect? {
        var box: CGRect
        switch layer.type {
        case .group, .bone: return nil
        case .path:
            box = layer.unwarpedShape.boundingBoxOfPath
            guard !box.isNull, !box.isInfinite else { return nil }
        case .text:
            let width = max(layer.width, layer.fontSize * 0.6 * Double(layer.text.count))
            let height = max(layer.height, layer.fontSize * 1.3)
            box = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        default: box = layer.bounds
        }
        let pad = layer.strokeWidth / 2 + layer.blur + 0.5
        return box.insetBy(dx: -pad, dy: -pad)
    }

    /// Every key frame and the midpoints between them, plus an even spread.
    private static func sampleFrames(_ clip: Clip) -> [Int] {
        var frames = Set(clip.tracks.flatMap { $0.keys.map(\.frame) }.filter { (0...clip.duration).contains($0) })
        for step in 0...24 { frames.insert(clip.duration * step / 24) }
        let sorted = frames.sorted()
        for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > 1 { frames.insert((a + b) / 2) }
        let all = frames.sorted()
        guard all.count > samples else { return all }
        return (0..<samples).map { all[$0 * (all.count - 1) / (samples - 1)] }
    }

    // MARK: Notes

    private static func studio(_ board: Artboard) -> [LintFinding] {
        var reasons: [String] = []
        func some(_ kind: String, _ layers: [Layer]) {
            guard let first = layers.first else { return }
            let others = layers.count - 1
            let rest = others == 0 ? "uses" : "and \(others) other layer\(others == 1 ? "" : "s") use"
            reasons.append("\(quoted(first.name)) \(rest) \(kind)")
        }
        if board.layers.count > Studio.layers {
            reasons.append("the artboard has \(board.layers.count) layers (Studio opens up to \(Studio.layers))")
        }
        if max(board.width, board.height) > Studio.dimension {
            reasons.append("the artboard is larger than 4,096 pixels on a side")
        }
        for clip in board.clips {
            let keys = clip.tracks.reduce(0) { $0 + $1.keys.count }
            if keys > Studio.keys {
                reasons.append("“\(clip.name)” has \(keys) keys (Studio opens up to 20,000)")
            }
        }
        some("a radial gradient", board.layers.filter { $0.gradient?.type == .radial })
        some("a constraint", board.layers.filter { $0.constraint != nil })
        some("automatic layout", board.layers.filter { $0.layout != nil || $0.layoutItem != nil })
        some("a motion script", board.layers.filter { $0.script != nil })
        if board.game != nil { reasons.append("the artboard is a runner game") }
        return reasons.map {
            .init(severity: .note, path: [board.name], message: "Hive Studio will not open this project: \($0).")
        }
    }

    // MARK: Text

    private static func duplicates(_ ids: [ID]) -> [ID] {
        var seen = Set<ID>()
        var repeated: [ID] = []
        for id in ids where id.isEmpty || !seen.insert(id).inserted {
            if !repeated.contains(id) { repeated.append(id) }
        }
        return repeated
    }

    /// A quoted name for each layer, with its identifier when the name is shared.
    private static func labels(_ board: Artboard) -> [ID: String] {
        let counts = Dictionary(board.layers.map { ($0.name, 1) }, uniquingKeysWith: +)
        return Dictionary(
            board.layers.map { ($0.id, counts[$0.name] == 1 ? quoted($0.name) : "\(quoted($0.name)) (\($0.id))") },
            uniquingKeysWith: { first, _ in first })
    }

    private static func quoted(_ name: String) -> String { "“\(name.isEmpty ? "unnamed" : name)”" }

    private static func colorHint(_ value: String) -> String {
        "“\(value)” is not a colour. Use #RRGGBB, #RRGGBBAA or none."
    }

    static func number(_ value: Double) -> String {
        guard value.isFinite else { return String(describing: value) }
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() && abs(rounded) < 1e15 ? String(Int(rounded)) : String(rounded)
    }

    static func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MiB", Double(bytes) / 1_048_576)
    }
}

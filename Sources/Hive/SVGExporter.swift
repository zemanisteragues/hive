#if os(macOS)
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Standalone SVG documents. Motion uses native SMIL elements and the exported
/// file never loads a script, a project file, or an image from a remote source.
final class SVGExporter {
    static func data(_ board: Artboard, layers: [Layer]) -> Data {
        SVGExporter(board: board, layers: layers, clip: nil).write(board)
    }

    static func animatedData(
        _ board: Artboard, clip: Clip, interactive: Bool = false, compactIndices: [ID: Int]? = nil
    ) -> Data {
        var layers = board.layers
        var engine = AnimationEngine(layers: layers, clip: clip, inputs: board.machine.inputs)
        engine.apply(frame: 0, to: &layers)
        let motion = bakeDrivenTracks(board, clip: clip, engine: &engine)
        var pose = Scene(layers, board: board).layers
        for index in pose.indices { pose[index].script = nil }
        return SVGExporter(
            board: board, layers: pose, clip: motion, authoredClip: clip, interactive: interactive,
            compactIndices: compactIndices
        ).write(board)
    }

    /// SMIL has no rig or layout solver. Bake the affected properties into bounded, linear samples.
    private static func bakeDrivenTracks(_ board: Artboard, clip: Clip, engine: inout AnimationEngine) -> Clip {
        let source = board.layers
        var targets: [ID: Set<AnimProp>] = [:]
        for (id, props) in engine.drivenProperties { targets[id] = props }
        let containers = Set(source.filter { $0.layout != nil }.map(\.id))
        for layer in source where layer.layoutItem != nil || layer.parentId.map(containers.contains) == true {
            targets[layer.id, default: []].formUnion(
                layer.type == .path ? [.x, .y, .scaleX, .scaleY] : [.x, .y, .width, .height])
        }
        for l in source {
            guard let rule = l.constraint else { continue }
            switch rule.kind {
            case .aim, .copyRotation: targets[l.id, default: []].insert(.rotation)
            case .follow: targets[l.id, default: []].formUnion([.x, .y])
            case .ik:
                let props: Set<AnimProp> = [.x, .y, .rotation, .pivotX, .pivotY]
                targets[l.id, default: []].formUnion(props)
                if let parent = l.parentId { targets[parent, default: []].formUnion(props) }
            }
        }
        guard !targets.isEmpty else { return clip }
        var result = clip
        result.tracks.removeAll { targets[$0.layerId]?.contains($0.prop) == true }
        var tracks: [Track] = []
        var indices: [Int] = []
        for i in source.indices {
            guard let props = targets[source[i].id] else { continue }
            for prop in AnimProp.allCases where props.contains(prop) {
                tracks.append(Track(layerId: source[i].id, prop: prop, keys: []))
                indices.append(i)
            }
        }
        let steps = min(clip.duration, max(1, min(3600, 100000 / max(1, tracks.count))))
        for k in 0...steps {
            let frame = k * clip.duration / steps
            var layers = source
            engine.apply(frame: Double(frame), to: &layers)
            layers = Scene(layers, board: board).layers
            for j in tracks.indices {
                let prop = tracks[j].prop
                var value = layers[indices[j]][prop]
                if prop == .rotation, let previous = tracks[j].keys.last?.value {
                    value -= 360 * ((value - previous) / 360).rounded()
                }
                tracks[j].keys.append(Keyframe(id: "", frame: frame, value: value, easing: .linear))
            }
        }
        result.tracks += tracks.filter { t in t.keys.contains { $0.value != t.keys.first?.value } }
        return result
    }

    private let scene: Scene
    private let board: Artboard
    private let authoredClip: Clip?
    private let interactive: Bool
    private let compactIndices: [ID: Int]?
    private let clip: Clip?
    private let tracks: [ID: [Track]]
    private var definitions = ""

    private init(
        board: Artboard, layers: [Layer], clip: Clip?, authoredClip: Clip? = nil, interactive: Bool = false,
        compactIndices: [ID: Int]? = nil
    ) {
        self.scene = Scene(layers, board: board, solve: clip == nil)
        self.board = board
        self.authoredClip = authoredClip
        self.interactive = interactive
        self.compactIndices = compactIndices
        self.clip = clip
        self.tracks = Dictionary(grouping: clip?.tracks ?? [], by: \.layerId)
    }

    private func write(_ board: Artboard) -> Data {
        let w = number(board.width), h = number(board.height)
        var body = ""
        if board.background != "none" {
            let name = compactIndices == nil ? attribute("data-name", "Background") : ""
            body +=
                #"<rect\#(name) width="\#(w)" height="\#(h)"\#(color("fill", board.background))/>"#
        }
        for i in scene.children[nil] ?? [] { body += element(i) }
        let defs = definitions.isEmpty ? "" : "<defs>\(definitions)</defs>"
        let source = """
            <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="\(w)" height="\(h)" viewBox="0 0 \(w) \(h)">
            <title>\(escape(board.name))</title>
            \(defs)
            \(body)
            </svg>
            """
        return Data(source.utf8)
    }

    private func element(_ i: Int) -> String {
        let layer = scene.layers[i]
        let descendants = scene.children[layer.id] ?? []
        var animations: [AnimProp: Series] = [:]
        if let clip {
            for track in tracks[layer.id] ?? [] {
                animations[track.prop] = Series(layer: layer, track: track, clip: clip)
            }
        }
        var bindings = Set<AnimProp>()
        if interactive {
            for binding in board.machine.bindings where binding.layerId == layer.id {
                bindings.insert(binding.prop)
                animations[binding.prop] = nil
            }
        }
        let container = !descendants.isEmpty || layer.type == .group || layer.type == .bone
        var attributes = compactIndices == nil ? attribute("data-name", layer.name) : ""
        if let compactIndices {
            if let index = compactIndices[layer.id] { attributes = attribute("data-i", String(index)) }
        } else if interactive {
            attributes += attribute("data-hive-index", String(i))
            if layer.type == .group || layer.type == .bone { attributes += attribute("data-group", "true") }
        }
        var content = ""
        if layer.hidden { attributes += attribute("display", "none") }
        if layer.opacity != 1 || animations[.opacity] != nil {
            attributes += attribute("opacity", number(layer.opacity))
            content += animations[.opacity]?.element("opacity") ?? ""
        }
        if ["Multiply", "Screen", "Overlay", "Add"].contains(layer.blend) {
            let mode = layer.blend == "Add" ? "plus-lighter" : layer.blend.lowercased()
            attributes += attribute("style", "mix-blend-mode:\(mode)")
        }
        if layer.clip {
            let rect = rectangle(layer, animations: animations)
            definitions += "<clipPath id=\"clip\(i)\">\(rect)</clipPath>"
            attributes += attribute("clip-path", "url(#clip\(i))")
        }
        if layer.blur > 0 || animations[.blur] != nil || bindings.contains(.blur) {
            let motion = animations[.blur]?.element("stdDeviation") { number(max(0, $0) / 2) } ?? ""
            let shadow = color("flood-color", layer.fill)
            definitions += """
                <filter id="blur\(i)" x="-50%" y="-50%" width="200%" height="200%">
                <feDropShadow dx="0" dy="0" stdDeviation="\(number(layer.blur / 2))"\(shadow)>\(motion)</feDropShadow>
                </filter>
                """
            attributes += attribute("filter", "url(#blur\(i))")
        }

        let transforms: [(AnimProp, String, Double, (Double) -> String)] = [
            (.x, "translate", 0, { "\(number($0)) 0" }), (.y, "translate", 0, { "0 \(number($0))" }),
            (.pivotX, "translate", 0, { "\(number($0)) 0" }), (.pivotY, "translate", 0, { "0 \(number($0))" }),
            (.rotation, "rotate", 0, number), (.skewX, "skewX", 0, number),
            (.scaleX, "scale", 1, { "\(number($0)) 1" }), (.scaleY, "scale", 1, { "1 \(number($0))" }),
            (.pivotX, "translate", 0, { "\(number(-$0)) 0" }), (.pivotY, "translate", 0, { "0 \(number(-$0))" }),
        ]
        let moving = transforms.contains { animations[$0.0] != nil || bindings.contains($0.0) }
        if !moving && !layer.transform.isIdentity {
            let m = layer.transform
            let values = [m.a, m.b, m.c, m.d, m.tx, m.ty].map { number($0) }.joined(separator: " ")
            attributes += attribute("transform", "matrix(\(values))")
        }
        if layer.type != .group && layer.type != .bone {
            content =
                shape(
                    layer, index: i, animations: animations,
                    attributes: container ? "" : attributes, content: container ? "" : content)
                + (container ? content : "")
        }
        for child in descendants { content += element(child) }
        if container { content = "<g\(attributes)>\(content)</g>" }
        // Independent axes can have unrelated key times and curves. Separate
        // transform nodes compose their effects without additive SMIL semantics.
        if moving {
            for (order, transformPart) in transforms.reversed().enumerated() {
                let (prop, type, initial, format) = transformPart
                guard layer[prop] != initial || animations[prop] != nil || bindings.contains(prop) else {
                    continue
                }
                let transform = "\(type)(\(format(layer[prop])))"
                let animation = animations[prop]?.element("transform", type: type, format: format) ?? ""
                var metadata = ""
                if bindings.contains(prop) {
                    metadata = attribute("data-binding", "\(i).\(prop.rawValue)")
                    if order < 2 { metadata += attribute("data-inverse", "true") }
                }
                content = "<g transform=\"\(transform)\"\(metadata)>\(animation)\(content)</g>"
            }
        }
        return content
    }

    private func rectangle(
        _ layer: Layer, animations: [AnimProp: Series],
        tag: String = "rect", attributes: String = "", content: String = ""
    ) -> String {
        var attrs = attributes, body = content
        for (prop, axis) in [(AnimProp.width, "x"), (.height, "y")] {
            attrs += attribute(axis, number(-layer[prop] / 2)) + attribute(prop.rawValue, number(layer[prop]))
            body += animations[prop]?.element(axis) { number(-$0 / 2) } ?? ""
            body += animations[prop]?.element(prop.rawValue) ?? ""
        }
        return "<\(tag)\(attrs)>\(body)</\(tag)>"
    }

    private func shape(
        _ layer: Layer, index: Int, animations: [AnimProp: Series],
        attributes: String, content: String
    ) -> String {
        var attrs = attributes, body = content
        if layer.type == .image {
            let image = MeshSVG.imageLayer(layer)
            guard let data = image.imageData, let uri = imageURI(data) else { return "" }
            attrs += " preserveAspectRatio=\"none\" xlink:href=\"\(uri)\""
            return rectangle(image, animations: animations, tag: "image", attributes: attrs, content: body)
        }
        if let gradient = layer.gradient, gradient.stops.count > 1 {
            definitions += gradientDefinition(gradient, layer: layer, index: index, animations: animations)
            attrs += attribute("fill", "url(#paint\(index))")
        } else {
            attrs += color("fill", layer.fill)
        }
        if layer.evenOdd { attrs += attribute("fill-rule", "evenodd") }
        if layer.stroke != "none" && (layer.strokeWidth > 0 || animations[.strokeWidth] != nil || interactive) {
            attrs += color("stroke", layer.stroke) + attribute("stroke-width", number(layer.strokeWidth))
            attrs += attribute("stroke-linecap", layer.lineCap) + attribute("stroke-linejoin", layer.lineJoin)
            body += animations[.strokeWidth]?.element("stroke-width") ?? ""
        }
        let kind: Layer.Kind = layer.mesh == nil ? layer.type : .path
        switch kind {
        case .rect:
            attrs += attribute("rx", number(max(0, layer.radius)))
            body += animations[.radius]?.element("rx") { number(max(0, $0)) } ?? ""
            return rectangle(layer, animations: animations, attributes: attrs, content: body)
        case .ellipse:
            attrs += attribute("rx", number(layer.width / 2)) + attribute("ry", number(layer.height / 2))
            body += animations[.width]?.element("rx") { number($0 / 2) } ?? ""
            body += animations[.height]?.element("ry") { number($0 / 2) } ?? ""
            return "<ellipse\(attrs)>\(body)</ellipse>"
        case .text:
            attrs += textAttributes(layer)
            return "<text\(attrs)>\(body)\(escape(layer.text))</text>"
        default:
            attrs += attribute("d", SVGPath.serialize(layer.shape))
            if layer.mesh != nil, let authoredClip {
                body += MeshSVG.animation(board: board, clip: authoredClip, index: index, compact: interactive)
            } else if layer.type == .star || layer.type == .polygon {
                body += sizeAnimation("d", layer: layer, animations: animations) { SVGPath.serialize($0.shape) }
            }
            return "<path\(attrs)>\(body)</path>"
        }
    }

    // Some SVG attributes depend on both dimensions at once. If their key
    // timing is independent, combine them in the engine before serialization.
    private func sizeAnimation(
        _ name: String, layer: Layer, animations: [AnimProp: Series],
        value: (Layer) -> String
    ) -> String {
        guard let clip else { return "" }
        let props = [AnimProp.width, .height].filter { animations[$0] != nil }
        guard let first = props.first, let timing = animations[first] else { return "" }
        if props.count == 1 {
            return timing.element(name) { scalar in
                var pose = layer
                pose[first] = scalar
                return value(pose)
            }
        }
        var mini = clip
        mini.tracks = (tracks[layer.id] ?? []).filter { props.contains($0.prop) }
        let frames = Set(mini.tracks.flatMap { $0.keys.map(\.frame) } + [0, clip.duration]).sorted()
        var samples = [Keyframe(frame: 0, value: 0, easing: .linear)]
        for (a, b) in zip(frames, frames.dropFirst()) {
            let count = min(120, b - a)
            for i in 1...count {
                let frame = a + (b - a) * i / count
                samples.append(Keyframe(frame: frame, value: Double(frame), easing: .linear))
            }
        }
        let time = Track(layerId: layer.id, prop: first, keys: samples)
        var pose = [layer]
        var engine = AnimationEngine(layers: pose, clip: mini)
        return Series(layer: layer, track: time, clip: clip)?.element(name) { frame in
            engine.apply(frame: frame, to: &pose)
            return value(pose[0])
        } ?? ""
    }

    private func gradientDefinition(
        _ gradient: PaintGradient, layer: Layer, index: Int,
        animations: [AnimProp: Series]
    ) -> String {
        let radial = gradient.type == .radial
        let tag = radial ? "radialGradient" : "linearGradient"
        var attrs = attribute("id", "paint\(index)") + attribute("gradientUnits", "userSpaceOnUse")
        var content = ""
        func coordinate(_ name: String, _ value: Double, _ prop: AnimProp) {
            attrs += attribute(name, number((value - 0.5) * layer[prop]))
            content += animations[prop]?.element(name) { number((value - 0.5) * $0) } ?? ""
        }
        coordinate(radial ? "cx" : "x1", gradient.x1, .width)
        coordinate(radial ? "cy" : "y1", gradient.y1, .height)
        if radial {
            func radius(_ pose: Layer) -> String {
                let dx = (gradient.x2 - gradient.x1) * pose.width
                let dy = (gradient.y2 - gradient.y1) * pose.height
                return number(hypot(dx, dy))
            }
            attrs += attribute("r", radius(layer))
            content += sizeAnimation("r", layer: layer, animations: animations, value: radius)
        } else {
            coordinate("x2", gradient.x2, .width)
            coordinate("y2", gradient.y2, .height)
        }
        for stop in gradient.stops {
            let paint = color("stop-color", stop.color)
            content += "<stop offset=\"\(number(stop.offset))\"\(paint)/>"
        }
        return "<\(tag)\(attrs)>\(content)</\(tag)>"
    }
}

private func number(_ value: Double) -> String {
    guard value.isFinite && value != 0 else { return "0" }
    return String(format: "%.12g", value)
}

private func escape(_ raw: String) -> String {
    String(raw.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\r" || $0 == "\t" })
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

private func attribute(_ name: String, _ value: String) -> String {
    " \(name)=\"\(escape(value))\""
}

private func color(_ name: String, _ value: String) -> String {
    let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
    guard hex.allSatisfy(\.isHexDigit), [3, 6, 8].contains(hex.count) else { return attribute(name, "none") }
    var result = attribute(name, "#" + hex.prefix(6))
    if hex.count == 8, let a = UInt8(hex.suffix(2), radix: 16) {
        result += attribute(
            name.replacingOccurrences(of: "-color", with: "") + "-opacity", number(Double(a) / 255))
    }
    return result
}

func svgTextLine(_ layer: Layer) -> CTLine {
    let font = CTFontCreateWithName(layer.fontFamily as CFString, max(1, layer.fontSize), nil)
    let chosen =
        layer.fontWeight > 550
        ? CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .boldTrait, .boldTrait) ?? font : font
    let attributed = NSAttributedString(
        string: layer.text, attributes: [.init(kCTFontAttributeName as String): chosen])
    return CTLineCreateWithAttributedString(attributed)
}

func svgTextMetrics(_ layer: Layer) -> (bounds: CGRect, advance: CGFloat) {
    let line = svgTextLine(layer)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    return (bounds.isNull ? .zero : bounds, CTLineGetTypographicBounds(line, nil, nil, nil))
}

private func textAttributes(_ layer: Layer) -> String {
    let bounds = svgTextMetrics(layer).bounds
    return attribute("font-family", layer.fontFamily) + attribute("font-weight", number(layer.fontWeight))
        + attribute("font-size", number(layer.fontSize)) + attribute("x", number(-bounds.midX))
        + attribute("y", number(bounds.midY))
}

private func imageURI(_ data: Data) -> String? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String)
    else { return nil }
    if let mime = type.preferredMIMEType, ["image/jpeg", "image/png", "image/webp", "image/gif"].contains(mime) {
        return "data:\(mime);base64," + data.base64EncodedString()
    }
    let png = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImageFromSource(output, source, 0, nil)
    guard CGImageDestinationFinalize(output) else { return nil }
    return "data:image/png;base64," + png.base64EncodedString(options: [])
}

/// One scalar timeline. Standard curves stay compact as SMIL splines. SMIL
/// cannot encode control points outside [0,1], so overshooting segments use
/// samples from the same engine that drives playback.
private struct Series {
    private var values: [Double] = []
    private var times: [Double] = []
    private var splines: [[Double]] = []
    private let duration: Double
    private let repeats: Bool

    init?(layer: Layer, track: Track, clip: Clip) {
        let keys = track.keys.filter { (0...max(0, clip.duration)).contains($0.frame) }
            .sorted { $0.frame < $1.frame }
        guard let first = keys.first, keys.count > 1, clip.duration > 0 else { return nil }
        let frames = Double(clip.duration)
        let length = clip.loop == .pingpong ? frames * 2 : frames
        duration = length / Double(max(1, clip.fps))
        repeats = clip.loop != .once
        values = [first.value]
        times = [0]

        func append(_ frame: Double, _ value: Double, _ spline: [Double] = [0, 0, 1, 1]) {
            guard let previous = times.last, frame > previous else { return }
            values.append(value)
            times.append(frame)
            splines.append(spline)
        }
        append(Double(first.frame), first.value)
        for (left, right) in zip(keys, keys.dropFirst()) where right.frame > left.frame {
            let t = Double(right.frame)
            switch left.easing {
            case .linear: append(t, right.value)
            case .ease: append(t, right.value, [0.25, 0.1, 0.25, 1])
            case .easeIn: append(t, right.value, [0.42, 0, 1, 1])
            case .easeOut: append(t, right.value, [0, 0, 0.58, 1])
            case .easeInOut: append(t, right.value, [0.42, 0, 0.58, 1])
            case .hold:
                // Keep the jump shorter than one thousandth of a frame.
                append(t - 0.0005, left.value)
                append(t, right.value)
            case let .cubic(x1, y1, x2, y2):
                let curve = [x1, y1, x2, y2]
                if curve.allSatisfy({ (0...1).contains($0) }) {
                    append(t, right.value, curve)
                } else {
                    var mini = clip
                    mini.tracks = [Track(layerId: layer.id, prop: track.prop, keys: [left, right])]
                    var layers = [layer]
                    var engine = AnimationEngine(layers: layers, clip: mini)
                    let count = min(120, right.frame - left.frame)
                    for i in 1...count {
                        let frame =
                            Double(left.frame) + Double(right.frame - left.frame) * Double(i) / Double(count)
                        engine.apply(frame: frame, to: &layers)
                        append(frame, layers[0][track.prop])
                    }
                }
            }
        }
        if let last = keys.last { append(frames, last.value) }
        if clip.loop == .pingpong {
            for i in splines.indices.reversed() {
                let p = splines[i]
                append(length - times[i], values[i], [1 - p[2], 1 - p[3], 1 - p[0], 1 - p[1]])
            }
        }
        times = times.map { $0 / length }
    }

    func element(_ name: String, type: String? = nil, format: (Double) -> String = number) -> String {
        let tag = type == nil ? "animate" : "animateTransform"
        var attrs = attribute("attributeName", name)
        if let type { attrs += attribute("type", type) }
        attrs += attribute("dur", number(duration) + "s") + attribute("fill", "freeze")
        if repeats { attrs += attribute("repeatCount", "indefinite") }
        attrs += attribute("calcMode", "spline")
        attrs += attribute("keyTimes", times.map(number).joined(separator: ";"))
        let curves = splines.map { $0.map(number).joined(separator: " ") }
        attrs += attribute("keySplines", curves.joined(separator: ";"))
        attrs += attribute("values", values.map(format).joined(separator: ";"))
        return "<\(tag)\(attrs)/>"
    }
}
#endif

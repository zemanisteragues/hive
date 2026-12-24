#if os(macOS)
import CoreGraphics
import Foundation

final class SVGImporter {
    /// Returns a flat paint-order hierarchy rooted at the origin. Moving the first
    /// layer places the whole import on the artboard, including nested groups.
    static func parse(_ data: Data, name: String = "Imported SVG") throws -> [Layer] {
        let importer = SVGImporter()
        let root = try importer.document.read(data)
        guard try importer.visit(root) != nil else { throw SVGDocument.ImportError.empty }
        importer.layers[0].name = name
        importer.layers[0].x = 0
        importer.layers[0].y = 0
        return importer.layers
    }

    static func parse(_ xml: String, name: String = "Imported SVG") throws -> [Layer] {
        try parse(Data(xml.utf8), name: name)
    }

    private let document = SVGDocument()
    private var layers: [Layer] = []
    private var active: Set<ObjectIdentifier> = []
    private var visits = 0

    private func visit(
        _ node: SVGElement, parent: ID? = nil, inherited: SVGAttributes = [:],
        viewport: CGSize = .zero, placement: CGAffineTransform = .identity,
        instance: SVGElement? = nil
    ) throws -> CGRect? {
        // Reused symbols are cloned as independent layers. Skip recursive <use>
        // cycles and bound the cost of expanding deeply nested references.
        let identity = ObjectIdentifier(node)
        guard active.insert(identity).inserted else { return nil }
        defer { active.remove(identity) }
        visits += 1
        guard active.count <= 128, visits <= 100_000 else { throw SVGDocument.ImportError.tooComplex }

        let style = document.style(node, parent: inherited)
        let matrix = Self.transform(style["transform"]).concatenating(placement)
        guard matrix.a * matrix.d != matrix.b * matrix.c else { return nil }
        var layer = Layer(name: node.name, type: .group, parentId: parent)
        layer.opacity = svgAlpha(style["opacity"])
        layer.hidden = style["display"] == "none" || style["visibility"] == "hidden"
        switch style["mix-blend-mode"] {
        case "screen": layer.blend = "Screen"
        case "multiply": layer.blend = "Multiply"
        case "overlay": layer.blend = "Overlay"
        case "plus-lighter": layer.blend = "Add"
        default: break
        }
        layer.fill = "none"
        let index = layers.count
        layers.append(layer)
        let bounds: CGRect
        switch node.tag {
        case "g", "a", "svg", "symbol", "use":
            var childView = viewport
            var childTransform = CGAffineTransform.identity
            var fixedBounds: CGRect?
            if node.tag == "svg" || node.tag == "symbol" {
                if node.tag == "symbol" && instance == nil {
                    layers.removeLast()
                    return nil
                }
                let view = Self.viewBox(node, instance: instance, parent: viewport)
                childView = view.size
                childTransform = view.transform
                fixedBounds = view.bounds
                layer.clip = style["overflow"] != "visible"
            }
            var union = CGRect.null
            if node.tag == "use" {
                if let ref = document.resolve(node.href) {
                    let move = CGAffineTransform(
                        translationX: svgLength(node["x"], relativeTo: viewport.width),
                        y: svgLength(node["y"], relativeTo: viewport.height))
                    union =
                        try visit(
                            ref, parent: layer.id, inherited: style, viewport: childView,
                            placement: move, instance: node) ?? .null
                }
            } else {
                for child in node.children {
                    if let box = try visit(
                        child, parent: layer.id, inherited: style,
                        viewport: childView, placement: childTransform)
                    {
                        union = union.union(box)
                    }
                }
            }
            guard !union.isNull else { layers.removeLast(); return nil }
            if let clip = clipBounds(style, viewport: viewport) {
                layer.clip = true
                bounds = clip
            } else {
                bounds = fixedBounds ?? union
            }
            // Group origins in Hive are at their centers. Only direct children
            // move into this coordinate space, preserving descendant transforms.
            for i in (index + 1)..<layers.count where layers[i].parentId == layer.id {
                layers[i].x -= bounds.midX
                layers[i].y -= bounds.midY
            }
        default:
            guard let box = shape(node, layer: &layer, style: style, viewport: viewport) else {
                layers.removeLast()
                return nil
            }
            bounds = box
            paint(&layer, style: style, bounds: box, viewport: viewport)
            if let clip = clipBounds(style, viewport: viewport), clip == bounds { layer.clip = true }
        }

        // Decompose into translation, rotation, horizontal shear, and scale in
        // that order. A negative Y scale represents a reflected coordinate system.
        let point = CGPoint(x: bounds.midX, y: bounds.midY).applying(matrix)
        let determinant = matrix.a * matrix.d - matrix.b * matrix.c
        layer.x = point.x
        layer.y = point.y
        layer.width = max(0.001, bounds.width)
        layer.height = max(0.001, bounds.height)
        layer.scaleX = hypot(matrix.a, matrix.b)
        layer.scaleY = determinant / layer.scaleX
        layer.rotation = atan2(matrix.b, matrix.a) * 180 / .pi
        layer.skewX = atan((matrix.a * matrix.c + matrix.b * matrix.d) / determinant) * 180 / .pi
        let rect = bounds.applying(matrix)
        guard
            [
                rect.minX, rect.minY, rect.maxX, rect.maxY, layer.scaleX, layer.scaleY,
                layer.rotation, layer.skewX,
            ].allSatisfy(\.isFinite)
        else {
            throw SVGDocument.ImportError.invalid
        }
        layers[index] = layer
        return rect
    }

    private func reference(_ text: String?) -> SVGElement? {
        guard let text, text.hasPrefix("url("), let close = text.firstIndex(of: ")") else { return nil }
        let href = text[..<close].dropFirst(4).trimmingCharacters(in: .init(charactersIn: " \"'"))
        return document.resolve(href)
    }

    private func clipBounds(_ style: SVGAttributes, viewport: CGSize) -> CGRect? {
        guard let clip = reference(style["clip-path"]), clip.tag == "clipPath",
            clip["clipPathUnits"] != "objectBoundingBox", clip.children.count == 1,
            let rect = clip.children.first, rect.tag == "rect"
        else { return nil }
        let transform = Self.transform(rect["transform"]).concatenating(Self.transform(clip["transform"]))
        guard transform.b == 0, transform.c == 0 else { return nil }
        let bounds = CGRect(
            x: svgLength(rect["x"], relativeTo: viewport.width),
            y: svgLength(rect["y"], relativeTo: viewport.height),
            width: svgLength(rect["width"], relativeTo: viewport.width),
            height: svgLength(rect["height"], relativeTo: viewport.height))
        return bounds.isEmpty ? nil : bounds.applying(transform)
    }

    private static func transform(_ text: String?) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        for part in (text ?? "").split(separator: ")") {
            let pair = part.split(separator: "(", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let p = SVGNumbers.list(String(pair[1]))
            guard let first = p.first else { continue }
            let t: CGAffineTransform
            switch pair[0].trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ","))) {
            case "matrix" where p.count == 6:
                t = CGAffineTransform(a: first, b: p[1], c: p[2], d: p[3], tx: p[4], ty: p[5])
            case "translate":
                t = CGAffineTransform(translationX: first, y: p.count > 1 ? p[1] : 0)
            case "scale":
                t = CGAffineTransform(scaleX: first, y: p.count > 1 ? p[1] : first)
            case "rotate":
                let cx = p.count == 3 ? p[1] : 0, cy = p.count == 3 ? p[2] : 0
                t = CGAffineTransform(translationX: cx, y: cy)
                    .rotated(by: first * .pi / 180).translatedBy(x: -cx, y: -cy)
            case "skewX": t = CGAffineTransform(a: 1, b: 0, c: tan(first * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY": t = CGAffineTransform(a: 1, b: tan(first * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: continue
            }
            result = t.concatenating(result)
        }
        return result
    }

    private static func viewBox(_ node: SVGElement, instance: SVGElement?, parent: CGSize)
        -> (size: CGSize, transform: CGAffineTransform, bounds: CGRect)
    {
        let v = SVGNumbers.list(node["viewBox"] ?? "")
        let hasBox = v.count == 4 && v[2] > 0 && v[3] > 0
        let w = parent.width > 0 ? parent.width : hasBox ? v[2] : 300
        let h = parent.height > 0 ? parent.height : hasBox ? v[3] : 150
        let width = svgLength(instance?["width"] ?? node["width"], w, relativeTo: w)
        let height = svgLength(instance?["height"] ?? node["height"], h, relativeTo: h)
        let bounds = CGRect(
            x: svgLength(node["x"], relativeTo: w), y: svgLength(node["y"], relativeTo: h),
            width: width, height: height)
        let box =
            hasBox ? CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) : CGRect(origin: .zero, size: bounds.size)
        var sx = bounds.width / max(0.001, box.width), sy = bounds.height / max(0.001, box.height)
        let align = node["preserveAspectRatio"] ?? "xMidYMid meet"
        if !align.contains("none") {
            sx = align.contains("slice") ? max(sx, sy) : min(sx, sy)
            sy = sx
        }
        let fx: CGFloat = align.contains("xMin") ? 0 : align.contains("xMax") ? 1 : 0.5
        let fy: CGFloat = align.contains("YMin") ? 0 : align.contains("YMax") ? 1 : 0.5
        let offsetX = bounds.minX + (width - sx * box.width) * fx - sx * box.minX
        let offsetY = bounds.minY + (height - sy * box.height) * fy - sy * box.minY
        let matrix = CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: offsetX, ty: offsetY)
        return (box.size, matrix, bounds)
    }

    private func shape(
        _ node: SVGElement, layer: inout Layer,
        style: SVGAttributes, viewport: CGSize
    ) -> CGRect? {
        func h(_ key: String) -> CGFloat { svgLength(style[key], relativeTo: viewport.width) }
        func v(_ key: String) -> CGFloat { svgLength(style[key], relativeTo: viewport.height) }
        let rect = CGRect(x: h("x"), y: v("y"), width: h("width"), height: v("height"))
        let path: CGPath
        switch node.tag {
        case "rect" where !rect.isEmpty:
            let rx = max(0, style["rx"] != nil ? h("rx") : v("ry"))
            let ry = max(0, style["ry"] != nil ? v("ry") : rx)
            if rx == ry {
                layer.type = .rect
                layer.radius = min(rx, rect.width / 2, rect.height / 2)
                return rect
            }
            path = CGPath(roundedRect: rect, cornerWidth: rx, cornerHeight: ry, transform: nil)
        case "circle", "ellipse":
            let r = svgLength(style["r"], relativeTo: hypot(viewport.width, viewport.height) / sqrt(2))
            let rx = node.tag == "circle" ? r : h("rx"), ry = node.tag == "circle" ? r : v("ry")
            guard rx > 0, ry > 0 else { return nil }
            layer.type = .ellipse
            return CGRect(x: h("cx") - rx, y: v("cy") - ry, width: 2 * rx, height: 2 * ry)
        case "line":
            let line = CGMutablePath()
            line.move(to: CGPoint(x: h("x1"), y: v("y1")))
            line.addLine(to: CGPoint(x: h("x2"), y: v("y2")))
            path = line
        case "polygon", "polyline":
            path = SVGPath.parse("M" + (node["points"] ?? "") + (node.tag == "polygon" ? "Z" : ""))
        case "path": path = SVGPath.parse(node["d"] ?? "")
        case "image":
            guard let href = node.href, let comma = href.firstIndex(of: ","),
                [
                    "data:image/png;base64", "data:image/jpeg;base64", "data:image/webp;base64",
                    "data:image/gif;base64",
                ].contains(href[..<comma].lowercased()),
                let image = Data(
                    base64Encoded: String(href[href.index(after: comma)...]),
                    options: .ignoreUnknownCharacters), !rect.isEmpty
            else { return nil }
            layer.type = .image
            layer.imageData = image
            return rect
        case "text":
            layer.type = .text
            layer.text = node.text.trimmingCharacters(in: .whitespacesAndNewlines)
            layer.fontSize = min(1_000_000, max(1, svgLength(style["font-size"], 16)))
            layer.fontFamily = String(style["font-family"]?.split(separator: ",").first ?? "Helvetica Neue")
                .trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            layer.fontWeight = style["font-weight"] == "bold" ? 700 : svgLength(style["font-weight"], 400)
            let (ink, advance) = svgTextMetrics(layer)
            let x = h("x") + h("dx"), y = v("y") + v("dy")
            let anchor = style["text-anchor"] == "middle" ? 0.5 : style["text-anchor"] == "end" ? 1.0 : 0.0
            let baseline = style["dominant-baseline"] == "middle" ? ink.height / 2 : ink.maxY
            return CGRect(
                x: x - anchor * advance + ink.minX, y: y - baseline, width: ink.width, height: ink.height)
        default: return nil
        }
        guard !path.isEmpty else { return nil }
        let bounds = path.boundingBoxOfPath
        var translation = CGAffineTransform(translationX: -bounds.midX, y: -bounds.midY)
        guard let centered = path.copy(using: &translation) else { return nil }
        layer.type = .path
        layer.d = SVGPath.serialize(centered)
        return bounds
    }

    private func paint(_ layer: inout Layer, style: SVGAttributes, bounds: CGRect, viewport: CGSize) {
        let alpha = svgAlpha(style["fill-opacity"])
        layer.fill = SVGColor.parse(style["fill"], style: style, alpha: alpha)
        layer.stroke = SVGColor.parse(
            style["stroke"] ?? "none", style: style,
            alpha: svgAlpha(style["stroke-opacity"]))
        layer.strokeWidth = layer.stroke == "none" ? 0 : max(0, svgLength(style["stroke-width"], 1))
        layer.lineCap = style["stroke-linecap"] ?? "butt"
        layer.lineJoin = style["stroke-linejoin"] ?? "miter"
        layer.evenOdd = style["fill-rule"] == "evenodd"
        if let node = reference(style["fill"]) {
            layer.gradient = gradient(node, alpha: alpha, bounds: bounds, viewport: viewport)
            layer.fill = layer.gradient?.stops.first?.color ?? "none"
        }
    }

    private func gradient(_ node: SVGElement, alpha: CGFloat, bounds: CGRect, viewport: CGSize) -> PaintGradient? {
        guard node.tag == "linearGradient" || node.tag == "radialGradient" else { return nil }
        var attrs = SVGAttributes()
        var stops: [PaintGradient.Stop] = []
        var current: SVGElement? = node
        var visited: Set<ObjectIdentifier> = []
        while let item = current, visited.insert(ObjectIdentifier(item)).inserted {
            attrs.merge(item.attributes) { old, _ in old }
            if stops.isEmpty {
                for stop in item.children where stop.tag == "stop" {
                    let style = document.style(stop, parent: attrs)
                    let opacity = alpha * svgAlpha(style["stop-opacity"])
                    let color = SVGColor.parse(style["stop-color"], style: style, alpha: opacity)
                    let offset = max(stops.last?.offset ?? 0, svgAlpha(style["offset"] ?? "0"))
                    stops.append(.init(offset: offset, color: color))
                }
            }
            current = document.resolve(item.href)
        }
        guard !stops.isEmpty else { return nil }
        if stops.count == 1 { stops.append(.init(offset: 1, color: stops[0].color)) }
        let userSpace = attrs["gradientUnits"] == "userSpaceOnUse"
        let w = userSpace ? viewport.width : 1, h = userSpace ? viewport.height : 1
        let transform = Self.transform(attrs["gradientTransform"])
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let p = CGPoint(x: x, y: y).applying(transform)
            guard userSpace else { return p }
            return CGPoint(
                x: (p.x - bounds.minX) / max(0.001, bounds.width),
                y: (p.y - bounds.minY) / max(0.001, bounds.height))
        }
        let from: CGPoint, to: CGPoint
        let radial = node.tag == "radialGradient"
        if radial {
            let cx = svgLength(attrs["cx"], w / 2, relativeTo: w)
            let cy = svgLength(attrs["cy"], h / 2, relativeTo: h)
            let r = svgLength(attrs["r"] ?? "50%", relativeTo: hypot(w, h) / sqrt(2))
            from = point(cx, cy)
            to = point(cx + r, cy)
        } else {
            from = point(svgLength(attrs["x1"], relativeTo: w), svgLength(attrs["y1"], relativeTo: h))
            to = point(svgLength(attrs["x2"], w, relativeTo: w), svgLength(attrs["y2"], relativeTo: h))
        }
        return PaintGradient(
            type: radial ? .radial : .linear, stops: stops,
            x1: from.x, y1: from.y, x2: to.x, y2: to.y)
    }
}
#endif

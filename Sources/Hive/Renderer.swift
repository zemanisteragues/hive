import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// The viewport, image export and preview all share this Core Graphics renderer.
final class Renderer {
    private let images = NSCache<NSData, CGImage>()
    private let paths = NSCache<NSString, CGPath>()
    private var paints: [String: CGColor] = [:]
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
    private let maxCachedStops = 128
    private var gradients: [[PaintGradient.Stop]: CGGradient] = [:]
    private struct RampKey: Hashable {
        let stops: [PaintGradient.Stop]
        let start, end: CGFloat
        let width, height: Int
        let deviceRGB: Bool
    }
    private var candidates: Set<RampKey> = []
    private var ramps: [RampKey: CGImage] = [:]
    private var rampBytes = 0
    private struct OutlineKey: Hashable {
        let type: Layer.Kind
        let width, height, radius, innerRadius: Double
        let sides, columns, rows: Int
        let d: String
    }
    private var outlines: [OutlineKey: MeshDeformation.Outline] = [:]
    private var outlineBytes = 0

    init() {
        paths.countLimit = 4096
        images.totalCostLimit = 128 * 1024 * 1024
    }

    private func color(_ hex: String) -> CGColor {
        if let value = paints[hex] { return value }
        let digits = hex.drop(while: { $0 == "#" })
        let number = UInt64(digits, radix: 16) ?? 0
        let rgb = digits.count == 8 ? number >> 8 : number
        let c = CGColor(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255,
            alpha: hex == "none" ? 0 : digits.count == 8 ? CGFloat(number & 255) / 255 : 1)
        if paints.count >= 2048 { paints.removeAll(keepingCapacity: true) }
        paints[hex] = c
        return c
    }
    private func path(_ layer: Layer) -> CGPath {
        if let mesh = layer.mesh, mesh.isDeformed {
            guard mesh.validGrid, layer.d.utf8.count <= 16384 else { return layer.shape }
            let key = OutlineKey(
                type: layer.type, width: layer.width, height: layer.height, radius: layer.radius,
                innerRadius: layer.innerRadius, sides: layer.sides, columns: mesh.columns, rows: mesh.rows,
                d: layer.d)
            if let outline = outlines[key] { return outline.path(points: mesh.vertices(in: layer.bounds)) }
            return mesh.warp(layer.unwarpedShape, in: layer.bounds) { [self] outline in
                let cost = outline.byteCount + key.d.utf8.count
                if outlines.count >= 256 || outlineBytes + cost > 4 << 20 {
                    outlines.removeAll(keepingCapacity: true)
                    outlineBytes = 0
                }
                outlines[key] = outline
                outlineBytes += cost
            }
        }
        guard layer.type == .path else { return layer.shape }
        if let p = paths.object(forKey: layer.d as NSString) { return p }
        let p = layer.shape
        paths.setObject(p, forKey: layer.d as NSString)
        return p
    }

    func draw(_ ctx: CGContext, board: Artboard, scene: Scene, bones: Bool = false) {
        ctx.saveGState()
        let rect = CGRect(x: 0, y: 0, width: board.width, height: board.height)
        ctx.clip(to: rect)
        ctx.setFillColor(color(board.background))
        ctx.fill(rect)
        drawChildren(ctx, scene: scene, parent: nil, bones: bones, shadowed: false)
        ctx.restoreGState()
    }

    private func drawChildren(_ ctx: CGContext, scene: Scene, parent: ID?, bones: Bool, shadowed: Bool) {
        guard let list = scene.children[parent] else { return }
        for i in list {
            let l = scene.layers[i]
            guard !l.hidden, l.opacity > 0, abs(l.scaleX * l.scaleY) > 1e-10 else { continue }
            ctx.saveGState()
            ctx.concatenate(l.transform)
            ctx.setAlpha(min(l.opacity, 1))
            switch l.blend {
            case "Multiply": ctx.setBlendMode(.multiply)
            case "Screen": ctx.setBlendMode(.screen)
            case "Overlay": ctx.setBlendMode(.overlay)
            case "Add": ctx.setBlendMode(.plusLighter)
            default: break
            }
            let isolate = (l.opacity < 1 || l.blend != "Normal") && scene.children[l.id] != nil
            if isolate { ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
            if l.clip { ctx.clip(to: l.bounds) }
            let hasShadow = shadowed || l.blur > 0
            if l.blur > 0 {
                ctx.setShadow(offset: .zero, blur: min(l.blur, 256), color: color(l.fill))
            }
            switch l.type {
            case .text:
                let font = CTFontCreateWithName(l.fontFamily as CFString, max(l.fontSize, 1), nil)
                let chosen =
                    l.fontWeight > 550
                    ? CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .boldTrait, .boldTrait) ?? font : font
                let attr = NSAttributedString(
                    string: l.text,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): chosen,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(l.fill),
                    ])
                let line = CTLineCreateWithAttributedString(attr)
                let b = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
                ctx.saveGState()
                ctx.scaleBy(x: 1, y: -1)
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            case .image:
                if let data = l.imageData {
                    let key = data as NSData
                    var image = images.object(forKey: key)
                    if image == nil, let source = try? BitmapInput.source(data) {
                        image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                        if let image {
                            images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
                        }
                    }
                    if let image { draw(image, layer: l, in: ctx) }
                }
            case .group: break
            case .bone where !bones: break
            default: paint(l, in: ctx, shadowed: hasShadow)
            }
            drawChildren(ctx, scene: scene, parent: l.id, bones: bones, shadowed: hasShadow)
            if isolate { ctx.endTransparencyLayer() }
            ctx.restoreGState()
        }
    }

    private func draw(_ image: CGImage, layer: Layer, in ctx: CGContext) {
        let bounds = layer.bounds
        guard bounds.width > 1e-8, bounds.height > 1e-8 else { return }
        guard let mesh = layer.mesh, mesh.validGrid, mesh.isDeformed else {
            ctx.saveGState()
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: bounds)
            ctx.restoreGState()
            return
        }

        let points = mesh.vertices(in: bounds)
        let dx = bounds.width / CGFloat(mesh.columns), dy = bounds.height / CGFloat(mesh.rows)
        ctx.saveGState()
        // Use a hard clip on the shared edges so adjacent triangles tile
        // without translucent seams. Texture filtering remains enabled.
        ctx.setShouldAntialias(false)
        for row in 0..<mesh.rows {
            for col in 0..<mesh.columns {
                let index = row * mesh.stride + col
                let x = bounds.minX + CGFloat(col) * dx, y = bounds.minY + CGFloat(row) * dy
                let first = points[index], last = points[index + mesh.stride + 1]
                for upper in [true, false] {
                    let corner = points[index + (upper ? 1 : mesh.stride)]
                    let a = (upper ? corner.x - first.x : last.x - corner.x) / dx
                    let b = (upper ? corner.y - first.y : last.y - corner.y) / dx
                    let c = (upper ? last.x - corner.x : corner.x - first.x) / dy
                    let d = (upper ? last.y - corner.y : corner.y - first.y) / dy
                    guard abs(a * d - b * c) > 1e-12 else { continue }
                    let matrix = CGAffineTransform(
                        a: a, b: b, c: c, d: d,
                        tx: first.x - a * x - c * y, ty: first.y - b * x - d * y)
                    ctx.saveGState()
                    ctx.move(to: first)
                    ctx.addLine(to: corner)
                    ctx.addLine(to: last)
                    ctx.closePath()
                    ctx.clip()
                    ctx.concatenate(matrix)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(image, in: bounds)
                    ctx.restoreGState()
                }
            }
        }
        ctx.restoreGState()
    }

    private func gradient(_ stops: [PaintGradient.Stop]) -> CGGradient? {
        if stops.count <= maxCachedStops, let cached = gradients[stops] { return cached }
        let result = CGGradient(
            colorsSpace: sRGB, colors: stops.map { color($0.color) } as CFArray,
            locations: stops.map { CGFloat($0.offset) })
        guard stops.count <= maxCachedStops else { return result }
        if gradients.count >= 128 { gradients.removeAll(keepingCapacity: true) }
        gradients[stops] = result
        return result
    }

    private let spread: CGGradientDrawingOptions = [.drawsAfterEndLocation, .drawsBeforeStartLocation]

    // A vertical gradient is invariant under horizontal motion. Reuse a
    // device-sized bitmap while paths scroll past, preserving the exact
    // subpixel phase of both stops and applying the current clip on each draw.
    private func drawRamp(
        _ gradient: CGGradient, stops: [PaintGradient.Stop], from a: CGPoint, to b: CGPoint, in ctx: CGContext
    ) -> Bool {
        let matrix = ctx.ctm
        guard stops.count <= maxCachedStops, a.x == b.x, a.y != b.y, matrix.b == 0, matrix.c == 0, matrix.a != 0,
            matrix.d != 0
        else {
            return false
        }
        let area = ctx.boundingBoxOfClipPath.applying(matrix).integral
        guard area.width >= 128, area.width <= 4096, area.height > 0, area.height <= 4096,
            area.width * area.height <= 2 * 1024 * 1024,
            ctx.bitsPerComponent == 8, let space = ctx.colorSpace, space.model == .rgb
        else { return false }
        let deviceRGB = CFEqual(space, CGColorSpaceCreateDeviceRGB())
        guard deviceRGB || (sRGB.map { CFEqual($0, space) } ?? false) else { return false }
        let key = RampKey(
            stops: stops, start: a.applying(matrix).y - area.minY,
            end: b.applying(matrix).y - area.minY, width: Int(area.width), height: Int(area.height),
            deviceRGB: deviceRGB)
        let image: CGImage
        if let cached = ramps[key] {
            image = cached
        } else {
            // Let one-off exports and changing gradients draw directly.
            if !candidates.contains(key) {
                if candidates.count >= 128 { candidates.removeAll(keepingCapacity: true) }
                candidates.insert(key)
                return false
            }
            guard
                let bitmap = CGContext(
                    data: nil, width: key.width, height: key.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            bitmap.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: key.start), end: CGPoint(x: 0, y: key.end), options: spread)
            guard let result = bitmap.makeImage() else { return false }
            image = result
            let cost = result.bytesPerRow * result.height
            if ramps.count >= 128 || rampBytes + cost > 16 << 20 {
                ramps.removeAll(keepingCapacity: true)
                candidates.removeAll(keepingCapacity: true)
                rampBytes = 0
            }
            ramps[key] = result
            rampBytes += cost
        }
        ctx.concatenate(matrix.inverted())
        ctx.interpolationQuality = .none
        ctx.draw(image, in: area)
        return true
    }

    private func paint(_ l: Layer, in ctx: CGContext, shadowed: Bool) {
        let p = path(l)
        let rule: CGPathFillRule = l.evenOdd ? .evenOdd : .winding
        if let g = l.gradient, g.stops.count > 1, let gradient = gradient(g.stops) {
            ctx.saveGState()
            ctx.addPath(p)
            ctx.clip(using: rule)
            let a = CGPoint(x: (g.x1 - 0.5) * l.width, y: (g.y1 - 0.5) * l.height)
            let b = CGPoint(x: (g.x2 - 0.5) * l.width, y: (g.y2 - 0.5) * l.height)
            if g.type == .linear {
                if shadowed || !drawRamp(gradient, stops: g.stops, from: a, to: b, in: ctx) {
                    ctx.drawLinearGradient(gradient, start: a, end: b, options: spread)
                }
            } else {
                ctx.drawRadialGradient(
                    gradient, startCenter: a, startRadius: 0, endCenter: a,
                    endRadius: hypot(b.x - a.x, b.y - a.y), options: spread)
            }
            ctx.restoreGState()
        } else if l.fill != "none" {
            ctx.setFillColor(color(l.fill))
            ctx.addPath(p)
            ctx.fillPath(using: rule)
        }
        if l.stroke != "none", l.strokeWidth > 0 {
            ctx.addPath(p)
            ctx.setLineWidth(l.strokeWidth)
            ctx.setStrokeColor(color(l.stroke))
            ctx.setLineCap(l.lineCap == "butt" ? .butt : l.lineCap == "square" ? .square : .round)
            ctx.setLineJoin(l.lineJoin == "miter" ? .miter : l.lineJoin == "bevel" ? .bevel : .round)
            ctx.strokePath()
        }
    }
}

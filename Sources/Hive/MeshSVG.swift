#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MeshSVG {
    /// A bent edge can cross different triangles from frame to frame. Discrete
    /// SMIL samples allow the path command count and type to change safely.
    static func animation(board: Artboard, clip: Clip, index: Int, compact: Bool = false) -> String {
        guard board.layers.indices.contains(index), board.layers[index].mesh != nil,
            board.layers[index].type != .image, clip.duration > 0, clip.fps > 0,
            !clip.tracks.isEmpty || board.layers.contains(where: { $0.script != nil })
        else { return "" }
        var layers = board.layers
        let count = layers.count { $0.mesh != nil && $0.type != .image }
        // Other lattices affect paint only. Avoid skinning them for each path.
        for i in layers.indices where i != index { layers[i].mesh = nil }
        var engine = AnimationEngine(layers: layers, clip: clip, inputs: board.machine.inputs)
        func path(_ frame: Double) -> String {
            engine.apply(frame: frame, to: &layers)
            return SVGPath.serialize(Scene(layers, board: board).layers[index].shape, compact: compact)
        }

        let frames = Double(clip.duration)
        let legs = clip.loop == .pingpong ? 2 : 1
        let first = path(0), middle = path(frames / 2), last = path(frames)
        let estimate = max(first.utf8.count, middle.utf8.count, last.utf8.count) + 24
        // Budget the path payload and total scene evaluations on large boards.
        let budget = min(4 << 20, (32 << 20) / count)
        let work = max(1, 2_000_000 / layers.count / count)
        let steps = min(360, clip.duration, work, (budget / estimate - 1) / legs)
        guard steps > 0 else { return "" }
        var values = [first], times = ["0"]
        var forward = [first]
        var bytes = first.utf8.count
        for k in 1...(steps * legs) {
            let sample: String
            if k > steps {
                sample = forward[2 * steps - k]
            } else {
                if k == steps {
                    sample = last
                } else if k * 2 == steps {
                    sample = middle
                } else {
                    sample = path(frames * Double(k) / Double(steps))
                }
                if legs == 2 { forward.append(sample) }
            }
            if sample == values.last { continue }
            bytes += sample.utf8.count + 24
            guard bytes <= budget else { return "" }
            values.append(sample)
            times.append(k == steps * legs ? "1" : String(Double(k) / Double(steps * legs)))
        }
        guard values.count > 1 else { return "" }
        let seconds = frames * Double(legs) / Double(clip.fps)
        let repeats = clip.loop == .once ? "" : #" repeatCount="indefinite""#
        return """
            <animate attributeName="d" calcMode="discrete" dur="\(seconds)s" fill="freeze"\(repeats) keyTimes="\(times.joined(separator: ";"))" values="\(values.joined(separator: ";"))"/>
            """
    }

    /// A single SVG image cannot express independently textured triangles.
    /// Rasterize the solved pose, padding symmetrically so the source layer's
    /// center, transform stack, opacity and effect attributes stay untouched.
    static func imageLayer(_ layer: Layer) -> Layer {
        guard layer.type == .image, let mesh = layer.mesh, mesh.validGrid, mesh.isDeformed,
            let data = layer.imageData, !layer.bounds.isEmpty,
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return layer }
        let points = mesh.vertices(in: layer.bounds)
        let width = 2 * points.reduce(CGFloat.zero) { max($0, abs($1.x)) }
        let height = 2 * points.reduce(CGFloat.zero) { max($0, abs($1.y)) }
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return layer }
        let pixelsX = (info[kCGImagePropertyPixelWidth as String] as? NSNumber)?.doubleValue ?? layer.width
        let pixelsY = (info[kCGImagePropertyPixelHeight as String] as? NSNumber)?.doubleValue ?? layer.height
        let scale = min(4096 / max(width, height), max(1, pixelsX / layer.width, pixelsY / layer.height))
        let w = min(4096, max(1, ceil(width * scale)))
        let h = min(4096, max(1, ceil(height * scale)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return layer }
        context.translateBy(x: 0, y: h)
        context.scaleBy(x: w / width, y: -h / height)
        context.interpolationQuality = .high
        let board = Artboard(width: width, height: height, background: "none")
        let local = Layer(
            name: layer.name, type: .image, x: width / 2, y: height / 2,
            width: layer.width, height: layer.height, imageData: data, mesh: mesh)
        Renderer().draw(context, board: board, scene: Scene([local], solve: false))
        let output = NSMutableData()
        guard let bitmap = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return layer }
        CGImageDestinationAddImage(destination, bitmap, nil)
        guard CGImageDestinationFinalize(destination) else { return layer }
        var result = layer
        result.width = width
        result.height = height
        result.imageData = output as Data
        result.mesh = nil
        return result
    }
}
#endif

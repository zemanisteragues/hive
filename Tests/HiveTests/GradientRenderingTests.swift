import CoreGraphics
import Foundation
import Testing

@testable import Hive

/// Compare the renderer with Core Graphics' full-area gradient, including
/// anti-aliased boundary pixels and painted alpha on transparent boards.
struct GradientRenderingTests {
    private let width = 448, height = 288
    private let ramp = PaintGradient(stops: [
        .init(offset: 0, color: "#132FA9FF"),
        .init(offset: 0.34, color: "#ECB22AFF"),
        .init(offset: 1, color: "#5D07ACFF"),
    ])
    private func bitmap() throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func reference(_ layer: Layer, in ctx: CGContext) throws {
        let fill = try #require(layer.gradient)
        let colors = try fill.stops.map { stop in
            let rgba = try #require(UInt32(stop.color.dropFirst(), radix: 16))
            func channel(_ shift: Int) -> CGFloat { CGFloat((rgba >> shift) & 255) / 255 }
            return CGColor(srgbRed: channel(24), green: channel(16), blue: channel(8), alpha: channel(0))
        }
        let gradient = try #require(
            CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                locations: fill.stops.map { CGFloat($0.offset) }))
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Match the separate background pass. Without it Core Graphics can
        // combine the artboard and shape clips, changing fractional edge coverage.
        let artboard = CGRect(x: 0, y: 0, width: 320, height: 192)
        ctx.clip(to: artboard)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
        ctx.fill(artboard)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: layer.x, y: layer.y)
        ctx.rotate(by: layer.rotation * .pi / 180)
        ctx.setAlpha(layer.opacity)
        let box = CGRect(x: -layer.width / 2, y: -layer.height / 2, width: layer.width, height: layer.height)
        if layer.type == .ellipse { ctx.addEllipse(in: box) } else { ctx.addRect(box) }
        ctx.clip()
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height)
        }
        ctx.drawLinearGradient(
            gradient, start: point(fill.x1, fill.y1), end: point(fill.x2, fill.y2),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func compare(
        _ layer: Layer, using renderer: Renderer,
        transform: CGAffineTransform = .identity, backdrop: Bool = false,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        func surface() throws -> CGContext {
            let ctx = try bitmap()
            if backdrop {
                ctx.setFillColor(CGColor(srgbRed: 0.6, green: 0.8, blue: 0.2, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
            ctx.concatenate(transform)
            return ctx
        }
        let board = Artboard(width: 320, height: 192, background: "none", layers: [layer])
        let scene = Scene(board.layers, board: board)
        let direct = try surface()
        defer { withExtendedLifetime(direct) {} }
        try reference(layer, in: direct)
        direct.flush()
        let expected = try #require(direct.data?.assumingMemoryBound(to: UInt8.self))

        // A new eligible gradient draws directly, fills the cache on its
        // second encounter and reuses the bitmap on its third. Only the
        // renderer persists between passes, so alpha never accumulates.
        for pass in 1...3 {
            let rendered = try surface()
            defer { withExtendedLifetime(rendered) {} }
            renderer.draw(rendered, board: board, scene: scene)
            rendered.flush()
            let actual = try #require(rendered.data?.assumingMemoryBound(to: UInt8.self))
            var worst = 0, index = 0
            for i in 0..<(width * height * 4) {
                let error = abs(Int(expected[i]) - Int(actual[i]))
                if error > worst { worst = error; index = i }
            }
            let x = index / 4 % width, y = index / 4 / width
            #expect(
                worst <= 2,
                "Pass \(pass), maximum error \(worst) at pixel (\(x), \(y)), channel \(index % 4)",
                sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func scaledAndClipped(inverted: Bool, translucent: Bool) throws {
        let renderer = Renderer()
        var layer = Layer(
            name: "Wash", type: .ellipse, x: 113.75, y: 69.25, width: 372.5, height: 222.5, gradient: ramp)
        if translucent {
            layer.opacity = 0.73
            layer.gradient?.stops[0].color = "#03132C08"
            layer.gradient?.stops[1].color = "#FB352AB0"
        }
        let aligned = CGAffineTransform(translationX: 20, y: inverted ? 264 : 15)
            .scaledBy(x: 1.25, y: inverted ? -1.25 : 1.25)
        try compare(layer, using: renderer, transform: aligned)
        let view = CGAffineTransform(translationX: 21.5, y: inverted ? 264.25 : 15.25)
            .scaledBy(x: 1.25, y: inverted ? -1.25 : 1.25)
        try compare(layer, using: renderer, transform: view)
        // Keep the gradient geometry while its clipping path moves horizontally.
        layer.x = 227.25
        try compare(layer, using: renderer, transform: view, backdrop: true)
    }

    @Test func redrawAfterEditing() throws {
        let renderer = Renderer()
        var layer = Layer(name: "Sky", type: .rect, x: 160, y: 96, width: 320, height: 192, gradient: ramp)
        try compare(layer, using: renderer)
        layer.width = 166
        try compare(layer, using: renderer)
        // Reuse the existing bitmap under a new horizontal origin and clip.
        layer.x += 30
        layer.type = .ellipse
        try compare(layer, using: renderer, backdrop: true)
        layer.gradient?.stops[1].color = "#1BCA83FF"
        try compare(layer, using: renderer)
        layer.gradient?.stops[1].offset = 0.81
        try compare(layer, using: renderer)
        layer.gradient?.y1 = 0.93
        layer.gradient?.y2 = 0.16
        try compare(layer, using: renderer)
        layer.y = 127.25
        try compare(layer, using: renderer)
        layer.height = 135.5
        try compare(layer, using: renderer)
    }

    @Test func slantedOrRotatedGradient() throws {
        let renderer = Renderer()
        var layer = Layer(name: "Sky", type: .rect, x: 164, y: 101, width: 264, height: 151, gradient: ramp)
        try compare(layer, using: renderer)
        layer.gradient?.x1 = 0.1
        layer.gradient?.x2 = 0.9
        try compare(layer, using: renderer)
        layer.gradient = ramp
        layer.rotation = 18.75
        try compare(layer, using: renderer)
    }
}

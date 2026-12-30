import CoreGraphics
import Foundation
import Testing

@testable import Hive

/// An independent, pixel-aligned reference for group isolation. Painting each
/// child at half opacity would incorrectly leave blue under the red sprite.
struct CompositingFrameTests {
    enum Mode: String, CaseIterable, Sendable {
        case opaque, clipped, translucent, reflectedMask
    }

    @Test(
        "The animated group composites once and hit testing selects the front visible child",
        arguments: Mode.allCases, 0...11)
    func pixelsAndPicking(mode: Mode, frame: Int) throws {
        let mask = mode == .clipped || mode == .reflectedMask
        let translucent = mode == .translucent || mode == .reflectedMask
        let group = Layer(
            id: "group", name: "Group", type: .group, x: 30, y: 20, width: 32, height: 16,
            scaleX: mode == .reflectedMask ? -1 : 1, opacity: translucent ? 0.5 : 1, clip: mask)
        let back = Layer(
            id: "blue", name: "Backdrop", type: .rect, parentId: group.id,
            width: 24, height: 12, fill: "#0000FF")
        let front = Layer(
            id: "red", name: "Sprite", type: .rect, parentId: group.id,
            width: 12, height: 24, fill: "#FF0000")
        let keys = [Keyframe(frame: 0, value: -22, easing: .linear), Keyframe(frame: 11, value: 22)]
        let track = Track(layerId: front.id, prop: .x, keys: keys)
        let clip = Clip(name: "Sweep", fps: 24, duration: 11, tracks: [track])
        let board = Artboard(
            width: 60, height: 40, background: "#FFFFFF",
            layers: [group, back, front], clips: [clip])
        let scene = Scene(PoseSampler().pose(board, clip: clip, frame: Double(frame)), board: board)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = try #require(
            CGContext(
                data: nil, width: 60, height: 40, bitsPerComponent: 8,
                bytesPerRow: 240, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        Renderer().draw(bitmap, board: board, scene: scene)
        let bytes = try #require(bitmap.data?.assumingMemoryBound(to: UInt8.self))
        // Expected coverage is computed in integer board coordinates. It
        // uses neither the sampler nor any of the renderer's matrices.
        let spriteX = mode == .reflectedMask ? 52 - 4 * frame : 8 + 4 * frame
        let low = translucent ? 128 : 0
        for y in 0..<40 {
            for x in 0..<60 {
                let visible = !mask || ((14..<46).contains(x) && (12..<28).contains(y))
                let red = visible && (spriteX - 6..<spriteX + 6).contains(x) && (8..<32).contains(y)
                let blue = !red && (18..<42).contains(x) && (14..<26).contains(y)
                let expected = [blue ? low : 255, red || blue ? low : 255, red ? low : 255, 255]
                let index = 4 * (60 * y + x)
                for c in 0..<4 where abs(Int(bytes[index + c]) - expected[c]) > 1 {
                    Issue.record("Pixel (\(x),\(y)) channel \(c) expected \(expected[c]), got \(bytes[index+c])")
                    return
                }
                if y == 20 {
                    let expectedLayer: ID? = red ? "red" : blue ? "blue" : nil
                    let hit = scene.hit(CGPoint(x: Double(x) + 0.5, y: 20.5))
                    #expect(hit == expectedLayer, "Pixel column \(x)")
                }
            }
        }
    }
}

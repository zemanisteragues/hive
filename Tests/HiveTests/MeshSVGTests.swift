#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Hive

struct MeshSVGTests {
    private func flag(loop: Clip.Loop, duration: Int = 2) -> Artboard {
        var layer = Layer(name: "Pennant", type: .rect, x: 32, y: 24, width: 32, height: 16)
        let bone = Layer(name: "Wind", type: .bone)
        var mesh = MeshDeformation()
        mesh.bind(bone: bone.id, to: layer.id, in: Scene([layer, bone]))
        mesh.setWeight(1, for: bone.id, at: 1)
        layer.mesh = mesh
        let track = Track(
            layerId: bone.id, prop: .y,
            keys: [
                Keyframe(frame: 0, value: 0, easing: .linear), Keyframe(frame: duration, value: -8),
            ])
        let clip = Clip(name: "Ripple", fps: 2, duration: duration, loop: loop, tracks: [track])
        return Artboard(width: 64, height: 48, layers: [layer, bone], clips: [clip])
    }

    @Test(arguments: [Clip.Loop.once, .loop, .pingpong])
    func svgSamplesMatchNativeMotion(_ mode: Clip.Loop) throws {
        let board = flag(loop: mode)
        let clip = board.clips[0]
        let svg = SVGExporter.animatedData(board, clip: clip)
        let document = try XMLDocument(data: svg)
        let elements = try document.nodes(forXPath: "//*[local-name()='animate' and @attributeName='d']")
        try #require(elements.count == 1)
        let shape = try #require(elements[0] as? XMLElement)
        #expect(shape.attribute(forName: "calcMode")?.stringValue == "discrete")
        #expect(shape.attribute(forName: "dur")?.stringValue == (mode == .pingpong ? "2.0s" : "1.0s"))
        #expect((shape.attribute(forName: "repeatCount") == nil) == (mode == .once))
        let values = try #require(shape.attribute(forName: "values")?.stringValue).split(separator: ";")
        let times = try #require(shape.attribute(forName: "keyTimes")?.stringValue).split(separator: ";")
        let frames = mode == .pingpong ? [0, 1, 2, 1, 0] : [0, 1, 2]
        try #require(values.count == frames.count && times.count == frames.count)
        let sampler = PoseSampler()
        for (i, frame) in frames.enumerated() {
            let pose = Scene(sampler.pose(board, clip: clip, frame: Double(frame)), board: board)
            #expect(values[i] == SVGPath.serialize(pose.layers[0].shape))
            #expect(Double(times[i]) == Double(i) / Double(frames.count - 1))
        }
    }

    @Test func boundedLongAnimationAndConstantPoseElision() {
        let board = flag(loop: .loop, duration: 1_000_000)
        var clip = board.clips[0]
        let animation = MeshSVG.animation(board: board, clip: clip, index: 0)
        #expect(!animation.isEmpty)
        #expect(animation.filter { $0 == ";" }.count <= 720)
        clip.tracks[0].keys[1].value = 0
        #expect(MeshSVG.animation(board: board, clip: clip, index: 0).isEmpty)
    }

    @Test func staticMeshImageIsPaddedAndEmbeddedInPlace() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        try RasterExport.png(Artboard(width: 16, height: 8, background: "#FF0000"), layers: [], to: url)
        var layer = Layer(
            name: "Warped", type: .image, x: 50, y: 40, width: 16, height: 8, opacity: 0.5,
            imageData: try Data(contentsOf: url))
        #expect(MeshSVG.imageLayer(layer) == layer)
        var mesh = MeshDeformation()
        mesh.offsets[5].x = 0.25
        layer.mesh = mesh
        let result = MeshSVG.imageLayer(layer)
        #expect(result.mesh == nil)
        #expect(result.transform == layer.transform)
        #expect(result.width == 24 && result.height == 8)
        let png = try #require(result.imageData)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let texture = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(texture.width == 24 && texture.height == 8)
        let svg = String(decoding: SVGExporter.data(Artboard(layers: [layer]), layers: [layer]), as: UTF8.self)
        #expect(svg.contains("data:image/png;base64," + png.base64EncodedString()))
        #expect(svg.contains(#"x="-12" width="24""#))
        #expect(svg.contains(#"opacity="0.5""#))
    }
}
#endif

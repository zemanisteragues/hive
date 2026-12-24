import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Hive

struct MeshTests {
    private let body = Layer(id: "body", name: "Body", type: .rect)
    private let bone = Layer(id: "bone", name: "Bone", type: .bone)

    @Test func vectorWarpSplitsStraightEdgesAndUpdatesHits() {
        var layer = body
        var mesh = MeshDeformation()
        layer.mesh = mesh
        #expect(layer.shape == body.shape)
        mesh.offsets[1].y = -0.25
        layer.mesh = mesh
        #expect(layer.shape.boundingBoxOfPath.minY == -75)
        let scene = Scene([layer])
        #expect(scene.hit(CGPoint(x: 0, y: -68)) == layer.id)
        #expect(scene.hit(CGPoint(x: 42, y: -68)) == nil)
        layer.type = .path
        layer.d = "M -50 0 L 50 0"
        mesh.offsets[4].y = 0.25
        layer.mesh = mesh
        #expect(layer.shape.boundingBoxOfPath.maxY == 25)
        #expect(layer.d == "M -50 0 L 50 0")
    }

    @Test func diagonalCrossingAndGridResampling() {
        var mesh = MeshDeformation(columns: 1, rows: 1)
        mesh.offsets[3].y = 0.5
        mesh.bind(bone: bone.id, to: body.id, in: Scene([body, bone]))
        mesh.setWeight(0.8, for: bone.id, at: 3)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 50, y: -50))
        path.addLine(to: CGPoint(x: -50, y: 50))
        var points: [CGPoint] = []
        mesh.warp(path, in: body.bounds).applyWithBlock { e in
            if e.pointee.type == .addLineToPoint { points.append(e.pointee.points[0]) }
        }
        #expect(points == [CGPoint(x: 0, y: 25), CGPoint(x: -50, y: 50)])
        let dense = mesh.resized(columns: 2, rows: 2)
        #expect(dense.bindings.first?.weights[4] == 0.4)
        #expect(dense.offsets[4].y == 0.25)
        #expect(dense.resized(columns: 1, rows: 1) == mesh)
    }

    @Test func skinningUsesNestedWorldSpaceAndIsIdempotent() throws {
        var layers = [
            body, bone, Layer(id: "parent", name: "Parent", type: .group, x: 25, rotation: 90, scaleX: 2),
        ]
        layers[0].x = 40
        layers[1].parentId = "parent"
        var mesh = MeshDeformation()
        let bound = mesh.bind(bone: bone.id, to: body.id, in: Scene(layers))
        #expect(bound)
        mesh.setWeight(0.5, for: bone.id, at: 4)
        layers[0].mesh = mesh
        #expect(Scene(layers).layers[0].mesh == mesh)
        layers[1].x = 20
        let posed = Scene(layers)
        var result = try #require(posed.layers[0].mesh)
        let vertices = result.vertices(in: body.bounds)
        #expect(abs(vertices[4].y - 20) < 1e-8)
        #expect(abs(vertices[4].x) < 1e-8)
        #expect(vertices[0] == CGPoint(x: -50, y: -50))
        #expect(Scene(posed.layers).layers[0].mesh == result)
        let encoded = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(MeshDeformation.self, from: encoded) == mesh)
        result.bake(in: body.bounds)
        #expect(result.bindings.isEmpty)
        #expect(abs(result.vertices(in: body.bounds)[4].y - 20) < 1e-8)
        layers[0].scaleX = 0
        #expect(Scene(layers).layers[0].mesh == mesh)
        let rebound = mesh.bind(bone: bone.id, to: body.id, in: Scene(layers))
        #expect(!rebound)
    }

    @Test func multipleBonesBlendAfterConstraints() throws {
        let other = Layer(id: "other", name: "Other", type: .bone)
        var layers = [body, bone, other, Layer(id: "target", name: "Target", type: .ellipse)]
        layers[1].constraint = LayerConstraint(targetId: "target", kind: .follow)
        var mesh = MeshDeformation()
        for id in [bone.id, other.id] { mesh.bind(bone: id, to: body.id, in: Scene(layers)) }
        mesh.setWeight(0.5, for: bone.id, at: 0)
        mesh.setWeight(0.75, for: other.id, at: 0)
        #expect(mesh.bindings[0].weights[0] == 0.25)
        layers[0].mesh = mesh
        layers[2].y = 20
        layers[3].x = 40
        let posed = try #require(Scene(layers).layers[0].mesh)
        #expect(posed.vertices(in: body.bounds)[0] == CGPoint(x: -40, y: -35))
    }

    @Test func archivesRejectInvalidGridsWeightsAndReferences() throws {
        var mesh = MeshDeformation()
        mesh.bind(bone: bone.id, to: body.id, in: Scene([body, bone]))
        mesh.setWeight(1, for: bone.id, at: 8)
        var layers = [body, bone]
        layers[0].mesh = mesh
        let project = Project(boards: [Artboard(layers: layers)])
        #expect(try ProjectArchive.decode(ProjectArchive.encode(project)) == project)
        #expect(!MeshSolver.valid([layers[0]]))
        var invalid = [MeshDeformation]()
        var copy = mesh
        copy.bindings[0].weights.removeLast()
        invalid.append(copy)
        copy = mesh
        copy.bindings[0].weights[0] = -0.1
        invalid.append(copy)
        copy = mesh
        copy.bindings.append(mesh.bindings[0])
        invalid.append(copy)
        copy = mesh
        copy.bindings[0].layerToBone = CGAffineTransform(scaleX: 0, y: 1)
        invalid.append(copy)
        copy = mesh
        copy.offsets.removeLast()
        invalid.append(copy)
        for value in invalid {
            layers[0].mesh = value
            #expect(throws: (any Error).self) { try Project(boards: [Artboard(layers: layers)]).validate() }
        }
    }

    @MainActor @Test func duplicateDeleteAndUndoMaintainBindings() throws {
        var art = body
        var mesh = MeshDeformation()
        mesh.bind(bone: bone.id, to: body.id, in: Scene([art, bone]))
        mesh.setWeight(0.65, for: bone.id, at: 5)
        art.mesh = mesh
        let editor = Editor(project: Project(boards: [Artboard(layers: [art, bone])]))
        editor.recoveryEnabled = false
        editor.select([art.id, bone.id])
        editor.duplicateLayers()
        let copies = editor.board.layers.suffix(2)
        let newBone = try #require(copies.first { $0.type == .bone })
        let copy = try #require(copies.first { $0.type == .rect })
        #expect(newBone.id != bone.id)
        #expect(copy.mesh?.bindings.first?.bone == newBone.id)
        editor.select([newBone.id])
        editor.deleteLayers()
        #expect(editor.scene[copy.id]?.mesh?.bindings.isEmpty == true)
        #expect(editor.scene[body.id]?.mesh == mesh)
        editor.undo()
        #expect(editor.scene[copy.id]?.mesh?.bindings.first?.weights[5] == 0.65)
        try editor.project.validate()
    }

    @Test func rasterMeshKeepsImageUprightAndTilesWithoutSeams() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let image = Artboard(width: 64, height: 32, background: "#0000FF")
        let top = Layer(name: "Red", type: .rect, x: 32, y: 8, width: 64, height: 16, fill: "#FF0000")
        try RasterExport.png(image, layers: [top], to: url)
        var texture = Layer(
            name: "Texture", type: .image, x: 40, y: 20, width: 64, height: 32,
            imageData: try Data(contentsOf: url))
        var mesh = MeshDeformation()
        mesh.offsets[1].y = -0.125
        mesh.offsets[4].y = 0.25
        texture.mesh = mesh
        let board = Artboard(width: 80, height: 40, background: "none")
        try RasterExport.png(board, layers: [texture], to: url)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let rgba = try pixels(result)
        func channel(_ x: Int, _ y: Int, _ c: Int) -> UInt8 { rgba[4 * (y * 80 + x) + c] }
        #expect(channel(40, 2, 0) > 240)
        #expect(channel(40, 23, 0) > 240)
        #expect(channel(10, 23, 2) > 240)
        #expect(channel(40, 33, 2) > 240)
        #expect(channel(10, 2, 3) == 0)
        #expect((5..<35).allSatisfy { y in (9..<71).allSatisfy { x in channel(x, y, 3) == 255 } })
    }

    @Test func gifResolvesAnimatedBoneEveryFrame() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".gif")
        defer { try? FileManager.default.removeItem(at: url) }
        var art = Layer(name: "Flag", type: .rect, x: 20, y: 20, width: 20, height: 20, fill: "#FF0000")
        var mesh = MeshDeformation(columns: 1, rows: 1)
        mesh.bind(bone: bone.id, to: art.id, in: Scene([art, bone]))
        mesh.setWeight(1, for: bone.id, at: 1)
        art.mesh = mesh
        let track = Track(
            layerId: bone.id, prop: .x, keys: [Keyframe(frame: 0, value: 0), Keyframe(frame: 2, value: 12)])
        let clip = Clip(name: "Pull", fps: 2, duration: 2, loop: .once, tracks: [track])
        let board = Artboard(width: 48, height: 40, background: "#000000", layers: [art, bone], clips: [clip])
        try RasterExport.gif(board, clip: clip, to: url)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 2)
        let start = try pixels(#require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        let end = try pixels(#require(CGImageSourceCreateImageAtIndex(source, 1, nil)))
        let red = (13 * 48 + 35) * 4
        #expect(start[red] < 20)
        #expect(end[red] > 225)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        let row = image.width * 4
        let context = try #require(
            CGContext(
                data: nil, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: bytes, count: row * image.height))
    }
}

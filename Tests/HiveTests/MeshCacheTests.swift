import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct MeshCacheTests {
    @Test func repeatedDrawsUseCurrentVerticesAndInvalidateChangedSourceGeometry() throws {
        let renderer = Renderer()
        let board = Artboard(width: 128, height: 128)
        func draw(_ layer: Layer, with renderer: Renderer) throws -> Data {
            let context = try #require(
                CGContext(
                    data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            renderer.draw(context, board: board, scene: Scene([layer]))
            context.flush()
            return Data(bytes: try #require(context.data), count: 128 * 512)
        }

        var layer = Layer(name: "Shape", type: .rect, x: 64, y: 64, width: 77, height: 80, radius: 6)
        layer.mesh = MeshDeformation(columns: 3, rows: 4)
        layer.mesh?.offsets[0].x = 0.15
        let first = try draw(layer, with: renderer)
        layer.mesh?.offsets[0].y = -0.2
        #expect(try draw(layer, with: renderer) != first)
        let edits: [(inout Layer) -> Void] = [
            { $0.fill = "#112233" }, { $0.radius = 14 }, { $0.width = 96 }, { $0.height = 65 },
            { $0.mesh = $0.mesh?.resized(columns: 2, rows: 2) },
            { $0.type = .ellipse }, { $0.type = .star }, { $0.sides = 7 }, { $0.innerRadius = 0.7 },
            {
                $0.type = .path; $0.d = "M-30 -20 L30 25 L-25 20 Z"
            },
            { $0.d = "M-30 25 Q-20 -30 20 -20 L30 25 Z M-15 10 L10 15" },
        ]
        for edit in edits {
            edit(&layer)
            #expect(try draw(layer, with: renderer) == draw(layer, with: Renderer()))
            layer.mesh?.offsets[0].y += 0.01
            #expect(try draw(layer, with: renderer) == draw(layer, with: Renderer()))
        }
    }

    @Test func sharedBonesResolveOncePerPoseWithOutOfOrderParents() throws {
        var layers = [
            Layer(id: "first", name: "First", type: .rect, x: 10),
            Layer(id: "tip", name: "Tip", type: .bone, parentId: "root", y: 18),
            Layer(id: "second", name: "Second", type: .ellipse, parentId: "common", x: -20),
            Layer(id: "root", name: "Root", type: .bone, parentId: "common", x: 9, pivotY: 4),
            Layer(id: "common", name: "Common", type: .group, scaleX: -1.5, skewX: 17),
        ]
        let rest = Scene(layers)
        for i in [0, 2] {
            var mesh = MeshDeformation()
            for (bone, weight) in [("tip", 0.6), ("root", 0.25)] {
                let bound = mesh.bind(bone: bone, to: layers[i].id, in: rest)
                #expect(bound)
                mesh.setWeight(weight, for: bone, at: 0)
            }
            layers[i].mesh = mesh
        }
        for angle in [5.0, -35, 67] {
            layers[3].rotation = angle
            layers[4].rotation = angle / 2
            let solved = Scene(layers)
            let reference = Scene(layers, solve: false)
            for i in [0, 2] {
                let layer = layers[i]
                let mesh = try #require(layer.mesh)
                let point = mesh.vertices(in: layer.bounds)[0]
                var expected = point
                for binding in mesh.bindings {
                    let world = binding.layerToBone.concatenating(reference.world(binding.bone))
                    let target = point.applying(world.concatenating(reference.world(layer.id).inverted()))
                    expected.x += (target.x - point.x) * binding.weights[0]
                    expected.y += (target.y - point.y) * binding.weights[0]
                }
                let actual = try #require(solved.layers[i].mesh?.vertices(in: layer.bounds)[0])
                #expect(hypot(actual.x - expected.x, actual.y - expected.y) < 1e-9)
            }
        }
    }
}

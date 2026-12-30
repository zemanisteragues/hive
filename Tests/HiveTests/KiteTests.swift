#if os(macOS)
import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct KiteTests {
    @Test func flightAndResponsiveRig() throws {
        let project = Kite.project()
        let pack = try ProjectArchive.encode(project)
        #expect(try ProjectArchive.encode(Kite.project()) == pack)
        #expect(pack.count < 16 * 1024)
        let decoded = try ProjectArchive.decode(pack)
        #expect(decoded == project)
        var board = decoded.boards[0]
        let sampler = PoseSampler()
        func scene(_ frame: Double) -> Scene {
            Scene(sampler.pose(board, clip: board.clips[0], frame: frame), board: board)
        }
        let start = scene(0), gust = scene(15), end = scene(90)
        #expect(start["kite"]?.rotation == 12)
        #expect((gust["kite"]?.rotation ?? 0) > 18)
        let ribbon = try #require(start["ribbon"])
        let vertices = try #require(ribbon.mesh?.vertices(in: ribbon.bounds))
        let moved = try #require(gust["ribbon"]?.mesh?.vertices(in: ribbon.bounds))
        #expect(vertices.count == 18)
        #expect(vertices[0] == moved[0])
        #expect(abs(vertices[17].x - moved[17].x) > 65)
        #expect(abs(vertices[5].x - moved[5].x) > 20)
        for frame in 0...90 {
            let pose = scene(Double(frame))
            let path = try #require(pose["ribbon"]?.shape)
            let transform = pose.world("ribbon")
            let box = path.boundingBoxOfPath.applying(transform)
            #expect(box.maxY < board.height && box.minX > 0 && box.maxX < board.width)
        }
        let last = try #require(end["ribbon"]?.mesh?.vertices(in: ribbon.bounds))
        for i in vertices.indices {
            #expect(abs(vertices[i].x - last[i].x) < 1e-6)
            #expect(abs(vertices[i].y - last[i].y) < 1e-6)
        }
        board.width = 840
        let wide = scene(0)
        #expect(wide["blue"]?.width == 840)
        #expect(wide["center"]?.x == 420)
        #expect(wide["west"]?.x == start["west"]?.x)
        #expect(wide["east"]?.x == 791)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_KITE_DIR"] != nil)) func exportKite() throws {
        let output = try #require(ProcessInfo.processInfo.environment["HIVE_KITE_DIR"])
        let folder = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pack = try ProjectArchive.encode(Kite.project())
        try pack.write(to: folder.appending(path: "Kite.hivepack"), options: .atomic)
        let board = try ProjectArchive.decode(pack).boards[0]
        let clip = board.clips[0]
        try WebExport.data(board, clip: clip, format: .module).write(
            to: folder.appending(path: "Kite.js"), options: .atomic)
        let sampler = PoseSampler()
        let first = sampler.pose(board, clip: clip, frame: 0)
        try RasterExport.png(board, layers: first, to: folder.appending(path: "Kite.png"))
        var preview = clip
        preview.fps = 15
        preview.duration = 45
        for i in preview.tracks.indices {
            for j in preview.tracks[i].keys.indices { preview.tracks[i].keys[j].frame /= 2 }
        }
        try RasterExport.gif(board, clip: preview, to: folder.appending(path: "Kite.gif"))
    }
}
#endif

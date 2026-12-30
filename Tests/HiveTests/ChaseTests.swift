#if os(macOS)
import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct ChaseTests {
    @Test func storyBeats() throws {
        let project = Chase.project()
        let pack = try ProjectArchive.encode(project)
        #expect(try ProjectArchive.encode(Chase.project()) == pack)
        let decoded = try ProjectArchive.decode(pack)
        let board = decoded.boards[0]
        let clip = board.clips[0]
        let sampler = PoseSampler()
        func scene(_ frame: Int) -> Scene {
            Scene(sampler.pose(board, clip: clip, frame: Double(frame)), board: board)
        }
        #expect(clip.fps == 30 && clip.duration == 192)
        let start = scene(0)
        let sprint = scene(72)
        let jump = scene(88)
        let trip = scene(108)
        let impact = scene(125)
        let ending = scene(177)
        #expect(start.world("zombie").tx < start.world("runner").tx)
        #expect(sprint.world("zombie").tx > start.world("zombie").tx)
        #expect(abs(jump.world("runner").tx - jump.world("pumpkin").tx) < 40)
        #expect(jump.world("runner").ty < 240)
        let toe = CGPoint(x: 33, y: 8).applying(trip.world("z-n-shoe"))
        let pumpkin = trip.world("pumpkin")
        #expect(abs(toe.x - pumpkin.tx) < 33 && abs(toe.y - pumpkin.ty) < 26)
        #expect(impact.world("zombie").ty > 400)
        #expect(impact.world("z-head").ty > 360)
        #expect(ending.world("runner").tx > 1080)
        #expect(ending.world("z-head").ty < impact.world("z-head").ty)
    }

    @Test func groundContact() {
        let board = Chase.project().boards[0]
        let sampler = PoseSampler()
        for frame in 0...112 {
            let pose = sampler.pose(board, clip: board.clips[0], frame: Double(frame))
            let scene = Scene(pose, board: board)
            for id in ["r-n-shoe", "r-f-shoe", "z-n-shoe", "z-f-shoe"] {
                let shoe = scene.world(id)
                let heel = CGPoint(x: -14, y: 15).applying(shoe)
                let toe = CGPoint(x: id.hasPrefix("r-") ? 29 : 33, y: 15).applying(shoe)
                #expect(max(heel.y, toe.y) <= 443, "\(id) below the paving at frame \(frame)")
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_CHASE_DIR"] != nil)) func exportChase()
        async throws
    {
        let env = ProcessInfo.processInfo.environment
        let location = try #require(env["HIVE_CHASE_DIR"])
        let directory = URL(fileURLWithPath: location)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pack = try ProjectArchive.encode(Chase.project())
        try pack.write(to: directory.appending(path: "Chase.hivepack"), options: .atomic)
        let project = try ProjectArchive.decode(pack)
        let board = project.boards[0]
        let clip = board.clips[0]
        let riv = try RivCodec.encode(project)
        #expect(riv.warnings.isEmpty)
        try riv.data.write(to: directory.appending(path: "Chase.riv"), options: .atomic)
        try WebExport.data(board, clip: clip).write(
            to: directory.appending(path: "Chase.html"), options: .atomic)
        print(
            "Layers", board.layers.count, "Tracks", clip.tracks.count, "Keys",
            clip.tracks.reduce(0) { $0 + $1.keys.count })
        try WebExport.data(board, clip: clip, format: .module).write(
            to: directory.appending(path: "Chase.js"), options: .atomic)
        let sampler = PoseSampler()
        if let frames = env["HIVE_CHASE_POSES"] {
            let folder = URL(fileURLWithPath: frames)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for f in [
                0, 2, 4, 7, 11, 15, 32, 37, 42, 47, 73, 79, 83, 88, 94, 99, 100, 106, 108, 110, 114, 117, 120, 123,
                125, 129,
                134, 142, 151, 158, 166, 176, 191,
            ] {
                let pose = sampler.pose(board, clip: clip, frame: Double(f))
                try RasterExport.png(
                    board, layers: pose, to: folder.appending(path: String(format: "f%03d.png", f)))
            }
        }
        try RasterExport.png(
            board, layers: sampler.pose(board, clip: clip, frame: 47), to: directory.appending(path: "Chase.png"))
        try await VideoExport.mp4(board, clip: clip, to: directory.appending(path: "Chase.mp4"))
    }
}
#endif

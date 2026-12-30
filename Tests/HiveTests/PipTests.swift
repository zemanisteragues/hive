import Foundation
import Testing

@testable import Hive

struct PipTests {
    @MainActor
    @Test func compactCharacterIsPlayable() throws {
        let project = Pip.project()
        let pack = try ProjectArchive.encode(project)
        let decoded = try ProjectArchive.decode(pack)
        #expect(decoded == project)
        let board = decoded.boards[0]
        #expect(board.layers.allSatisfy { $0.imageData == nil })
        let player = try HivePlayer(data: pack)
        #expect(player.stateName == "Hello")
        player.send(.pointerEnter, ids: ["pip"])
        player.advance(seconds: 0.03)
        #expect(player.stateName == "Listen")
        player.send(.click, ids: ["pip"])
        player.advance(seconds: 0.03)
        #expect(player.stateName == "Hop")
        player.advance(seconds: 0.5)
        #expect(player.scene["pip"]?.y == 272)
        player.advance(seconds: 0.61)
        #expect(player.stateName == "Listen")
        player.send(.pointerLeave, ids: ["pip"])
        player.advance(seconds: 0.03)
        #expect(player.stateName == "Hello")
        for clip in board.clips where clip.loop == .loop {
            let sampler = PoseSampler()
            let start = sampler.pose(board, clip: clip, frame: 0)
            let end = sampler.pose(board, clip: clip, frame: Double(clip.duration))
            #expect(start == end)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_PIP_DIR"] != nil)) func exportPipDeliverables()
        throws
    {
        let output = try #require(ProcessInfo.processInfo.environment["HIVE_PIP_DIR"])
        let folder = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let project = Pip.project()
        let board = project.boards[0]
        try WebExport.data(board, clip: board.clips[0], format: .module).write(
            to: folder.appending(path: "Pip.js"), options: .atomic)
        let riv = try RivCodec.encode(project)
        #expect(riv.warnings.isEmpty)
        try riv.data.write(to: folder.appending(path: "Pip.riv"), options: .atomic)
        try WebExport.data(board, clip: board.clips[0]).write(
            to: folder.appending(path: "Pip.html"), options: .atomic)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_PIP_DIR"] != nil)) func exportCharacter()
        async throws
    {
        let output = try #require(ProcessInfo.processInfo.environment["HIVE_PIP_DIR"])
        let folder = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let project = Pip.project()
        let pack = try ProjectArchive.encode(project)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(project)
        let board = try ProjectArchive.decode(pack).boards[0]
        let clip = board.clips[0]
        let svg = SVGExporter.animatedData(board, clip: clip)
        try data.write(to: folder.appending(path: "Pip.hive"), options: .atomic)
        try pack.write(to: folder.appending(path: "Pip.hivepack"), options: .atomic)
        try svg.write(to: folder.appending(path: "Pip.svg"), options: .atomic)
        let sampler = PoseSampler()
        let layers = sampler.pose(board, clip: clip, frame: 0)
        try RasterExport.png(board, layers: layers, to: folder.appending(path: "Pip.png"))
        if let directory = ProcessInfo.processInfo.environment["HIVE_PIP_FRAMES"] {
            try await capturePreview(pack, directory: directory)
        }
    }

    /// Play the delivered archive with a repeatable pointer sequence. Warm up a full
    /// cycle so the last pose flows back to the first, including the transition blend.
    @MainActor
    private func capturePreview(_ pack: Data, directory: String) throws {
        let frames = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let player = try HivePlayer(data: pack)
        let duration = 150
        var initial: [Layer] = []
        for index in 0...duration * 2 {
            let frame = index % duration
            switch frame {
            case 74: player.send(.pointerEnter, ids: ["pip"])
            case 110: player.send(.click, ids: ["pip"])
            case 128: player.send(.pointerLeave, ids: ["pip"])
            default: break
            }
            player.advance(seconds: 1.0 / 25)
            guard index >= duration else { continue }
            if index == duration { initial = player.scene.layers }
            if index == duration * 2 {
                #expect(initial == player.scene.layers)
                break
            }
            // Begin on an open-eyed wave so a static thumbnail reads clearly.
            let file = String(format: "Pip-%03d.png", (frame + duration - 17) % duration)
            try RasterExport.png(player.board, layers: player.scene.layers, to: frames.appending(path: file))
        }
    }
}

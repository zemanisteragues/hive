import AppKit
import Foundation
import Testing

@testable import Hive

@MainActor
@Test func previewAndPublicPlayer() throws {
    let project = Demo.project()
    let data = try JSONEncoder().encode(project)
    let player = try HivePlayer(data: data)
    #expect(player.inputs.contains("Wave"))
    #expect(!player.fire("absent"))
    #expect(player.stateName == "Idle")
    #expect(player.fire("Wave"))
    player.advance(seconds: 1.0 / 60)
    #expect(player.stateName == "Wave")
    let editor = Editor(project: project)
    editor.recoveryEnabled = false
    editor.previewScene()
    editor.send(.click, ["bot"])
    editor.tick(1.0 / 60)
    for _ in 0...12 {
        player.advance(seconds: 1.0 / 60)
        editor.tick(1.0 / 60)
        #expect(player.scene["right"]?.rotation == editor.scene["right"]?.rotation)
    }
    editor.stop()
    player.advance(seconds: 2)
    #expect(player.stateName == "Idle")
    player.paused = true
    let current = player.scene["bot"]?.y
    player.advance(seconds: 1)
    #expect(player.scene["bot"]?.y == current)
    let timed = try HivePlayer(data: data, animation: "Idle")
    timed.advance(seconds: 0.5)
    #expect(timed.scene["bot"]?.y == 267)
    #expect(throws: HivePlayer.Failure.self) { try HivePlayer(data: data, animation: "unavailable") }
}

@MainActor
@Test func changeCoalescingAndAutoKey() throws {
    let layer = Layer(name: "Leaf", type: .rect, x: 123)
    let editor = Editor(project: Project(boards: [Artboard(layers: [layer])]))
    editor.recoveryEnabled = false
    editor.scrub(20)
    editor.beginGesture()
    for i in 10...40 { editor.setProperties([layer.id: [.x: Double(i)]]) }
    editor.endGesture()
    #expect(editor.scene[layer.id]?.x == 40)
    #expect(editor.board.layers[0].x == 123)
    #expect(editor.clip.tracks[0].keys.map(\.frame) == [0, 20])
    editor.undo()
    #expect(editor.clip.tracks.isEmpty)
    #expect(!editor.canUndo)
    editor.redo()
    editor.setMode(.design)
    #expect(editor.scene[layer.id]?.x == 123)
    editor.select([layer.id])
    editor.duplicateLayers()
    let duplicate = try #require(editor.selection.first)
    #expect(duplicate != layer.id)
    #expect(editor.clip.tracks.count == 2)
    editor.deleteLayers()
    #expect(editor.clip.tracks.count == 1)
    try editor.project.validate()
}

@MainActor
@Test func groupingRetainsWorldCoordinatesAndBreaksCycles() throws {
    let a = Layer(name: "A", type: .ellipse, x: 20, y: 75)
    let b = Layer(name: "B", type: .rect, x: 125, y: 60)
    let editor = Editor(project: Project(boards: [Artboard(layers: [a, b])]))
    editor.recoveryEnabled = false
    editor.select([a.id, b.id])
    editor.groupSelection()
    let group = try #require(editor.selected)
    #expect(editor.scene.world(a.id) == a.transform)
    editor.reparent(group.id, to: a.id)
    #expect(editor.scene[group.id]?.parentId == nil)
    editor.reparent(a.id, to: nil)
    #expect(editor.scene.world(a.id) == a.transform)
    try editor.project.validate()
}

@MainActor
@Test func separateArtboardPoseCaches() {
    let a = Layer(name: "A", type: .ellipse, x: 8)
    var clip = Clip(name: "Timeline")
    AnimationEngine.setKey(&clip, layerId: a.id, prop: .x, frame: 0, value: 42)
    let board1 = Artboard(layers: [a], clips: [clip])
    AnimationEngine.setKey(&clip, layerId: a.id, prop: .x, frame: 0, value: 21)
    let board2 = Artboard(layers: [a], clips: [clip])
    let editor = Editor(project: Project(boards: [board1, board2]))
    #expect(editor.scene[a.id]?.x == 42)
    editor.switchBoard(board2.id)
    #expect(editor.scene[a.id]?.x == 21)
    editor.setMode(.interact)
    editor.togglePlay()
    #expect(!editor.machineActive)
}

@Test func benchmarkAnimation() throws {
    guard ProcessInfo.processInfo.environment["HIVE_BENCHMARK"] != nil else { return }
    let board = Demo.project().boards[0]
    let context = try #require(
        CGContext(
            data: nil, width: 960, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let renderer = Renderer()
    let clip = board.clips[0]
    let sampler = PoseSampler()
    var count = 0
    let start = CACurrentMediaTime()
    let iterations = 360
    for i in 0..<iterations {
        autoreleasepool {
            let scene = Scene(sampler.pose(board, clip: clip, frame: Double(i % 120)))
            renderer.draw(context, board: board, scene: scene)
            context.flush()
            count += scene.layers.count
        }
    }
    let ms = (CACurrentMediaTime() - start) * 1000 / Double(iterations)
    print("HIVE_BENCHMARK \(iterations) frames, \(count/iterations) layers, 960x600, mean \(ms) ms/frame")
    var usage = rusage()
    if getrusage(RUSAGE_SELF, &usage) == 0 {
        print("Benchmark process peak RSS", Double(usage.ru_maxrss) / 1_048_576, "MiB")
    }
    #expect(count > 0)
}

@MainActor
@Test func projectRoundTripAndExport() throws {
    let editor = Editor()
    editor.recoveryEnabled = false
    let folder = ProcessInfo.processInfo.environment["HIVE_EXAMPLE_DIR"].map { URL(fileURLWithPath: $0) }
    let url = (folder ?? FileManager.default.temporaryDirectory).appending(
        path: folder == nil ? uid() + ".hive" : "Orbit Buddy.hive")
    defer { if folder == nil { try? FileManager.default.removeItem(at: url) } }
    editor.fileURL = url
    try #require(editor.save())
    let before = editor.project
    editor.newDocument()
    #expect(editor.board.layers.isEmpty)
    editor.openDocument(url)
    #expect(editor.project == before)
    if let folder {
        try SVGExporter.animatedData(editor.board, clip: editor.clip).write(
            to: folder.appending(path: "Orbit Buddy.svg"))
        try RasterExport.png(
            editor.board, layers: editor.scene.layers, to: folder.appending(path: "Orbit Buddy.png"))
    }
}

@MainActor
@Test func constraintRoundTripAndDeletion() throws {
    var follower = Layer(name: "Follower", type: .rect)
    let target = Layer(name: "Target", type: .ellipse, x: 70)
    follower.constraint = LayerConstraint(targetId: target.id, kind: .follow, strength: 0.5)
    var clip = Clip(name: "Follow", duration: 2)
    AnimationEngine.setKey(&clip, layerId: target.id, prop: .x, frame: 0, value: 70)
    AnimationEngine.setKey(&clip, layerId: target.id, prop: .x, frame: 2, value: 90)
    let board = Artboard(layers: [follower, target], clips: [clip])
    let editor = Editor(project: Project(boards: [board]))
    editor.recoveryEnabled = false
    #expect(editor.scene[follower.id]?.x == 35)
    let xml = String(decoding: SVGExporter.animatedData(board, clip: clip), as: UTF8.self)
    #expect(xml.contains("35 0;40 0;45 0"))
    editor.select([target.id])
    editor.deleteLayers()
    #expect(editor.board.layers.first?.constraint == nil)
    try editor.project.validate()
    editor.undo()
    #expect(editor.scene[follower.id]?.x == 35)
}

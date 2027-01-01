#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Hive

private struct Workspace {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// A 120 × 80 board with a square that crosses it in 60 frames.
    func project(_ change: (inout Project) -> Void = { _ in }) throws -> URL {
        let square = Layer(
            id: "square", name: "Square", type: .rect, x: 20, y: 40, width: 20, height: 20, fill: "#FF0000")
        let slide = Track(
            id: "slide", layerId: "square", prop: .x,
            keys: [
                Keyframe(id: "a", frame: 0, value: 20, easing: .linear), Keyframe(id: "b", frame: 60, value: 100),
            ])
        let clip = Clip(id: "clip", name: "Slide", fps: 30, duration: 60, tracks: [slide])
        var project = Project(
            name: "Demo",
            boards: [
                Artboard(
                    id: "board", name: "Stage", width: 120, height: 80, background: "#000000", layers: [square],
                    clips: [clip])
            ])
        change(&project)
        let url = folder.appendingPathComponent("Demo.hive")
        try JSONEncoder().encode(project).write(to: url)
        return url
    }

    func size(_ name: String) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }
}

private func run(_ arguments: [String]) -> (status: Int32, text: String) {
    var text = ""
    let status = HiveCommandLine.run(arguments, output: &text)
    return (status, text)
}

@Test func renderWritesAContactSheetByDefault() throws {
    let work = try Workspace()
    defer { work.remove() }
    let file = try work.project()
    let sheet = work.folder.appendingPathComponent("sheet.png").path
    let result = run(["render", file.path, "--frames", "0,30,60", "--columns", "3", "--out", sheet])
    #expect(result.status == 0)
    #expect(result.text.contains("Demo · Stage 120 × 80 · Slide · 60 frames at 30 fps (2.00 s)"))
    #expect(result.text.contains("3 frames (0, 30, 60)"))
    // Three 120-pixel cells, four 8-pixel gaps, one 26-pixel label row.
    let size = try work.size("sheet.png")
    #expect(size.0 == 392 && size.1 == 122)
}

@Test func renderWritesOneFrameOrAFolderOfFrames() throws {
    let work = try Workspace()
    defer { work.remove() }
    let file = try work.project()
    let one = run([
        "render", file.path, "--frames", "30", "--width", "240", "--out",
        work.folder.appendingPathComponent("one.png").path,
    ])
    #expect(one.status == 0)
    let single = try work.size("one.png")
    #expect(single.0 == 240 && single.1 == 160)

    let folder = work.folder.appendingPathComponent("frames")
    let many = run(["render", file.path, "--every", "30", "--out", folder.path])
    #expect(many.status == 0)
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(names == ["Demo-00.png", "Demo-30.png", "Demo-60.png"])
}

@Test func renderSamplesTheRequestedFrame() throws {
    let work = try Workspace()
    defer { work.remove() }
    let file = try work.project()
    for (frame, x) in [(0, 20), (60, 100)] {
        let out = work.folder.appendingPathComponent("f\(frame).png")
        #expect(run(["render", file.path, "--frames", String(frame), "--out", out.path]).status == 0)
        let source = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let data = try #require(image.dataProvider?.data as Data?)
        let offset = 40 * image.bytesPerRow + x * 4
        #expect(data[offset] == 255 && data[offset + 1] == 0, "the square is centred on x \(x) at frame \(frame)")
    }
}

@Test func renderExplainsBadArguments() throws {
    let work = try Workspace()
    defer { work.remove() }
    let file = try work.project()
    let late = run(["render", file.path, "--frames", "0,90"])
    #expect(late.status == 2)
    #expect(late.text == "Hive — Frame “90” is outside “Slide”, which runs from 0 to 60.\n")
    let board = run(["render", file.path, "--artboard", "Nowhere"])
    #expect(board.status == 2)
    #expect(board.text == "Hive — There is no artboard named “Nowhere”. Choose from “Stage”.\n")
    #expect(run(["render", file.path, "--sheet"]).status == 2)
    #expect(run(["render"]).status == 2)
    #expect(run(["render", work.folder.appendingPathComponent("missing.hive").path]).status == 1)
}

@Test func lintReportsASummaryAndFailsOnErrors() throws {
    let work = try Workspace()
    defer { work.remove() }
    let clean = run(["lint", try work.project().path])
    #expect(clean.status == 0)
    #expect(
        clean.text == """
            Demo.hive · Demo
            Stage · 120 × 80 · 1 layer
              Slide · 60 frames at 30 fps (2.00 s) · 1 tracks · 2 keys · loop
            0 errors, 0 warnings

            """)

    let broken = run(["lint", try work.project { $0.boards[0].clips[0].tracks[0].keys[1].frame = 75 }.path])
    #expect(broken.status == 1)
    #expect(
        broken.text.contains(
            "error    Stage › Slide › “Square” x: the key at frame 75 is outside the timeline (0–60)."))
    #expect(broken.text.hasSuffix("1 error, 0 warnings\n"))

    let warned = try work.project { $0.boards[0].layers[0].fill = "none" }.path
    #expect(run(["lint", warned]).status == 0)
    #expect(run(["lint", warned, "--strict"]).status == 1)
}

@Test func lintPointsAtTheFieldThatFailedToDecode() throws {
    let work = try Workspace()
    defer { work.remove() }
    let file = try work.project()
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    var boards = try #require(json["boards"] as? [[String: Any]])
    var layers = try #require(boards[0]["layers"] as? [[String: Any]])
    layers[0]["name"] = nil
    boards[0]["layers"] = layers
    json["boards"] = boards
    try JSONSerialization.data(withJSONObject: json).write(to: file)
    let result = run(["lint", file.path])
    #expect(result.status == 1)
    #expect(
        result.text == "Demo.hive\nerror    boards[0].layers[0]: the required field “name” is missing.\n1 error\n")
}
#endif

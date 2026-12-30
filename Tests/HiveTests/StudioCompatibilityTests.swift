import Foundation
import ImageIO
import Testing

@testable import Hive

struct StudioCompatibilityTests {
    private func fixture(_ name: String) throws -> Data {
        let folder = try #require(Bundle.module.resourceURL).appending(path: "Fixtures")
        return try Data(contentsOf: folder.appending(path: name))
    }

    @Test(arguments: ["0.4.1", "0.5.0", "0.6.0", "0.7.0", "0.8.0"])
    func previewDocumentsRoundTripThroughMac(version: String) throws {
        let name = version == "0.6.0" ? "StudioMotion.hive" : "Studio/\(version).hive"
        let document = try ProjectArchive.decode(fixture(name))
        #expect(!document.boards.isEmpty)
        #expect(try ProjectArchive.decode(ProjectArchive.encode(document)) == document)
        #expect(try ProjectArchive.decode(JSONEncoder().encode(document)) == document)
    }

    // Scripts/check-studio-compat.mjs authors the JSON via the shared Windows
    // and browser model. The .hivepack was written by ProjectArchive.encode.
    @Test func studioImageAndAnimationSurviveNativeArchive() throws {
        let project = try ProjectArchive.decode(fixture("StudioMotion.hive"))
        #expect(try ProjectArchive.decode(fixture("StudioMotion.hivepack")) == project)
        #expect(try ProjectArchive.decode(ProjectArchive.encode(project)) == project)
        #expect(try ProjectArchive.decode(JSONEncoder().encode(project)) == project)
        #expect(project.name == "Signal / 虹")
        try #require(project.boards.map(\.name) == ["Badge", "Label"])
        let board = project.boards[0]
        try #require(board.clips.map(\.name) == ["Drift", "Bounce"])
        let badge = try #require(board.layers.first)
        #expect(badge.type == .image)
        let png = try #require(badge.imageData)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 4 && image.height == 3)
        let drift = board.clips[0]
        #expect(drift.fps == 24 && drift.duration == 12)
        #expect(drift.tracks.first?.keys.first?.easing == .cubic(0.25, -0.15, 0.6, 1.25))
        #expect(abs(AnimationEngine.sample(badge, clip: drift, frame: 3).x - 95.3636110844207) < 1e-8)
        let bounce = board.clips[1]
        #expect(bounce.loop == .pingpong)
        let track = try #require(bounce.tracks.first)
        #expect(track.keys.map(\.frame) == Array(0...12))
        #expect(abs(AnimationEngine.sample(badge, clip: bounce, frame: 4.5).y - 243.11490545016704) < 1e-8)
        #expect(AnimationEngine.sample(badge, clip: bounce, frame: 12).y == 176)
        let label = project.boards[1]
        let caption = try #require(label.layers.first)
        let fade = try #require(label.clips.first)
        #expect(caption.text == "夜空 🌒")
        #expect(fade.loop == .once && fade.fps == 60)
        #expect(AnimationEngine.sample(caption, clip: fade, frame: 11.99).opacity == 0)
        #expect(AnimationEngine.sample(caption, clip: fade, frame: 12).opacity == 1)
    }

    @Test func legacyStudioBindingsAreOptional() throws {
        let decoded = try ProjectArchive.decode(fixture("Projects/Legacy.hive"))
        let board = try #require(decoded.boards.first)
        #expect(board.machine.bindings.isEmpty)
        #expect(board.machine.entry == "idle")
        #expect(board.machine.states.first?.clipId == board.clips.first?.id)
        #expect(try ProjectArchive.decode(JSONEncoder().encode(decoded)) == decoded)
        #expect(try ProjectArchive.decode(ProjectArchive.encode(decoded)) == decoded)
    }

    @MainActor
    @Test func recoveredStudioDocumentRetainsEveryBoardAfterFailedImport() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: uid(), directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let project = try ProjectArchive.decode(fixture("StudioMotion.hive"))
        let editor = Editor(project: project, recoveryDirectory: directory)
        editor.change { $0.boards[1].name = "Recovered label" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let draft = try #require(editor.draftURL)
        let bytes = try Data(contentsOf: draft)
        let restored = Editor(project: Project(), recoveryDirectory: directory)
        restored.recoveryEnabled = false
        restored.openDocument(draft)
        #expect(restored.fileURL == nil && restored.modified)
        #expect(restored.project == editor.project)
        #expect(restored.project != project)
        let truncated = try fixture("StudioMotion.hivepack").dropLast()
        let broken = directory.appending(path: "damaged.hivepack")
        try truncated.write(to: broken)
        restored.documentPrompts.replace = { _ in
            Issue.record("A damaged project must be rejected before asking to discard changes.")
            return .cancel
        }
        restored.importFile(broken)
        #expect(restored.problem != nil)
        #expect(restored.project == editor.project)
        #expect(try Data(contentsOf: draft) == bytes)
    }
}

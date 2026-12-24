#if os(macOS)
import Foundation
import Testing

@testable import Hive

struct PiploTests {
    @Test func exportPiploMascot() throws {
        var project = Pip.project()
        project.boards[0].background = "none"
        project.name = "Pip at the café"
        let generated = try ProjectArchive.encode(project)
        let restored = try ProjectArchive.decode(generated)
        #expect(restored == project)

        // Keep any artwork edits made in Hive when rebuilding the web app.
        let root = ProcessInfo.processInfo.environment["HIVE_PIPLO_DIR"].map { URL(fileURLWithPath: $0) }
        let file = root?.appending(path: "art/Pip.hivepack")
        let editable: Project
        if let file, FileManager.default.fileExists(atPath: file.path) {
            editable = try ProjectArchive.decode(Data(contentsOf: file))
        } else {
            editable = restored
            if let file { try generated.write(to: file, options: .atomic) }
        }

        let board = try #require(editable.boards.first)
        try #require(board.width == 640 && board.height == 640)
        for input in project.boards[0].machine.inputs {
            try #require(board.machine.inputs.contains { $0.name == input.name && $0.type == input.type })
        }
        let clip = try #require(board.clips.first)
        let js = try WebExport.data(board, clip: clip, format: .module)
        if let root { try js.write(to: root.appending(path: "src/hive/Pip.js"), options: .atomic) }
    }
}
#endif

#if os(macOS)
import Foundation
import Testing

@testable import Hive

struct PiploTests {
    @Test func exportPiploRuntime() throws {
        let runtime = try WebExport.sharedRuntime()
        let source = String(decoding: runtime, as: UTF8.self)
        #expect(source.components(separatedBy: "const hiveFrames =").count == 2)
        #expect(source.components(separatedBy: "function createHivePlayer(").count == 2)
        #expect(source.components(separatedBy: "= createHiveCrowd();").count == 2)
        #expect(source.contains("export function createHiveMount("))
        #expect(source.contains("renderer === \"svg\""))
        #expect(source.contains("renderer === \"canvas\""))
        #expect(!source.contains("const asset = "))
        if let directory = ProcessInfo.processInfo.environment["HIVE_PIPLO_DIR"] {
            let file = URL(fileURLWithPath: directory).appending(path: "src/hive/runtime.js")
            try runtime.write(to: file, options: .atomic)
        }
    }

    @Test func sharedModuleKeepsPayloadAndCanvasEligibility() throws {
        var board = Pip.project().boards[0]
        board.clips[0].name = "</script>"
        func module(_ format: WebExport.Format) throws -> String {
            String(decoding: try WebExport.data(board, clip: board.clips[0], format: format), as: UTF8.self)
        }
        let full = try module(.module)
        let asset = try module(.sharedModule)
        let payload = try #require(full.split(separator: "\n").first { $0.hasPrefix("const asset = ") })
        #expect(asset.split(separator: "\n").contains(payload))
        #expect(asset.contains("import { createHiveMount } from \"./runtime.js\""))
        #expect(asset.contains("export default createHiveMount(asset,"))
        #expect(asset.hasSuffix(", true);"))
        #expect(!asset.contains("</script>"))
        #expect(!asset.contains("createHivePlayer"))
        #expect(!asset.contains("createHiveCrowd"))
        #expect(!full.contains("./runtime.js"))
        board.machine.bindings = [MachineBinding(inputId: "over", layerId: "pip", prop: .rotation)]
        #expect(try module(.sharedModule).hasSuffix(", false);"))
    }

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
        let js = try WebExport.data(board, clip: clip, format: .sharedModule)
        if let root { try js.write(to: root.appending(path: "src/hive/Pip.js"), options: .atomic) }
    }
}
#endif

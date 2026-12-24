import Foundation
import Testing

@testable import Hive

struct ProjectArchiveTests {
    @Test func losslessArchiveAndOriginalJSON() throws {
        var source = Demo.project()
        source.name = "小鳥 / 🐦"
        let image = Layer(name: "Embedded", type: .image, imageData: Data(0...255))
        source.boards.append(Artboard(name: "Second", layers: [image]))
        let data = try ProjectArchive.encode(source)
        let json = try JSONEncoder().encode(source)
        #expect(ProjectArchive.isArchive(data))
        #expect(!ProjectArchive.isArchive(json))
        #expect(data.count < json.count / 2)
        #expect(try ProjectArchive.decode(data) == source)
        #expect(try ProjectArchive.decode(json) == source)
        #expect(try ProjectArchive.encode(source) == data)
        let prefixed = Data([0x00]) + data
        #expect(try ProjectArchive.decode(prefixed.dropFirst()) == source)
    }

    @Test func invalidHeadersAndPayloads() throws {
        let data = try ProjectArchive.encode(Project())
        for end in [6, 10, 12, data.count / 2, data.count - 1] {
            #expect(throws: ProjectArchive.Failure.corrupt) {
                try ProjectArchive.decode(data.prefix(end))
            }
        }
        var copy = data
        copy[7] = 2
        #expect(throws: ProjectArchive.Failure.unsupportedVersion) { try ProjectArchive.decode(copy) }
        copy = data
        copy[8] = 255
        #expect(throws: ProjectArchive.Failure.tooLarge) { try ProjectArchive.decode(copy) }
        copy = data
        copy[11] ^= 1
        #expect(throws: ProjectArchive.Failure.corrupt) { try ProjectArchive.decode(copy) }
        copy = data
        copy[copy.endIndex - 1] ^= 1
        #expect(throws: ProjectArchive.Failure.corrupt) { try ProjectArchive.decode(copy) }
        #expect(throws: ProjectArchive.Failure.corrupt) { try ProjectArchive.decode(data + Data([0])) }
        let invalid = Project(boards: [])
        #expect(throws: (any Error).self) { try ProjectArchive.encode(invalid) }
        let json = try JSONEncoder().encode(invalid)
        #expect(throws: (any Error).self) { try ProjectArchive.decode(json) }
    }

    @MainActor
    @Test func playbackAndEditorCopy() throws {
        let project = Demo.project()
        let pack = try ProjectArchive.encode(project)
        let player = try HivePlayer(data: pack)
        let original = try HivePlayer(data: JSONEncoder().encode(project))
        #expect(player.stateName == original.stateName)
        #expect(player.fire("Wave"))
        #expect(original.fire("Wave"))
        for step in [0.016, 0.05, 0.5, 1.2] {
            player.advance(seconds: step)
            original.advance(seconds: step)
            #expect(player.scene.layers == original.scene.layers)
        }
        let url = FileManager.default.temporaryDirectory.appending(path: uid() + ".hivepack")
        defer { try? FileManager.default.removeItem(at: url) }
        try pack.write(to: url)
        let editor = Editor(project: Project())
        editor.recoveryEnabled = false
        editor.importFile(url)
        #expect(editor.problem == nil)
        #expect(editor.fileURL == nil)
        #expect(editor.project == project)
        #expect(try Data(contentsOf: url) == pack)
    }
}

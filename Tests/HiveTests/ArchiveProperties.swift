import Foundation
import Testing

@testable import Hive

struct ArchiveProperties {
    private static let pack = try? Data(contentsOf: TestFixture.url("Projects/Pip.hivepack"))
    @Test(arguments: 0..<512)
    func rejectsTruncatedPack(seed: Int) throws {
        let pack = try #require(Self.pack)
        let offset = (seed * pack.count) / 512
        #expect(throws: (any Error).self) { try ProjectArchive.decode(pack.prefix(offset)) }
    }

    // Mutate the deflate body, keeping the uncompressed size and the stream
    // checksum intact. Changes to unused bits may leave the original intact.
    @Test(arguments: 0..<128)
    func damagedStreamsNeverYieldDifferentProjects(seed: Int) throws {
        var rng = CaseGenerator(seed)
        var bytes = try #require(Self.pack)
        let count = 1 + rng.index(4)
        for _ in 0..<count {
            let i = 14 + rng.index(bytes.count - 18)
            bytes[i] ^= 1 << rng.index(8)
        }
        do {
            let recovered = try ProjectArchive.decode(bytes)
            #expect(try recovered == TestFixture.project("Pip"))
        } catch ProjectArchive.Failure.corrupt {
            // Most changes break the stream or checksum.
        }
    }

    @Test(arguments: 0..<512)
    func rejectsBrokenProjects(seed: Int) throws {
        var rng = CaseGenerator(seed)
        let layer = Layer(id: "subject", name: "Part", type: .rect)
        let n = rng.index(500) + 1
        let key = Keyframe(id: "key", frame: n, value: rng.scalar())
        let track = Track(layerId: layer.id, prop: .width, keys: [key])
        var board = Artboard(layers: [layer], clips: [Clip(name: "A", duration: n, tracks: [track])])
        switch seed % 16 {
        case 0: board.width = -Double(n)
        case 1: board.clips[0].fps = 240 + n
        case 2: board.layers.append(layer)
        case 3: board.layers[0].parentId = layer.id
        case 4: board.layers[0].script = "x = unknown\(n)"
        case 5: board.clips[0].tracks.append(track)
        case 6: board.clips[0].tracks[0].keys.append(Keyframe(frame: n, value: 0))
        case 7: board.clips[0].tracks[0].keys[0].frame += 1
        case 8: board.clips[0].tracks[0].keys[0].easing = .cubic(-Double(n), 0, 1, 0)
        case 9: board.machine.entry = "no-state-\(n)"
        case 10: board.layers[0].opacity = 1 + Double(n)
        case 11: board.layers[0].gradient = PaintGradient(stops: [.init(offset: rng.scalar(), color: "#123456")])
        case 12: board.game = RunnerGame(lives: 5 + n)
        case 13: board.clips[0].tracks[0].layerId = "deleted"
        case 14: board.layers[0].width = 1_000_000_000 + Double(n)
        default: board.machine.listeners = [MachineListener(inputId: "invalid")]
        }
        let bytes = try JSONEncoder().encode(Project(boards: [board]))
        #expect(throws: (any Error).self) { try ProjectArchive.decode(bytes) }
    }

    @Test(arguments: ["Pip", "Kite", "Chase", "Dash"])
    func historicalMastersRemainEditable(_ name: String) throws {
        let project = try TestFixture.project(name)
        let board = try #require(project.boards.first)
        switch name {
        case "Pip": #expect(board.layers.count == 97 && board.machine.inputs.contains { $0.name == "Jump" })
        case "Kite":
            #expect(board.layers.contains { $0.mesh != nil } && board.layers.contains { $0.script != nil })
        case "Dash": #expect(board.game?.levels.count == 3)
        default: #expect(board.layers.count == 283 && board.clips[0].duration == 192)
        }
        let json = try JSONEncoder().encode(project)
        #expect(try ProjectArchive.decode(json) == project)
        #expect(try ProjectArchive.decode(ProjectArchive.encode(project)) == project)
    }

    @Test func legacyJSONDefaultsMissingFields() throws {
        let url = try TestFixture.url("Projects/Legacy.hive")
        let original = try ProjectArchive.decode(Data(contentsOf: url))
        let board = try #require(original.boards.first)
        #expect(board.game == nil && board.machine.bindings.isEmpty)
        #expect(board.machine.states.first?.name == "Idle")
        #expect(try ProjectArchive.decode(ProjectArchive.encode(original)) == original)
    }
}

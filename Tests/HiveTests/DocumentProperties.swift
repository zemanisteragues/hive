import Foundation
import Testing

@testable import Hive

struct DocumentProperties {
    enum Profile: String, CaseIterable, Sendable {
        case legacy, interaction, responsive, scripted
    }

    struct Timeline: Sendable, CustomStringConvertible {
        let profile: Profile
        let property: AnimProp
        var description: String { "\(profile.rawValue), \(property.rawValue)" }
    }

    private static let timelines = Profile.allCases.flatMap { profile in
        AnimProp.allCases.map { Timeline(profile: profile, property: $0) }
    }

    private func makeProject(kind: Layer.Kind, timeline: Timeline) -> Project {
        var parent = Layer(id: "parent", name: "Container", type: .group)
        var layer = Layer(
            id: "subject", name: "雲 / ☁️", type: kind, parentId: parent.id,
            x: -0.375, y: 20, rotation: -90, scaleX: -1,
            d: kind == .path ? "M0 0L2 2L5 0Z" : "", text: kind == .text ? "अक्षर\n\"Test\"" : "")
        if kind == .image {
            layer.imageData = Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
        }
        let keys = [
            Keyframe(id: "from", frame: 0, value: 0, easing: .cubic(0.01, -0.25, 0.8, 1.4)),
            Keyframe(id: "hold", frame: 10, value: 0.75, easing: .hold),
            Keyframe(id: "to", frame: 23, value: 0.5, easing: .linear),
        ]
        let track = Track(id: "channel", layerId: layer.id, prop: timeline.property, keys: keys)
        var clip = Clip(id: "move", name: "Move", fps: 24, duration: 23, tracks: [track])
        var graph = createMachine([clip])
        switch timeline.profile {
        case .legacy: break
        case .interaction:
            clip.loop = .once
            let input = MachineInput(id: "value", name: "Value", type: .number, initial: 0.75)
            graph.inputs = [input]
            graph.listeners = [.init(event: .click, layerId: layer.id, inputId: input.id, value: 0.625)]
            graph.bindings = [
                .init(inputId: input.id, layerId: layer.id, prop: timeline.property, multiplier: 0.25)
            ]
        case .responsive:
            parent.layout = LayoutContainer(mode: .grid, crossGap: 2, top: 3, left: 1)
            layer.layoutItem = LayoutItem(
                width: .percent, height: .fill, widthPercent: 75, maxWidth: 172,
                margin: LayoutEdges(top: 4, left: 1.75))
            clip.fps = 240
        case .scripted:
            layer.script = "x = x + sin(time)\ny = y - 0.125"
            layer.gradient = PaintGradient(
                type: .radial,
                stops: [
                    .init(offset: 0, color: "#12345678"), .init(offset: 1, color: "#FFFFFF"),
                ])
            clip.loop = .pingpong
        }
        let board = Artboard(id: "stage", layers: [parent, layer], clips: [clip], machine: graph)
        return Project(name: "🐝 / \(timeline.description)", boards: [board])
    }

    // Some v1 projects predate machine property bindings. Removing the field
    // models a missing key, distinct from a present but empty bindings array.
    private func omitBindings(_ bytes: Data) throws -> Data {
        var document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var boards = try #require(document["boards"] as? [[String: Any]])
        var machine = try #require(boards[0]["machine"] as? [String: Any])
        machine.removeValue(forKey: "bindings")
        boards[0]["machine"] = machine
        document["boards"] = boards
        return try JSONSerialization.data(withJSONObject: document)
    }

    @Test(arguments: Layer.Kind.allCases, timelines)
    func editableAndPackedRoundTrip(kind: Layer.Kind, timeline: Timeline) throws {
        let before = makeProject(kind: kind, timeline: timeline)
        let json = try DocumentStore.encode(before)
        let saved = try ProjectArchive.decode(timeline.profile == .legacy ? omitBindings(json) : json)
        #expect(saved == before)
        let pack = try ProjectArchive.encode(saved)
        let restored = try ProjectArchive.decode(pack)
        #expect(restored == before)
        #expect(try DocumentStore.encode(restored) == json)
        let sampler = PoseSampler()
        let board = restored.boards[0]
        let original = before.boards[0]
        let expected = PoseSampler().pose(original, clip: original.clips[0], frame: 6.5)
        #expect(sampler.pose(board, clip: board.clips[0], frame: 6.5) == expected)
    }

    // Compare the editor's two stacks against a single linear history with a
    // cursor. A branching edit must truncate redo. No-ops must preserve it.
    @MainActor
    @Test(arguments: 0..<512)
    func historyTracksIndependentSnapshots(seed: Int) throws {
        var rng = CaseGenerator(seed)
        let kind = Layer.Kind.allCases[rng.index(Layer.Kind.allCases.count)]
        let project = makeProject(kind: kind, timeline: Self.timelines[rng.index(Self.timelines.count)])
        let editor = Editor(project: project)
        editor.recoveryEnabled = false
        editor.setMode(.design)
        var snapshots = [project], cursor = 0
        for step in 0..<40 {
            var next = snapshots[cursor]
            switch rng.index(10) {
            case 0, 1, 2:
                editor.undo()
                cursor = max(0, cursor - 1)
                next = snapshots[cursor]
            case 3, 4:
                editor.redo()
                cursor = min(snapshots.count - 1, cursor + 1)
                next = snapshots[cursor]
            case 5:
                editor.change { _ in }
            case 6:
                next.name = "Snapshot \(step)"
                editor.change { $0.name = next.name }
            case 7:
                let value = Double(rng.index(100) + 1)
                next.boards[0].layers[1].rotation = value
                editor.beginGesture()
                editor.setProperties(["subject": [.rotation: -value]])
                editor.setProperties(["subject": [.rotation: value]])
                editor.endGesture()
            case 8:
                let value = Double(rng.index(24)) / 24
                next.boards[0].clips[0].tracks[0].keys[1].value = value
                editor.mutateBoard { $0.clips[0].tracks[0].keys[1].value = value }
            default:
                let script = rng.index(2) == 0 ? nil : "x = x + \(step) * time"
                next.boards[0].layers[1].script = script
                editor.updateLayer("subject") { $0.script = script }
            }
            if next != snapshots[cursor] {
                snapshots.removeSubrange((cursor + 1)..<snapshots.count)
                snapshots.append(next)
                cursor += 1
            }
            try #require(editor.project == snapshots[cursor], "Unexpected document after step \(step)")
            #expect(editor.canUndo == (cursor > 0))
            #expect(editor.canRedo == (cursor + 1 < snapshots.count))
        }
        try editor.project.validate()
    }

    @MainActor
    @Test func historyCapAndBranch() {
        let editor = Editor(project: Project())
        editor.recoveryEnabled = false
        for n in 1...96 { editor.change { $0.name = String(n) } }
        for _ in 0..<90 { editor.undo() }
        #expect(editor.project.name == "16")
        #expect(!editor.canUndo && editor.canRedo)
        for _ in 0..<90 { editor.redo() }
        #expect(editor.project.name == "96")
        #expect(editor.canUndo && !editor.canRedo)
        editor.undo()
        editor.change { $0.name = "Fork" }
        editor.redo()
        #expect(!editor.canRedo && editor.project.name == "Fork")
    }
}

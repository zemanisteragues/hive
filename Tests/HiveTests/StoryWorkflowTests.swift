import Foundation
import Testing

@testable import Hive

/// Every story gets private project, recovery and review paths. No system panels or shared pasteboard.
private final class StoryFolder {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "Hive Story \(UUID())", directoryHint: .isDirectory)
    var source: URL { root.appending(path: "Flight.hive") }
    var alternate: URL { root.appending(path: "Flight · local.hive") }
    var recovery: URL { root.appending(path: "Recovery", directoryHint: .isDirectory) }
    let initial = Project(
        name: "Flight",
        boards: [
            Artboard(
                layers: [
                    Layer(id: "kite", name: "Kite", type: .polygon, x: 100, y: 75),
                    Layer(id: "cloud", name: "Cloud", type: .ellipse, x: 240, y: 110),
                ],
                clips: [
                    Clip(id: "rise", name: "Rise", fps: 24, duration: 48),
                    Clip(id: "land", name: "Land", fps: 30, duration: 60),
                ])
        ])

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try DocumentStore.encode(initial).write(to: source, options: .atomic)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @MainActor func editor(opening url: URL? = nil, recover: Bool = false) -> Editor {
        let editor = Editor(project: Project(name: "Blank"), recoveryDirectory: recovery)
        editor.documentPrompts = DocumentPrompts(replace: { _ in .cancel }, saveLocation: { _ in nil })
        editor.recoveryEnabled = recover
        if let url { editor.openDocument(url) }
        return editor
    }

    func read(_ url: URL) throws -> Project {
        try ProjectArchive.decode(Data(contentsOf: url))
    }
}

@MainActor
struct StoryWorkflowTests {
    @Test(
        "Given a drag on a clean file, when Save is chosen during reopen, then the new pose stays editable",
        arguments: [EditorMode.design, .animate])
    func reopenDuringGesture(mode: EditorMode) throws {
        let files = try StoryFolder()
        let editor = files.editor(opening: files.source)
        try #require(editor.project == files.initial)
        editor.setMode(mode)
        editor.scrub(12)
        editor.beginGesture()
        editor.setProperties(["kite": [.x: 180]])
        editor.setProperties(["kite": [.x: 210]])
        let moved = editor.project
        editor.documentPrompts.replace = { _ in .save }
        editor.openDocument(files.source)
        #expect(try files.read(files.source) == moved)
        #expect(editor.scene["kite"]?.x == 210)
        #expect(editor.canUndo && !editor.modified)
        editor.undo()
        #expect(editor.project == files.initial)
        editor.redo()
        #expect(editor.project == moved)
        editor.change { $0.name = "Flight revised" }
        try #require(editor.save())
        #expect(try files.read(files.source) == editor.project)
    }
    @Test("Given a pending drag, when saving before switching files, then only the outgoing file gains keys")
    func switchDuringGesture() throws {
        let files = try StoryFolder()
        let destination = Project(name: "Next scene")
        try DocumentStore.encode(destination).write(to: files.alternate)
        let editor = files.editor(opening: files.source)
        editor.setMode(.animate)
        editor.select(["kite"])
        editor.scrub(24)
        editor.beginGesture()
        editor.nudge(35, 10)
        editor.documentPrompts.replace = { _ in .save }
        editor.openDocument(files.alternate)

        let player = try HivePlayer(data: Data(contentsOf: files.source), animation: "Rise")
        #expect(player.seek(to: 1))
        #expect(player.scene["kite"]?.x == 135 && player.scene["kite"]?.y == 85)
        #expect(editor.project == destination)
        #expect(editor.fileURL == files.alternate.resolvingSymlinksInPath())
        #expect(!editor.canUndo && !editor.canRedo && !editor.modified)
        #expect(try files.read(files.alternate) == destination)
    }

    @Test(
        "Given a changed project with redo available, when New is cancelled, then redo restores the last edit",
        arguments: [false, true])
    func cancelNew(atSavePanel: Bool) throws {
        let files = try StoryFolder()
        let editor = files.editor()
        editor.addBoard()
        editor.insert([Layer(name: "Title", type: .text, text: "Clouds")])
        let withTitle = editor.project
        editor.undo()
        try #require(editor.canRedo && editor.modified)
        editor.documentPrompts.replace = { _ in atSavePanel ? .save : .cancel }
        editor.newDocument()
        #expect(editor.canRedo && editor.canUndo)
        editor.redo()
        #expect(editor.project == withTitle)
        editor.documentPrompts.saveLocation = { [destination = files.alternate] _ in destination }
        try #require(editor.save())
        #expect(try files.read(files.alternate) == withTitle)
    }

    enum Incoming: CaseIterable {
        case packed, packedWithProjectExtension, jsonWithPackExtension
    }

    @Test(
        "Given a shared compact project, when saving and revising a copy, then its source remains byte-identical",
        arguments: Incoming.allCases)
    func independentCopy(format: Incoming) throws {
        let files = try StoryFolder()
        let input = files.root.appending(
            path: format == .packedWithProjectExtension ? "Input.hive" : "Input.HIVEPACK")
        let bytes =
            try format == .jsonWithPackExtension
            ? DocumentStore.encode(files.initial) : ProjectArchive.encode(files.initial)
        try bytes.write(to: input)
        let editor = files.editor(opening: input)
        try #require(editor.project == files.initial && editor.fileURL == nil)
        editor.setMode(.animate)
        editor.setClip("land")
        editor.scrub(30)
        editor.setProperties(["kite": [.rotation: 90]])
        let keyed = editor.project
        editor.documentPrompts.saveLocation = { [destination = files.alternate] _ in destination }
        try #require(editor.save())
        editor.undo()
        try #require(editor.save())
        #expect(try files.read(files.alternate) == files.initial)
        editor.redo()
        try #require(editor.save())

        let copy = files.editor(opening: files.alternate)
        #expect(copy.project == keyed && !copy.canUndo && !copy.canRedo)
        let player = try HivePlayer(data: Data(contentsOf: files.alternate), animation: "Land")
        #expect(player.seek(to: 1) && player.scene["kite"]?.rotation == 90)
        #expect(try Data(contentsOf: input) == bytes)
    }

    @Test("Given animation on two timelines, when duplicating and saving, then each copy has independent keys")
    func duplicateAcrossTimelines() throws {
        let files = try StoryFolder()
        let editor = files.editor(opening: files.source)
        editor.setMode(.animate)
        editor.select(["kite"])
        for clip in editor.board.clips {
            editor.setClip(clip.id)
            editor.scrub(Double(clip.fps))
            editor.setProperties(["kite": [.x: 300, .rotation: 45]])
        }
        let authored = editor.project
        editor.duplicateLayers()
        let copy = try #require(editor.selected?.id)
        try #require(copy != "kite")
        let duplicated = editor.project
        editor.undo()
        #expect(editor.project == authored)
        editor.redo()
        #expect(editor.project == duplicated)
        editor.setProperties([copy: [.rotation: 120]])
        try #require(editor.save())

        let saved = files.editor(opening: files.source)
        for clip in saved.board.clips {
            let pose = saved.poseLayers(clip, frame: Double(clip.fps))
            let original = try #require(pose.first { $0.id == "kite" })
            let duplicate = try #require(pose.first { $0.id == copy })
            #expect(duplicate.x == original.x + 18)
            #expect(original.rotation == 45)
            #expect(duplicate.rotation == (clip.id == "land" ? 120 : 45))
            let keys = clip.tracks.flatMap(\.keys).map(\.id)
            #expect(keys.count == 8 && Set(keys).count == keys.count)
        }
    }

    @Test(
        "Given a click interaction, when undoing a saved deletion, then preview and playback agree again",
        arguments: [false, true])
    func restoreInteraction(removeTimeline: Bool) throws {
        let files = try StoryFolder()
        let editor = files.editor(opening: files.source)
        editor.mutateBoard { $0.machine = sampleMachine($0.clips, "kite") }
        let interactive = editor.project
        if removeTimeline {
            editor.mutateBoard { $0.clips.removeLast() }
            #expect(editor.board.machine.transitions.isEmpty)
        } else {
            editor.select(["kite"])
            editor.deleteLayers()
            #expect(editor.board.machine.listeners.isEmpty)
        }
        let reduced = editor.project
        try #require(editor.save())
        editor.undo()
        #expect(editor.project == interactive)
        editor.previewScene()
        editor.send(.click, ["kite"])
        editor.tick(0.01)
        #expect(editor.player?.stateId == editor.board.machine.states.last?.id)
        editor.redo()
        #expect(!editor.machineActive && editor.project == reduced)
        #expect(try files.read(files.source) == reduced)
        editor.undo()
        try #require(editor.save())
        let player = try HivePlayer(data: Data(contentsOf: files.source))
        try #require(player.fire("Wave"))
        player.advance(seconds: 0.01)
        #expect(player.stateName == "Land")
    }

    @Test("Given a valid draft, when a later snapshot fails validation, then recovery opens the last good pose")
    func recoverLastGoodPose() async throws {
        let files = try StoryFolder()
        let editor = files.editor(opening: files.source, recover: true)
        editor.setMode(.animate)
        editor.scrub(12)
        editor.setProperties(["kite": [.x: 260]])
        let checkpoint = editor.project
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let draft = try #require(editor.draftURL)
        try #require(try files.read(draft) == checkpoint)
        editor.mutateBoard { $0.width = 0 }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value

        let rescue = files.editor(opening: draft)
        #expect(rescue.project == checkpoint && rescue.fileURL == nil && rescue.modified)
        rescue.scrub(12)
        #expect(rescue.scene["kite"]?.x == 260)
        rescue.documentPrompts.saveLocation = { [destination = files.alternate] _ in destination }
        try #require(rescue.save())
        #expect(try files.read(files.alternate) == checkpoint)
        #expect(try files.read(draft) == checkpoint)
        #expect(try files.read(files.source) == files.initial)
    }

    @Test("Given a saved animation, when undo immediately starts a new draft, then cleanup keeps the newer draft")
    func undoAfterSave() async throws {
        let files = try StoryFolder()
        let editor = files.editor(opening: files.source, recover: true)
        editor.setMode(.animate)
        editor.scrub(18)
        editor.setProperties(["cloud": [.opacity: 0.25]])
        let animated = editor.project
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let retired = try #require(editor.draftURL)
        try #require(editor.save())
        let cleanup = try #require(editor.recovery)
        editor.undo()
        let active = try #require(editor.draftURL)
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        await cleanup.value
        #expect(retired != active)
        #expect(!FileManager.default.fileExists(atPath: retired.path))
        #expect(try files.read(active) == files.initial)
        #expect(try files.read(files.source) == animated)
        editor.redo()
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        #expect(try files.read(active) == animated)
    }

    @Test("Given two timeline authors, when one publishes late, then both animations play in the merged file")
    func mergeTimelines() throws {
        let files = try StoryFolder()
        let store = ReviewStore(in: files.root)
        let start = try store.create(project: files.initial, author: "A")
        let base = try #require(start.log.revisions.last?.id)
        let first = files.editor(opening: files.source)
        let second = files.editor(opening: files.source)
        first.setMode(.animate)
        first.scrub(24)
        first.setProperties(["kite": [.y: 25]])
        second.setMode(.animate)
        second.setClip("land")
        second.scrub(30)
        second.setProperties(["kite": [.y: 350]])
        let head = try store.publish(
            first.project, review: start.log.id, base: base, author: "A", message: "Lift")
        let merged = try store.publish(
            second.project, review: start.log.id, base: base, author: "B", message: "Descend")
        #expect(merged.log.revisions.count == 3)
        #expect(try store.project(head.log.revisions[1].id) == first.project)
        let bytes = try DocumentStore.encode(store.join().project)
        let rise = try HivePlayer(data: bytes, animation: "Rise")
        let land = try HivePlayer(data: bytes, animation: "Land")
        #expect(rise.seek(to: 1) && rise.scene["kite"]?.y == 25)
        #expect(land.seek(to: 1) && land.scene["kite"]?.y == 350)
        let replay = try store.publish(
            second.project, review: start.log.id, base: base, author: "B", message: "Retry")
        #expect(replay.log == merged.log && replay.project == merged.project)
    }

    @Test(
        "Given a stale keyed edit, when the target changes remotely, then an independent copy preserves the work",
        arguments: [false, true])
    func rescueConflictedKeys(deleted: Bool) throws {
        let files = try StoryFolder()
        let store = ReviewStore(in: files.root)
        let start = try store.create(project: files.initial, author: "A")
        let base = try #require(start.log.revisions.last?.id)
        let remote = files.editor(opening: files.source)
        let local = files.editor(opening: files.source)
        local.setMode(.animate)
        local.scrub(24)
        local.setProperties(["kite": [.rotation: 45]])
        if deleted {
            remote.select(["kite"])
            remote.deleteLayers()
        } else {
            remote.mutateBoard { $0.clips[0].duration = 12 }
        }
        let published = try store.publish(
            remote.project, review: start.log.id, base: base, author: "A", message: "Change target")
        #expect(throws: (any Error).self) {
            try store.publish(local.project, review: start.log.id, base: base, author: "B", message: "Rotate")
        }
        #expect(try store.read() == published.log)
        #expect(try store.join().project == remote.project)
        local.documentPrompts.saveLocation = { [destination = files.alternate] _ in destination }
        try #require(local.save(asCopy: true))
        let copy = files.editor(opening: files.alternate)
        copy.scrub(24)
        #expect(copy.scene["kite"]?.rotation == 45)
        #expect(try files.read(files.source) == files.initial)
    }
}

import AppKit
import Foundation
import Testing

@testable import Hive

/// One folder per scenario. Never touch the logged-in user's recovery files.
private final class DocumentSandbox {
    let root = FileManager.default.temporaryDirectory.appending(
        path: UUID().uuidString, directoryHint: .isDirectory)
    var document: URL { root.appending(path: "Scene.hive") }
    var recovery: URL { root.appending(path: "Recovery", directoryHint: .isDirectory) }
    let initial = Project(name: "Before")

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try DocumentStore.encode(initial).write(to: document, options: .atomic)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @MainActor func editor(recover: Bool = false) -> Editor {
        let editor = Editor(project: initial, recoveryDirectory: recovery)
        editor.recoveryEnabled = recover
        editor.documentPrompts = DocumentPrompts(replace: { _ in .cancel }, saveLocation: { _ in nil })
        return editor
    }

    func read(_ url: URL) throws -> Project {
        try ProjectArchive.decode(Data(contentsOf: url))
    }
}

@MainActor
struct DocumentLifecycleTests {
    @Test(
        "Given a dirty file, when reopening and saving, the following save keeps both changes",
        arguments: [false, true])
    func saveOnReopen(alias: Bool) throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.openDocument(files.document)
        editor.change { $0.name = "After" }
        let target = alias ? files.root.appending(path: "Shortcut.hive") : files.document
        if alias { try FileManager.default.createSymbolicLink(at: target, withDestinationURL: files.document) }
        editor.documentPrompts.replace = { _ in .save }
        editor.openDocument(target)
        #expect(editor.project.name == "After")
        #expect(editor.canUndo && !editor.modified)
        #expect(try files.read(files.document) == editor.project)
        editor.mutateBoard { $0.width = 512 }
        try #require(editor.save())
        let saved = try files.read(files.document)
        #expect(saved.name == "After" && saved.boards[0].width == 512)
    }

    @Test("Given an unnamed project, saving into the incoming file must not install stale bytes")
    func saveAsIncomingFile() throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.change { $0.name = "Unsaved" }
        editor.documentPrompts = DocumentPrompts(replace: { _ in .save }, saveLocation: { _ in files.document })
        editor.openDocument(files.document)
        #expect(editor.project.name == "Unsaved")
        #expect(editor.canUndo && !editor.modified)
        #expect(try files.read(files.document) == editor.project)
    }

    @Test("Saving before opening a different file still opens the requested project")
    func saveAndSwitch() throws {
        let files = try DocumentSandbox()
        let other = files.root.appending(path: "Other.hive")
        let editor = files.editor()
        editor.change { $0.name = "Other" }
        editor.documentPrompts = DocumentPrompts(replace: { _ in .save }, saveLocation: { _ in other })
        editor.openDocument(files.document)
        #expect(try files.read(other).name == "Other")
        #expect(editor.project == files.initial)
        #expect(!editor.modified && !editor.canUndo)
        #expect(editor.fileURL == files.document.resolvingSymlinksInPath())
    }

    @Test("Cancelling either prompt preserves unsaved changes and Undo", arguments: [false, true])
    func cancelOpen(atSavePanel: Bool) throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.change { $0.name = "Unsaved" }
        editor.documentPrompts.replace = { _ in atSavePanel ? .save : .cancel }
        editor.openDocument(files.document)
        #expect(editor.project.name == "Unsaved" && editor.modified && editor.canUndo)
        #expect(editor.fileURL == nil)
        #expect(try files.read(files.document) == files.initial)
    }

    @Test("When a user explicitly discards, reopen the current version from disk")
    func discardOnReopen() throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.openDocument(files.document)
        editor.change { $0.name = "Discarded" }
        editor.documentPrompts.replace = { _ in .discard }
        editor.openDocument(files.document)
        #expect(editor.project == files.initial)
        #expect(!editor.modified && !editor.canUndo)
    }

    @Test(
        "An invalid destination or failed validation leaves the original file and local work intact",
        arguments: [false, true])
    func failedSave(invalidModel: Bool) throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.change { $0.name = "Unsaved" }
        if invalidModel { editor.mutateBoard { $0.height = 0 } }
        let destination = invalidModel ? files.document : files.root.appending(path: "Missing/Nowhere.hive")
        editor.documentPrompts = DocumentPrompts(replace: { _ in .save }, saveLocation: { _ in destination })
        editor.openDocument(files.document)
        #expect(editor.problem != nil)
        #expect(editor.project.name == "Unsaved" && editor.modified && editor.canUndo)
        #expect(try files.read(files.document) == files.initial)
    }

    @Test("Opening malformed input never requests discard or resets editor history")
    func invalidIncomingFile() throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.change { $0.name = "Keep" }
        editor.documentPrompts.replace = { _ in
            Issue.record("A broken input should not prompt for discard")
            return .discard
        }
        try Data("bad".utf8).write(to: files.document)
        editor.openDocument(files.document)
        #expect(editor.problem != nil)
        #expect(editor.modified && editor.canUndo && editor.project.name == "Keep")
    }

    @Test("Given another writer, ordinary Save and Save As via an alias refuse to clobber its revision")
    func twoEditors() throws {
        let files = try DocumentSandbox()
        let a = files.editor(), b = files.editor()
        a.openDocument(files.document)
        b.openDocument(files.document)
        a.change { $0.name = "Editor A" }
        b.change { $0.name = "Editor B" }
        try #require(a.save())
        #expect(!b.save())
        #expect(b.problem?.contains("Save As") == true && b.modified && b.canUndo)
        let alias = files.root.appending(path: "Alias.hive")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: files.document)
        b.documentPrompts.saveLocation = { _ in alias }
        #expect(!b.save(asCopy: true))
        let copy = files.root.appending(path: "Local.hive")
        b.documentPrompts.saveLocation = { _ in copy }
        try #require(b.save(asCopy: true))
        b.mutateBoard { $0.height = 100 }
        try #require(b.save())
        #expect(try files.read(files.document) == a.project)
        #expect(try files.read(copy) == b.project)
    }

    @Test(
        "A deletion or equal-length edit with preserved modification time is still detected",
        arguments: [false, true])
    func externalChanges(deleted: Bool) throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.openDocument(files.document)
        editor.change { $0.name = "Unsaved" }
        if deleted {
            try FileManager.default.removeItem(at: files.document)
        } else {
            let date = try #require(
                files.document.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            var changed = files.initial
            changed.name = "Edited"
            try DocumentStore.encode(changed).write(to: files.document)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: files.document.path)
        }
        #expect(!editor.save())
        #expect(editor.modified && editor.project.name == "Unsaved")
        if deleted {
            #expect(!FileManager.default.fileExists(atPath: files.document.path))
        } else {
            #expect(try files.read(files.document).name == "Edited")
        }
    }

    @Test("When independent writers race, exactly one may save against the original revision")
    func concurrentWriters() async throws {
        let files = try DocumentSandbox()
        let destination = files.document
        let baseline = DocumentStore.Revision(try Data(contentsOf: destination))
        let winners = try await withThrowingTaskGroup(of: String?.self) { group in
            for index in 0..<8 {
                group.addTask {
                    let project = Project(name: "Writer \(index)")
                    do {
                        _ = try DocumentStore.write(project, to: destination, matching: baseline)
                        return project.name
                    } catch DocumentStore.Issue.changed { return nil }
                }
            }
            var names: [String] = []
            for try await name in group {
                if let name { names.append(name) }
            }
            return names
        }
        #expect(winners == [try files.read(destination).name])
    }

    @Test("A burst of edits cancels older snapshots and recovers the newest complete model")
    func latestDraft() async throws {
        let files = try DocumentSandbox()
        let editor = files.editor(recover: true)
        let name = String(repeating: "🐝/Tile:\n", count: 50)
        editor.change { $0.name = name }
        let draft = try #require(editor.draftURL)
        let pending = try #require(editor.recovery)
        for n in 0..<16 { editor.mutateBoard { $0.width = Double(n + 1) } }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        await pending.value
        #expect(pending.isCancelled)
        #expect(draft.deletingLastPathComponent() == files.recovery)
        #expect(try files.read(draft) == editor.project)
        editor.undo()
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        #expect(try files.read(draft).boards[0].width == 15)
    }

    @Test("Two interrupted sessions with the same project title each retain a recoverable copy")
    func independentDrafts() async throws {
        let files = try DocumentSandbox()
        let a = files.editor(recover: true), b = files.editor(recover: true)
        a.mutateBoard { $0.width = 480 }
        b.mutateBoard { $0.width = 640 }
        a.scheduleRecovery(after: .zero)
        b.scheduleRecovery(after: .zero)
        await a.recovery?.value
        await b.recovery?.value
        let first = try #require(a.draftURL)
        let second = try #require(b.draftURL)
        #expect(first != second)
        let restored = files.editor()
        restored.openDocument(first)
        #expect(restored.project == a.project && restored.fileURL == nil && restored.modified)
        restored.documentPrompts.saveLocation = { _ in first }
        #expect(!restored.save())
        a.documentPrompts.saveLocation = { _ in files.document }
        try #require(a.save())
        await a.recovery?.value
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try files.read(second) == b.project)
    }

    @Test("Opening a legacy recovery file makes an unsaved copy")
    func legacyDraft() throws {
        let files = try DocumentSandbox()
        try FileManager.default.createDirectory(at: files.recovery, withIntermediateDirectories: true)
        let url = files.recovery.appending(path: "Draft.hive")
        try FileManager.default.copyItem(at: files.document, to: url)
        let editor = files.editor()
        editor.openDocument(url)
        #expect(editor.project == files.initial && editor.fileURL == nil && editor.modified)
        #expect(!editor.save())
        #expect(try files.read(url) == files.initial)
    }

    @Test("A failed explicit save preserves the last good draft, and discard retires it")
    func recoveryOnFailure() async throws {
        let files = try DocumentSandbox()
        let editor = files.editor(recover: true)
        editor.change { $0.name = "Recover" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let draft = try #require(editor.draftURL)
        editor.documentPrompts.saveLocation = { _ in files.root }
        #expect(!editor.save())
        #expect(try files.read(draft) == editor.project)
        editor.documentPrompts.replace = { _ in .discard }
        editor.newDocument()
        await editor.recovery?.value
        #expect(!FileManager.default.fileExists(atPath: draft.path))
        #expect(editor.draftURL == nil)
    }

    @Test("Quit during a drag prompts for unsaved work, and Cancel preserves the edit and undo")
    func quitDuringGesture() throws {
        let files = try DocumentSandbox()
        let editor = files.editor()
        editor.beginGesture()
        editor.mutateBoard { $0.width = 431 }
        let reply = editor.terminationReply { Issue.record("A cancelled quit must not resume.") }
        #expect(reply == .terminateCancel)
        #expect(editor.modified && editor.canUndo && editor.board.width == 431)
        editor.undo()
        #expect(editor.project == files.initial)
    }

    @Test("A failed Save during Quit retains the last completed recovery file")
    func failedQuit() async throws {
        let files = try DocumentSandbox()
        let editor = files.editor(recover: true)
        editor.change { $0.name = "Keep this" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let draft = try #require(editor.draftURL)
        editor.documentPrompts = DocumentPrompts(replace: { _ in .save }, saveLocation: { _ in files.root })
        let reply = editor.terminationReply { Issue.record("A failed save must not resume quitting.") }
        #expect(reply == .terminateCancel)
        #expect(editor.modified && editor.canUndo && editor.problem != nil)
        #expect(try files.read(draft) == editor.project)
    }

    @Test(
        "Quit finishes removal of saved or discarded drafts, including the previous session",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func quitAfterDraftCleanup(save: Bool) async throws {
        let files = try DocumentSandbox()
        let editor = files.editor(recover: true)
        editor.documentPrompts.replace = { _ in .discard }
        editor.change { $0.name = "First" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let first = try #require(editor.draftURL)
        try #require(try files.read(first) == editor.project)
        editor.newDocument()
        editor.change { $0.name = "Second" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        let second = try #require(editor.draftURL)
        try #require(try files.read(second) == editor.project)
        editor.documentPrompts = DocumentPrompts(
            replace: { _ in save ? .save : .discard }, saveLocation: { _ in files.document })
        let (responses, continuation) = AsyncStream<Bool>.makeStream()
        let reply = editor.terminationReply {
            let draftsGone = [first, second].allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }
            continuation.yield(draftsGone)
            continuation.finish()
        }
        try #require(reply == .terminateLater)
        var iterator = responses.makeAsyncIterator()
        #expect(await iterator.next() == true)
        #expect(try files.read(files.document) == (save ? editor.project : files.initial))
    }

    @Test("An unwritable recovery location surfaces a warning without discarding changes")
    func unavailableRecoveryFolder() async throws {
        let files = try DocumentSandbox()
        let bytes = Data("existing file".utf8)
        try bytes.write(to: files.recovery)
        let editor = files.editor(recover: true)
        editor.change { $0.name = "Pending" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        #expect(editor.notice == "Could not write recovery file")
        #expect(editor.canUndo && editor.modified)
        #expect(try Data(contentsOf: files.recovery) == bytes)
    }

    @Test("Image dimensions are checked before decoding, including integer overflow boundaries")
    func bitmapBudget() throws {
        let maximum = BitmapInput.maximumPixels
        try BitmapInput.validate(width: 8192, height: 8192)
        try BitmapInput.validate(width: maximum, height: 1)
        for (width, height) in [(8192, 8193), (1, maximum + 1), (Int.max, Int.max)] {
            #expect(throws: BitmapInput.TooLarge.self) { try BitmapInput.validate(width: width, height: height) }
        }
        #expect(throws: CocoaError.self) { try BitmapInput.validate(width: 1, height: 0) }
        #expect(throws: CocoaError.self) { try BitmapInput.validate(width: -1, height: 1) }
    }

    @Test(
        "An oversized input is rejected before decoding or editing the current document",
        arguments: ["hive", "hivepack", "riv", "svg", "png"])
    func fileBudget(ext: String) throws {
        let files = try DocumentSandbox()
        let url = files.root.appending(path: "Large." + ext)
        let limit =
            switch ext {
            case "riv", "svg": 32 * 1024 * 1024
            case "png": BitmapInput.maximumBytes
            default: ProjectArchive.maximumFileSize
            }
        // Create a sparse file, so none of these cases allocates its declared size.
        try Data().write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(limit) + 1)
        try handle.close()
        let editor = files.editor()
        editor.change { $0.name = "Keep" }
        editor.importFile(url)
        #expect(editor.problem?.contains("\(limit / 1_048_576) MiB") == true)
        #expect(editor.project.name == "Keep" && editor.modified && editor.canUndo)
    }
}

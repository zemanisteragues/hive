import AppKit
import Darwin
import Foundation

@testable import Hive

/// Run destructive fault injection only in child processes against synthetic files.
@main @MainActor
private struct CheckStorage {
    @MainActor private final class QuitDelegate: NSObject, NSApplicationDelegate {
        let editor: Editor
        init(_ editor: Editor) { self.editor = editor }

        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            editor.terminationReply { sender.reply(toApplicationShouldTerminate: true) }
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message) }
    }

    private static let files = FileManager.default
    let root: URL
    var review: ReviewStore { ReviewStore(in: root) }
    var scene: URL { root.appending(path: "Scene.hive") }
    var drafts: URL { root.appending(path: "Recovery") }
    var archive: URL { root.appending(path: "Saved.hive") }

    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            if args.count == 3 && args[0] == "--worker" {
                alarm(45)
                try await CheckStorage(root: URL(fileURLWithPath: args[2])).work(args[1])
                return
            }
            let mount = args.count == 2 && args[0] == "--mount"
            try check(args.isEmpty || mount, "Expected --mount followed by a mounted test directory.")
            let parent = mount ? URL(fileURLWithPath: args[1]) : files.temporaryDirectory
            if mount {
                let info = try parent.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey])
                try check(
                    info.isDirectory == true && info.volumeIsLocal == false,
                    "Expected an existing directory on a network volume. Local tests omit --mount.")
            }
            let root = parent.appending(path: "Hive-Storage-\(UUID().uuidString)", directoryHint: .isDirectory)
            try files.createDirectory(at: root, withIntermediateDirectories: false)
            let suite = CheckStorage(root: root)
            do {
                if !mount { try suite.checkRecovery() }
                try suite.checkDocument()
                try suite.checkReview(injectFailure: !mount)
            } catch {
                try? files.removeItem(at: root)
                throw error
            }
            try files.removeItem(at: root)
            print(mount ? "Network volume checks passed from this Mac." : "Local storage checks passed.")
        } catch {
            FileHandle.standardError.write(Data("Storage check failed. \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    func run(_ task: String, signal: Int32? = nil) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--worker", task, root.path]
        try child.run()
        child.waitUntilExit()
        try Self.check(
            child.terminationReason == (signal == nil ? .exit : .uncaughtSignal)
                && child.terminationStatus == (signal ?? 0),
            "\(task) exited with status \(child.terminationStatus) (expected \(signal ?? 0)).")
    }

    // Cause a partial write followed by SIGXFSZ. This limit affects this process
    // alone and does not require filling the user's disk or changing any volume.
    func limitWrites(interrupt: Bool = true) throws {
        signal(SIGXFSZ, interrupt ? SIG_DFL : SIG_IGN)
        var limit = rlimit(rlim_cur: 1024, rlim_max: 1024)
        try Self.check(setrlimit(RLIMIT_FSIZE, &limit) == 0, "Unable to set the worker file size limit.")
    }

    func work(_ task: String) async throws {
        let editor = Editor(project: Project(), recoveryDirectory: drafts)
        editor.documentPrompts = DocumentPrompts(replace: { _ in .cancel }, saveLocation: { _ in archive })
        switch task {
        case "quit":
            try quitWithDraft(editor)
        case "peer-save":
            editor.recoveryEnabled = false
            editor.openDocument(scene)
            try Self.check(editor.fileURL != nil, "The second process could not open the project.")
            editor.change { $0.name = "Peer" }
            try Self.check(editor.save(), "The second process could not update the project.")
        case "crash", "interrupt-draft", "interrupt-save", "failed-save":
            editor.openDocument(scene)
            try Self.check(editor.fileURL != nil, "The worker could not open the initial file.")
            editor.change { $0.name = "Completed edit" }
            await editor.recovery?.value
            guard let draft = editor.draftURL else { throw Failure("No draft was scheduled.") }
            try Self.check(
                try ProjectArchive.decode(Data(contentsOf: draft)) == editor.project, "Draft was incomplete.")
            editor.change { $0.name = String(repeating: "A", count: 65_536) }
            if task == "crash" {
                // Simulate abrupt termination with another edit pending in the debounce window.
                kill(getpid(), SIGKILL)
                throw Failure("Could not interrupt the worker.")
            }
            try limitWrites(interrupt: task != "failed-save")
            if task == "interrupt-draft" {
                editor.scheduleRecovery(after: .zero)
                await editor.recovery?.value
            } else {
                let saved = editor.save()
                try Self.check(
                    !saved && editor.modified && editor.canUndo && editor.problem != nil,
                    "A failed save cleared the unsaved edit or undo history.")
            }
        case "restart":
            let candidates = try Self.files.contentsOfDirectory(at: drafts, includingPropertiesForKeys: nil)
                .filter(editor.recoveryStore.isDraft)
            try Self.check(candidates.count == 1, "Expected a single recoverable draft.")
            editor.openDocument(candidates[0])
            try Self.check(editor.fileURL == nil && editor.modified, "Recovery must open an unsaved copy.")
            try Self.check(editor.save(), "The fresh process could not save the restored project.")
        case "busy", "interrupt-publication", "publish":
            let start = try review.join()
            var project = start.project
            project.name = "Published"
            // A large message makes the manifest exceed 1 KiB only after the
            // compact revision has been written under the directory lock.
            let interrupt = task == "interrupt-publication"
            let message = interrupt ? String(repeating: "🐝", count: 280) : "Rename"
            if interrupt { try limitWrites() }
            do {
                _ = try review.publish(
                    project, review: start.log.id, base: start.log.revisions[0].id,
                    author: "Peer", message: message)
                try Self.check(task != "busy", "The peer ignored the other process's directory lock.")
            } catch ReviewIssue.busy where task == "busy" {}
        default: throw Failure("Unknown storage worker.")
        }
    }

    // Enter AppKit's real shutdown loop with no visible UI. A synchronous
    // terminateNow would exit before the queued draft removal runs.
    func quitWithDraft(_ editor: Editor) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let delegate = QuitDelegate(editor)
        app.delegate = delegate
        editor.documentPrompts.replace = { _ in .discard }
        editor.change { $0.name = "Discard on Quit" }
        editor.scheduleRecovery(after: .zero)
        Task {
            await editor.recovery?.value
            guard let url = editor.draftURL, Self.files.fileExists(atPath: url.path) else { exit(1) }
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        }
        withExtendedLifetime(delegate) { app.run() }
        throw Failure("The application returned from its event loop without quitting.")
    }

    func checkRecovery() throws {
        let initial = Project(name: "Original")
        let original = try DocumentStore.encode(initial)
        var expected = initial
        expected.name = "Completed edit"
        try original.write(to: scene, options: .atomic)
        for (task, signal) in [
            ("crash", SIGKILL), ("interrupt-draft", SIGXFSZ), ("interrupt-save", SIGXFSZ), ("failed-save", nil),
        ] {
            try run(task, signal: signal)
            try run("restart")
            try Self.check(try Data(contentsOf: scene) == original, "\(task) changed the original project.")
            try Self.check(
                try ProjectArchive.decode(Data(contentsOf: archive)) == expected,
                "\(task) did not restore the last completed edit.")
            print("Passed \(task) followed by recovery and Save As in a fresh process.")
            try Self.files.removeItem(at: drafts)
            try Self.files.removeItem(at: archive)
        }
        try run("quit")
        let remaining = try Self.files.contentsOfDirectory(atPath: drafts.path)
        try Self.check(remaining.isEmpty, "Quit left the discarded draft on disk.")
        print("Passed AppKit shutdown after Discard.")
    }

    func checkDocument() throws {
        let initial = Project(name: "Original")
        try DocumentStore.encode(initial).write(to: scene, options: .atomic)
        let editor = Editor(project: Project(), recoveryDirectory: drafts)
        editor.recoveryEnabled = false
        editor.openDocument(scene)
        try Self.check(editor.project == initial && editor.fileURL != nil, "The initial project could not open.")
        editor.change { $0.name = "Local" }
        try run("peer-save")
        try Self.check(!editor.save() && editor.modified && editor.canUndo, "A stale save was not rejected.")
        try Self.check(
            try ProjectArchive.decode(Data(contentsOf: scene)).name == "Peer", "The peer edit was lost.")
        print("Passed two-process file conflict detection.")
    }

    func checkReview(injectFailure: Bool) throws {
        let initial = try review.create(project: Project(name: "Original"), author: "Local")
        let base = initial.log.revisions[0].id
        do {
            let descriptor = open(review.folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            try Self.check(descriptor >= 0, "Could not open the shared directory.")
            defer { close(descriptor) }
            try Self.check(flock(descriptor, LOCK_EX | LOCK_NB) == 0, "Directory locks are unavailable.")
            try run("busy")
        }
        if injectFailure {
            try run("interrupt-publication", signal: SIGXFSZ)
            let packs = try Self.files.contentsOfDirectory(at: review.folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "hivepack" }
            try Self.check(packs.count == 2, "The interruption did not reach the manifest write.")
            let names = try packs.map { try ProjectArchive.decode(Data(contentsOf: $0)).name }
            try Self.check(Set(names) == ["Original", "Published"], "The immutable packs are incomplete.")
            print("Passed interrupted review manifest replacement.")
        }
        try Self.check(try review.join().log == initial.log, "An interrupted publication changed the manifest.")
        try run("publish")
        var local = initial.project
        local.boards[0].width = 732
        let merged = try review.publish(
            local, review: initial.log.id, base: base, author: "Local", message: "Width")
        local.name = "Published"
        try Self.check(merged.project == local && merged.log.revisions.count == 3, "Stale merge lost an edit.")
        try Self.check(try review.project(base) == initial.project, "Publishing changed an earlier revision.")
        print("Passed competing processes, retry, stale merge and immutable history.")

        // Simulate an unavailable path and a different review appearing there.
        let offline = root.appending(path: "Offline")
        try Self.files.moveItem(at: review.folder, to: offline)
        for replaced in [false, true] {
            if replaced { _ = try review.create(project: Project(), author: "Other") }
            do {
                _ = try review.publish(
                    local, review: initial.log.id, base: base, author: "Local", message: "Retry")
                throw Failure("A missing or replaced review accepted a stale publication.")
            } catch ReviewIssue.invalid {}
        }
        try Self.files.moveItem(at: review.folder, to: root.appending(path: "Other"))
        try Self.files.moveItem(at: offline, to: review.folder)
        let restored = try review.join()
        try Self.check(
            restored.log == merged.log && restored.project == local,
            "The restored directory lost its history or latest project.")
        print("Passed unavailable folder, replaced review and restoration.")
    }
}

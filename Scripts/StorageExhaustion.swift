import Darwin
import Foundation

@testable import Hive

/// Only run on a disposable disk image created by check-exhaustion.sh.
@main @MainActor
struct StorageExhaustion {
    struct Failure: Error { let message: String }
    static func verify(_ result: Bool, _ message: String) throws {
        if !result { throw Failure(message: message) }
    }

    static func exhaust(_ file: URL) throws {
        let fd = open(file.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        try verify(fd >= 0, "Cannot open disposable filler")
        defer { close(fd) }
        let block = [UInt8](repeating: 23, count: 65_536)
        var total = 0
        while total < 128 * 1024 * 1024 {
            let n = block.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if n < 0 && errno == ENOSPC {
                print("Confirmed ENOSPC in isolated image after writing \(total) bytes")
                return
            }
            try verify(n > 0, "Unexpected filler write error")
            total += n
        }
        throw Failure(message: "Volume did not reach ENOSPC inside the test limit")
    }

    static func test() async throws {
        try verify(CommandLine.arguments.count == 3, "Use the accompanying script")
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let metadata = try root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeNameKey, .isVolumeKey])
        guard metadata.isVolume == true, metadata.volumeName == CommandLine.arguments[2],
            let size = metadata.volumeTotalCapacity, size > 0, size <= 128 * 1024 * 1024
        else { throw Failure(message: "Expected a disposable volume no larger than 128 MiB") }
        let scene = root.appending(path: "Scene.hive")
        let original = try DocumentStore.encode(Project(name: "Original"))
        try original.write(to: scene, options: .withoutOverwriting)
        let editor = Editor(project: Project(), recoveryDirectory: root.appending(path: "Recovery"))
        editor.openDocument(scene)
        try verify(editor.fileURL != nil, "Could not load initial file")
        editor.change { $0.name = "Completed edit" }
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        guard let draft = editor.draftURL else { throw Failure(message: "No draft") }
        let snapshot = try Data(contentsOf: draft)
        try verify(try ProjectArchive.decode(snapshot) == editor.project, "Invalid initial draft")
        let filler = root.appending(path: "filler")
        try exhaust(filler)
        editor.change { $0.name = String(repeating: "B", count: 262_144) }
        let pending = editor.project
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        try verify(editor.notice == "Could not write recovery file", "Failed autosave was not reported")
        try verify(!editor.save() && editor.problem != nil, "Failed file save was not reported")
        print("Observed editor error: \(editor.problem ?? "")")
        try verify(editor.modified && editor.canUndo && editor.project == pending, "Lost unsaved edits")
        try verify(try Data(contentsOf: scene) == original, "Original changed")
        try verify(try Data(contentsOf: draft) == snapshot, "Draft changed")
        print("PASS Original, prior draft, unsaved edit and undo state survived failed autosave and save")
        try FileManager.default.removeItem(at: filler)
        editor.scheduleRecovery(after: .zero)
        await editor.recovery?.value
        try verify(try ProjectArchive.decode(Data(contentsOf: draft)) == pending, "Autosave retry failed")
        try verify(editor.save() && !editor.modified, "Save retry failed")
        await editor.recovery?.value
        try verify(!FileManager.default.fileExists(atPath: draft.path), "Stale draft after successful save")
        try verify(try ProjectArchive.decode(Data(contentsOf: scene)) == pending, "Saved data did not match")
        print("PASS Autosave, save, draft cleanup and re-decoding after space was released")
    }

    static func main() async {
        do { try await test() } catch {
            print("FAIL \(error)")
            exit(1)
        }
    }
}

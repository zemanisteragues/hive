#if os(macOS)
import Foundation
import Testing

@testable import Hive

/// A private defaults suite and folder per scenario. The user's own list is never read.
@MainActor
private final class RecentSandbox {
    let root = FileManager.default.temporaryDirectory.appending(
        path: UUID().uuidString, directoryHint: .isDirectory)
    let suite = "hive.tests." + UUID().uuidString
    let store: RecentDocuments

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = RecentDocuments(defaults: try #require(UserDefaults(suiteName: suite)))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func file(_ name: String, in folder: String? = nil) throws -> URL {
        let directory = folder.map { root.appending(path: $0, directoryHint: .isDirectory) } ?? root
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name + ".hive").resolvingSymlinksInPath()
        try DocumentStore.encode(Project(name: name)).write(to: url, options: .atomic)
        return url
    }

    func editor() -> Editor {
        let editor = Editor(recoveryDirectory: root.appending(path: "Recovery", directoryHint: .isDirectory))
        editor.recoveryEnabled = false
        editor.documentPrompts = DocumentPrompts(replace: { _ in .discard }, saveLocation: { _ in nil })
        editor.recentStore = store
        return editor
    }
}

@MainActor
struct RecentDocumentsTests {
    @Test func storeKeepsTheNewestTenOnce() throws {
        let sandbox = try RecentSandbox()
        let urls = (1...12).map { URL(fileURLWithPath: "/tmp/Scene \($0).hive") }
        urls.forEach(sandbox.store.note)
        sandbox.store.note(urls[5])
        #expect(sandbox.store.urls.count == RecentDocuments.limit)
        #expect(sandbox.store.urls.first == urls[5])
        #expect(sandbox.store.urls.filter { $0 == urls[5] }.count == 1)
        sandbox.store.last = urls[5]
        sandbox.store.forget(urls[5])
        #expect(!sandbox.store.urls.contains(urls[5]) && sandbox.store.last == nil)
        sandbox.store.clear()
        #expect(sandbox.store.urls.isEmpty)
    }

    @Test func openingAndSavingFillTheRecentMenu() throws {
        let sandbox = try RecentSandbox()
        let harbour = try sandbox.file("Harbour")
        let lighthouse = try sandbox.file("Lighthouse")
        let editor = sandbox.editor()
        #expect(editor.recentDocuments.isEmpty)
        editor.openDocument(harbour)
        editor.openDocument(lighthouse)
        #expect(editor.recentDocuments == [lighthouse, harbour])

        // Save As adds the new file and makes it the one to reopen.
        let copy = sandbox.root.appending(path: "Pier.hive").resolvingSymlinksInPath()
        editor.documentPrompts.saveLocation = { _ in copy }
        #expect(editor.save(asCopy: true))
        #expect(editor.recentDocuments == [copy, lighthouse, harbour])
        #expect(sandbox.store.last == copy)

        editor.openRecent(harbour)
        #expect(editor.project.name == "Harbour")
        #expect(editor.recentDocuments == [harbour, copy, lighthouse])
        editor.clearRecentDocuments()
        #expect(editor.recentDocuments.isEmpty && sandbox.store.urls.isEmpty)
    }

    @Test func aNewLaunchReopensTheProjectThatWasOpen() throws {
        let sandbox = try RecentSandbox()
        let harbour = try sandbox.file("Harbour")
        sandbox.editor().openDocument(harbour)

        let relaunched = sandbox.editor()
        #expect(relaunched.recentDocuments == [harbour])
        relaunched.reopenLastDocument()
        #expect(relaunched.project.name == "Harbour" && relaunched.fileURL == harbour && !relaunched.modified)

        // After a new project there is nothing to reopen, but the list remains.
        relaunched.newDocument()
        let fresh = sandbox.editor()
        fresh.reopenLastDocument()
        #expect(fresh.fileURL == nil && fresh.project.name != "Harbour")
        #expect(fresh.recentDocuments == [harbour])
    }

    @Test func aMissingFileIsDroppedWithoutAnError() throws {
        let sandbox = try RecentSandbox()
        let harbour = try sandbox.file("Harbour")
        sandbox.editor().openDocument(harbour)
        try FileManager.default.removeItem(at: harbour)

        let relaunched = sandbox.editor()
        relaunched.reopenLastDocument()
        #expect(relaunched.fileURL == nil && relaunched.problem == nil && relaunched.recentDocuments.isEmpty)

        // Choosing a missing project from the menu explains what happened.
        let lighthouse = try sandbox.file("Lighthouse")
        relaunched.openDocument(lighthouse)
        try FileManager.default.removeItem(at: lighthouse)
        relaunched.openRecent(lighthouse)
        #expect(relaunched.recentDocuments.isEmpty)
        #expect(relaunched.problem?.contains("Lighthouse.hive") == true)
    }

    @Test func sharedNamesShowTheirFolder() throws {
        let sandbox = try RecentSandbox()
        let first = try sandbox.file("Scene", in: "Harbour")
        let second = try sandbox.file("Scene", in: "Pier")
        let other = try sandbox.file("Lighthouse")
        let all = [first, second, other]
        #expect(RecentTitles.title(first, among: all) == "Scene — Harbour")
        #expect(RecentTitles.title(second, among: all) == "Scene — Pier")
        #expect(RecentTitles.title(other, among: all) == "Lighthouse")
    }

    @Test func editorsWithoutAStoreKeepNoList() throws {
        let sandbox = try RecentSandbox()
        let harbour = try sandbox.file("Harbour")
        let editor = Editor(
            recoveryDirectory: sandbox.root.appending(path: "Recovery", directoryHint: .isDirectory))
        editor.recoveryEnabled = false
        editor.openDocument(harbour)
        editor.reopenLastDocument()
        #expect(editor.recentDocuments.isEmpty && sandbox.store.urls.isEmpty)
    }
}
#endif

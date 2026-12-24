import Foundation
import Testing

@testable import Hive

struct ReviewTests {
    private func fixture(_ body: (URL, Project) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let board = Artboard(layers: [Layer(name: "A", type: .ellipse), Layer(name: "B", type: .rect)])
        let initial = Project(boards: [board])
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root, initial)
    }

    @Test func twoEditorsMergeDisjointWorkAndKeepVersions() throws {
        try fixture { root, initial in
            let alice = ReviewStore(in: root)
            let bob = ReviewStore(in: root)
            let start = try alice.create(project: initial, author: "A")
            let base = try #require(start.log.revisions.last?.id)
            let peer = try bob.join()
            #expect(peer.project == initial)
            #expect(throws: ReviewIssue.self) { try bob.create(project: initial, author: "B") }
            var a = initial, b = peer.project
            a.boards[0].layers[0].x = 5
            b.boards[0].layers[1].y = 42
            let first = try alice.publish(a, review: start.log.id, base: base, author: "A", message: "Move A")
            let second = try bob.publish(b, review: start.log.id, base: base, author: "B", message: "Move B")
            #expect(second.project.boards[0].layers[0].x == 5)
            #expect(second.project.boards[0].layers[1].y == 42)
            #expect(second.log.revisions.count == 3)
            #expect(try alice.project(base) == initial)
            #expect(try bob.project(first.log.revisions[1].id) == a)
            #expect(try alice.join().project == second.project)
            a.boards[0].layers[1].x = -5
            #expect(throws: ReviewIssue.self) {
                try alice.publish(
                    a, review: start.log.id, base: first.log.revisions[1].id, author: "A", message: "Collision")
            }
            #expect(try bob.read() == second.log)
        }
    }

    @MainActor
    @Test func undoOfPullRestoresTheOriginalMergeBase() throws {
        try fixture { root, initial in
            let store = ReviewStore(in: root)
            let start = try store.create(project: initial, author: "A")
            let id = start.log.id, base = start.log.revisions[0].id
            let editor = Editor(project: initial)
            editor.recoveryEnabled = false
            editor.review = ReviewSession(store: store, log: start.log, base: base)
            editor.change { $0.name = "Local" }
            var remote = initial
            remote.name = "Remote"
            let next = try store.publish(remote, review: id, base: base, author: "B", message: "Rename")
            let head = next.log.revisions[1].id
            editor.change { $0 = next.project }
            editor.review = ReviewSession(store: store, log: next.log, base: head)
            editor.undo()
            let previous = try #require(editor.review?.base)
            #expect(previous == base)
            #expect(throws: ReviewIssue.self) {
                try store.publish(editor.project, review: id, base: previous, author: "A", message: "Try again")
            }
            editor.redo()
            #expect(editor.review?.base == head && editor.project == remote)
        }
    }

    @Test func discussionsArePinnedAndPersistAcrossEdits() throws {
        try fixture { root, initial in
            let store = ReviewStore(in: root)
            let created = try store.create(project: initial, author: "A")
            let board = initial.boards[0]
            let id = created.log.id
            let post = try store.comment(
                review: id, author: "A", text: "Review glow", board: board,
                layer: board.layers[1], clip: board.clips[0].id, frame: 21)
            let thread = try #require(post.threads.first)
            #expect(thread.frame == 21 && thread.layer == board.layers[1].id)
            let peer = ReviewStore(in: root)
            let resolved = try peer.resolve(review: id, thread: thread.id, resolved: true)
            #expect(resolved.threads[0].resolved)
            _ = try store.comment(
                review: id, author: "B", text: "Revisit", board: board,
                layer: nil, clip: board.clips[0].id, frame: 0, reply: thread.id)
            var latest = initial
            latest.name = "Another version"
            let publication = try peer.publish(
                latest, review: id, base: created.log.revisions[0].id, author: "B", message: "Rename")
            let log = try store.read()
            #expect(log == publication.log)
            #expect(!log.threads[0].resolved)
            #expect(log.threads[0].notes.map(\.author) == ["A", "B"])
            #expect(log.threads[0].frame == 21)
            #expect(throws: ReviewIssue.self) { try store.read(expected: UUID()) }
        }
    }

    @Test func conflictingStructureOrDamagedRevisionsDoNotReplaceHistory() throws {
        try fixture { root, initial in
            let store = ReviewStore(in: root)
            let created = try store.create(project: initial, author: "A")
            let base = created.log.revisions[0].id
            var local = initial, remote = initial
            local.boards[0].layers.removeLast()
            remote.boards[0].layers[1].width = 79
            #expect(throws: ReviewIssue.self) {
                try ReviewStore.merge(base: initial, local: local, remote: remote)
            }
            try Data("bad".utf8).write(to: store.folder.appending(path: base.uuidString + ".hivepack"))
            #expect(throws: (any Error).self) { try store.join() }
            #expect(throws: (any Error).self) {
                try store.publish(local, review: created.log.id, base: base, author: "B", message: "Remove layer")
            }
            #expect(try store.read() == created.log)
        }
    }
}

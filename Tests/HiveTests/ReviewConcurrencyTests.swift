import Darwin
import Foundation
import Testing

@testable import Hive

struct ReviewConcurrencyTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: ReviewStore { ReviewStore(in: root) }

    @Test("Given a shared game, a stale rename preserves published lives and every revision")
    func renameAfterCourseEdit() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let original = GraveyardDash.project()
        let created = try store.create(project: original, author: "Alice")
        let peer = ReviewStore(in: root)
        let checkout = try peer.join()
        let review = created.log.id
        let base = created.log.revisions[0].id
        var changed = original
        changed.boards[0].game?.lives = 5
        let first = try store.publish(changed, review: review, base: base, author: "Alice", message: "Five lives")
        var renamed = checkout.project
        renamed.name = "New title"
        let second = try peer.publish(renamed, review: review, base: base, author: "Bob", message: "Rename")
        var expected = changed
        expected.name = renamed.name

        #expect(second.project == expected)
        #expect(try store.join().project == expected)
        #expect(second.log.revisions.count == 3)
        #expect(try store.project(base) == original)
        let gameRevision = try #require(first.log.revisions.last?.id)
        #expect(try store.project(gameRevision) == changed)

        var conflict = original
        conflict.boards[0].game?.lives = 2
        #expect(throws: ReviewIssue.conflict("the runner rules or courses on “\(original.boards[0].name)”")) {
            try store.publish(conflict, review: review, base: base, author: "Charlie", message: "Two lives")
        }
        #expect(try store.read() == second.log)
        #expect(try store.join().project == expected)
    }

    @Test("When two editors change the same game concurrently only one revision is accepted")
    func competingCourseEdits() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let original = Project(boards: [Artboard(game: RunnerGame())])
        let log = try store.create(project: original, author: "Alice").log
        let base = log.revisions[0].id
        @Sendable func publish(_ lives: Int) throws {
            var changed = original
            changed.boards[0].game?.lives = lives
            _ = try ReviewStore(in: root).publish(
                changed, review: log.id, base: base, author: "Editor \(lives)", message: "\(lives) lives")
        }
        let winners = try await withThrowingTaskGroup(of: Int?.self) { group in
            for lives in [2, 5] {
                group.addTask {
                    do {
                        try publish(lives)
                        return lives
                    } catch ReviewIssue.busy, ReviewIssue.conflict {
                        return nil
                    }
                }
            }
            var accepted: [Int] = []
            for try await result in group {
                if let result { accepted.append(result) }
            }
            return accepted
        }
        try #require(winners.count == 1)
        let final = try store.join()
        #expect(final.log.revisions.count == 2)
        #expect(final.project.boards[0].game?.lives == winners[0])
        // Once the lock is free the losing editor must see a conflict on retry.
        do {
            try publish(winners[0] == 2 ? 5 : 2)
            Issue.record("A stale course change replaced the winning publication.")
        } catch ReviewIssue.conflict {}
        #expect(try store.read() == final.log)
    }

    @Test("A locked review tells writers to retry and leaves the manifest untouched")
    func busyFolder() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = try store.create(project: Project(), author: "Alice")
        let descriptor = open(store.folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        try #require(flock(descriptor, LOCK_EX | LOCK_NB) == 0)
        let base = initial.log.revisions[0].id
        var local = initial.project
        local.name = "Edited"
        #expect(throws: ReviewIssue.busy) {
            try store.publish(local, review: initial.log.id, base: base, author: "Bob", message: "Rename")
        }
        #expect(try store.read() == initial.log)
        try #require(flock(descriptor, LOCK_UN) == 0)
        let published = try store.publish(
            local, review: initial.log.id, base: base, author: "Bob", message: "Rename")
        #expect(try store.join().project == local)
        #expect(published.log.revisions.count == 2)
    }

    @Test("Competing writers preserve every independent edit and discussion after retry")
    func concurrentEditsAndComments() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let board = Artboard(layers: [Layer(name: "Dot", type: .ellipse)], game: RunnerGame())
        let original = Project(boards: [board])
        let log = try store.create(project: original, author: "Alice").log

        enum Action: String, CaseIterable, Sendable { case move, lives, rename, comment, secondComment }

        @Sendable func apply(_ action: Action) throws {
            let client = ReviewStore(in: root)
            var changed = original
            switch action {
            case .move: changed.boards[0].layers[0].x = 27
            case .lives: changed.boards[0].game?.lives = 5
            case .rename: changed.name = "Updated"
            case .comment, .secondComment:
                _ = try client.comment(
                    review: log.id, author: action.rawValue, text: "Feedback", board: board,
                    layer: board.layers[0], clip: board.clips[0].id, frame: 12)
                return
            }
            _ = try client.publish(
                changed, review: log.id, base: log.revisions[0].id, author: action.rawValue, message: "Edit")
        }

        // Retry only lock contention once all writers have returned. The test does
        // not depend on which task gets the lock first or on scheduler timing.
        let pending = try await withThrowingTaskGroup(of: Action?.self) { group in
            for action in Action.allCases {
                group.addTask {
                    do {
                        try apply(action)
                        return nil
                    } catch ReviewIssue.busy {
                        return action
                    }
                }
            }
            var retry: [Action] = []
            for try await result in group {
                if let result { retry.append(result) }
            }
            return retry
        }
        #expect(pending.count < Action.allCases.count)
        for action in pending { try apply(action) }

        let final = try store.join()
        #expect(final.project.boards[0].game?.lives == 5)
        #expect(final.project.boards[0].layers[0].x == 27)
        #expect(final.project.name == "Updated")
        #expect(final.log.revisions.count == 4)
        #expect(final.log.threads.count == 2)
        #expect(Set(final.log.threads.flatMap(\.notes).map(\.author)) == ["comment", "secondComment"])
        #expect(try store.project(log.revisions[0].id) == original)
    }
}

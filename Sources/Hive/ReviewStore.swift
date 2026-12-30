#if os(macOS)
import Darwin
import Foundation

struct ReviewLog: Codable, Sendable, Equatable {
    struct Revision: Codable, Sendable, Identifiable, Equatable {
        let id: UUID
        let author: String
        let date: Date
        let message: String
    }
    struct Note: Codable, Sendable, Identifiable, Equatable {
        let id: UUID
        let author: String
        let date: Date
        let text: String
    }
    struct Thread: Codable, Sendable, Identifiable, Equatable {
        let id: UUID
        let board: String
        let layer: String?
        let target: String
        let frame: Int
        let clip: String
        var notes: [Note]
        var resolved = false
    }
    let version: Int
    let id: UUID
    var revisions: [Revision]
    var threads: [Thread] = []
}

enum ReviewIssue: LocalizedError, Equatable {
    case busy
    case conflict(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .busy: "The review is busy. Try again."
        case .conflict(let field):
            "Both copies changed \(field). Save your work separately, then open the latest revision to resolve the conflict."
        case .invalid(let message): message
        }
    }
}

/// One manifest per shared directory and one immutable HivePack per revision.
/// flock serializes local writers. Every mutation re-reads the manifest while
/// holding the lock so a comment can't overwrite a concurrent publication.
struct ReviewStore: Sendable {
    let folder: URL
    private var manifest: URL { folder.appending(path: "Review.json") }
    private static let maximumLogSize = 8 * 1024 * 1024

    init(in parent: URL) { folder = parent.appending(path: "Hive Review", directoryHint: .isDirectory) }

    struct Checkout: Sendable {
        let log: ReviewLog
        let project: Project
    }

    private func archive(_ id: UUID) -> URL { folder.appending(path: id.uuidString + ".hivepack") }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw ReviewIssue.invalid("Choose the folder containing the Hive Review directory.")
        }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw ReviewIssue.busy }
            throw ReviewIssue.invalid("Hive could not lock this folder. Check that it supports advisory locks.")
        }
        return try body()
    }

    func read(expected: UUID? = nil) throws -> ReviewLog {
        let info = try manifest.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard info.isSymbolicLink != true, (info.fileSize ?? 0) <= Self.maximumLogSize else {
            throw ReviewIssue.invalid("The review index is too large or invalid.")
        }
        let data = try DocumentStore.read(manifest, limit: Self.maximumLogSize)
        let log = try JSONDecoder().decode(ReviewLog.self, from: data)
        guard log.version == 1, expected == nil || log.id == expected, !log.revisions.isEmpty,
            Set(log.revisions.map(\.id)).count == log.revisions.count,
            Set(log.threads.map(\.id)).count == log.threads.count,
            log.threads.allSatisfy({ !$0.notes.isEmpty && Set($0.notes.map(\.id)).count == $0.notes.count })
        else { throw ReviewIssue.invalid("This review is invalid or has been replaced. Rejoin to continue.") }
        return log
    }

    private func save(_ log: ReviewLog) throws {
        let data = try JSONEncoder().encode(log)
        guard data.count <= Self.maximumLogSize else {
            throw ReviewIssue.invalid("This review is full. Start a new review in another folder.")
        }
        try data.write(to: manifest, options: .atomic)
    }

    func project(_ revision: UUID) throws -> Project {
        let path = archive(revision)
        let info = try path.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard info.isSymbolicLink != true, (info.fileSize ?? 0) <= ProjectArchive.maximumFileSize else {
            throw ReviewIssue.invalid("The selected revision is invalid.")
        }
        // Copy a bounded snapshot so a disappeared mount reports a read error
        // instead of invalidating a memory mapping during decompression.
        return try ProjectArchive.decode(DocumentStore.read(path, limit: ProjectArchive.maximumFileSize))
    }

    func join() throws -> Checkout {
        let log = try read()
        guard let id = log.revisions.last?.id else { throw ReviewIssue.invalid("This review has no revisions.") }
        return Checkout(log: log, project: try project(id))
    }

    private func commit(_ pack: Data, as id: UUID, log: ReviewLog) throws {
        let url = archive(id)
        try pack.write(to: url, options: .withoutOverwriting)
        do { try save(log) } catch {
            // A disconnected share may have committed the replacement before
            // the client received its reply. Never delete a referenced pack.
            if let current = try? read(expected: log.id), !current.revisions.contains(where: { $0.id == id }) {
                try? FileManager.default.removeItem(at: url)
            }
            throw error
        }
    }

    func create(project: Project, author: String) throws -> Checkout {
        let pack = try ProjectArchive.encode(project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try withLock {
            guard !FileManager.default.fileExists(atPath: manifest.path) else {
                throw ReviewIssue.invalid(
                    "This folder already contains a review. Join it or choose a different folder.")
            }
            let initial = ReviewLog.Revision(
                id: UUID(), author: try clean(author, limit: 80), date: Date(), message: "First revision")
            let log = ReviewLog(version: 1, id: UUID(), revisions: [initial])
            try commit(pack, as: initial.id, log: log)
            return Checkout(log: log, project: project)
        }
    }

    func publish(_ local: Project, review: UUID, base: UUID, author: String, message: String) throws -> Checkout {
        try withLock {
            var log = try read(expected: review)
            guard let head = log.revisions.last?.id, log.revisions.contains(where: { $0.id == base }) else {
                throw ReviewIssue.invalid("The base revision is missing. Rejoin to continue.")
            }
            let latest = try project(head)
            let merged = head == base ? local : try Self.merge(base: project(base), local: local, remote: latest)
            if merged != latest {
                let revision = ReviewLog.Revision(
                    id: UUID(), author: try clean(author, limit: 80), date: Date(),
                    message: try clean(message, limit: 280))
                let pack = try ProjectArchive.encode(merged)
                log.revisions.append(revision)
                try commit(pack, as: revision.id, log: log)
            }
            return Checkout(log: log, project: merged)
        }
    }

    func comment(
        review: UUID, author: String, text: String, board: Artboard, layer: Layer?, clip: ID, frame: Int,
        reply: UUID? = nil
    ) throws -> ReviewLog {
        let note = ReviewLog.Note(
            id: UUID(), author: try clean(author, limit: 80), date: Date(), text: try clean(text, limit: 2000))
        return try withLock {
            var log = try read(expected: review)
            if let reply {
                guard let i = log.threads.firstIndex(where: { $0.id == reply }) else {
                    throw ReviewIssue.invalid("The discussion no longer exists.")
                }
                log.threads[i].notes.append(note)
                log.threads[i].resolved = false
            } else {
                log.threads.append(
                    .init(
                        id: UUID(), board: board.id, layer: layer?.id, target: layer?.name ?? board.name,
                        frame: frame, clip: clip, notes: [note]))
            }
            try save(log)
            return log
        }
    }

    func resolve(review: UUID, thread: UUID, resolved: Bool) throws -> ReviewLog {
        try withLock {
            var log = try read(expected: review)
            guard let i = log.threads.firstIndex(where: { $0.id == thread }) else {
                throw ReviewIssue.invalid("The discussion no longer exists.")
            }
            log.threads[i].resolved = resolved
            try save(log)
            return log
        }
    }

    private func clean(_ text: String, limit: Int) throws -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= limit else {
            throw ReviewIssue.invalid("Enter 1–\(limit) characters.")
        }
        return value
    }

    /// Arrays keep their authored ordering. Concurrent structural edits fail
    /// closed instead of silently discarding new layers, clips or artboards.
    static func merge(base: Project, local: Project, remote: Project) throws -> Project {
        func pick<T: Equatable>(_ old: T, _ a: T, _ b: T, _ name: String) throws -> T {
            if a == b || b == old { return a }
            if a == old { return b }
            throw ReviewIssue.conflict(name)
        }
        func items<T: Identifiable & Equatable>(
            _ old: [T], _ a: [T], _ b: [T], _ name: String,
            merge: (T, T, T) throws -> T
        ) throws -> [T] {
            if old.map(\.id) != a.map(\.id) || old.map(\.id) != b.map(\.id) {
                return try pick(old, a, b, name)
            }
            return try old.indices.map { try merge(old[$0], a[$0], b[$0]) }
        }
        var result = base
        result.name = try pick(base.name, local.name, remote.name, "the project name")
        result.boards = try items(base.boards, local.boards, remote.boards, "artboard structure") { old, a, b in
            var board = old
            board.name = try pick(old.name, a.name, b.name, "the artboard name")
            board.width = try pick(old.width, a.width, b.width, "the artboard width")
            board.height = try pick(old.height, a.height, b.height, "the artboard height")
            board.background = try pick(old.background, a.background, b.background, "the artboard background")
            board.machine = try pick(old.machine, a.machine, b.machine, "the state machine")
            // Levels are ordered and have no stable IDs. Merging by position could
            // attach one author's changes to another author's reordered course.
            board.game = try pick(old.game, a.game, b.game, "the runner rules or courses on “\(old.name)”")
            board.layers = try items(old.layers, a.layers, b.layers, "the layer structure") {
                try pick($0, $1, $2, "layer “\($0.name)”")
            }
            board.clips = try items(old.clips, a.clips, b.clips, "the timeline structure") {
                try pick($0, $1, $2, "timeline “\($0.name)”")
            }
            return board
        }
        try result.validate()
        return result
    }
}
#endif

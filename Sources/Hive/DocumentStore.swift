#if os(macOS)
import CryptoKit
import Foundation

enum DocumentStore {
    enum Issue: LocalizedError {
        case changed, tooLarge(Int), recoveryLocation, notRegularFile

        var errorDescription: String? {
            switch self {
            case .changed:
                "This file was changed or removed outside Hive. Choose Save As to keep your edits in a separate file. You can then reopen the original."
            case let .tooLarge(limit):
                "This file exceeds the \(limit / 1_048_576) MiB limit. Try a smaller file."
            case .notRegularFile:
                "Select a regular file to open in Hive."
            case .recoveryLocation:
                "Choose a different filename or folder to keep the recovery draft intact."
            }
        }
    }

    // Compare the actual bytes. Size and modification time can both survive an external edit.
    struct Revision: Equatable, Sendable {
        private let digest: SHA256.Digest
        init(_ data: Data) { digest = SHA256.hash(data: data) }
    }

    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        if a.resolvingSymlinksInPath() == b.resolvingSymlinksInPath() { return true }
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let id = try? a.resourceValues(forKeys: key).fileResourceIdentifier,
            let other = try? b.resourceValues(forKeys: key).fileResourceIdentifier
        else { return false }
        return id.isEqual(other)
    }

    // Bound both the initial size and what we read if the file grows while opening.
    static func read(_ url: URL, limit: Int) throws -> Data {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Issue.notRegularFile
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        guard size <= limit else { throw Issue.tooLarge(limit) }
        try file.seek(toOffset: 0)
        let data = try file.read(upToCount: Int(size) + 1) ?? Data()
        guard data.count == size else { throw Issue.changed }
        return data
    }

    static func encode(_ project: Project) throws -> Data {
        try project.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(project)
        guard data.count <= ProjectArchive.maximumSize else { throw Issue.tooLarge(ProjectArchive.maximumSize) }
        return data
    }

    static func write(_ project: Project, to url: URL, matching expected: Revision?) throws -> Revision {
        let data = try encode(project)
        let revision = Revision(data)
        // Coordinate the comparison and atomic replacement as one operation across Hive instances.
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) {
            path in
            result = Result {
                if let expected {
                    guard let current = try? read(path, limit: ProjectArchive.maximumSize),
                        Revision(current) == expected
                    else { throw Issue.changed }
                }
                try data.write(to: path, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
        return revision
    }
}

/// Serialize replacement and removal. An older, already writing task must finish
/// before a newer snapshot can commit, even if cancellation arrives mid-write.
actor RecoveryStore {
    nonisolated let directory: URL
    init(directory: URL) {
        self.directory = directory
    }

    nonisolated func newDraft(for name: String) -> URL {
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
        var prefix = ""
        for scalar in name.unicodeScalars {
            if prefix.utf8.count >= 96 { break }
            prefix.unicodeScalars.append(invalid.contains(scalar) ? "-" : scalar)
        }
        return directory.appending(path: "Draft-\(prefix)-\(UUID().uuidString).hive")
    }

    nonisolated func isDraft(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath()
        guard path.pathExtension == "hive" else { return false }
        let name = path.deletingPathExtension().lastPathComponent
        guard name == "Draft" || (name.hasPrefix("Draft-") && UUID(uuidString: String(name.suffix(36))) != nil)
        else { return false }
        return DocumentStore.sameFile(path.deletingLastPathComponent(), directory)
    }

    func write(_ data: Data, to url: URL) throws {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
#endif

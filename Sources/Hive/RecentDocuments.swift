#if os(macOS)
import Foundation

/// The projects last opened or saved in the Mac editor, newest first, and the
/// one that was open when Hive last quit. Only file paths are stored. The app
/// gives its editor a store. Editors made for tests have none, so they never
/// touch the signed-in user's list.
@MainActor
struct RecentDocuments {
    static let limit = 10
    private static let list = "recentDocuments"
    private static let open = "lastDocument"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }

    /// The project file that was open most recently, or nil after a new or example project.
    var last: URL? {
        get { defaults.string(forKey: Self.open).map { URL(fileURLWithPath: $0) } }
        nonmutating set { defaults.set(newValue?.standardizedFileURL.path, forKey: Self.open) }
    }

    func note(_ url: URL) {
        let path = url.standardizedFileURL.path
        defaults.set(Array(([path] + paths.filter { $0 != path }).prefix(Self.limit)), forKey: Self.list)
    }

    func forget(_ url: URL) {
        let path = url.standardizedFileURL.path
        defaults.set(paths.filter { $0 != path }, forKey: Self.list)
        if last?.path == path { last = nil }
    }

    func clear() { defaults.removeObject(forKey: Self.list) }

    private var paths: [String] { defaults.stringArray(forKey: Self.list) ?? [] }
}
#endif

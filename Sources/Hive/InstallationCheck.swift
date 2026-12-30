#if os(macOS)
import SwiftUI

/// Invoked only by the packaged executable's --check-installation flag.
/// All documents and recovery files belong to this one diagnostic run.
@MainActor
package enum HiveInstallationCheck {
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    package static func run() throws {
        // Test the resources actually shipped. SwiftPM's development fallback
        // can otherwise hide a missing bundle on the machine that built Hive.
        guard Bundle.main.bundleURL.pathExtension == "app",
            let resources = Bundle.main.url(forResource: "Hive_Hive", withExtension: "bundle"),
            let bundle = Bundle(url: resources)
        else { throw Failure("Expected a packaged Hive.app with the Hive_Hive resource bundle.") }
        for file in ["player.js", "crowd.js", "runner.js", "runner.css"] {
            guard let url = bundle.url(forResource: file, withExtension: nil),
                (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0 > 0
            else { throw Failure("Missing or empty runtime asset \(file).") }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: folder) }
        let document = folder.appending(path: "First project.hive")
        let editor = Editor(recoveryDirectory: folder)
        editor.recoveryEnabled = false
        editor.replace(Pip.project())
        editor.change { $0.name = "First save" }
        editor.documentPrompts.saveLocation = { _ in document }
        guard editor.save() else { throw Failure(editor.problem ?? "Save failed.") }

        let reopened = Editor(recoveryDirectory: folder)
        reopened.recoveryEnabled = false
        reopened.openDocument(document)
        guard reopened.problem == nil, reopened.project == editor.project else {
            throw Failure(reopened.problem ?? "The saved project changed on reopen.")
        }
        let host = NSHostingView(rootView: Workspace(editor: reopened))
        let rect = NSRect(x: 0, y: 0, width: 1410, height: 910)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        guard host.hitTest(NSPoint(x: rect.midX, y: rect.midY)) is StageCanvas else {
            throw Failure("Could not load the editor stage.")
        }

        let image = folder.appending(path: "Pip.png")
        try RasterExport.png(reopened.board, layers: reopened.scene.layers, to: image)
        guard let png = NSBitmapImageRep(data: try Data(contentsOf: image)),
            png.pixelsWide == Int(reopened.board.width), png.pixelsHigh == Int(reopened.board.height)
        else { throw Failure("The exported PNG has an unexpected size.") }
        let page = try WebExport.data(reopened.board, clip: reopened.clip)
        let runtime = try WebExport.sharedRuntime()
        guard page.range(of: Data("createHivePlayer".utf8)) != nil,
            runtime.range(of: Data("createHiveCrowd".utf8)) != nil
        else { throw Failure("The packaged web export is incomplete.") }
        try page.write(to: folder.appending(path: "Pip.html"), options: .atomic)
        print(
            "PASS Hive installation check. Loaded the editor stage, saved and reopened Pip, exported PNG and HTML."
        )
    }
}
#endif

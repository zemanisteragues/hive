#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable {
    case pack = "Compact Hive project"
    case web = "Interactive web page", module = "JavaScript module", riv = "Rive runtime file (experimental)"
    case png = "PNG image", svg = "SVG image", motion = "Animated SVG", gif = "Animated GIF", movie = "MP4 video"
    case movieWithAudio = "MP4 video with audio"
    var ext: String {
        switch self {
        case .pack: "hivepack"
        case .web: "html"
        case .module: "js"
        case .riv: "riv"
        case .png: "png"
        case .gif: "gif"
        case .movie, .movieWithAudio: "mp4"
        case .svg, .motion: "svg"
        }
    }
}

@MainActor
struct DocumentPrompts {
    enum Decision { case save, discard, cancel }
    var replace: (String) -> Decision = { name in
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(name)”?"
        alert.informativeText = "Save the project to keep your edits."
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }
    var saveLocation: (String) -> URL? = { name in
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name + ".hive"
        panel.allowedContentTypes = [UTType(filenameExtension: "hive") ?? .data]
        return panel.runModal() == .OK ? panel.url : nil
    }
    var exportLocation: (ExportFormat, String) -> URL? = { format, name in
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.ext) ?? .data]
        panel.nameFieldStringValue = name + "." + format.ext
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension Editor {
    func canReplace() -> Bool {
        // Quit or Open can be invoked with a drag still in progress.
        endGesture()
        guard modified else { return true }
        switch documentPrompts.replace(project.name) {
        case .save: return save()
        case .discard:
            clearRecovery()
            return true
        case .cancel: return false
        }
    }
    func openRecovery() {
        let panel = NSOpenPanel()
        panel.title = "Open recovery draft"
        panel.directoryURL = recoveryStore.directory
        panel.allowedContentTypes = [UTType(filenameExtension: "hive") ?? .data]
        guard panel.runModal() == .OK, let path = panel.url else { return }
        openDocument(path)
    }
    func noteRecent(_ url: URL) {
        recentStore?.note(url)
        recentDocuments = recentStore?.urls ?? []
    }
    func clearRecentDocuments() {
        recentStore?.clear()
        recentDocuments = []
    }
    /// Open a project from the recent list, or drop it from the list if its file has gone.
    func openRecent(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            recentStore?.forget(url)
            recentDocuments = recentStore?.urls ?? []
            problem = "“\(url.lastPathComponent)” is no longer at \(url.deletingLastPathComponent().path)."
            return
        }
        openDocument(url)
    }
    /// At launch, return to the project file that was open when Hive last quit.
    /// A new or example project leaves nothing to reopen.
    func reopenLastDocument() {
        guard let store = recentStore, fileURL == nil, !modified, let url = store.last else { return }
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            store.forget(url)
            recentDocuments = store.urls
            return
        }
        openDocument(url)
    }
    func newDocument() {
        guard canReplace() else { return }
        var b = Artboard()
        b.machine = createMachine(b.clips)
        replace(Project(boards: [b]))
    }
    func openDocument(_ url: URL? = nil) {
        let path: URL
        if let url {
            path = url
        } else {
            let panel = NSOpenPanel()
            panel.title = "Open Hive or Rive project"
            panel.allowedContentTypes = [
                UTType(filenameExtension: "hive") ?? .data, UTType(filenameExtension: "hivepack") ?? .data,
                UTType(filenameExtension: "riv") ?? .data, .json,
            ]
            guard panel.runModal() == .OK, let selected = panel.url else { return }
            path = selected
        }
        do {
            let path = path.resolvingSymlinksInPath()
            let isRive = path.pathExtension.lowercased() == "riv"
            let data = try DocumentStore.read(
                path, limit: isRive ? 32 * 1024 * 1024 : ProjectArchive.maximumFileSize)
            if isRive || data.starts(with: "RIVE".utf8) {
                let result = try RivCodec.decode(data, name: path.deletingPathExtension().lastPathComponent)
                guard confirmConversion(result.warnings, exporting: false), canReplace() else { return }
                replace(result.project)
                notify("Opened an editable copy · Save as a Hive project")
                return
            }
            let doc = try ProjectArchive.decode(data)
            let draft = recoveryStore.isDraft(path)
            let opensAsCopy =
                draft || ProjectArchive.isArchive(data) || path.pathExtension.lowercased() == "hivepack"
            // Decode first so a bad file never prompts a user to discard current work.
            // A successful Save or Save As can replace the exact file just decoded.
            let hadEdits = modified
            guard canReplace() else { return }
            if hadEdits, !modified, let fileURL, DocumentStore.sameFile(fileURL, path) { return }
            replace(doc, url: opensAsCopy ? nil : path)
            if !opensAsCopy { fileRevision = DocumentStore.Revision(data) }
            if draft { modified = true } else { noteRecent(path) }
        } catch { problem = error.localizedDescription }
    }
    @discardableResult
    func save(asCopy: Bool = false) -> Bool {
        endGesture()
        let destination = asCopy || fileURL == nil ? documentPrompts.saveLocation(project.name) : fileURL
        guard let url = destination?.resolvingSymlinksInPath() else { return false }
        do {
            guard !recoveryStore.isDraft(url) else { throw DocumentStore.Issue.recoveryLocation }
            let expected = fileURL.map { DocumentStore.sameFile($0, url) } == true ? fileRevision : nil
            let revision = try DocumentStore.write(project, to: url, matching: expected)
            fileURL = url
            fileRevision = revision
            clearRecovery()
            modified = false
            noteRecent(url)
            notify("Saved \(url.lastPathComponent)")
            return true
        } catch { problem = error.localizedDescription; return false }
    }
    func pickImport() {
        let panel = NSOpenPanel()
        panel.title = "Import artwork"
        panel.allowedContentTypes = [.svg, .png, .jpeg, .heic, .tiff, .webP, .gif]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { for url in panel.urls { importFile(url) } }
    }
    func importFile(_ url: URL) {
        if ["hive", "hivepack", "riv"].contains(url.pathExtension.lowercased()) { openDocument(url); return }
        do {
            let svg = url.pathExtension.lowercased() == "svg"
            let data = try DocumentStore.read(
                url.resolvingSymlinksInPath(), limit: svg ? 32 * 1024 * 1024 : BitmapInput.maximumBytes)
            let name = url.deletingPathExtension().lastPathComponent
            var layers: [Layer]
            if svg {
                layers = try SVGImporter.parse(data, name: name)
                for layer in layers {
                    if let bytes = layer.imageData { _ = try BitmapInput.source(bytes) }
                }
            } else {
                let source = try BitmapInput.source(data)
                guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { throw CocoaError(.fileReadCorruptFile) }
                layers = [
                    Layer(
                        name: name, type: .image, width: Double(image.width), height: Double(image.height),
                        imageData: data)
                ]
            }
            guard let root = layers.first else { return }
            let factor = min(1, board.width * 0.9 / max(root.width, 1), board.height * 0.9 / max(root.height, 1))
            layers[0].x = board.width / 2
            layers[0].y = board.height / 2
            layers[0].scaleX *= factor
            layers[0].scaleY *= factor
            // The combined document must still be saveable after importing embedded assets.
            var candidate = project
            candidate.boards[boardIndex].layers += layers
            _ = try DocumentStore.encode(candidate)
            insert(layers)
            notify("Imported \(name)")
        } catch { problem = error.localizedDescription }
    }

    private func confirmConversion(_ warnings: [String], exporting: Bool) -> Bool {
        guard !warnings.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = exporting ? "Export with these changes?" : "Open a partial copy?"
        alert.informativeText = warnings.map { "• " + $0 }.joined(separator: "\n")
        alert.addButton(withTitle: exporting ? "Export" : "Open copy")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func export(_ format: ExportFormat) {
        guard !exporting else { return }
        let audioURL: URL?
        if format == .movieWithAudio {
            let picker = NSOpenPanel()
            picker.allowedContentTypes = [.wav, .aiff, .mp3, .mpeg4Audio]
            picker.message =
                "Choose audio for this export. It starts at frame zero and stops at the end of the movie."
            guard picker.runModal() == .OK, let selection = picker.url else { return }
            audioURL = selection
        } else {
            audioURL = nil
        }
        let name = [.pack, .riv, .web, .module].contains(format) ? project.name : project.name + "-" + clip.name
        guard let url = documentPrompts.exportLocation(format, name) else { return }
        let project = self.project, board = self.board, clip = self.clip
        // Static exports receive the evaluated pose. Do not apply constraints twice.
        var pose = (format == .png || format == .svg) ? scene.layers : []
        for i in pose.indices {
            let bounds = pose[i].bounds
            pose[i].mesh?.bake(in: bounds)
            pose[i].constraint = nil
            pose[i].layout = nil
            pose[i].layoutItem = nil
            pose[i].script = nil
        }
        let layers = pose
        exporting = true
        Task {
            defer { exporting = false }
            do {
                if format == .riv {
                    let result = try await Task.detached(priority: .userInitiated) {
                        try RivCodec.encode(project)
                    }.value
                    guard confirmConversion(result.warnings, exporting: true) else { return }
                    try await Task.detached { try result.data.write(to: url, options: .atomic) }.value
                    let size = ByteCountFormatter.string(
                        fromByteCount: Int64(result.data.count), countStyle: .file)
                    notify("Exported \(url.lastPathComponent) · \(size)")
                    return
                }
                let bytes = try await Task.detached(priority: .userInitiated) {
                    switch format {
                    case .riv: break
                    case .web, .module:
                        try WebExport.data(board, clip: clip, format: format == .web ? .page : .module).write(
                            to: url, options: .atomic)
                    case .pack: try ProjectArchive.encode(project).write(to: url, options: .atomic)
                    case .svg: try SVGExporter.data(board, layers: layers).write(to: url, options: .atomic)
                    case .motion: try SVGExporter.animatedData(board, clip: clip).write(to: url, options: .atomic)
                    case .movie, .movieWithAudio:
                        try await VideoExport.mp4(board, clip: clip, to: url, audioURL: audioURL)
                    case .gif: try RasterExport.gif(board, clip: clip, to: url)
                    case .png: try RasterExport.png(board, layers: layers, to: url)
                    }
                    return try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                }.value
                let size =
                    bytes.map { " · " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
                    ?? ""
                notify("Exported \(url.lastPathComponent)\(size)")
            } catch { problem = error.localizedDescription }
        }
    }
}

enum RecentTitles {
    /// The project's file name, with its folder when two recent projects share a name.
    static func title(_ url: URL, among all: [URL]) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let shared = all.filter { $0.deletingPathExtension().lastPathComponent == name }.count > 1
        return shared ? "\(name) — \(url.deletingLastPathComponent().lastPathComponent)" : name
    }
}

struct FileActions: View {
    let editor: Editor
    var body: some View {
        Button("New project") { editor.newDocument() }.keyboardShortcut("n")
        Button("Open…") { editor.openDocument() }.keyboardShortcut("o")
        Menu("Open Recent") {
            ForEach(editor.recentDocuments, id: \.self) { url in
                Button(RecentTitles.title(url, among: editor.recentDocuments)) { editor.openRecent(url) }
            }
            Divider()
            Button("Clear Menu") { editor.clearRecentDocuments() }
        }
        .disabled(editor.recentDocuments.isEmpty)
        Button("Open recovery draft…") { editor.openRecovery() }
        Button("Open Orbit Buddy example") { if editor.canReplace() { editor.replace(Demo.project()) } }
        Button("Open Graveyard Dash game") { if editor.canReplace() { editor.replace(GraveyardDash.project()) } }
        Button("Open Midnight Sprint example") { if editor.canReplace() { editor.replace(Chase.project()) } }
        Button("Open Breezy the Kite example") { if editor.canReplace() { editor.replace(Kite.project()) } }
        Button("Open Pip example") { if editor.canReplace() { editor.replace(Pip.project()) } }
        Divider()
        Button("Save") { editor.save() }.keyboardShortcut("s")
        Button("Save As…") { editor.save(asCopy: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
        Divider()
        Button("Project review…") {
            editor.stop(); editor.showReview = true
        }
        Button("Import artwork…") { editor.pickImport() }.keyboardShortcut("i")
    }
}

struct ExportActions: View {
    let editor: Editor
    var body: some View {
        ForEach(ExportFormat.allCases, id: \.self) { f in Button(f.rawValue + "…") { editor.export(f) } }
    }
}
#endif

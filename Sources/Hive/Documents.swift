#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable {
    case pack = "Compact Hive project"
    case web = "Interactive web page", module = "JavaScript module", riv = "Rive runtime file (experimental)"
    case png = "PNG image", svg = "SVG image", motion = "Animated SVG", gif = "Animated GIF", movie = "MP4 video"
    var ext: String {
        switch self {
        case .pack: "hivepack"
        case .web: "html"
        case .module: "js"
        case .riv: "riv"
        case .png: "png"
        case .gif: "gif"
        case .movie: "mp4"
        case .svg, .motion: "svg"
        }
    }
}

extension Editor {
    func canReplace() -> Bool {
        guard modified else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(project.name)”?"
        alert.informativeText = "Save the project to keep your edits."
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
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
            let data = try Data(contentsOf: path, options: .mappedIfSafe)
            if path.pathExtension.lowercased() == "riv" || data.starts(with: "RIVE".utf8) {
                let result = try RivCodec.decode(data, name: path.deletingPathExtension().lastPathComponent)
                guard confirmConversion(result.warnings, exporting: false), canReplace() else { return }
                replace(result.project)
                notify("Opened an editable copy · Save as a Hive project")
                return
            }
            let doc = try ProjectArchive.decode(data)
            let opensAsCopy =
                path == Self.draftURL || ProjectArchive.isArchive(data)
                || path.pathExtension.lowercased() == "hivepack"
            guard canReplace() else { return }
            replace(doc, url: opensAsCopy ? nil : path)
            if path == Self.draftURL { modified = true }
        } catch { problem = error.localizedDescription }
    }
    @discardableResult
    func save(asCopy: Bool = false) -> Bool {
        var url = fileURL
        if asCopy || url == nil {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = project.name + ".hive"
            panel.allowedContentTypes = [UTType(filenameExtension: "hive") ?? .data]
            guard panel.runModal() == .OK else { return false }
            url = panel.url
        }
        guard let url else { return false }
        do {
            try project.validate()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(project).write(to: url, options: .atomic)
            fileURL = url
            modified = false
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
            let data = try Data(contentsOf: url)
            let name = url.deletingPathExtension().lastPathComponent
            var layers: [Layer]
            if url.pathExtension.lowercased() == "svg" {
                layers = try SVGImporter.parse(data, name: name)
            } else {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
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
            try Project(boards: [Artboard(layers: layers)]).validate()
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
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.ext) ?? .data]
        let name = [.pack, .riv, .web, .module].contains(format) ? project.name : project.name + "-" + clip.name
        panel.nameFieldStringValue = name + "." + format.ext
        guard panel.runModal() == .OK, let url = panel.url else { return }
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
                    case .movie: try await VideoExport.mp4(board, clip: clip, to: url)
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

struct FileActions: View {
    let editor: Editor
    var body: some View {
        Button("New project") { editor.newDocument() }.keyboardShortcut("n")
        Button("Open…") { editor.openDocument() }.keyboardShortcut("o")
        Button("Open recovery draft") { editor.openDocument(Editor.draftURL) }
            .disabled(!FileManager.default.fileExists(atPath: Editor.draftURL.path))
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

#if os(macOS)
import SwiftUI

extension Layer.Kind {
    var symbol: String {
        switch self {
        case .group: "square.on.square"
        case .path: "point.topleft.down.to.point.bottomright.curvepath"
        case .image: "photo"
        case .text: "textformat"
        case .bone: "link"
        default: Tool(rawValue: rawValue)?.icon ?? "square"
        }
    }
}

struct Hierarchy: View {
    @Bindable var editor: Editor
    @State private var search = ""
    @State private var assets = false
    @State private var hover: ID?
    @State private var collapsed: Set<ID> = []
    private struct Row: Identifiable {
        let layer: Layer
        let depth: Int
        let children: Bool
        var id: ID { layer.id }
    }
    private var rows: [Row] {
        let graph = Scene(editor.board.layers)
        var rows: [Row] = []
        func append(_ id: ID?, level: Int) {
            guard let indices = graph.children[id] else { return }
            for i in indices.reversed() {
                let l = graph.layers[i]
                if search.isEmpty || l.name.localizedCaseInsensitiveContains(search) {
                    rows.append(
                        Row(layer: l, depth: search.isEmpty ? level : 0, children: graph.children[l.id] != nil))
                }
                if editor.expanded.contains(l.id) || !search.isEmpty { append(l.id, level: level + 1) }
            }
        }
        append(nil, level: 0)
        return rows
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                tab("Layers", false)
                tab("Assets", true)
                Spacer()
                IconButton("plus", assets ? "Import asset" : "Add artboard", size: 13, width: 24) {
                    if assets { editor.pickImport() } else { editor.addBoard() }
                }
            }.padding(.horizontal, 15).frame(height: 43)
            UI.line.frame(height: 1)
            if assets {
                assetBrowser
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(UI.muted)
                    TextField("Search layers", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        IconButton("xmark.circle.fill", "Clear", size: 12, width: 16) { search = "" }
                    }
                }.padding(.horizontal, 9).frame(height: 28).background(
                    UI.field, in: RoundedRectangle(cornerRadius: 6)
                )
                .padding(.horizontal, 12).padding(.vertical, 11)
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(editor.project.boards) { board in
                            boardRow(board)
                            if board.id == editor.board.id && !collapsed.contains(board.id) {
                                ForEach(rows) { row in layerRow(row) }
                            }
                        }
                    }.padding(.horizontal, 6).padding(.bottom, 12)
                }
            }
            UI.line.frame(height: 1)
            HStack(spacing: 5) {
                IconButton("folder.badge.plus", "Group selection", size: 13) { editor.groupSelection() }
                IconButton("square.on.square", "Duplicate", size: 13) { editor.duplicateLayers() }
                IconButton("arrow.up.to.line", "Move forward", size: 13) {
                    if let id = editor.selection.last { editor.reorder(id, direction: 1) }
                }
                IconButton("arrow.down.to.line", "Move backward", size: 13) {
                    if let id = editor.selection.last { editor.reorder(id, direction: -1) }
                }
                Spacer()
                IconButton("trash", "Delete", size: 13) { editor.deleteLayers() }
            }.padding(.horizontal, 10).frame(height: 39)
        }.background(UI.panel)
    }

    private func tab(_ label: String, _ value: Bool) -> some View {
        Button {
            assets = value
        } label: {
            Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(
                value == assets ? UI.text : UI.muted
            )
            .frame(height: 43).overlay(alignment: .bottom) { if assets == value { UI.accent.frame(height: 2) } }
        }.buttonStyle(.plain).accessibilityAddTraits(value == assets ? .isSelected : [])
    }
    private func boardRow(_ b: Artboard) -> some View {
        let active = editor.boardId == b.id
        return HStack(spacing: 7) {
            Button {
                if !active { editor.switchBoard(b.id) }
                if collapsed.contains(b.id) { collapsed.remove(b.id) } else if active { collapsed.insert(b.id) }
            } label: {
                Image(systemName: active && !collapsed.contains(b.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold)).frame(width: 12)
            }.buttonStyle(.plain)
                .accessibilityLabel((active && !collapsed.contains(b.id) ? "Collapse " : "Expand ") + b.name)
            Button {
                if !active { editor.switchBoard(b.id) }
                editor.select([])
                collapsed.remove(b.id)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "squareshape.split.3x3").font(.system(size: 13))
                    Text(b.name).lineLimit(1).fontWeight(.semibold)
                    Spacer()
                    if active { Image(systemName: "ellipsis").foregroundStyle(UI.muted) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(b.name) artboard")
                .accessibilityAddTraits(active ? .isSelected : [])
        }
        .padding(.horizontal, 8).frame(height: 31)
        .background(
            active && editor.selection.isEmpty ? UI.selected : .clear, in: RoundedRectangle(cornerRadius: 5)
        )
        .contextMenu {
            Button("New artboard") { editor.addBoard() }
            Button("Delete artboard") {
                editor.switchBoard(b.id); editor.removeBoard()
            }
            .disabled(editor.project.boards.count == 1)
        }
    }
    private func layerRow(_ row: Row) -> some View {
        let l = row.layer
        let selected = editor.selection.contains(l.id)
        let over = hover == l.id
        return HStack(spacing: 6) {
            if row.children {
                Button {
                    if editor.expanded.contains(l.id) {
                        editor.expanded.remove(l.id)
                    } else {
                        editor.expanded.insert(l.id)
                    }
                } label: {
                    Image(systemName: editor.expanded.contains(l.id) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).frame(width: 12, height: 24)
                }.buttonStyle(.plain).foregroundStyle(selected ? UI.accent : UI.muted)
                    .accessibilityLabel((editor.expanded.contains(l.id) ? "Collapse " : "Expand ") + l.name)
            } else {
                Color.clear.frame(width: 12)
            }
            Button {
                if NSApp.keyWindow?.firstResponder is NSTextView { NSApp.keyWindow?.makeFirstResponder(nil) }
                editor.toggleSelection(
                    l.id, extending: !NSEvent.modifierFlags.intersection([.shift, .command]).isEmpty)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: l.type.symbol).font(.system(size: 12, weight: .medium)).frame(width: 15)
                        .foregroundStyle(l.type == .group ? Color(hex: "B7A1F8") : Color(hex: "8BC5E8"))
                    Text(l.name).lineLimit(1).foregroundStyle(selected ? Color(hex: "DDCEFF") : UI.text)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(l.name) layer")
                .accessibilityValue(
                    [l.hidden ? "Hidden" : nil, l.locked ? "Locked" : nil].compactMap { $0 }.joined(
                        separator: ", ")
                )
                .accessibilityAddTraits(selected ? .isSelected : [])
            if over || l.locked {
                IconButton(
                    l.locked ? "lock.fill" : "lock.open", l.locked ? "Unlock layer" : "Lock layer", size: 10,
                    width: 16
                ) {
                    editor.updateLayer(l.id) { $0.locked.toggle() }
                }
            }
            if over || l.hidden {
                IconButton(
                    l.hidden ? "eye.slash" : "eye", l.hidden ? "Show layer" : "Hide layer", size: 11, width: 16
                ) {
                    editor.updateLayer(l.id) { $0.hidden.toggle() }
                }
            }
        }
        .padding(.leading, min(118, 22 + Double(row.depth) * 15)).padding(.trailing, 9).frame(height: 28)
        .opacity(l.hidden ? 0.5 : 1)
        .background(selected ? UI.selected : over ? UI.field : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onHover { value in if value { hover = l.id } else if hover == l.id { hover = nil } }
        .contextMenu {
            Button("Duplicate") {
                editor.select([l.id]); editor.duplicateLayers()
            }
            Button("Bring forward") { editor.reorder(l.id, direction: 1) }
            Button("Send backward") { editor.reorder(l.id, direction: -1) }
            Button("Group selection") { editor.groupSelection() }
            ShapeActions(editor: editor)
            Divider()
            Button("Delete", role: .destructive) {
                editor.select([l.id]); editor.deleteLayers()
            }.disabled(l.locked)
        }
    }

    private var assetBrowser: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Button {
                    editor.pickImport()
                } label: {
                    Label("Import SVG or image", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                        .padding(10)
                        .background(UI.field, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
                Text("Images").fontWeight(.semibold)
                ForEach(editor.board.layers.filter { $0.imageData != nil }) { l in
                    Button {
                        editor.select([l.id]); assets = false
                    } label: {
                        HStack {
                            if let data = l.imageData, let image = NSImage(data: data) {
                                Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
                            }
                            Text(l.name).lineLimit(1)
                        }
                    }.buttonStyle(.plain)
                }
                if !editor.board.layers.contains(where: { $0.imageData != nil }) {
                    Text("No images on this artboard").foregroundStyle(UI.muted)
                }
                Divider()
                Text("Document colors").fontWeight(.semibold)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 9) {
                    ForEach(Set(editor.board.layers.map(\.fill)).sorted().filter { $0 != "none" }, id: \.self) {
                        color in
                        Button {
                            if let id = editor.selection.last {
                                editor.updateLayer(id) {
                                    $0.gradient = nil; $0.fill = color
                                }
                            }
                        } label: {
                            RoundedRectangle(cornerRadius: 5).fill(Color(hex: color)).frame(height: 23)
                        }.buttonStyle(.plain).help("Apply " + color).accessibilityLabel("Apply " + color)
                    }
                }
            }.padding(14)
        }
    }
}
#endif

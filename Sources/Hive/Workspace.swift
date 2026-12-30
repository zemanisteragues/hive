#if os(macOS)
import SwiftUI

struct IconButton: View {
    let icon: String
    var help: String
    var active = false
    var size = 14.0
    var width = 28.0
    var action: () -> Void
    @State private var hover = false
    init(
        _ icon: String, _ help: String, active: Bool = false, size: Double = 14, width: Double = 28,
        action: @escaping () -> Void
    ) {
        self.icon = icon; self.help = help; self.active = active; self.size = size; self.width = width;
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? UI.accent : hover ? Color.white : Color(hex: "C4C4CF"))
                .frame(width: width, height: width)
                .background(
                    active ? UI.accent.opacity(0.18) : hover ? .white.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help).accessibilityLabel(help)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct HiveMark: View {
    var body: some View {
        Canvas { c, s in
            for i in 0...2 {
                let x = s.width * (0.08 + 0.31 * Double(i)), y = s.height * (i == 1 ? 0.04 : 0.24)
                let r = CGRect(x: x, y: y, width: s.width * 0.23, height: s.height * (i == 1 ? 0.92 : 0.57))
                c.fill(
                    Path(roundedRect: r, cornerRadius: r.width / 2),
                    with: .color(i == 1 ? Color(hex: "D1C1FF") : UI.accent))
            }
        }.rotationEffect(.degrees(25))
    }
}

struct Workspace: View {
    @Bindable var editor: Editor
    @State private var height: Double = 264
    @State private var resizeStart: Double?
    @State private var rename = false
    @State private var name = ""
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                header
                UI.line.frame(height: 1)
                HStack(spacing: 0) {
                    if !editor.preview {
                        Hierarchy(editor: editor).frame(width: UI.left - 1)
                        UI.line.frame(width: 1)
                    }
                    Viewport(editor: editor)
                    if !editor.preview {
                        UI.line.frame(width: 1)
                        Inspector(editor: editor).frame(width: UI.right - 1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if editor.mode != .design && !editor.preview {
                    UI.line.frame(height: 1)
                    lowerPanel.frame(height: min(height, max(220, geo.size.height - 425)))
                        .overlay(alignment: .top) { splitter }
                }
            }
        }
        .frame(minWidth: 1050, minHeight: 695)
        .ignoresSafeArea()
        .playbackClock(running: editor.playing || editor.player != nil, advance: editor.tick)
        .background(UI.panel.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(UI.accent)
        .foregroundStyle(UI.text)
        .font(.system(size: 12))
        .sheet(isPresented: $editor.showReview) { ReviewPanel(editor: editor) }
        .sheet(isPresented: $editor.showGame) {
            GamePreview(board: editor.board, clip: editor.clip, close: editor.stop)
        }
        .alert("Rename project", isPresented: $rename) {
            TextField("Project name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if !name.isEmpty { editor.change { $0.name = name } } }
        }
        .alert(
            "Hive", isPresented: Binding(get: { editor.problem != nil }, set: { if !$0 { editor.problem = nil } })
        ) {
            Button("OK") { editor.problem = nil }
        } message: {
            Text(editor.problem ?? "")
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in editor.importFile(url) } }
                }
            }
            return true
        }
    }
    private var splitter: some View {
        Color.clear.frame(height: 8).contentShape(Rectangle()).offset(y: -4)
            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                    if resizeStart == nil { resizeStart = height }
                    height = max(220, min(580, (resizeStart ?? height) - value.translation.height))
                }.onEnded { _ in resizeStart = nil })
    }
    @ViewBuilder private var lowerPanel: some View {
        if editor.mode == .interact {
            MachineView(
                data: editor.board.machine, clips: editor.board.clips, layers: editor.board.layers,
                player: editor.player,
                onChange: { data in editor.mutateBoard { $0.machine = data } }, onPlayer: editor.setPlayer)
        } else {
            AnimationTimeline(
                board: editor.board, clip: editor.clip, frame: editor.frame, playing: editor.playing,
                selected: editor.selection,
                onSelect: editor.select, onFrame: editor.scrub, onPlay: editor.play, onClip: editor.setClip,
                mutateBoard: editor.mutateBoard)
        }
    }
    private var header: some View {
        ZStack {
            WindowDragArea()
            HStack(spacing: 9) {
                HiveMark().frame(width: 24, height: 24).accessibilityHidden(true)
                Menu {
                    Button("Rename…") {
                        name = editor.project.name; rename = true
                    }
                    Divider()
                    FileActions(editor: editor)
                } label: {
                    Text(editor.project.name).lineLimit(1).font(.system(size: 13, weight: .semibold))
                }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize().frame(
                    maxWidth: 150, alignment: .leading
                ).clipped().fixedSize().tint(UI.text)
                Image(systemName: editor.modified ? "circle.fill" : "checkmark.circle")
                    .font(.system(size: editor.modified ? 6 : 12)).foregroundStyle(UI.muted).help(
                        editor.modified ? "Unsaved changes" : "No unsaved changes"
                    )
                    .accessibilityLabel(editor.modified ? "Unsaved changes" : "No unsaved changes")
                Spacer()
                if !editor.preview {
                    IconButton("person.2", "Project review", active: editor.review != nil) {
                        editor.stop()
                        editor.showReview = true
                    }
                    HStack(spacing: 1) {
                        IconButton("arrow.uturn.backward", "Undo") { editor.undo() }.disabled(!editor.canUndo)
                            .opacity(editor.canUndo ? 1 : 0.45)
                        IconButton("arrow.uturn.forward", "Redo") { editor.redo() }.disabled(!editor.canRedo)
                            .opacity(editor.canRedo ? 1 : 0.45)
                    }
                    UI.line.frame(width: 1, height: 22)
                }
                Button {
                    if editor.preview { editor.stop() } else { editor.previewScene() }
                } label: {
                    Label(
                        editor.preview ? "Exit Preview" : editor.board.game == nil ? "Preview" : "Play game",
                        systemImage: editor.preview ? "stop.fill" : "play.fill"
                    )
                    .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 30)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.09)))
                }.buttonStyle(.plain)
                Menu {
                    ExportActions(editor: editor)
                } label: {
                    Label(editor.exporting ? "Exporting…" : "Export", systemImage: "square.and.arrow.up")
                }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                    .tint(Color(hex: "231A37")).padding(.horizontal, 11).frame(height: 30)
                    .background(UI.accent, in: RoundedRectangle(cornerRadius: 7)).disabled(editor.exporting)
            }
            .padding(.leading, 80).padding(.trailing, 14)
            if !editor.preview {
                HStack(spacing: 2) {
                    ForEach(EditorMode.allCases, id: \.self) { mode in
                        Button {
                            editor.setMode(mode)
                        } label: {
                            HStack(spacing: 6) {
                                Image(
                                    systemName: mode == .design
                                        ? "pencil.and.outline"
                                        : mode == .animate
                                            ? "timeline.selection" : "point.3.connected.trianglepath.dotted"
                                )
                                .font(.system(size: 12, weight: .medium))
                                Text(mode.rawValue).font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 13).frame(height: 28)
                            .foregroundStyle(editor.mode == mode ? Color(hex: "C7B4FF") : Color(hex: "B1B1BD"))
                            .background(
                                editor.mode == mode ? UI.selected : .clear, in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(mode.rawValue)
                            .accessibilityAddTraits(editor.mode == mode ? .isSelected : [])
                    }
                }.padding(3).background(Color(hex: "141416"), in: RoundedRectangle(cornerRadius: 9))
            } else {
                Text(
                    editor.player.flatMap { p in
                        editor.board.machine.states.first(where: { $0.id == p.stateId })?.name
                    } ?? editor.clip.name
                )
                .foregroundStyle(UI.accent).fontWeight(.medium)
            }
        }.frame(height: 54).background(UI.header)
    }
}

private struct WindowDragArea: NSViewRepresentable {
    final class Area: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) {}
}

private struct Viewport: View {
    @Bindable var editor: Editor
    @State private var previewRequested = false
    @State private var lastShape: Tool = .rect
    @State private var canvasFocus = CanvasFocus()
    var body: some View {
        ZStack {
            Stage(editor: editor, scene: editor.scene, focus: canvasFocus).id(editor.boardId)
                .focusedSceneValue(\.canvasFocus, canvasFocus)

            if !editor.preview {
                VStack(spacing: 0) {
                    tools.padding(.top, 13)
                    Spacer()
                    HStack(spacing: 4) {
                        HStack(spacing: 0) {
                            IconButton("minus", "Zoom out", size: 11, width: 26) {
                                editor.changeZoom(editor.zoom / 1.2)
                            }
                            Button {
                                editor.fit()
                            } label: {
                                Text("\(Int((editor.zoom*100).rounded()))%").monospacedDigit().frame(width: 46)
                            }.buttonStyle(.plain).help("Fit artboard (⇧1)")
                                .accessibilityLabel("Fit artboard")
                                .accessibilityValue("\(Int((editor.zoom*100).rounded())) percent")
                            IconButton("plus", "Zoom in", size: 11, width: 26) {
                                editor.changeZoom(editor.zoom * 1.2)
                            }
                        }.padding(2).surface()
                        IconButton("arrow.up.left.and.arrow.down.right", "Fit artboard", size: 12, width: 30) {
                            editor.fit()
                        }.surface()
                        Spacer()
                        HStack(spacing: 1) {
                            if editor.mode == .animate {
                                IconButton("square.on.square", "Onion skin", active: editor.onion) {
                                    editor.onion.toggle()
                                }
                            }
                            IconButton("grid", "Grid", active: editor.grid) { editor.grid.toggle() }
                            IconButton("scope", "Snapping", active: editor.snapping) { editor.snapping.toggle() }
                        }.padding(2).surface()
                    }.padding(12)
                }
            }
            if let notice = editor.notice {
                Text(notice).fontWeight(.medium).padding(.horizontal, 15).padding(.vertical, 10).surface()
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).clipped().background(UI.stage)
        .sheet(isPresented: $editor.showGettingStarted, onDismiss: finishGettingStarted) {
            GettingStarted {
                previewRequested = true
                editor.showGettingStarted = false
            }
        }
    }

    private func finishGettingStarted() {
        // Dismiss first so the normal Save / Discard / Cancel prompt can own the window.
        guard previewRequested else { return }
        previewRequested = false
        guard editor.canReplace() else { return }
        editor.replace(Pip.project())
        editor.previewScene()
        // Changing boards replaces the StageCanvas. Let AppKit attach the new responder.
        RunLoop.main.perform { MainActor.assumeIsolated { _ = canvasFocus.focus() } }
    }

    private var tools: some View {
        HStack(spacing: 3) {
            tool(.select); tool(.hand)
            UI.line.frame(width: 1, height: 20).padding(.horizontal, 3)
            HStack(spacing: 0) {
                tool(editor.tool.shape ? editor.tool : lastShape)
                Menu {
                    ForEach(Tool.allCases.filter(\.shape), id: \.self) { t in
                        Button {
                            lastShape = t; editor.tool = t
                        } label: {
                            Label(t.label, systemImage: t.icon)
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).frame(
                        width: 14, height: 30)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Choose shape tool")
            }
            tool(.pen); tool(.pencil); tool(.text)
            UI.line.frame(width: 1, height: 20).padding(.horizontal, 3)
            tool(.bone)
        }.padding(5).surface()
    }
    private func tool(_ t: Tool) -> some View {
        IconButton(t.icon, t.label + "  " + t.shortcut.uppercased(), active: editor.tool == t, size: 15, width: 31)
        {
            editor.stop()
            editor.tool = t
        }
    }
}
extension View {
    func surface() -> some View {
        background(Color(hex: "242428"), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.10)))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
    }
}
#endif

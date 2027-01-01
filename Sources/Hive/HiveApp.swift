#if os(macOS)
import SwiftUI

public struct HiveApp: App {
    public init() {}
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var editor = Editor()
    @State private var restored = false
    public var body: some SwiftUI.Scene {
        Window("Hive", id: "editor") {
            Workspace(editor: editor)
                .onAppear {
                    delegate.editor = editor; NSApp.activate(ignoringOtherApps: true)
                    // Once per launch, bring back the recent list and the project that was open.
                    guard !restored else { return }
                    restored = true
                    editor.recentStore = RecentDocuments()
                    editor.reopenLastDocument()
                }
                .onOpenURL { editor.importFile($0) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1410, height: 910)
        .windowResizability(.contentMinSize)
        .commands { EditorCommands(editor: editor) }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var editor: Editor?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let editor else { return .terminateNow }
        return editor.terminationReply { sender.reply(toApplicationShouldTerminate: true) }
    }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.regular) }
}

struct EditorCommands: Commands {
    let editor: Editor
    @FocusedValue(\.timelineCommands) var timeline
    @FocusedValue(\.canvasFocus) var canvasFocus
    var body: some Commands {
        // Let sheets handle their own key equivalents without editing the canvas behind them.
        if !editor.showGame && !editor.editingCourse && !editor.showGettingStarted { workspaceCommands }
        CommandGroup(replacing: .help) {
            Button("Getting Started") { editor.showGettingStarted = true }
                .keyboardShortcut("/", modifiers: [.command, .shift])
                .disabled(
                    editor.showGame || editor.editingCourse || editor.showReview || editor.showGettingStarted)
        }
    }

    @CommandsBuilder private var workspaceCommands: some Commands {
        CommandGroup(replacing: .newItem) {
            FileActions(editor: editor)
            Menu("Export") { ExportActions(editor: editor) }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { editor.undo() }.keyboardShortcut("z").disabled(!editor.canUndo)
            Button("Redo") { editor.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(
                !editor.canRedo)
        }
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                if !sendText(#selector(NSText.cut(_:))) {
                    if let timeline {
                        timeline.copy(); timeline.delete()
                    } else {
                        editor.copyLayers(); editor.deleteLayers()
                    }
                }
            }.keyboardShortcut("x")
            Button("Copy") {
                if !sendText(#selector(NSText.copy(_:))) {
                    if let timeline { timeline.copy() } else { editor.copyLayers() }
                }
            }.keyboardShortcut("c")
            Button("Paste") {
                if !sendText(#selector(NSText.paste(_:))) {
                    if let timeline { timeline.paste() } else { editor.pasteLayers() }
                }
            }.keyboardShortcut("v")
            Button("Duplicate") {
                if let timeline { timeline.duplicate() } else { editor.duplicateLayers() }
            }.keyboardShortcut("d")
            Button("Delete") {
                if !sendText(#selector(NSResponder.deleteBackward(_:))) {
                    if let timeline { timeline.delete() } else { editor.deleteLayers() }
                }
            }.keyboardShortcut(.delete, modifiers: [])
            Button("Select All") {
                if !sendText(#selector(NSText.selectAll(_:))) {
                    editor.select(editor.board.layers.filter { $0.parentId == nil && !$0.locked }.map(\.id))
                }
            }.keyboardShortcut("a")
            Button("Group") { editor.groupSelection() }.keyboardShortcut("g")
        }
        CommandMenu("Layer") {
            ShapeActions(editor: editor)
            Divider()
            Button("Move forward") { if let id = editor.selection.last { editor.reorder(id, direction: 1) } }
                .keyboardShortcut("]")
            Button("Move backward") { if let id = editor.selection.last { editor.reorder(id, direction: -1) } }
                .keyboardShortcut("[")
        }
        CommandMenu("Tools") {
            Button("Focus artboard") { canvasFocus?.focus() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(canvasFocus == nil)
            Divider()
            ForEach(Tool.allCases, id: \.self) { t in
                Button(t.label) {
                    editor.stop(); editor.tool = t
                }.keyboardShortcut(
                    KeyEquivalent(Character(t.shortcut)), modifiers: [])
            }
            Divider()
            Button("Fit artboard") { editor.fit() }.keyboardShortcut("1", modifiers: .shift)
            Button("Zoom in") { editor.changeZoom(editor.zoom * 1.2) }.keyboardShortcut("=")
            Button("Zoom out") { editor.changeZoom(editor.zoom / 1.2) }.keyboardShortcut("-")
            Divider()
            Group {
                Button("Move left") {
                    if timeline != nil { editor.scrub(editor.frame - 1) } else { editor.nudge(-1, 0) }
                }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Move right") {
                    if timeline != nil { editor.scrub(editor.frame + 1) } else { editor.nudge(1, 0) }
                }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Move up") { editor.nudge(0, -1) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("Move down") { editor.nudge(0, 1) }.keyboardShortcut(.downArrow, modifiers: [])
            }.disabled(editor.machineActive || editor.preview)
        }
        CommandMenu("Animation") {
            Button("Play or pause") { editor.togglePlay() }.keyboardShortcut(.space, modifiers: [])
            Button(editor.board.game == nil ? "Preview" : "Play game") {
                if editor.preview { editor.stop() } else { editor.previewScene(); canvasFocus?.focus() }
            }.keyboardShortcut(.return)
            Button("Previous frame") { editor.scrub(editor.frame - 1) }.keyboardShortcut(",", modifiers: [])
            Button("Next frame") { editor.scrub(editor.frame + 1) }.keyboardShortcut(".", modifiers: [])
        }
    }
    private func sendText(_ action: Selector) -> Bool {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return NSApp.sendAction(action, to: text, from: nil)
    }
}
#endif

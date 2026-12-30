import AppKit
import SwiftUI
import Testing

@testable import Hive

private final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // AppKit can reposition a sheet on the main display even for an offscreen parent.
    override func beginSheet(
        _ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        sheetWindow.alphaValue = 0
        sheetWindow.ignoresMouseEvents = true
        sheetWindow.animationBehavior = .none
        super.beginSheet(sheetWindow, completionHandler: handler)
    }
}

@MainActor
private final class WorkspaceSession {
    let editor = Editor()
    let window: TestWindow
    let hosting: NSHostingView<Workspace>
    let folder: String
    private var captured: NSView?

    init(folder: String) {
        self.folder = folder
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        editor.recoveryEnabled = false
        hosting = NSHostingView(rootView: Workspace(editor: editor))
        let rect = CGRect(x: 0, y: 0, width: 1410, height: 910)
        hosting.frame = rect
        window = TestWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        editor.stop()
        window.orderOut(nil)
        window.contentView = nil
    }

    func dragOnStage(from start: CGPoint, to end: CGPoint) throws {
        let center = CGPoint(x: hosting.bounds.midX, y: hosting.bounds.midY)
        let canvas = try #require(hosting.hitTest(center) as? StageCanvas)
        func send(_ event: NSEvent.EventType, at point: CGPoint) throws {
            let p = canvas.convert(canvas.screen(point), to: nil)
            try mouse(event, p.x, hosting.bounds.height - p.y)
        }
        try send(.leftMouseDown, at: start)
        try send(.leftMouseDragged, at: end)
        try send(.leftMouseUp, at: end)
    }

    func flush() {
        window.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.14))
        hosting.layoutSubtreeIfNeeded()
    }
    func capture(_ name: String) throws {
        flush()
        let rect = hosting.bounds
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: rect))
        hosting.cacheDisplay(in: rect, to: rep)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
    func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws {

        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: hosting.bounds.height - y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
        // Route directly to the hit-tested native view. An offscreen test process
        // cannot reliably become the frontmost app to own the system mouse queue.
        if type == .leftMouseDown {
            captured = hosting.hitTest(event.locationInWindow)
        }
        let view = try #require(captured)
        try #require(view is StageCanvas || view is TimelineMouseSurface.Surface)
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        case .leftMouseUp: view.mouseUp(with: event); captured = nil; flush()
        default: break
        }
    }
}

@MainActor
@Test(
    "Starting from an empty project, drag a shape, animate it, play and export its pose",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotNewAnimation() async throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor
    editor.newDocument()
    try #require(editor.board.layers.isEmpty)
    editor.tool = .rect
    session.flush()
    try session.dragOnStage(from: CGPoint(x: 190, y: 250), to: CGPoint(x: 290, y: 350))
    let shape = try #require(editor.selected)
    try #require(shape.type == .rect && editor.tool == .select)
    #expect(abs(shape.x - 240) < 2)

    // Scrub via the native timeline ruler, then drag the selected shape to
    // author the destination and implicit frame-zero key in one gesture.
    editor.setMode(.animate)
    session.flush()
    try session.mouse(.leftMouseDown, 790, 704)
    try session.mouse(.leftMouseDragged, 820, 704)
    try session.mouse(.leftMouseUp, 820, 704)
    let destination = editor.currentFrame
    try #require(destination > 0 && destination < editor.clip.duration)
    try session.dragOnStage(from: CGPoint(x: 240, y: 300), to: CGPoint(x: 600, y: 300))
    let track = try #require(editor.clip.tracks.first { $0.layerId == shape.id && $0.prop == .x })
    #expect(track.keys.map(\.frame) == [0, destination])
    editor.scrub(0)
    editor.togglePlay()
    try #require(editor.playing)
    // Offscreen windows do not receive display links. Drive the same tick
    // callback with deterministic elapsed time to inspect the in-between pose.
    let half = Double(destination) / (2 * Double(editor.clip.fps))
    editor.tick(half)
    let midpoint = try #require(editor.scene[shape.id])
    #expect(abs(midpoint.x - 420) < 3)
    editor.tick(half)
    editor.togglePlay()
    #expect(!editor.playing)
    try session.capture("new-animation")

    // Exercise the editor export command and its background snapshot. Only the
    // OS save dialog is replaced. A later delete must not affect this export.
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: file) }
    editor.documentPrompts.exportLocation = { format, _ in format == .png ? file : nil }
    editor.export(.png)
    try #require(editor.exporting)
    editor.deleteLayers()
    try #require(editor.board.layers.isEmpty)
    let deadline = ContinuousClock.now + .seconds(30)
    while editor.exporting && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!editor.exporting && editor.problem == nil)
    let bytes = try Data(contentsOf: file)
    let image = try #require(NSBitmapImageRep(data: bytes))
    try #require(image.pixelsWide == 960 && image.pixelsHigh == 600)
    let start = try #require(image.colorAt(x: 240, y: 300)?.usingColorSpace(.sRGB))
    let end = try #require(image.colorAt(x: 600, y: 300)?.usingColorSpace(.sRGB))
    #expect(start.redComponent > 0.97 && start.greenComponent > 0.97)
    #expect(end.greenComponent < 0.7 && end.blueComponent > 0.9)
    try bytes.write(to: URL(fileURLWithPath: folder).appending(path: "new-animation-pose.png"), options: .atomic)
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil)) func workspaceSnapshot() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor, window = session.window
    let capture = session.capture, flush = session.flush, mouse = session.mouse
    try capture("editor")
    editor.setMode(.design)
    editor.tool = .rect
    flush()
    let count = editor.board.layers.count
    try mouse(.leftMouseDown, 430, 360)
    try mouse(.leftMouseDragged, 488, 440)
    try mouse(.leftMouseUp, 488, 440)
    #expect(editor.board.layers.count == count + 1)
    #expect(editor.selected?.type == .rect)
    #expect(editor.tool == .select)
    editor.undo()
    editor.select(["bot"])
    flush()
    editor.setMode(.animate)
    flush()
    try mouse(.leftMouseDown, 790, 704)
    try mouse(.leftMouseDragged, 820, 704)
    try mouse(.leftMouseUp, 820, 704)
    #expect(abs(editor.frame - 60) < 2)
    try mouse(.leftMouseDown, 820, 734)
    try mouse(.leftMouseDragged, 915, 734)
    try mouse(.leftMouseUp, 915, 734)
    #expect(editor.clip.tracks.first?.keys.contains { $0.frame == 70 } == true)
    editor.undo()
    flush()
    editor.togglePlay()
    #expect(editor.playing)
    editor.togglePlay()
    #expect(!editor.playing)
    editor.previewScene()
    #expect(editor.preview)
    try capture("preview")
    try mouse(.leftMouseDown, 705, 430)
    try mouse(.leftMouseUp, 705, 430)
    editor.tick(1.0 / 60)
    #expect(editor.player?.stateId == editor.board.machine.states[1].id)
    editor.stop()
    editor.scrub(0)
    editor.setMode(.interact)
    try capture("machine")
    editor.setMode(.design)
    editor.select(["head"])
    try capture("design")
    editor.setMode(.animate)
    editor.select(["bot"])
    window.setContentSize(NSSize(width: 1090, height: 710))
    try capture("compact")
    window.setContentSize(NSSize(width: 1410, height: 910))
    editor.replace(Kite.project())
    editor.scrub(15)
    #expect(editor.scene["ribbon"]?.mesh?.isDeformed == true)
    try capture("kite")
    editor.showReview = true
    flush()
    #expect(window.sheets.count == 1)
    editor.showReview = false
    flush()
    editor.replace(Chase.project())
    editor.scrub(47)
    try capture("chase")
    editor.replace(GraveyardDash.project())
    editor.select([])
    try capture("dash")
    editor.editingCourse = true
    flush()
    #expect(window.sheets.count == 1)
    editor.stop()
    flush()
    editor.previewScene()
    flush()
    #expect(window.sheets.count == 1)
    editor.stop()
    flush()
}

extension WorkspaceSession {
    func focusArtboard() throws -> StageCanvas {
        flush()
        let center = CGPoint(x: hosting.bounds.midX, y: hosting.bounds.midY)
        let canvas = try #require(hosting.hitTest(center) as? StageCanvas)
        let focus = CanvasFocus()
        focus.view = canvas
        try #require(focus.focus())
        try #require(window.firstResponder === canvas)
        return canvas
    }

    // Keep events inside the test window. This exercises first responder
    // routing without posting any global events to another application.
    func press(_ key: String, _ keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }
}

@MainActor
@Test(
    "Keyboard focus, insertion, layer selection, autokey, playback and stop work without a mouse",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotCanvasKeyboard() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor
    editor.newDocument()
    let stage = try session.focusArtboard()
    try session.press("r", 15)
    try session.press("\r", 36)
    let rectangle = try #require(editor.selected)
    #expect(rectangle.type == .rect && rectangle.x == 480 && rectangle.y == 300)
    try session.press("o", 31)
    try session.press("\r", 36)
    try #require(editor.selected?.type == .ellipse)
    try session.press("]", 30)
    #expect(editor.selected == rectangle)
    try session.press("2", 19)
    try session.press(".", 47)
    try session.press("\u{F703}", 124, modifiers: .shift)
    #expect(editor.mode == .animate && editor.currentFrame == 1)
    let x = try #require(editor.clip.tracks.first { $0.layerId == rectangle.id && $0.prop == .x })
    #expect(x.keys.map(\.frame) == [0, 1])
    #expect(x.keys.map(\.value) == [480, 490])
    #expect((stage.accessibilityValue() as? String)?.contains("X 490") == true)
    try session.press("\u{F729}", 115)
    #expect(editor.frame == 0)
    try session.press(" ", 49)
    #expect(editor.playing)
    try session.press("\u{1B}", 53)
    #expect(!editor.playing && editor.tool == .select)
    try session.press("1", 18)
    #expect(editor.mode == .design)
}

@MainActor
@Test(
    "The artboard exposes AppKit accessibility metadata, named actions and preview activation",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotCanvasAccessibility() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor
    let stage = try session.focusArtboard()
    #expect(stage.isAccessibilityElement())
    #expect(stage.accessibilityWindow() as? NSWindow === session.window)
    #expect(stage.accessibilityParent() != nil)
    #expect(stage.accessibilityIdentifier() == "Hive.canvas")
    #expect(stage.accessibilityRole() == .group)
    #expect(stage.accessibilityLabel() == "\(editor.board.name) artboard")
    #expect(stage.accessibilityHelp()?.contains("arrow keys") == true)
    let project = editor.project
    let selection = editor.selection

    func invoke(_ name: String) throws {
        let action = try #require(stage.accessibilityCustomActions()?.first { $0.name == name })
        try #require(action.handler?() == true)
    }
    try invoke("Next layer")
    #expect(editor.selection != selection)
    try invoke("Previous layer")
    #expect(editor.selection == selection)
    try invoke("Play")
    #expect(editor.playing)
    try invoke("Pause")
    #expect(!editor.playing)
    editor.previewScene()
    let robot = try #require(editor.board.layers.first { $0.id == "bot" })
    #expect(stage.accessibilityHelp()?.contains("activate") == true)
    #expect((stage.accessibilityValue() as? String)?.contains(robot.name) == true)
    try invoke("Activate \(robot.name)")
    editor.tick(1.0 / 60)
    #expect(editor.player?.stateId == editor.board.machine.states[1].id)
    try invoke("Stop preview")
    editor.previewScene()
    try session.press("\r", 36)
    editor.tick(1.0 / 60)
    #expect(editor.player?.stateId == editor.board.machine.states[1].id)
    try session.press("\u{1B}", 53)
    #expect(!editor.preview && editor.project == project && editor.selection == selection)
}

@MainActor
@Test(
    "Hidden preview controls cannot fire and keyboard focus follows the artboard after switching boards",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotCanvasControlVisibility() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor
    editor.updateLayer("bot") { $0.hidden = true }
    let first = try session.focusArtboard()
    editor.previewScene()
    #expect(first.accessibilityCustomActions()?.map(\.name) == ["Stop preview"])
    try session.press("\r", 36)
    editor.tick(1.0 / 60)
    #expect(editor.player?.stateId == editor.board.machine.entry)
    editor.stop()
    editor.addBoard()
    let second = try session.focusArtboard()
    #expect(first !== second)
    #expect(second.accessibilityLabel() == "\(editor.board.name) artboard")
    try session.press("r", 15)
    try #require(second.accessibilityPerformPress())
    #expect(editor.selected?.type == .rect)
    #expect(editor.board.layers.count == 1)
}

@MainActor
@Test(
    "Getting Started respects pending work and moves keyboard focus to Pip after confirmation",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotGettingStarted() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"])
    let session = WorkspaceSession(folder: folder)
    defer { session.close() }
    let editor = session.editor
    editor.change { $0.name = "Work in progress" }
    let project = editor.project
    var prompts = 0
    editor.documentPrompts.replace = { _ in
        prompts += 1
        return prompts == 1 ? .cancel : .discard
    }
    func guide(escape: Bool) throws {
        editor.showGettingStarted = true
        let deadline = Date(timeIntervalSinceNow: 4)
        repeat { session.flush() } while session.window.attachedSheet == nil && Date() < deadline
        let sheet = try #require(session.window.attachedSheet)
        if escape {
            let content = try #require(sheet.contentView)
            let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: image)
            let data = try #require(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder).appending(path: "getting-started.png"))
        }
        let key = escape ? "\u{1B}" : "\r"
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: escape ? 53 : 36))
        if !sheet.performKeyEquivalent(with: event) { sheet.sendEvent(event) }
        repeat { session.flush() } while session.window.attachedSheet != nil && Date() < deadline
        session.flush()
        try #require(!editor.showGettingStarted && session.window.attachedSheet == nil)
    }
    try guide(escape: true)
    #expect(prompts == 0 && editor.modified && editor.project == project)
    try guide(escape: false)
    #expect(prompts == 1 && editor.modified && editor.canUndo && editor.project == project)
    try guide(escape: false)
    try #require(prompts == 2 && editor.preview && !editor.modified && editor.board.name == "Pip")
    // Sheet dismissal and attaching the new NSView are separate AppKit events.
    let deadline = ContinuousClock.now + .seconds(4)
    while (session.window.firstResponder as? StageCanvas)?.boardId != editor.boardId
        && ContinuousClock.now < deadline
    {
        session.flush()
    }
    let canvas = try #require(session.window.firstResponder as? StageCanvas)
    try #require(canvas.scene["pip"] != nil)
    try session.press("\r", 36)
    editor.tick(1.0 / 60)
    #expect(editor.board.machine.states.first { $0.id == editor.player?.stateId }?.name == "Hop")
    try session.press("\u{1B}", 53)
    #expect(!editor.preview && !editor.modified)
}

@MainActor
@Test(
    "Preview focus waits for the target canvas and works when the same board is reused",
    .enabled(if: ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil))
func workspaceSnapshotDelayedCanvasAttachment() throws {
    _ = NSApplication.shared
    let editor = Editor()
    editor.recoveryEnabled = false
    let focus = CanvasFocus()
    let window = TestWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    defer { window.contentView = nil }
    let previous = StageCanvas(editor, focus: focus)
    window.contentView = previous
    editor.replace(Pip.project())
    editor.previewScene()
    focus.requestPreviewFocus(on: editor.boardId)
    // Keep the outgoing board attached for a full turn, then delay the replacement.
    func drain() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    drain()
    #expect(window.firstResponder !== previous)
    let next = StageCanvas(editor, focus: focus)
    drain()
    window.contentView = next
    drain()
    try #require(window.firstResponder === next)
    try #require(window.makeFirstResponder(nil))
    focus.requestPreviewFocus(on: editor.boardId)
    drain()
    #expect(window.firstResponder === next)
}

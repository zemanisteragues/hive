import AppKit
import SwiftUI
import Testing

@testable import Hive

private final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
@Test func workspaceSnapshot() throws {
    guard let folder = ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] else { return }
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let editor = Editor()
    editor.recoveryEnabled = false
    let hosting = NSHostingView(rootView: Workspace(editor: editor))
    let rect = CGRect(x: 0, y: 0, width: 1410, height: 910)
    hosting.frame = rect
    let window = TestWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = hosting
    window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
    window.makeKeyAndOrderFront(nil)
    var captured: NSView?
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
                with: type, location: CGPoint(x: x, y: rect.height - y),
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
    window.orderOut(nil)
}

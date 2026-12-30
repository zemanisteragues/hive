#if os(macOS)
import AppKit
import SwiftUI
import Testing

@testable import Hive

private struct ClockHost: View {
    let reference: HivePlayer
    let subject: HivePlayer?
    var phase: ScenePhase = .active
    var clock: HiveView.Clock = .automatic

    var body: some View {
        HStack(spacing: 0) {
            HiveView(player: reference).environment(\.scenePhase, .active)
            if let subject {
                HiveView(player: subject, clock: clock, preferredFramesPerSecond: 60)
                    .environment(\.scenePhase, phase)
            }
        }
    }
}

@MainActor
@Test func workspaceSnapshotClockLifecycle() throws {
    guard ProcessInfo.processInfo.environment["HIVE_SNAPSHOTS"] != nil else { return }
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let screen = try #require(NSScreen.main)

    // A linear track makes the sampled x position equal to elapsed seconds.
    let mark = Layer(name: "Mark", type: .rect, width: 2, height: 2)
    let track = Track(
        layerId: mark.id, prop: .x,
        keys: [Keyframe(frame: 0, value: 0, easing: .linear), Keyframe(frame: 3600, value: 60)])
    let clip = Clip(name: "Measure", fps: 60, duration: 3600, tracks: [track])
    let board = Artboard(width: 60, height: 60, layers: [mark], clips: [clip])
    let data = try JSONEncoder().encode(Project(boards: [board]))
    let reference = try HivePlayer(data: data)
    let subject = try HivePlayer(data: data)
    let host = NSHostingView(rootView: ClockHost(reference: reference, subject: subject))

    // AppKit suppresses display links outside a screen. Keep a tiny, non-key
    // window on the display without taking focus or intercepting mouse events.
    let frame = NSRect(origin: screen.visibleFrame.origin, size: NSSize(width: 24, height: 12))
    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.contentView = host
    window.orderFrontRegardless()
    defer {
        window.orderOut(nil)
        window.contentView = nil
    }

    func position(_ player: HivePlayer) -> Double { player.scene.layers[0].x }
    func advances(_ player: HivePlayer) -> Bool {
        let start = position(player)
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            if position(player) > start + 0.06 { return true }
        }
        return false
    }
    func verifyStopped() throws {
        // Let SwiftUI reconcile, then observe a second interval of real display
        // callbacks. A stalled window cannot make a false pause check pass.
        try #require(advances(reference))
        let held = position(subject)
        try #require(advances(reference))
        #expect(position(subject) == held)
    }

    try #require(
        advances(subject),
        "No automatic playback. Keep a display awake in a logged-in macOS session for display-link tests.")
    host.rootView = ClockHost(reference: reference, subject: subject, clock: .manual)
    try verifyStopped()
    let before = position(subject)
    subject.advance(seconds: 0.25)
    #expect(abs(position(subject) - before - 0.25) < 1e-9)
    try verifyStopped()
    host.rootView = ClockHost(reference: reference, subject: subject)
    try #require(advances(subject))
    subject.paused = true
    try verifyStopped()
    subject.paused = false
    try #require(advances(subject))
    host.rootView = ClockHost(reference: reference, subject: subject, phase: .background)
    try verifyStopped()
    host.rootView = ClockHost(reference: reference, subject: subject)
    try #require(advances(subject))
    host.rootView = ClockHost(reference: reference, subject: nil)
    try verifyStopped()
    host.rootView = ClockHost(reference: reference, subject: subject)
    try #require(advances(subject))
}
#endif

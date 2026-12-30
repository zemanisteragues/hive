import AppKit
import Foundation
import SwiftUI

@testable import Hive

private struct Failed: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

@MainActor private final class HostWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func beginSheet(
        _ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        sheetWindow.alphaValue = 0
        sheetWindow.ignoresMouseEvents = true
        sheetWindow.animationBehavior = .none
        super.beginSheet(sheetWindow, completionHandler: handler)
    }
}

@MainActor private final class Probe: ObservableObject {
    @Published var presented: MachineDraft?
    var results = [MachineData]()
}

private struct Fixture {
    let clips = [Clip(id: "still", name: "Still"), Clip(id: "fly", name: "Fly")]
    let layers = [Layer(id: "bird", name: "Bird", type: .ellipse)]
    let model = MachineData(
        states: [
            .init(id: "idle", name: "Idle", clipId: "still"),
            .init(id: "flight", name: "Flight", clipId: "fly", x: 220),
        ], entry: "idle",
        inputs: [
            .init(id: "speed", name: "Speed", type: .number, initial: 2),
            .init(id: "show", name: "Visible", type: .boolean),
            .init(id: "launch", name: "Launch", type: .trigger),
        ],
        transitions: [
            .init(
                id: "forward", from: "idle", to: "flight",
                conditions: [
                    .init(inputId: "speed", comparison: .greater, value: 3),
                    .init(inputId: "show"), .init(inputId: "launch"),
                ], exit: 0),
            .init(id: "back", from: "flight", to: "idle"),
        ],
        listeners: [
            .init(id: "pace", layerId: "bird", inputId: "speed", value: 4),
            .init(id: "hide", inputId: "show", toggle: true),
            .init(id: "start", inputId: "launch"),
        ],
        bindings: [
            .init(id: "position", inputId: "speed", layerId: "bird", prop: .x, multiplier: 8, offset: 24),
            .init(id: "visible", inputId: "show", layerId: "bird", prop: .opacity),
        ])
    func draft(_ kind: MachineDraft.Kind, _ id: ID, new: Bool = false) -> MachineDraft {
        MachineDraft(id: id, kind: kind, data: model, isNew: new)
    }
    func validate(_ machine: MachineData) throws {
        try Project(boards: [Artboard(layers: layers, clips: clips, machine: machine)]).validate()
    }
}

private struct SheetRoot: View {
    @ObservedObject var probe: Probe
    let f: Fixture
    var body: some View {
        Color.clear.frame(width: 620, height: 620)
            .sheet(item: $probe.presented) { item in
                MachineInspector(draft: item, clips: f.clips, layers: f.layers) { probe.results.append($0) }
            }
    }
}

@main @MainActor
private struct InspectorChecks {
    static let f = Fixture()
    static func check(_ value: Bool, _ context: String) throws {
        guard value else { throw Failed(context) }
    }

    static func drafts() throws {
        try f.validate(f.model)
        let samples: [MachineDraft] = [
            f.draft(.input, "speed"), f.draft(.listener, "pace"), f.draft(.binding, "position"),
            f.draft(.transition, "forward"), f.draft(.state, "idle"),
        ]
        for sample in samples {
            try check(sample.isValid, "Default \(sample.kind) rejected")
            var next = sample
            next.delete()
            try check(!next.isValid, "Removed \(sample.kind) is still valid")
            let clean = reconcileMachine(next.data, f.clips, f.layers)
            try f.validate(clean)
            try check(sample.data == f.model, "Draft leaked changes into the source")
            switch sample.kind {
            case .input:
                try check(
                    clean.inputs.map(\.id) == ["show", "launch"] && clean.transitions.map(\.id) == ["back"]
                        && clean.listeners.map(\.id) == ["hide", "start"]
                        && clean.bindings.map(\.id) == ["visible"],
                    "Input removal changed unrelated data or left references")
            case .listener:
                try check(clean.listeners.map(\.id) == ["hide", "start"], "Removed incorrect listeners")
            case .binding: try check(clean.bindings.map(\.id) == ["visible"], "Removed incorrect bindings")
            case .transition: try check(clean.transitions.map(\.id) == ["back"], "Removed incorrect edges")
            case .state:
                try check(
                    clean.entry == "flight" && clean.transitions.isEmpty && clean.states.count == 1,
                    "Entry state removal did not repair dependent edges")
            }
        }
        print(
            "PASS all five draft kinds accepted, deleted, reconciled and revalidated without mutating the source")
        var count = 0
        func reject(_ sample: MachineDraft, _ body: (inout MachineData) -> Void) throws {
            var edited = sample
            body(&edited.data)
            try check(!edited.isValid, "Invalid \(edited.kind) mutation \(count) accepted")
            count += 1
        }
        let input = samples[0], listener = samples[1], binding = samples[2], edge = samples[3], state = samples[4]
        try reject(input) { $0.inputs[0].name = " \n\t " }
        try reject(input) { $0.inputs[0].name = " vIsIbLe " }
        try reject(state) { $0.states[0].name = "\n " }
        try reject(binding) { $0.bindings[0].prop = .opacity }
        try reject(edge) { $0.transitions[0].to = "idle" }
        try reject(edge) { $0.transitions[0].exit = -0.1 }
        try reject(edge) { $0.transitions[0].duration = -1 }
        for v in [Double.nan, .infinity, -.infinity] {
            try reject(input) { $0.inputs[0].initial = v }
            try reject(listener) { $0.listeners[0].value = v }
            try reject(binding) { $0.bindings[0].multiplier = v }
            try reject(binding) { $0.bindings[0].offset = v }
            try reject(edge) { $0.transitions[0].conditions[0].value = v }
            try reject(edge) { $0.transitions[0].exit = v }
            try reject(edge) { $0.transitions[0].duration = v }
        }
        print(
            "PASS \(count) invalid drafts rejected, including duplicate inputs and bindings, invalid times and nonfinite values"
        )
    }

    static func pump(_ seconds: TimeInterval = 0.04) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func offscreen() throws -> HostWindow {
        let x = (NSScreen.screens.map { $0.frame.minX }.min() ?? 0) - 4096
        let w = HostWindow(
            contentRect: NSRect(x: x, y: 0, width: 620, height: 620),
            styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.ignoresMouseEvents = true
        w.alphaValue = 0
        w.animationBehavior = .none
        w.isExcludedFromWindowsMenu = true
        try check(!NSScreen.screens.contains { $0.frame.intersects(w.frame) }, "Unable to create offscreen host")
        return w
    }

    static func markup() throws {
        let w = try offscreen()
        defer { w.orderOut(nil); w.contentView = nil }
        var emptyName = f.draft(.input, "speed")
        emptyName.data.inputs[0].name = ""
        var badBinding = f.draft(.binding, "position")
        badBinding.data.bindings[0].prop = .opacity
        var sameState = f.draft(.transition, "forward")
        sameState.data.transitions[0].from = "flight"
        var priority = f.draft(.transition, "back")
        priority.data.transitions[1].from = "idle"
        priority.data.transitions[1].to = "flight"
        let samples: [MachineDraft] = [
            f.draft(.state, "idle"), f.draft(.state, "flight"),
            f.draft(.input, "speed"), f.draft(.input, "launch", new: true), f.draft(.input, "show"), emptyName,
            f.draft(.listener, "pace"), f.draft(.listener, "start"), f.draft(.listener, "hide"),
            f.draft(.binding, "position"), f.draft(.binding, "visible"), badBinding,
            f.draft(.transition, "forward"), f.draft(.transition, "back"), sameState, priority,
        ]
        for sample in samples {
            try autoreleasepool {
                var saved = false
                let view = NSHostingView(
                    rootView: MachineInspector(draft: sample, clips: f.clips, layers: f.layers) { _ in saved = true
                    })
                w.contentView = view
                let size = view.fittingSize
                try check(
                    abs(size.width - 432) < 1 && size.height > 100 && size.height <= 620,
                    "Invalid size \(size) for \(sample.kind)")
                w.setContentSize(size)
                w.makeKeyAndOrderFront(nil)
                pump()
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                    throw Failed("No bitmap for \(sample.kind)")
                }
                view.cacheDisplay(in: view.bounds, to: rep)
                guard let bytes = rep.bitmapData, rep.bitsPerPixel == 32 else {
                    throw Failed("Unexpected bitmap format")
                }
                defer { withExtendedLifetime(rep) {} }
                let pixels = UnsafeRawPointer(bytes).assumingMemoryBound(to: UInt32.self)
                var changed = 0
                for y in 0..<rep.pixelsHigh {
                    let row = y * rep.bytesPerRow / 4
                    for x in 0..<rep.pixelsWide where pixels[row + x] != pixels[0] { changed += 1 }
                }
                try check(changed > 500 && !saved, "Blank inspector or unexpected save on mount")
                print(
                    "PASS render \(sample.isNew ? "add" : "edit") \(sample.kind.rawValue) \(sample.id) valid=\(sample.isValid) \(Int(size.width))×\(Int(size.height)) pt"
                )
            }
        }
        print("PASS \(samples.count) distinct inspector layouts rendered without saving, no image files retained")
    }

    enum Key: String { case enter = "Return", cancel = "Escape" }
    static func keyboard(_ sample: MachineDraft, _ key: Key) throws {
        let w = try offscreen()
        let offscreenOrigin = w.frame.origin
        let probe = Probe()
        let host = NSHostingView(rootView: SheetRoot(probe: probe, f: f))
        w.contentView = host
        defer {
            probe.presented = nil
            if let child = w.attachedSheet { w.endSheet(child, returnCode: .cancel) }
            w.orderOut(nil)
            w.contentView = nil
        }
        w.makeKeyAndOrderFront(nil)
        pump()
        probe.presented = sample
        let deadline = Date().addingTimeInterval(2)
        while w.attachedSheet == nil && Date() < deadline { pump() }
        guard let sheet = w.attachedSheet else { throw Failed("No native sheet available for \(key.rawValue)") }
        sheet.alphaValue = 0
        sheet.ignoresMouseEvents = true
        sheet.animationBehavior = .none
        pump(0.25)
        // SwiftUI can initially position its transparent sheet on the main display.
        w.setFrameOrigin(offscreenOrigin)
        sheet.setFrameOrigin(offscreenOrigin)
        try check(
            w.alphaValue == 0 && sheet.alphaValue == 0
                && !NSScreen.screens.contains { $0.frame.intersects(sheet.frame) },
            "Sheet is not offscreen \(w.frame) / \(sheet.frame)")
        sheet.makeFirstResponder(nil)
        let chars = key == .enter ? "\r" : "\u{1B}"
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber, context: nil,
                characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
                keyCode: key == .enter ? 36 : 53)
        else { throw Failed("Could not synthesize \(key.rawValue)") }
        let shortcut = sheet.performKeyEquivalent(with: event)
        if !shortcut { sheet.sendEvent(event) }
        pump(0.42)
        let shouldCommit = key == .enter && sample.isValid
        let shouldClose = shouldCommit || key == .cancel
        try check(
            probe.results == (shouldCommit ? [sample.data] : []),
            "Unexpected save count or payload for \(key.rawValue) \(sample.kind.rawValue)")
        try check(
            (probe.presented == nil) == shouldClose && (w.attachedSheet == nil) == shouldClose,
            "Unexpected dismissal for \(key.rawValue) \(sample.kind.rawValue)")
        print(
            "PASS \(key.rawValue) \(sample.kind.rawValue) valid=\(sample.isValid), saved=\(probe.results.count), dismissed=\(shouldClose)"
        )
    }

    static func main() {
        do {
            try drafts()
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.prohibited)
            NSApp.appearance = NSAppearance(named: .darkAqua)
            var failed = 0
            func attempt(_ body: () throws -> Void) {
                do { try body() } catch {
                    failed += 1
                    print("FAIL \(error)")
                }
            }
            attempt { try markup() }
            var invalid = f.draft(.state, "flight")
            invalid.data.states[1].name = " "
            var edit = f.draft(.binding, "position")
            edit.data.bindings[0].multiplier = 5
            for item in [edit, f.draft(.input, "show", new: true), f.draft(.transition, "forward"), invalid] {
                attempt { try keyboard(item, .enter) }
            }
            attempt { try keyboard(edit, .cancel) }
            try check(failed == 0, "\(failed) inspector probe(s) failed")
            print("PASS local inspector qualification. No global events, VoiceOver or system settings were used.")
        } catch {
            print("FAIL \(error)")
            exit(1)
        }
    }
}

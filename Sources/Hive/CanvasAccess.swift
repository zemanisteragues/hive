#if os(macOS)
import SwiftUI

/// Bridge the window's Tools menu to this scene's native responder, even while
/// an inspector field has focus. Replacing an artboard replaces its canvas.
@MainActor
final class CanvasFocus {
    weak var view: StageCanvas?
    private var previewBoard: ID?

    func requestPreviewFocus(on board: ID) {
        previewBoard = board
        focusPreviewIfReady()
    }

    // A sheet can finish dismissing before SwiftUI replaces the old artboard.
    // A reused canvas is already attached. A new one completes the request
    // from viewDidMoveToWindow, even if it arrives several run loops later.
    func focusPreviewIfReady() {
        guard let board = previewBoard, let view, view.boardId == board, view.window != nil else { return }
        previewBoard = nil
        RunLoop.main.perform { [weak self, weak view] in
            MainActor.assumeIsolated {
                guard let view, self?.view === view, view.editor.preview, view.editor.boardId == board else {
                    return
                }
                _ = self?.focus()
            }
        }
    }

    @discardableResult
    func focus() -> Bool {
        guard let view, let window = view.window, window.attachedSheet == nil else { return false }
        return window.makeFirstResponder(view)
    }
}

private struct CanvasFocusKey: FocusedValueKey {
    typealias Value = CanvasFocus
}
extension FocusedValues {
    var canvasFocus: CanvasFocus? {
        get { self[CanvasFocusKey.self] }
        set { self[CanvasFocusKey.self] = newValue }
    }
}

extension StageCanvas {
    private var active: Bool { editor.machineActive || editor.preview }
    private var canInsert: Bool { !active && (editor.tool.shape || editor.tool == .text) }

    /// Use listener order and keep preview navigation independent of the
    /// editor selection. A nil listener target is the whole artboard.
    private var targets: [ID?] {
        if !active { return editor.board.layers.reversed().map(\.id) }
        guard editor.machineActive else { return [] }
        let pose = editor.scene
        var seen = Set<ID?>()
        var result: [ID?] = []
        for listener in editor.board.machine.listeners {
            guard [.pointerDown, .pointerUp, .click].contains(listener.event),
                seen.insert(listener.layerId).inserted
            else { continue }
            if let id = listener.layerId {
                guard pose[id] != nil,
                    pose.lineage(id).allSatisfy({ ancestor in
                        guard let layer = pose[ancestor] else { return false }
                        return !layer.hidden && layer.opacity > 0 && abs(layer.scaleX * layer.scaleY) >= 1e-10
                    })
                else { continue }
            }
            result.append(listener.layerId)
        }
        return result
    }

    private func previewTarget(in choices: [ID?]) -> ID? {
        if let previewIndex, choices.indices.contains(previewIndex) { return choices[previewIndex] }
        return choices.first ?? nil
    }

    private var targetName: String? {
        let choices = targets
        guard !choices.isEmpty else { return nil }
        if let id = previewTarget(in: choices) {
            return editor.board.layers.first { $0.id == id }?.name
        }
        return editor.board.name
    }

    var canvasValue: String {
        if let player = editor.player {
            let state = editor.board.machine.states.first { $0.id == player.stateId }?.name ?? "Running"
            return [state, targetName.map { "Control \($0)" }].compactMap { $0 }.joined(separator: ", ")
        }
        var values = [editor.preview ? "Preview" : editor.mode.rawValue]
        if editor.isAnimating || editor.preview {
            values.append("\(editor.clip.name), frame \(editor.currentFrame) of \(editor.clip.duration)")
        }
        if editor.playing { values.append("Playing") }
        if !editor.preview {
            if let layer = editor.scene[editor.selection.last] {
                values.append("\(layer.name), X \(layer.x.formatted()), Y \(layer.y.formatted())")
                if layer.locked { values.append("Locked") }
                if layer.hidden { values.append("Hidden") }
            } else {
                values.append("No layer selected")
            }
        }
        return values.joined(separator: ", ")
    }

    @discardableResult
    func moveCanvasSelection(by step: Int) -> Bool {
        let choices = targets
        guard !choices.isEmpty else { return false }
        let current = active ? previewIndex ?? 0 : choices.firstIndex(of: editor.selection.last)
        let start = current ?? (step < 0 ? 0 : -1)
        let next = (start + step + choices.count) % choices.count
        if active {
            previewIndex = next
            if let name = targetName { editor.notify(name) }
        } else if let id = choices[next] {
            editor.select([id])
        }
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }

    @discardableResult
    func performCanvasAction() -> Bool {
        if active {
            let choices = targets
            guard !choices.isEmpty else { return false }
            let ids = editor.scene.lineage(previewTarget(in: choices))
            editor.send(.pointerDown, ids)
            editor.send(.pointerUp, ids)
            editor.send(.click, ids)
        } else {
            guard canInsert else { return false }
            editor.stop()
            let center = CGPoint(x: editor.board.width / 2, y: editor.board.height / 2)
            editor.insert([shape(from: center, at: center, square: false, tool: editor.tool)])
        }
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }

    var canvasActions: [NSAccessibilityCustomAction] {
        var result: [NSAccessibilityCustomAction] = []
        func action(_ name: String, _ perform: @escaping (StageCanvas) -> Bool) {
            result.append(
                NSAccessibilityCustomAction(name: name) { [weak self] in
                    guard let self else { return false }
                    return perform(self)
                })
        }
        if active, let name = targetName {
            action("Activate \(name)") { $0.performCanvasAction() }
        } else if canInsert {
            action("Insert \(editor.tool.label) at center") { $0.performCanvasAction() }
        }
        if !targets.isEmpty {
            action(active ? "Next control" : "Next layer") { $0.moveCanvasSelection(by: 1) }
            action(active ? "Previous control" : "Previous layer") { $0.moveCanvasSelection(by: -1) }
        }
        action(active ? "Stop preview" : editor.playing ? "Pause" : "Play") {
            if $0.active { $0.editor.stop() } else { $0.editor.togglePlay() }
            return true
        }
        return result
    }
}
#endif

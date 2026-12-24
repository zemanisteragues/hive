#if os(macOS)
import SwiftUI

struct ScriptSection: View {
    let editor: Editor
    let layer: Layer
    @State private var editing = false
    var body: some View {
        HStack {
            Label("Script", systemImage: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button(layer.script == nil ? "Add…" : "Edit…") {
                editor.stop(); editing = true
            }
        }
        .padding(15).overlay(alignment: .bottom) { UI.line.frame(height: 1) }
        .sheet(isPresented: $editing) { ScriptEditor(editor: editor, layer: layer) }
    }
}

private struct ScriptEditor: View {
    let editor: Editor
    let layer: Layer
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    init(editor: Editor, layer: Layer) {
        self.editor = editor
        self.layer = layer
        _text = State(
            initialValue: layer.script ?? "let wave = sin(progress * tau)\nrotation = rotation + 12 * wave")
    }
    var body: some View {
        let result = Result { try MotionScript(text) }
        VStack(alignment: .leading, spacing: 14) {
            Label(layer.name, systemImage: "chevron.left.forwardslash.chevron.right").font(.title3.bold())
            Text("Runs after keyframes during animation and preview. Use one assignment per line.")
                .foregroundStyle(UI.muted)
            TextEditor(text: $text).font(.system(size: 14, design: .monospaced))
                .scrollContentBackground(.hidden).padding(12)
                .background(UI.stage, in: RoundedRectangle(cornerRadius: 8))
            switch result {
            case .success(let program):
                let missing = program.inputs.subtracting(editor.board.machine.inputs.map(\.name))
                if missing.isEmpty {
                    Label(
                        "Drives " + program.outputs.map(\.rawValue).sorted().joined(separator: ", "),
                        systemImage: "checkmark.circle"
                    ).foregroundStyle(.green)
                } else {
                    Text("Missing inputs use zero · " + missing.sorted().joined(separator: ", ")).foregroundStyle(
                        .orange)
                }
            case .failure(let error):
                Text(error.localizedDescription).foregroundStyle(.orange)
            }
            Text("time (seconds)    frame    progress (0–1)    pi    tau    input(\"Name\")")
            Text("sin   cos   abs   min   max   clamp   mix   choose   sqrt   round   floor   ceil")
                .foregroundStyle(UI.muted)
            HStack {
                if layer.script != nil {
                    Button("Remove", role: .destructive) {
                        editor.updateLayer(layer.id) { $0.script = nil }
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    editor.updateLayer(layer.id) { $0.script = text }
                    editor.setMode(.animate)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled((try? result.get()) == nil)
            }
        }.padding(24).frame(width: 550, height: 420).background(UI.panel)
    }
}
#endif

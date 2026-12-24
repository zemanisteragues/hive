#if os(macOS)
import SwiftUI

/// Edits are local until Save, so a sheet creates at most one undo step.
struct MachineDraft: Identifiable {
    enum Kind: String { case input, listener, binding, transition, state }
    var id: ID
    var kind: Kind
    var data: MachineData
    var isNew = false

    var isValid: Bool {
        switch kind {
        case .input:
            guard let input = data.inputs.first(where: { $0.id == id }) else { return false }
            let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && input.initial.isFinite
                && !data.inputs.contains {
                    $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
                }
        case .listener:
            return data.listeners.first { $0.id == id }?.value.isFinite == true
        case .binding:
            guard let link = data.bindings.first(where: { $0.id == id }) else { return false }
            return link.multiplier.isFinite && link.offset.isFinite
                && !data.bindings.contains {
                    $0.id != id && $0.layerId == link.layerId && $0.prop == link.prop
                }
        case .state:
            return data.states.first { $0.id == id }?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                == false
        case .transition:
            guard let t = data.transitions.first(where: { $0.id == id }) else { return false }
            return t.from != t.to && t.exit.isFinite && t.duration.isFinite && t.exit >= 0 && t.duration >= 0
                && t.conditions.allSatisfy { $0.value.isFinite }
        }
    }

    mutating func delete() {
        switch kind {
        case .state: data.states.removeAll { $0.id == id }
        case .input: data.inputs.removeAll { $0.id == id }
        case .listener: data.listeners.removeAll { $0.id == id }
        case .binding: data.bindings.removeAll { $0.id == id }
        case .transition: data.transitions.removeAll { $0.id == id }
        }
    }
}

struct MachineInspector: View {
    @State var draft: MachineDraft
    let clips: [Clip]
    let layers: [Layer]
    let onSave: (MachineData) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var title: String { (draft.isNew ? "Add " : "Edit ") + draft.kind.rawValue }

    private var deleteMessage: String {
        switch draft.kind {
        case .input: "This also removes listeners, bindings and transitions that use this input."
        case .state: "This also removes transitions connected to the state. Its timeline will remain available."
        default: "You can undo this change after closing the sheet."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.bold())
            contents
            Divider()
            HStack {
                if !draft.isNew {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                        .foregroundStyle(.red)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(draft.isNew ? "Add" : "Save") { save() }
                    .disabled(!draft.isValid)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 432)
        .background(UI.panel)
        .tint(UI.accent)
        .buttonStyle(.automatic)
        .confirmationDialog("Delete \(draft.kind.rawValue)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                var next = draft
                next.delete()
                dismiss()
                onSave(reconcileMachine(next.data, clips, layers))
            }
        } message: {
            Text(deleteMessage)
        }
    }

    private func save() {
        dismiss()
        onSave(reconcileMachine(draft.data, clips, layers))
    }

    @ViewBuilder private var contents: some View {
        switch draft.kind {
        case .input:
            if let i = draft.data.inputs.firstIndex(where: { $0.id == draft.id }) {
                inputEditor($draft.data.inputs[i])
            }
        case .state:
            if let i = draft.data.states.firstIndex(where: { $0.id == draft.id }) {
                stateEditor($draft.data.states[i])
            }
        case .listener:
            if let i = draft.data.listeners.firstIndex(where: { $0.id == draft.id }) {
                listenerEditor($draft.data.listeners[i])
            }
        case .binding:
            if let i = draft.data.bindings.firstIndex(where: { $0.id == draft.id }) {
                bindingEditor($draft.data.bindings[i])
            }
        case .transition:
            if let i = draft.data.transitions.firstIndex(where: { $0.id == draft.id }) {
                transitionEditor($draft.data.transitions[i])
            }
        }
    }

    @ViewBuilder private func stateEditor(_ item: Binding<MachineState>) -> some View {
        LabeledContent("Name") { TextField("Name", text: item.name).frame(width: 252) }
        Picker("Timeline", selection: item.clipId) {
            ForEach(clips) { clip in Text(clip.name).tag(clip.id) }
        }
        if draft.data.entry == draft.id {
            Label("Entry state", systemImage: "flag.fill").foregroundStyle(.mint)
        } else {
            Button("Make entry state") { draft.data.entry = draft.id }
        }
    }

    @ViewBuilder private func inputEditor(_ item: Binding<MachineInput>) -> some View {
        LabeledContent("Name") { TextField("Unique name", text: item.name).frame(width: 252) }
        LabeledContent("Type", value: item.wrappedValue.type.rawValue)
        if draft.isValid == false {
            Text("Enter a unique name and a valid initial value.").foregroundStyle(.orange).font(.caption)
        }
        switch item.wrappedValue.type {
        case .trigger:
            Text("A trigger fires once. Use Fire to test it in the preview.").foregroundStyle(UI.muted)
        case .number:
            LabeledContent("Initial value") { numericField(item.initial) }
        case .boolean:
            Toggle(
                "Initially on",
                isOn: Binding(
                    get: { item.wrappedValue.initial != 0 },
                    set: { item.wrappedValue.initial = $0 ? 1 : 0 }))
        }
    }

    private func numericField(_ value: Binding<Double>) -> some View {
        TextField("0", value: value, format: .number.precision(.fractionLength(0...5)))
            .multilineTextAlignment(.trailing)
            .frame(width: 80)
    }

    private func inputSelector(_ inputId: Binding<ID>) -> some View {
        Picker("Input", selection: inputId) {
            ForEach(draft.data.inputs) { input in Text(input.name).tag(input.id) }
        }
    }

    @ViewBuilder private func bindingEditor(_ item: Binding<MachineBinding>) -> some View {
        let link = item.wrappedValue
        let input = draft.data.inputs.first { $0.id == link.inputId }
        Picker("Input", selection: item.inputId) {
            ForEach(draft.data.inputs.filter { $0.type != .trigger }) { source in
                Text("\(source.name)  ·  \(source.type.rawValue)").tag(source.id)
            }
        }
        Picker("Layer", selection: item.layerId) {
            ForEach(layers.indices.reversed(), id: \.self) { i in
                Text("\(layers[i].name)  ·  \(i + 1)").tag(layers[i].id)
            }
        }
        Picker("Property", selection: item.prop) {
            ForEach(AnimProp.allCases, id: \.self) { prop in Text(prop.label).tag(prop) }
        }
        Divider()
        HStack {
            LabeledContent("Multiplier") { numericField(item.multiplier) }
            Spacer(minLength: 28)
            LabeledContent("Offset") { numericField(item.offset) }
        }
        if !draft.isValid {
            Text("Use finite numbers and only one binding per layer property.").foregroundStyle(.orange)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(link.prop.label) = input × \(link.multiplier.formatted()) + \(link.offset.formatted())")
                    .fontWeight(.medium)
                if input?.type == .boolean, let off = link.output(0), let on = link.output(1) {
                    Text("False → \(off.formatted())     True → \(on.formatted())").foregroundStyle(UI.accent)
                }
                Text("This value overrides the animated property while the state machine runs.")
                    .foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
            }.font(.callout)
        }
    }

    @ViewBuilder private func listenerEditor(_ item: Binding<MachineListener>) -> some View {
        Picker("Target", selection: item.layerId) {
            Text("Entire artboard").tag(nil as ID?)
            ForEach(layers.reversed()) { layer in Text(layer.name).tag(Optional(layer.id)) }
        }
        Picker("Event", selection: item.event) {
            ForEach(MachineEvent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        Divider()
        inputSelector(item.inputId)
            .onChange(of: item.wrappedValue.inputId) {
                item.wrappedValue.toggle = false
                item.wrappedValue.value = 1
            }
        if let input = draft.data.inputs.first(where: { $0.id == item.wrappedValue.inputId }) {
            switch input.type {
            case .number:
                LabeledContent("Set value") { numericField(item.value) }
            case .boolean:
                Picker(
                    "Action",
                    selection: Binding(
                        get: { item.wrappedValue.toggle ? 2.0 : item.wrappedValue.value },
                        set: { value in
                            item.wrappedValue.toggle = value == 2
                            item.wrappedValue.value = value == 0 ? 0 : 1
                        })
                ) {
                    Text("Set true").tag(1.0)
                    Text("Set false").tag(0.0)
                    Text("Toggle").tag(2.0)
                }
            case .trigger:
                Text("Fire \(input.name) when this event occurs.").foregroundStyle(UI.muted)
            }
        }
    }

    @ViewBuilder private func conditionRow(_ item: Binding<MachineCondition>, edge: Binding<MachineTransition>)
        -> some View
    {
        HStack(spacing: 6) {
            inputSelector(item.inputId)
                .labelsHidden()
                .frame(width: 152)
                .onChange(of: item.wrappedValue.inputId) {
                    item.wrappedValue.comparison = .equal
                    item.wrappedValue.value = 1
                }
            if let input = draft.data.inputs.first(where: { $0.id == item.wrappedValue.inputId }) {
                switch input.type {
                case .trigger: Text("fires").foregroundStyle(UI.muted)
                case .boolean:
                    Picker("Value", selection: item.value) {
                        Text("is true").tag(1.0)
                        Text("is false").tag(0.0)
                    }.labelsHidden().frame(width: 120)
                case .number:
                    Picker("Comparison", selection: item.comparison) {
                        ForEach(MachineCondition.Comparison.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 60)
                    numericField(item.value)
                }
            }
            Spacer()
            Button {
                let id = item.wrappedValue.id
                edge.wrappedValue.conditions.removeAll { $0.id == id }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain).help("Remove condition")
        }
    }

    @ViewBuilder private func transitionEditor(_ item: Binding<MachineTransition>) -> some View {
        HStack {
            Picker("From", selection: item.from) {
                ForEach(draft.data.states) { state in Text(state.name).tag(state.id) }
            }
            Picker("To", selection: item.to) {
                ForEach(draft.data.states) { state in Text(state.name).tag(state.id) }
            }
        }
        if item.wrappedValue.from == item.wrappedValue.to {
            Text("Choose a different destination state.").foregroundStyle(.orange)
        }
        HStack {
            LabeledContent("Exit time") {
                numericField(
                    Binding(
                        get: { item.wrappedValue.exit * 100 },
                        set: { item.wrappedValue.exit = $0 / 100 }))
                Text("%")
            }
            Spacer(minLength: 28)
            LabeledContent("Blend") {
                numericField(item.duration); Text("ms")
            }
        }
        Text(
            "Exit time is the earliest point a transition can start. Use 0% for immediate responses or 100% to finish one cycle."
        )
        .font(.callout).foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
        Divider()
        HStack {
            Text("Conditions").fontWeight(.semibold)
            Text("Match all").font(.caption).foregroundStyle(UI.muted)
            Spacer()
            Button {
                guard let input = draft.data.inputs.first else { return }
                if item.wrappedValue.conditions.isEmpty && draft.isNew { item.wrappedValue.exit = 0 }
                item.wrappedValue.conditions.append(MachineCondition(inputId: input.id))
            } label: {
                Label("Condition", systemImage: "plus")
            }
            .disabled(draft.data.inputs.isEmpty)
        }
        if item.wrappedValue.conditions.isEmpty {
            Text(
                draft.data.inputs.isEmpty
                    ? "Add inputs to build conditions. This transition currently uses exit time alone."
                    : "This transition depends only on exit time."
            )
            .font(.callout).foregroundStyle(UI.muted)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(item.conditions) { binding in conditionRow(binding, edge: item) }
                }.padding(.vertical, 2)
            }
            .frame(height: min(146, 32 * Double(item.wrappedValue.conditions.count)))
        }
        if let first = draft.data.transitions.firstIndex(where: { $0.from == item.wrappedValue.from }),
            draft.data.transitions[first].id != draft.id
        {
            Button("Check this transition first") {
                if let current = draft.data.transitions.firstIndex(where: { $0.id == draft.id }) {
                    draft.data.transitions.move(fromOffsets: IndexSet(integer: current), toOffset: first)
                }
            }
        }
    }
}
#endif

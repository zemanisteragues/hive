#if os(macOS)
import SwiftUI

private extension MachineInput.Kind {
    var icon: String {
        switch self {
        case .number: "number"
        case .boolean: "switch.2"
        case .trigger: "bolt.fill"
        }
    }
}

struct MachineView: View {
    let data: MachineData
    let clips: [Clip]
    let layers: [Layer]
    let player: MachinePlayer?
    let onChange: (MachineData) -> Void
    let onPlayer: (MachinePlayer?) -> Void

    @State private var editor: MachineDraft?
    private enum Tab: String { case inputs = "Inputs", listeners = "Listeners", bindings = "Bindings" }
    @State private var selectedTab: Tab = .inputs
    @State private var connecting = false
    @State private var source: ID?
    @State private var camera: MachineCamera?

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: UI.left - 1)
            UI.line.frame(width: 1)
            GeometryReader { proxy in
                let size = CGSize(width: proxy.size.width, height: max(1, proxy.size.height - 41))
                let view = camera ?? MachineCamera.fit(data, size: size)
                VStack(spacing: 0) {
                    header(view)
                    UI.line.frame(height: 1)
                    MachineGraph(
                        data: data, clips: clips, player: player, camera: view,
                        connecting: connecting, source: source, onCamera: { camera = $0 },
                        onEdit: { editor = $0 }, onChange: commit, onConnect: connect
                    )
                    .frame(width: size.width, height: size.height)
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(UI.text)
        .background(UI.panel)
        .onChange(of: data.states.map(\.id)) {
            camera = nil
            connect(nil)
        }
        .sheet(item: $editor) { draft in
            MachineInspector(draft: draft, clips: clips, layers: layers, onSave: commit)
        }
    }

    private func commit(_ next: MachineData) {
        if next == data { return }
        if player != nil { onPlayer(nil) }
        onChange(next)
    }

    private func connect(_ id: ID?) {
        guard let id else {
            source = nil
            connecting = false
            return
        }
        guard let from = source else {
            source = id
            connecting = true
            return
        }
        if from == id { return }
        var draft = data
        let edge = MachineTransition(from: from, to: id)
        draft.transitions.append(edge)
        editor = MachineDraft(id: edge.id, kind: .transition, data: draft, isNew: true)
        source = nil
        connecting = false
    }

    private func addState(_ clip: Clip) {
        var next = data
        var state = MachineState(name: clip.name, clipId: clip.id)
        var n = 1
        while data.states.contains(where: { $0.name == state.name }) {
            n += 1
            state.name = "\(clip.name) \(n)"
        }
        let left = data.states.map(\.x).min() ?? 0
        let top = data.states.map(\.y).min() ?? 0
        var slot = 0
        repeat {
            state.x = left + Double(slot % 3) * 328
            state.y = top + Double(slot / 3) * 156
            slot += 1
        } while data.states.contains { abs($0.x - state.x) < 190 && abs($0.y - state.y) < 100 }
        if next.states.isEmpty { next.entry = state.id }
        next.states.append(state)
        commit(next)
    }

    private func addInput(_ type: MachineInput.Kind) {
        var next = data
        var item = MachineInput(name: type.rawValue, type: type)
        var n = 1
        while data.inputs.contains(where: { $0.name == item.name }) {
            n += 1
            item.name = "\(type.rawValue) \(n)"
        }
        next.inputs.append(item)
        editor = MachineDraft(id: item.id, kind: .input, data: next, isNew: true)
    }

    private func addListener() {
        guard let input = data.inputs.first else { return }
        var next = data
        let listener = MachineListener(inputId: input.id)
        next.listeners.append(listener)
        editor = MachineDraft(id: listener.id, kind: .listener, data: next, isNew: true)
    }

    private var bindingSource: MachineInput? {
        data.inputs.first { $0.type != .trigger }
    }

    private func addBinding() {
        guard let input = bindingSource, let layer = layers.last(where: { !$0.locked }) ?? layers.last else {
            return
        }
        var next = data
        let used = Set(data.bindings.filter { $0.layerId == layer.id }.map(\.prop))
        let prop = ([AnimProp.opacity] + AnimProp.allCases).first { !used.contains($0) } ?? .opacity
        let link = MachineBinding(inputId: input.id, layerId: layer.id, prop: prop)
        next.bindings.append(link)
        editor = MachineDraft(id: link.id, kind: .binding, data: next, isNew: true)
    }

    private func testInput(_ input: MachineInput, value: Double) {
        guard !data.states.isEmpty else { return }
        onPlayer(setMachineInput(data, player ?? startMachine(data), input.id, value))
    }

    private func header(_ view: MachineCamera) -> some View {
        HStack(spacing: 14) {
            Button {
                onPlayer(player == nil ? startMachine(data) : nil)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: player == nil ? "play.fill" : "stop.fill").font(.system(size: 10))
                    Text(player == nil ? "Run" : "Stop").fontWeight(.semibold)
                }
                .frame(width: 68, height: 24)
                .foregroundStyle(UI.stage)
                .background(
                    player == nil ? UI.accent : Color(hex: "F59191"), in: RoundedRectangle(cornerRadius: 5))
            }
            .disabled(data.states.isEmpty)
            .help(player == nil ? "Preview interactions on the artboard" : "Stop preview and reset inputs")
            if connecting {
                Text(source == nil ? "Choose a source state" : "Choose a destination")
                    .foregroundStyle(UI.accent)
            } else if let current = data.states.first(where: { $0.id == player?.stateId }) {
                Label(current.name, systemImage: "circle.fill").foregroundStyle(.mint)
            } else {
                Text("\(data.states.count) \(data.states.count == 1 ? "state" : "states")")
                    .foregroundStyle(UI.muted)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(clips) { clip in Button(clip.name) { addState(clip) } }
            } label: {
                Label("Add state", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize().disabled(clips.isEmpty)
            .help("Choose a timeline for the new state")
            Button {
                source = nil
                connecting.toggle()
            } label: {
                Label(
                    connecting ? "Cancel" : "Connect",
                    systemImage: connecting ? "xmark" : "arrow.right"
                )
                .foregroundStyle(connecting ? UI.accent : UI.text)
            }
            .fixedSize().disabled(data.states.count < 2)
            .help("Connect two states with a transition")
            UI.line.frame(width: 1, height: 20)
            HStack(spacing: 4) {
                Button {
                    camera = view.zoomed(0.8)
                } label: {
                    Image(systemName: "minus").frame(width: 20, height: 23)
                }.help("Zoom out")
                Button {
                    camera = nil
                } label: {
                    Text(view.scale.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit().frame(width: 42, height: 23)
                }.help("Fit graph")
                Button {
                    camera = view.zoomed(1.25)
                } label: {
                    Image(systemName: "plus").frame(width: 20, height: 23)
                }.help("Zoom in")
            }
        }
        .lineLimit(1).padding(.horizontal, 14)
        .frame(height: 40)
    }

    private func tab(_ tab: Tab) -> some View {
        Button {
            selectedTab = tab
        } label: {
            Text(tab.rawValue)
                .fontWeight(.semibold)
                .foregroundStyle(selectedTab == tab ? UI.text : UI.muted)
                .frame(height: 40)
                .overlay(alignment: .bottom) {
                    if selectedTab == tab { UI.accent.frame(height: 2) }
                }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                tab(.inputs)
                tab(.listeners)
                tab(.bindings)
                Spacer(minLength: 0)
                if selectedTab == .bindings {
                    Button(action: addBinding) {
                        Image(systemName: "plus").frame(width: 22, height: 24)
                    }
                    .disabled(layers.isEmpty || bindingSource == nil)
                    .help("Bind an input to a layer property")
                } else if selectedTab == .listeners {
                    Button(action: addListener) {
                        Image(systemName: "plus").frame(width: 22, height: 24)
                    }
                    .disabled(data.inputs.isEmpty)
                    .help(data.inputs.isEmpty ? "Add an input first" : "Add listener")
                } else {
                    Menu {
                        ForEach(MachineInput.Kind.allCases, id: \.self) { kind in
                            Button {
                                addInput(kind)
                            } label: {
                                Label(kind.rawValue, systemImage: kind.icon)
                            }
                        }
                    } label: {
                        Image(systemName: "plus").frame(width: 22, height: 24)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Add input")
                }
            }
            .padding(.horizontal, 11)
            UI.line.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if selectedTab == .bindings {
                        if bindingSource == nil {
                            Text("Add a number or boolean input to drive a layer property.").foregroundStyle(
                                UI.muted)
                        } else if layers.isEmpty {
                            Text("Add a layer to bind a property.").foregroundStyle(UI.muted)
                        } else if data.bindings.isEmpty {
                            Button(action: addBinding) {
                                Label("Add binding", systemImage: "plus").foregroundStyle(UI.accent)
                            }
                        } else {
                            ForEach(data.bindings) { bindingRow($0) }
                        }
                    } else if data.inputs.isEmpty {
                        if selectedTab == .listeners {
                            Text("Add an input first, then connect it to a pointer event.").foregroundStyle(
                                UI.muted)
                        } else {
                            Text("Add an input to control transitions.").foregroundStyle(UI.muted)
                        }
                    } else if selectedTab == .listeners {
                        ForEach(data.listeners) { listenerRow($0) }
                        if data.listeners.isEmpty {
                            Button(action: addListener) {
                                Label("Add listener", systemImage: "plus").foregroundStyle(UI.accent)
                            }
                        }
                    } else {
                        ForEach(data.inputs) { inputRow($0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
    }

    private func bindingRow(_ item: MachineBinding) -> some View {
        let target = layers.first { $0.id == item.layerId }?.name ?? ""
        let source = data.inputs.first { $0.id == item.inputId }?.name ?? ""
        return Button {
            editor = MachineDraft(id: item.id, kind: .binding, data: data)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "link").foregroundStyle(UI.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(source) → \(item.prop.label)")
                    Text(target).foregroundStyle(UI.muted).font(.caption)
                }
                Spacer(minLength: 0)
                if let input = player?.inputs[item.inputId], let value = item.output(input) {
                    Text(value.formatted(.number.precision(.fractionLength(0...3))))
                        .monospacedDigit().foregroundStyle(UI.accent)
                } else {
                    Image(systemName: "pencil").foregroundStyle(UI.muted)
                }
            }
            .lineLimit(1).padding(.vertical, 4).contentShape(Rectangle())
        }.help("Edit binding • \(source) → \(target) • \(item.prop.label)")
    }

    private func listenerRow(_ item: MachineListener) -> some View {
        let target = layers.first { $0.id == item.layerId }?.name ?? "Entire artboard"
        let input = data.inputs.first { $0.id == item.inputId }
        return Button {
            editor = MachineDraft(id: item.id, kind: .listener, data: data)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "cursorarrow.click").foregroundStyle(UI.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(item.event.rawValue) → \(input?.name ?? "")")
                    Text(target).foregroundStyle(UI.muted).font(.caption)
                }
                Spacer(minLength: 0)
                Image(systemName: "pencil").foregroundStyle(UI.muted)
            }
            .lineLimit(1).padding(.vertical, 4)
            .contentShape(Rectangle())
        }.help("Edit listener")
    }

    private func inputRow(_ item: MachineInput) -> some View {
        let value = player?.inputs[item.id] ?? item.initial
        return HStack(spacing: 8) {
            Button {
                editor = MachineDraft(id: item.id, kind: .input, data: data)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: item.type.icon).foregroundStyle(UI.accent).frame(width: 14)
                    Text(item.name).lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .help("Edit \(item.name)")
            Group {
                switch item.type {
                case .number:
                    TextField(
                        "0", value: Binding(get: { value }, set: { testInput(item, value: $0) }), format: .number
                    )
                    .multilineTextAlignment(.trailing).frame(width: 64)
                case .boolean:
                    Toggle("", isOn: Binding(get: { value != 0 }, set: { testInput(item, value: $0 ? 1 : 0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(UI.accent)
                case .trigger:
                    Button {
                        testInput(item, value: 1)
                    } label: {
                        Text("Fire").font(.system(size: 11, weight: .medium))
                            .foregroundStyle(UI.accent)
                            .frame(width: 44, height: 21)
                            .background(UI.selected, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
            .disabled(data.states.isEmpty).help("Preview \(item.name)")
        }.frame(height: 28)
    }
}
#endif

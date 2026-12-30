#if os(macOS)
import SwiftUI

struct ValueField: View {
    var label: String
    var value: Double
    var suffix = ""
    var commit: (Double) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool
    private var string: String {
        value.formatted(
            .number.grouping(.never).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX")))
    }
    var body: some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(UI.muted).font(.system(size: 11, weight: .medium)).fixedSize()
            TextField("", text: Binding(get: { focused ? draft : string }, set: { draft = $0 }))
                .focused($focused).textFieldStyle(.plain).monospacedDigit()
                .accessibilityLabel(label)
                .onSubmit { focused = false }
                .onChange(of: focused) {
                    if focused {
                        draft = string
                    } else if let v = Double(draft), v.isFinite, abs(v) < 1e8, draft != string {
                        commit(v)
                    }
                }
            if !suffix.isEmpty { Text(suffix).foregroundStyle(UI.muted).fixedSize() }
        }.padding(.horizontal, 8).frame(height: 28)
            .background(UI.field, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(focused ? UI.accent : .clear))
    }
}

struct Inspector: View {
    let editor: Editor
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let selected = editor.selected {
                    let l =
                        editor.isAnimating
                        ? AnimationEngine.sample(selected, clip: editor.clip, frame: editor.frame) : selected
                    layerHeader(l)
                    VStack(spacing: 0) {
                        transform(l)
                        appearance(l)
                        if l.type == .text { typography(l) }
                        if ![.group, .image].contains(l.type) { paints(l) }
                        parenting(l)
                        ScriptSection(editor: editor, layer: selected)
                        LayoutSection(editor: editor, layer: selected)
                        ConstraintSection(editor: editor, layer: l)
                        if MeshDeformation.supports(selected) { MeshSection(editor: editor, layer: selected) }
                    }.disabled(l.locked).opacity(l.locked ? 0.55 : 1)
                } else {
                    boardInspector
                    if editor.board.game != nil { GameSection(editor: editor) }
                }
            }.padding(.bottom, 20)
        }.background(UI.panel)
    }
    private func layerHeader(_ l: Layer) -> some View {
        HStack(spacing: 9) {
            Image(systemName: l.type.symbol).foregroundStyle(UI.accent)
            TextField("Layer name", text: layerBinding(l, \.name)).textFieldStyle(.plain).fontWeight(.semibold)
            IconButton(
                l.locked ? "lock.fill" : "lock.open", l.locked ? "Unlock layer" : "Lock layer", active: l.locked,
                size: 12, width: 20
            ) {
                editor.updateLayer(l.id) { $0.locked.toggle() }
            }
            IconButton(
                l.hidden ? "eye.slash" : "eye", l.hidden ? "Show layer" : "Hide layer", active: l.hidden, size: 13,
                width: 20
            ) {
                editor.updateLayer(l.id) { $0.hidden.toggle() }
            }
        }.frame(height: 43).padding(.horizontal, 15).overlay(alignment: .bottom) { UI.line.frame(height: 1) }
    }
    private func layerBinding<T>(_ layer: Layer, _ key: WritableKeyPath<Layer, T>) -> Binding<T> {
        Binding(
            get: { layer[keyPath: key] },
            set: { value in editor.updateLayer(layer.id) { $0[keyPath: key] = value } })
    }
    private func section<Content: View>(_ name: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.system(size: 12, weight: .semibold))
            content()
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { UI.line.frame(height: 1) }
    }
    private func field(
        _ l: Layer, _ prop: AnimProp, _ label: String, _ suffix: String = "", multiplier: Double = 1
    ) -> some View {
        let sizeByScale =
            l.layout == nil && [.group, .path, .text, .bone].contains(l.type) && [.width, .height].contains(prop)
        let target = sizeByScale ? (prop == .width ? AnimProp.scaleX : .scaleY) : prop
        let factor = sizeByScale ? max(0.001, l[prop]) : multiplier
        return HStack(spacing: 3) {
            ValueField(label: label, value: l[target] * factor, suffix: suffix) { value in
                var v = value / factor
                if [.radius, .blur, .strokeWidth].contains(target) { v = max(0, v) }
                if [.width, .height].contains(target) { v = max(1, v) }
                if target == .opacity { v = min(max(v, 0), 1) }
                editor.setProperties([l.id: [target: v]])
            }
            if editor.isAnimating {
                let active = editor.hasKey(l.id, target)
                Button {
                    editor.toggleKey(l, target)
                } label: {
                    Image(systemName: active ? "diamond.fill" : "diamond")
                        .font(.system(size: 8, weight: .semibold)).frame(width: 12, height: 23)
                        .foregroundStyle(active ? UI.accent : Color(hex: "858591"))
                }.buttonStyle(.plain).help((active ? "Remove " : "Add ") + target.label + " keyframe")
                    .accessibilityLabel((active ? "Remove " : "Add ") + target.label + " keyframe")
            }
        }.frame(maxWidth: .infinity)
    }
    private func transform(_ l: Layer) -> some View {
        VStack(spacing: 0) {
            HStack {
                ForEach(0..<6, id: \.self) { n in
                    let symbol = [
                        "horizontal.left", "horizontal.center", "horizontal.right", "vertical.top",
                        "vertical.center", "vertical.bottom",
                    ][n]
                    IconButton("align." + symbol, "Align " + symbol, size: 13, width: 26) { align(l, n) }
                    if n < 5 { Spacer(minLength: 0) }
                }
            }.padding(.horizontal, 12).frame(height: 40).overlay(alignment: .bottom) { UI.line.frame(height: 1) }
            section("Transform") {
                HStack(spacing: 8) {
                    field(l, .x, "X"); field(l, .y, "Y")
                }
                HStack(spacing: 8) {
                    field(l, .width, "W"); field(l, .height, "H")
                }
                HStack(spacing: 8) {
                    field(l, .rotation, "↻", "°"); field(l, .skewX, "Skew", "°")
                }
                HStack(spacing: 8) {
                    field(l, .scaleX, "SX", "%", multiplier: 100); field(l, .scaleY, "SY", "%", multiplier: 100)
                }
                if l.type == .rect { field(l, .radius, "Corner radius") }
                if [.star, .polygon].contains(l.type) {
                    Stepper("Sides    \(l.sides)", value: layerBinding(l, \.sides), in: 3...128)
                    if l.type == .star { Slider(value: layerBinding(l, \.innerRadius), in: 0.01...1) }
                }
            }
        }
    }
    private func align(_ l: Layer, _ n: Int) {
        let parent = editor.scene[l.parentId]
        let area = parent?.bounds ?? CGRect(x: 0, y: 0, width: editor.board.width, height: editor.board.height)
        let r = l.bounds.applying(l.transform)
        let offsets = [
            area.minX - r.minX, area.midX - r.midX, area.maxX - r.maxX, area.minY - r.minY, area.midY - r.midY,
            area.maxY - r.maxY,
        ]
        let prop: AnimProp = n < 3 ? .x : .y
        editor.setProperties([l.id: [prop: l[prop] + offsets[n]]])
    }
    private func appearance(_ l: Layer) -> some View {
        section("Appearance") {
            HStack(spacing: 8) {
                Picker("", selection: layerBinding(l, \.blend)) {
                    ForEach(["Normal", "Multiply", "Screen", "Overlay", "Add"], id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(maxWidth: .infinity)
                field(l, .opacity, "α", "%", multiplier: 100)
            }
            if l.type == .group {
                Toggle("Clip content", isOn: layerBinding(l, \.clip)).toggleStyle(.checkbox)
            } else if l.type != .image {
                field(l, .blur, "Glow")
            }
        }
    }
    private func typography(_ l: Layer) -> some View {
        section("Text") {
            TextField("Text", text: layerBinding(l, \.text)).textFieldStyle(.roundedBorder)
            Picker("", selection: layerBinding(l, \.fontFamily)) {
                ForEach(NSFontManager.shared.availableFontFamilies.sorted(), id: \.self) { Text($0).tag($0) }
            }.labelsHidden()
            ValueField(label: "Size", value: l.fontSize) { v in
                editor.updateLayer(l.id) { $0.fontSize = min(max(1, v), 4096) }
            }
            Toggle(
                "Bold",
                isOn: Binding(
                    get: { l.fontWeight > 550 },
                    set: { v in editor.updateLayer(l.id) { $0.fontWeight = v ? 700 : 400 } }))
        }
    }
    private func swatch(_ label: String, _ hex: String, _ change: @escaping (String) -> Void) -> some View {
        HStack {
            ColorPicker(
                "", selection: Binding(get: { Color(hex: hex) }, set: { change($0.hexString) }),
                supportsOpacity: false
            )
            .labelsHidden().frame(width: 29)
            Text(label).foregroundStyle(UI.muted)
            Spacer()
            Text(hex).font(.system(size: 11, design: .monospaced))
        }.frame(height: 25)
    }
    private func paints(_ l: Layer) -> some View {
        VStack(spacing: 0) {
            section("Fill") {
                Picker(
                    "",
                    selection: Binding(
                        get: { l.gradient?.type.rawValue ?? (l.fill == "none" ? "none" : "solid") },
                        set: { type in
                            editor.updateLayer(l.id) { layer in
                                if let kind = PaintGradient.Kind(rawValue: type) {
                                    let c = layer.fill == "none" ? "#A78BFA" : layer.fill
                                    layer.gradient = PaintGradient(
                                        type: kind,
                                        stops: layer.gradient?.stops ?? [
                                            .init(offset: 0, color: c), .init(offset: 1, color: "#F6CCFF"),
                                        ], y1: kind == .radial ? 0.5 : 0)
                                } else {
                                    layer.gradient = nil
                                    if type == "none" {
                                        layer.fill = "none"
                                    } else if layer.fill == "none" {
                                        layer.fill = "#A78BFA"
                                    }
                                }
                            }
                        })
                ) {
                    ForEach(["none", "solid", "linear", "radial"], id: \.self) { Text($0.capitalized).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                if let g = l.gradient {
                    ForEach(g.stops.indices, id: \.self) { index in
                        swatch("Stop \(index+1)", g.stops[index].color) { v in
                            editor.updateLayer(l.id) { $0.gradient?.stops[index].color = v }
                        }
                    }
                } else if l.fill != "none" {
                    swatch("Color", l.fill) { v in editor.updateLayer(l.id) { $0.fill = v } }
                }
            }
            section("Stroke") {
                Toggle(
                    "Enabled",
                    isOn: Binding(
                        get: { l.stroke != "none" && l.strokeWidth > 0 },
                        set: { on in
                            editor.updateLayer(l.id) {
                                $0.stroke = on ? "#262235" : "none";
                                if on { $0.strokeWidth = max(1, $0.strokeWidth) }
                            }
                        }))
                if l.stroke != "none" {
                    swatch("Color", l.stroke) { v in editor.updateLayer(l.id) { $0.stroke = v } }
                    field(l, .strokeWidth, "Weight")
                }
            }
        }
    }
    private func parenting(_ l: Layer) -> some View {
        section("Origin") {
            HStack(spacing: 8) {
                field(l, .pivotX, "X"); field(l, .pivotY, "Y")
            }
        }
        .modifier(ParentSection(editor: editor, layer: l))
    }
    private var boardInspector: some View {
        let b = editor.board
        return section("Artboard") {
            TextField(
                "Name", text: Binding(get: { b.name }, set: { name in editor.mutateBoard { $0.name = name } })
            ).textFieldStyle(.roundedBorder)
            HStack {
                ValueField(label: "W", value: b.width) { v in
                    editor.mutateBoard { $0.width = max(1, min(v, 32768)) }
                }
                ValueField(label: "H", value: b.height) { v in
                    editor.mutateBoard { $0.height = max(1, min(v, 32768)) }
                }
            }
            swatch("Background", b.background) { v in editor.mutateBoard { $0.background = v } }
            Toggle(
                "Transparent",
                isOn: Binding(
                    get: { b.background == "none" },
                    set: { on in editor.mutateBoard { $0.background = on ? "none" : "#FFFFFF" } }))
            Divider()
            Button("Add artboard") { editor.addBoard() }
        }
    }
}

private struct ParentSection: ViewModifier {
    let editor: Editor
    let layer: Layer
    func body(content: Content) -> some View {
        let excluded = Scene(editor.board.layers).subtree([layer.id])
        VStack(spacing: 0) {
            content
            HStack {
                Text("Parent").fontWeight(.semibold)
                Spacer()
                Picker(
                    "",
                    selection: Binding(
                        get: { layer.parentId ?? "" },
                        set: { editor.reparent(layer.id, to: $0.isEmpty ? nil : $0) })
                ) {
                    Text("Artboard").tag("")
                    ForEach(
                        editor.board.layers.filter {
                            [.bone, .group].contains($0.type) && !excluded.contains($0.id)
                        }
                    ) {
                        Text($0.name).tag($0.id)
                    }
                }.labelsHidden().frame(maxWidth: 130)
            }.padding(15)
        }
    }
}
#endif

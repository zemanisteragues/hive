#if os(macOS)
import SwiftUI

struct LayoutSection: View {
    let editor: Editor
    let layer: Layer

    private var parent: LayoutContainer? {
        guard let id = layer.parentId else { return nil }
        return editor.board.layers.first(where: { $0.id == id })?.layout
    }

    private var container: LayoutContainer { layer.layout ?? LayoutContainer() }
    private var item: LayoutItem { layer.layoutItem ?? LayoutItem() }

    private func group<T>(_ key: WritableKeyPath<LayoutContainer, T>) -> Binding<T> {
        Binding(
            get: { container[keyPath: key] },
            set: { value in editor.updateLayer(layer.id) { $0.layout?[keyPath: key] = value } })
    }

    private func child<T>(_ key: WritableKeyPath<LayoutItem, T>) -> Binding<T> {
        Binding(
            get: { item[keyPath: key] },
            set: { value in
                editor.updateLayer(layer.id) {
                    if $0.layoutItem == nil { $0.layoutItem = LayoutItem() }
                    $0.layoutItem?[keyPath: key] = value
                }
            })
    }

    private func field(
        _ title: String, _ value: Binding<Double>, suffix: String = "", range: ClosedRange<Double> = 0...1e9
    ) -> some View {
        ValueField(label: title, value: value.wrappedValue, suffix: suffix) {
            value.wrappedValue = max(range.lowerBound, min(range.upperBound, $0))
        }.accessibilityLabel(title)
    }

    var body: some View {
        if layer.type == .group || layer.parentId == nil || parent != nil {
            VStack(alignment: .leading, spacing: 10) {
                Label("Layout", systemImage: "rectangle.split.3x1")
                    .font(.system(size: 12, weight: .semibold))
                if layer.type == .group {
                    Toggle(
                        "Arrange children",
                        isOn: Binding(
                            get: { layer.layout != nil },
                            set: { on in editor.updateLayer(layer.id) { $0.layout = on ? LayoutContainer() : nil }
                            }))
                    if layer.layout != nil { arrangement }
                }
                if layer.parentId == nil {
                    Toggle(
                        "Fit to artboard",
                        isOn: Binding(
                            get: { layer.layoutItem != nil },
                            set: { on in
                                editor.updateLayer(layer.id) {
                                    $0.layoutItem = on ? LayoutItem(width: .fill, height: .fill) : nil
                                }
                            })
                    )
                    .help("Position and size this layer relative to the artboard.")
                }
                if parent != nil || (layer.parentId == nil && layer.layoutItem != nil) {
                    sizing
                    if layer.parentId == nil {
                        DisclosureGroup("Resize preview") {
                            LayoutPreview(editor: editor).padding(.top, 5)
                        }
                    }
                }
            }
            .padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { UI.line.frame(height: 1) }
            .id(layer.id)
        }
    }

    @ViewBuilder private var arrangement: some View {
        Picker("Arrangement", selection: group(\.mode)) {
            ForEach(LayoutContainer.Mode.allCases, id: \.self) { mode in
                Text(mode.rawValue.capitalized).tag(mode)
            }
        }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
        if container.mode == .grid {
            Stepper("Columns  \(container.columns)", value: group(\.columns), in: 1...256)
        } else if container.isFlow {
            Toggle("Wrap to next line", isOn: group(\.wrap))
        }
        HStack {
            if container.mode != .stack { field("Gap", group(\.gap)) }
            field("Padding", group(\.padding))
        }
        if container.mode == .grid || (container.isFlow && container.wrap) {
            overrideField("Line gap", \.crossGap, fallback: container.gap)
        }
        DisclosureGroup("Edge padding") {
            VStack(spacing: 6) {
                HStack {
                    overrideField("Left", \.left, fallback: container.padding)
                    overrideField("Right", \.right, fallback: container.padding)
                }
                HStack {
                    overrideField("Top", \.top, fallback: container.padding)
                    overrideField("Bottom", \.bottom, fallback: container.padding)
                }
            }.padding(.top, 5)
        }
        Picker(container.isFlow ? "Distribute" : "Horizontal", selection: group(\.justify)) {
            Text("Start").tag(LayoutContainer.Distribution.start)
            Text("Center").tag(LayoutContainer.Distribution.center)
            Text("End").tag(LayoutContainer.Distribution.end)
            if container.isFlow {
                Text("Between").tag(LayoutContainer.Distribution.spaceBetween)
                Text("Around").tag(LayoutContainer.Distribution.spaceAround)
                Text("Evenly").tag(LayoutContainer.Distribution.spaceEvenly)
            } else if ![.start, .center, .end].contains(container.justify) {
                Text("Center").tag(container.justify)
            }
        }
        Picker(container.isFlow ? "Align" : "Vertical", selection: group(\.align)) {
            ForEach(LayoutAlignment.allCases, id: \.self) { a in Text(a.rawValue.capitalized).tag(a) }
        }
    }

    private func overrideField(
        _ title: String, _ key: WritableKeyPath<LayoutContainer, Double?>, fallback: Double
    ) -> some View {
        let value = group(key)
        return HStack(spacing: 3) {
            field(title, Binding(get: { value.wrappedValue ?? fallback }, set: { value.wrappedValue = $0 }))
            if value.wrappedValue != nil {
                Button {
                    value.wrappedValue = nil
                } label: {
                    Image(systemName: "arrow.uturn.backward").font(.caption)
                }.buttonStyle(.plain).accessibilityLabel("Reset \(title)").help("Use the shared value")
            }
        }
    }

    @ViewBuilder private var sizing: some View {
        if layer.layout != nil { Divider() }
        if parent != nil {
            Picker("Position", selection: child(\.absolute)) {
                Text("In flow").tag(false)
                Text("Absolute").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
        }
        if item.absolute {
            alignment
            Text("Free axes keep their Transform position. Stretch pins both edges.")
                .font(.caption).foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
        }
        if !item.absolute || item.horizontal != nil { sizePicker("Width", \.width, percent: \.widthPercent) }
        if !item.absolute || item.vertical != nil { sizePicker("Height", \.height, percent: \.heightPercent) }
        if !item.absolute {
            if (parent?.mode == .row && item.width == .fill) || (parent?.mode == .column && item.height == .fill) {
                field("Fill weight", child(\.grow), range: 0.001...1_000_000)
            }
            DisclosureGroup("Align in parent") { alignment }
        }
        DisclosureGroup(item.absolute ? "Edge offsets" : "Margins") {
            VStack(spacing: 6) {
                HStack {
                    margin("Left", \.left)
                    margin("Right", \.right)
                }
                HStack {
                    margin("Top", \.top)
                    margin("Bottom", \.bottom)
                }
            }.padding(.top, 5)
        }
        DisclosureGroup("Size limits") {
            VStack(spacing: 6) {
                limit("W", min: \.minWidth, max: \.maxWidth, size: layer.width)
                limit("H", min: \.minHeight, max: \.maxHeight, size: layer.height)
            }.padding(.top, 5)
        }
        if !editor.playing && !editor.machineActive, let result = editor.scene[layer.id] {
            let width = result.width.formatted(.number.precision(.fractionLength(0...1)))
            let height = result.height.formatted(.number.precision(.fractionLength(0...1)))
            Text("Frame  \(width) × \(height)").font(.caption.monospacedDigit()).foregroundStyle(UI.muted)
        }
    }

    private func sizePicker(
        _ title: String, _ mode: WritableKeyPath<LayoutItem, LayoutItem.Sizing>,
        percent: WritableKeyPath<LayoutItem, Double>
    ) -> some View {
        HStack {
            Picker(title, selection: child(mode)) {
                ForEach(LayoutItem.Sizing.allCases, id: \.self) { rule in
                    Text(rule.rawValue.capitalized).tag(rule)
                        .disabled(rule == .hug && layer.layout == nil && layer.type != .text)
                }
            }
            if item[keyPath: mode] == .percent {
                field("", child(percent), suffix: "%", range: 0...100)
                    .frame(width: 65).accessibilityLabel("\(title) percent")
            }
        }
    }

    @ViewBuilder private var alignment: some View {
        if item.absolute || parent?.mode != .row { anchor("Horizontal", \.horizontal) }
        if item.absolute || parent?.mode != .column { anchor("Vertical", \.vertical) }
    }

    private func anchor(_ title: String, _ key: WritableKeyPath<LayoutItem, LayoutAlignment?>) -> some View {
        Picker(title, selection: child(key)) {
            Text(item.absolute ? "Free" : "Auto").tag(nil as LayoutAlignment?)
            ForEach(LayoutAlignment.allCases, id: \.self) { a in Text(a.rawValue.capitalized).tag(Optional(a)) }
        }
    }

    private func margin(_ title: String, _ key: WritableKeyPath<LayoutEdges, Double>) -> some View {
        let edges = child(\.margin)
        return field(
            title,
            Binding(
                get: { (edges.wrappedValue ?? LayoutEdges())[keyPath: key] },
                set: { value in
                    var next = edges.wrappedValue ?? LayoutEdges()
                    next[keyPath: key] = value
                    edges.wrappedValue = next
                }))
    }

    private func limit(
        _ title: String, min lower: WritableKeyPath<LayoutItem, Double>,
        max upper: WritableKeyPath<LayoutItem, Double?>, size: Double
    ) -> some View {
        let minimum = child(lower)
        let maximum = child(upper)
        return HStack {
            field("Min \(title)", minimum, range: 0...(maximum.wrappedValue ?? 1e9))
            if let value = maximum.wrappedValue {
                field(
                    "Max \(title)", Binding(get: { value }, set: { maximum.wrappedValue = $0 }),
                    range: minimum.wrappedValue...1e9)
                Button {
                    maximum.wrappedValue = nil
                } label: {
                    Image(systemName: "minus.circle")
                }.buttonStyle(.plain).accessibilityLabel("Remove maximum \(title)")
            } else {
                Button("Set max \(title)") { maximum.wrappedValue = max(size, minimum.wrappedValue) }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// A local viewport for checking breakpoints without editing the artboard or its history.
private struct LayoutPreview: View {
    let editor: Editor
    @State private var ratio = 1.0
    @State private var renderer = Renderer()

    var body: some View {
        let source = editor.board
        let width = max(1, (source.width * ratio).rounded())
        VStack(spacing: 8) {
            Canvas { context, size in
                var board = source
                board.width = width
                let scale = min(size.width / width, size.height / board.height)
                let scene = Scene(board.layers, board: board)
                context.withCGContext { cg in
                    cg.translateBy(
                        x: (size.width - width * scale) / 2, y: (size.height - board.height * scale) / 2)
                    cg.scaleBy(x: scale, y: scale)
                    renderer.draw(cg, board: board, scene: scene)
                }
            }.frame(height: 110).background(UI.stage, in: RoundedRectangle(cornerRadius: 5))
            HStack {
                Slider(value: $ratio, in: 0.25...2) { Text("Preview width") }.labelsHidden()
                Text("\(Int(width)) pt").font(.caption.monospacedDigit())
            }
            Text("Design preview only").font(.caption).foregroundStyle(UI.muted)
        }
    }
}
#endif

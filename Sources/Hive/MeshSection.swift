#if os(macOS)
import SwiftUI

struct MeshSection: View {
    let editor: Editor
    let layer: Layer
    @State private var showing = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("Mesh").fontWeight(.semibold)
                if let mesh = layer.mesh {
                    Text("\(mesh.offsets.count) points · \(mesh.bindings.count) bones")
                        .font(.caption).foregroundStyle(UI.muted)
                }
            }
            Spacer()
            Button(layer.mesh == nil ? "Add mesh" : "Edit mesh…") {
                editor.stop()
                if layer.mesh == nil { editor.updateLayer(layer.id) { $0.mesh = MeshDeformation() } }
                showing = true
            }
            .disabled(layer.bounds.isEmpty)
            .popover(isPresented: $showing, arrowEdge: .leading) {
                MeshEditor(editor: editor, id: layer.id, showing: $showing)
            }
        }
        .padding(15)
        .overlay(alignment: .bottom) { UI.line.frame(height: 1) }
    }
}

private struct MeshEditor: View {
    let editor: Editor
    let id: ID
    @Binding var showing: Bool
    @State private var point = 0
    @State private var boneID = ""

    private func edit(_ body: (inout MeshDeformation) -> Void) {
        editor.updateLayer(id) { layer in
            if var mesh = layer.mesh {
                body(&mesh)
                layer.mesh = mesh
            }
        }
    }

    private func bind(_ bone: ID) {
        let scene = Scene(editor.board.layers, board: editor.board)
        edit { mesh in
            if !mesh.bind(bone: bone, to: id, in: scene) {
                editor.notify("Use a nonzero scale for the layer, bone and their parents.")
            }
        }
    }

    var body: some View {
        if let layer = editor.board.layers.first(where: { $0.id == id }), let mesh = layer.mesh {
            let index = min(point, mesh.offsets.count - 1)
            let bones = editor.board.layers.filter { $0.type == .bone }
            let bone =
                bones.first { $0.id == boneID } ?? bones.first { $0.id == mesh.bindings.first?.bone }
                ?? bones.first
            let binding = mesh.bindings.first { $0.bone == bone?.id }
            VStack(spacing: 14) {
                HStack {
                    Image(systemName: "square.grid.3x3").foregroundStyle(UI.accent)
                    Text(layer.name).fontWeight(.semibold).lineLimit(1)
                    Text("Rest mesh").foregroundStyle(UI.muted)
                    Spacer()
                    Button("Done") { showing = false }.keyboardShortcut(.defaultAction)
                }
                HStack(alignment: .top, spacing: 18) {
                    MeshCanvas(
                        editor: editor, layer: layer, mesh: mesh, bone: bone, binding: binding,
                        selected: index, select: { point = $0 })
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Grid").fontWeight(.semibold)
                        Stepper(
                            "Columns   \(mesh.columns)",
                            value: Binding(
                                get: { mesh.columns },
                                set: { value in
                                    edit { $0 = $0.resized(columns: value, rows: $0.rows) }
                                    point = 0
                                }), in: MeshDeformation.cells)
                        Stepper(
                            "Rows         \(mesh.rows)",
                            value: Binding(
                                get: { mesh.rows },
                                set: { value in
                                    edit { $0 = $0.resized(columns: $0.columns, rows: value) }
                                    point = 0
                                }), in: MeshDeformation.cells)
                        Divider()
                        Stepper(
                            "Point   \(index + 1) of \(mesh.offsets.count)",
                            value: Binding(get: { index }, set: { point = $0 }), in: 0...(mesh.offsets.count - 1))
                        Button("Reset point") { edit { $0.offsets[index] = .zero } }
                            .disabled(mesh.offsets[index] == .zero)
                        Divider()
                        Text("Bone influence").fontWeight(.semibold)
                        if let bone {
                            Picker("Bone", selection: Binding(get: { bone.id }, set: { boneID = $0 })) {
                                ForEach(bones) { candidate in
                                    let bound = mesh.bindings.contains { $0.bone == candidate.id }
                                    Text(candidate.name + (bound ? "  •" : "")).tag(candidate.id)
                                }
                            }.labelsHidden().frame(maxWidth: .infinity)
                            if let binding {
                                HStack {
                                    Slider(
                                        value: Binding(
                                            get: { binding.weights[index] },
                                            set: { weight in
                                                edit { $0.setWeight(weight, for: bone.id, at: index) }
                                            }), in: 0...1, step: 0.01
                                    ) {
                                        Text("Weight")
                                    } onEditingChanged: { editing in
                                        if editing { editor.beginGesture() } else { editor.endGesture() }
                                    }.labelsHidden()
                                    Text(
                                        binding.weights[index].formatted(
                                            .percent.precision(.fractionLength(0)))
                                    )
                                    .frame(width: 38, alignment: .trailing)
                                }
                                HStack {
                                    Button("Rebind") { bind(bone.id) }
                                        .help("Save the design pose as the new rest pose for this bone")
                                    Button("Unbind") { edit { $0.bindings.removeAll { $0.bone == bone.id } } }
                                        .help("Remove this bone from all points")
                                }
                            } else {
                                Button("Bind bone") { bind(bone.id) }
                                    .disabled(mesh.bindings.count >= MeshDeformation.maxBones)
                                if mesh.bindings.count >= MeshDeformation.maxBones {
                                    Text("Unbind a bone to free a slot.").foregroundStyle(UI.muted)
                                }
                            }
                        } else {
                            Text("Add a bone with the Bone tool (J) to animate these points.")
                                .foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(width: 180).monospacedDigit()
                }
                HStack {
                    Text("Drag a point to reshape the artwork.").foregroundStyle(UI.muted)
                    Spacer()
                    Button("Reset warp") { edit { $0.offsets = $0.offsets.map { _ in .zero } } }
                        .help("Restore a regular grid and keep all bone weights")
                    Button("Remove mesh", role: .destructive) {
                        showing = false
                        editor.updateLayer(id) { $0.mesh = nil }
                    }
                }
            }
            .font(.system(size: 12)).controlSize(.small)
            .padding(16).frame(width: 558)
            .foregroundStyle(UI.text).background(UI.panel)
        }
    }
}

private struct MeshCanvas: View {
    let editor: Editor
    let layer: Layer
    let mesh: MeshDeformation
    let bone: Layer?
    let binding: MeshDeformation.Binding?
    let selected: Int
    let select: (Int) -> Void

    private struct Drag {
        let index: Int
        let start: CGPoint
        let scale: CGFloat
    }
    @State private var drag: Drag?
    @State private var renderer = Renderer()
    private let side: CGFloat = 328

    var body: some View {
        let rest = mesh.vertices(in: layer.bounds)
        let extent = rest.reduce(max(1, layer.bounds.width / 2, layer.bounds.height / 2)) {
            max($0, abs($1.x), abs($1.y))
        }
        let scale = drag?.scale ?? (side * 0.39 / extent)
        let points = rest.map { CGPoint(x: side / 2 + $0.x * scale, y: side / 2 + $0.y * scale) }
        Canvas { context, _ in
            context.withCGContext { ctx in
                ctx.saveGState()
                ctx.scaleBy(x: scale, y: scale)
                drawArtwork(size: side / scale, in: ctx)
                ctx.restoreGState()
            }
            drawGrid(points, in: context)
        }
        .frame(width: side, height: side)
        .background(UI.stage).clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if drag == nil {
                        func distance(_ i: Int) -> CGFloat {
                            hypot(points[i].x - value.startLocation.x, points[i].y - value.startLocation.y)
                        }
                        guard let nearest = points.indices.min(by: { distance($0) < distance($1) }),
                            distance(nearest) <= 14
                        else { return }
                        select(nearest)
                        editor.beginGesture()
                        drag = Drag(index: nearest, start: mesh.offsets[nearest], scale: scale)
                    }
                    guard let drag else { return }
                    let x = drag.start.x + value.translation.width / max(1e-8, layer.bounds.width * drag.scale)
                    let y =
                        drag.start.y + value.translation.height / max(1e-8, layer.bounds.height * drag.scale)
                    editor.updateLayer(layer.id) {
                        $0.mesh?.offsets[drag.index] = CGPoint(x: min(8, max(-8, x)), y: min(8, max(-8, y)))
                    }
                }
                .onEnded { _ in endDrag() }
        )
        .onDisappear { endDrag() }
    }

    private func endDrag() {
        if drag != nil { editor.endGesture() }
        drag = nil
    }

    private func drawArtwork(size: CGFloat, in ctx: CGContext) {
        var local = layer
        local.parentId = nil
        local.x = size / 2
        local.y = size / 2
        local.scaleX = 1
        local.scaleY = 1
        local.rotation = 0
        local.skewX = 0
        local.hidden = false
        local.opacity = 1
        local.blend = "Normal"
        let board = Artboard(width: size, height: size, background: "none")
        renderer.draw(ctx, board: board, scene: Scene([local], solve: false))
        if let bone, let binding {
            ctx.translateBy(x: size / 2, y: size / 2)
            ctx.concatenate(binding.layerToBone.inverted())
            ctx.addPath(bone.shape)
            ctx.setFillColor(NSColor.systemOrange.withAlphaComponent(0.7).cgColor)
            ctx.fillPath()
        }
    }

    private func drawGrid(_ points: [CGPoint], in context: GraphicsContext) {
        var grid = Path(), diagonals = Path()
        for i in points.indices {
            let right = i % mesh.stride < mesh.columns, below = i + mesh.stride < points.count
            if right { grid.move(to: points[i]); grid.addLine(to: points[i + 1]) }
            if below { grid.move(to: points[i]); grid.addLine(to: points[i + mesh.stride]) }
            if right && below {
                diagonals.move(to: points[i])
                diagonals.addLine(to: points[i + mesh.stride + 1])
            }
        }
        context.stroke(diagonals, with: .color(.white.opacity(0.4)), style: StrokeStyle(dash: [3, 3]))
        context.stroke(grid, with: .color(.black.opacity(0.6)), lineWidth: 2)
        context.stroke(grid, with: .color(.white.opacity(0.85)), lineWidth: 1)
        for (i, p) in points.enumerated() {
            let radius: CGFloat = i == selected ? 6 : 4
            let dot = Path(
                ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(i == selected ? UI.accent : UI.stage))
            context.stroke(dot, with: .color(.white), lineWidth: i == selected ? 2 : 1)
            if let binding, binding.weights[i] > 0 {
                var ring = Path()
                ring.addArc(
                    center: p, radius: radius + 3, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + binding.weights[i] * 360), clockwise: false)
                context.stroke(ring, with: .color(.orange), lineWidth: 2)
            }
        }
    }
}
#endif

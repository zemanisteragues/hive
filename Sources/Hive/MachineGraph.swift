#if os(macOS)
import SwiftUI

struct MachineCamera {
    var center: CGPoint
    var scale: Double

    static func fit(_ data: MachineData, size: CGSize) -> MachineCamera {
        let xs = data.states.map(\.x)
        let ys = data.states.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        let bounds = CGRect(x: minX - 94, y: minY - 70, width: maxX - minX + 188, height: maxY - minY + 140)
        let content = MachineLink.links(data, data.states).reduce(bounds) { rect, link in
            rect.union(CGRect(x: link.middle.x - 65, y: link.middle.y - 24, width: 130, height: 48))
        }
        let scale = min(1, size.width / content.width, size.height / content.height)
        return MachineCamera(center: CGPoint(x: content.midX, y: content.midY), scale: max(0.1, scale))
    }

    func zoomed(_ factor: Double) -> MachineCamera {
        MachineCamera(center: center, scale: min(2.5, max(0.1, scale * factor)))
    }

    func panned(_ delta: CGSize) -> MachineCamera {
        let point = CGPoint(x: center.x - delta.width / scale, y: center.y - delta.height / scale)
        return MachineCamera(center: point, scale: scale)
    }
}

/// Curves run to the side of each node, leaving opposite directions and
/// multiple transitions individually accessible.
private struct MachineLink: Identifiable {
    var edge: MachineTransition
    var start, end, control: CGPoint
    var id: ID { edge.id }
    var middle: CGPoint {
        CGPoint(x: (start.x + 2 * control.x + end.x) / 4, y: (start.y + 2 * control.y + end.y) / 4)
    }

    static func links(_ data: MachineData, _ states: [MachineState]) -> [MachineLink] {
        var nodes: [ID: MachineState] = [:]
        var lanes: [ID: [ID: Int]] = [:]
        for state in states { nodes[state.id] = state }
        return data.transitions.compactMap { edge in
            guard let a = nodes[edge.from], let b = nodes[edge.to] else { return nil }
            let lane = Double(lanes[a.id]?[b.id] ?? 0)
            lanes[a.id, default: [:]][b.id, default: 0] += 1
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let dx = b.x - a.x, dy = b.y - a.y
            if abs(dx) > abs(dy) * 1.4 {
                let direction = dx > 0 ? 1.0 : -1.0
                let height = (abs(dx) > 450 ? 156.0 : 46.0) + lane * 56
                return MachineLink(
                    edge: edge,
                    start: CGPoint(x: a.x + 74 * direction, y: a.y - 10 * direction),
                    end: CGPoint(x: b.x - 77 * direction, y: b.y - 10 * direction),
                    control: CGPoint(x: mid.x, y: mid.y - direction * height))
            } else {
                let direction = dy > 0 ? 1.0 : -1.0
                return MachineLink(
                    edge: edge,
                    start: CGPoint(x: a.x + 30 * direction, y: a.y + 28 * direction),
                    end: CGPoint(x: b.x + 30 * direction, y: b.y - 31 * direction),
                    control: CGPoint(x: mid.x + direction * (100 + lane * 200), y: mid.y))
            }
        }
    }

    func draw(_ context: inout GraphicsContext, active: Bool) {
        let color = active ? UI.accent : Color(hex: "767487")
        var curve = Path()
        curve.move(to: start)
        curve.addQuadCurve(to: end, control: control)
        context.stroke(curve, with: .color(color), lineWidth: active ? 2.5 : 1.5)
        var arrow = Path()
        let dx = control.x - end.x, dy = control.y - end.y
        let d = max(0.01, hypot(dx, dy))
        arrow.move(to: end)
        arrow.addLine(to: CGPoint(x: end.x + (10 * dx - 5 * dy) / d, y: end.y + (10 * dy + 5 * dx) / d))
        arrow.addLine(to: CGPoint(x: end.x + (10 * dx + 5 * dy) / d, y: end.y + (10 * dy - 5 * dx) / d))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(color))
    }
}

struct MachineGraph: View {
    let data: MachineData
    let clips: [Clip]
    let player: MachinePlayer?
    let camera: MachineCamera
    let connecting: Bool
    let source: ID?
    let onCamera: (MachineCamera) -> Void
    let onEdit: (MachineDraft) -> Void
    let onChange: (MachineData) -> Void
    let onConnect: (ID?) -> Void

    @GestureState private var pan: CGSize = .zero
    @GestureState private var zoom: Double = 1
    @GestureState private var drag: (id: ID, delta: CGSize)?
    @State private var hover: ID?
    private var current: MachineCamera { camera.zoomed(zoom).panned(pan) }
    private var scale: Double { current.scale }

    private func point(_ position: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(
            x: (position.x - current.center.x) * scale + size.width / 2,
            y: (position.y - current.center.y) * scale + size.height / 2)
    }

    private var states: [MachineState] {
        var states = data.states
        if let drag, let i = states.firstIndex(where: { $0.id == drag.id }) {
            states[i].x += drag.delta.width / scale
            states[i].y += drag.delta.height / scale
        }
        return states
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let nodes = states
            let links = MachineLink.links(data, nodes)
            ZStack {
                background(links)
                ForEach(links) { link in
                    edgeButton(link)
                        .scaleEffect(scale)
                        .position(point(link.middle, size))
                }
                ForEach(nodes) { state in
                    node(state)
                        .scaleEffect(scale)
                        .position(point(CGPoint(x: state.x, y: state.y), size))
                }
                if data.states.isEmpty {
                    Text("Use Add state to choose a timeline.").foregroundStyle(UI.muted)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "machine-graph")
            .clipped()
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($zoom) { value, state, _ in state = value.magnification }
                    .onEnded { onCamera(camera.zoomed($0.magnification)) })
        }
    }

    private func background(_ links: [MachineLink]) -> some View {
        Canvas { context, size in
            let origin = point(.zero, size)
            let pitch = max(10, 18 * scale)
            var grid = Path()
            for x in stride(from: origin.x.truncatingRemainder(dividingBy: pitch), to: size.width, by: pitch) {
                for y in stride(from: origin.y.truncatingRemainder(dividingBy: pitch), to: size.height, by: pitch)
                {
                    grid.addEllipse(in: CGRect(x: x, y: y, width: 1.45, height: 1.45))
                }
            }
            context.fill(grid, with: .color(Color(hex: "36363D")))
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: scale, y: scale)
            for link in links {
                link.draw(&context, active: player?.blend?.transitionId == link.id || hover == link.id)
            }
        }
        .background(UI.stage)
        .contentShape(Rectangle())
        .onTapGesture { onConnect(nil) }
        .gesture(
            DragGesture().updating($pan) { value, delta, _ in delta = value.translation }
                .onEnded { onCamera(camera.panned($0.translation)) })
    }

    private func conditionText(_ edge: MachineTransition) -> String {
        var terms = edge.conditions.compactMap { test -> String? in
            guard let input = data.inputs.first(where: { $0.id == test.inputId }) else { return nil }
            switch input.type {
            case .boolean: return test.value == 1 ? input.name : "!\(input.name)"
            case .trigger: return input.name
            case .number: return "\(input.name) \(test.comparison.rawValue) \(test.value.formatted())"
            }
        }
        if edge.exit > 0 {
            let end = terms.isEmpty ? "On finish" : "End"
            terms.append(edge.exit == 1 ? end : "At \(edge.exit.formatted(.percent))")
        }
        return terms.isEmpty ? "Immediate" : terms.joined(separator: " + ")
    }

    private func edgeButton(_ link: MachineLink) -> some View {
        let title = conditionText(link.edge)
        let active = player?.blend?.transitionId == link.id || hover == link.id
        return Button {
            onEdit(MachineDraft(id: link.id, kind: .transition, data: data))
        } label: {
            HStack(spacing: 5) {
                Image(systemName: link.edge.conditions.isEmpty ? "clock" : "bolt.fill")
                    .font(.system(size: 9)).foregroundStyle(UI.accent)
                Text(title).font(.system(size: 11, weight: .medium))
                    .lineLimit(1).frame(maxWidth: 92)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8).frame(height: 22)
            .background(active ? UI.selected : UI.field, in: Capsule())
            .overlay(Capsule().stroke(active ? UI.accent : Color(hex: "4A4857")))
        }
        .help("Edit transition • \(title) • \(link.edge.duration.formatted()) ms")
        .onHover { hover = $0 ? link.id : nil }
    }

    private func move(_ id: ID, _ delta: CGSize) {
        var next = data
        guard let i = next.states.firstIndex(where: { $0.id == id }) else { return }
        next.states[i].x += delta.width / scale
        next.states[i].y += delta.height / scale
        onCamera(camera)
        onChange(next)
    }

    private func edit(_ state: MachineState) {
        onEdit(MachineDraft(id: state.id, kind: .state, data: data))
    }

    private func node(_ state: MachineState) -> some View {
        let active = state.id == player?.stateId || state.id == source || state.id == drag?.id
        let highlight = active || state.id == hover
        let entry = state.id == data.entry
        let clip = clips.first { $0.id == state.clipId }
        return HStack(spacing: 9) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 18))
                .foregroundStyle(UI.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.name).font(.system(size: 13, weight: .semibold))
                if entry {
                    Label("Entry", systemImage: "flag.fill")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.mint)
                } else {
                    Text(
                        clip?.name == state.name
                            ? "\(clip?.duration ?? 0) frames" : clip?.name ?? "Missing timeline"
                    )
                    .font(.system(size: 10)).foregroundStyle(UI.muted)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: connecting ? "arrow.right.circle" : "pencil")
                .foregroundStyle(highlight ? UI.accent : UI.muted)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(width: 148, height: 56)
        .background(active ? UI.selected : UI.field, in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(highlight ? UI.accent : Color(hex: "4A4857"), lineWidth: active ? 2 : 1)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named("machine-graph"))
                .updating($drag) { value, move, _ in move = (state.id, value.translation) }
                .onEnded { move(state.id, $0.translation) }
        )
        .onTapGesture {
            if connecting { onConnect(state.id) } else { edit(state) }
        }
        .onHover { hover = $0 ? state.id : nil }
        .contextMenu {
            Button("Edit state") { edit(state) }
            Button("Connect") { onConnect(state.id) }.disabled(data.states.count < 2)
            Button("Make entry state") {
                var next = data
                next.entry = state.id
                onChange(next)
            }.disabled(entry)
        }
        .help(connecting ? "Connect \(state.name)" : "Drag to move or click to edit \(state.name)")
    }
}
#endif

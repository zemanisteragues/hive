#if os(macOS)
import SwiftUI

extension Easing {
    var timelineLabel: String {
        switch self {
        case .linear: "Linear"
        case .hold: "Hold"
        case .ease: "Ease"
        case .easeIn: "Ease in"
        case .easeOut: "Ease out"
        case .easeInOut: "Ease in-out"
        case .cubic: "Custom"
        }
    }

    fileprivate var points: (CGPoint, CGPoint) {
        switch self {
        case .linear: (CGPoint(x: 1.0 / 3, y: 1.0 / 3), CGPoint(x: 2.0 / 3, y: 2.0 / 3))
        case .hold: (CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 0))
        case .ease: (CGPoint(x: 0.25, y: 0.1), CGPoint(x: 0.25, y: 1))
        case .easeIn: (CGPoint(x: 0.42, y: 0), CGPoint(x: 1, y: 1))
        case .easeOut: (CGPoint(x: 0, y: 0), CGPoint(x: 0.58, y: 1))
        case .easeInOut: (CGPoint(x: 0.42, y: 0), CGPoint(x: 0.58, y: 1))
        case let .cubic(x1, y1, x2, y2): (CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2))
        }
    }

    fileprivate func path(in bounds: CGRect) -> Path {
        var result = Path()
        result.move(to: CGPoint(x: bounds.minX, y: bounds.maxY))
        let end = CGPoint(x: bounds.maxX, y: bounds.minY)
        if self == .hold {
            result.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
            result.addLine(to: end)
        } else {
            result.addCurve(to: end, control1: bounds.plot(points.0), control2: bounds.plot(points.1))
        }
        return result
    }
}

private extension CGRect {
    func plot(_ value: CGPoint) -> CGPoint {
        CGPoint(x: minX + width * value.x, y: maxY - height * value.y)
    }
}

struct TimelineEasingSymbol: View {
    var easing: Easing
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 2)
            context.stroke(
                easing.path(in: rect), with: .foreground,
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 14, height: 14)
    }
}

struct TimelineEasingEditor: View {
    let apply: (Easing) -> Void
    @State private var curve: Easing
    @State private var draggingFirst: Bool?
    @Environment(\.dismiss) private var dismiss
    private let presets: [Easing] = [.linear, .hold, .easeIn, .easeOut, .ease, .easeInOut]
    private let accent = Color(hex: "AE95FF")
    private let graph = CGRect(x: 14, y: 34, width: 202, height: 108)

    init(initial: Easing, apply: @escaping (Easing) -> Void) {
        self.apply = apply
        _curve = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Outgoing easing").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(presets, id: \.self) { preset in
                    Button {
                        curve = preset
                    } label: {
                        HStack(spacing: 7) {
                            TimelineEasingSymbol(easing: preset)
                            Text(preset.timelineLabel)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 26)
                        .foregroundStyle(curve == preset ? accent : Color.primary)
                        .background(
                            curve == preset ? accent.opacity(0.16) : .white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            graphEditor
            if curve == .hold {
                Text("Keep the value until the next key.").foregroundStyle(.secondary)
            } else {
                let (a, b) = curve.points
                Text(String(format: "%.2f, %.2f, %.2f, %.2f", a.x, a.y, b.x, b.y))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Apply") {
                    apply(curve); dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 12)).padding(16).frame(width: 262)
    }

    private var graphEditor: some View {
        Canvas { context, _ in
            for i in 0...4 {
                let fraction = CGFloat(i) / 4
                var grid = Path()
                grid.move(to: graph.plot(CGPoint(x: 0, y: fraction)))
                grid.addLine(to: graph.plot(CGPoint(x: 1, y: fraction)))
                grid.move(to: graph.plot(CGPoint(x: fraction, y: 0)))
                grid.addLine(to: graph.plot(CGPoint(x: fraction, y: 1)))
                let alpha = i == 0 || i == 4 ? 0.17 : 0.07
                context.stroke(grid, with: .color(.white.opacity(alpha)), lineWidth: 1)
            }
            context.stroke(curve.path(in: graph), with: .color(accent), lineWidth: 2)
            guard curve != .hold else { return }
            for (end, point) in [(CGPoint.zero, curve.points.0), (CGPoint(x: 1, y: 1), curve.points.1)] {
                var tangent = Path()
                let handle = graph.plot(point)
                tangent.move(to: graph.plot(end))
                tangent.addLine(to: handle)
                context.stroke(tangent, with: .color(.white.opacity(0.45)), lineWidth: 1)
                let circle = Path(ellipseIn: CGRect(x: handle.x - 4, y: handle.y - 4, width: 8, height: 8))
                context.fill(circle, with: .color(accent))
                context.stroke(circle, with: .color(.white), lineWidth: 1.25)
            }
        }
        .frame(width: 230, height: 176)
        .background(Color(hex: "18181B"), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
                guard curve != .hold else { return }
                let (a, b) = curve.points
                let start = value.startLocation
                let p1 = graph.plot(a), p2 = graph.plot(b)
                if draggingFirst == nil {
                    draggingFirst = hypot(start.x - p1.x, start.y - p1.y) <= hypot(start.x - p2.x, start.y - p2.y)
                }
                let x = max(0, min(1, (value.location.x - graph.minX) / graph.width))
                let y = max(-0.25, min(1.25, (graph.maxY - value.location.y) / graph.height))
                curve = draggingFirst == true ? .cubic(x, y, b.x, b.y) : .cubic(a.x, a.y, x, y)
            }.onEnded { _ in draggingFirst = nil }
        )
        .help("Drag a handle to adjust the cubic Bézier curve")
    }
}
#endif

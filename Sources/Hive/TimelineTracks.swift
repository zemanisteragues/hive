#if os(macOS)
import SwiftUI

struct TimelineRow: Identifiable, Equatable {
    let layerId: ID
    let name: String
    let locked: Bool
    let symbol: String
    let tracks: [Track]
    let property: AnimProp?

    var id: String { property == nil ? "layer-\(layerId)" : "property-\(tracks[0].id)" }
    static let height: CGFloat = 29

    static func build(board: Artboard, clip: Clip, expanded: Set<ID>, filter: Set<ID>?) -> [Self] {
        let entries = Dictionary(grouping: clip.tracks.filter { !$0.keys.isEmpty }, by: \.layerId)
        var rows: [Self] = []
        let layers = Dictionary(board.layers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen: Set<ID> = []
        for item in clip.tracks where seen.insert(item.layerId).inserted {
            guard let layer = layers[item.layerId], let tracks = entries[layer.id],
                filter?.contains(layer.id) != false
            else { continue }
            let symbol: String =
                switch layer.type {
                case .rect: "square"
                case .ellipse: "circle"
                case .group: "square.on.square"
                case .image: "photo"
                case .bone: "link"
                case .path: "point.topleft.down.to.point.bottomright.curvepath"
                case .polygon: "hexagon"
                case .star: "star"
                case .text: "textformat"
                }
            rows.append(
                Self(
                    layerId: layer.id, name: layer.name, locked: layer.locked,
                    symbol: symbol, tracks: tracks, property: nil))
            if expanded.contains(layer.id) {
                for track in tracks {
                    rows.append(
                        Self(
                            layerId: layer.id, name: track.prop.label, locked: layer.locked,
                            symbol: "arrow.turn.down.right", tracks: [track], property: track.prop))
                }
            }
        }
        return rows
    }

    func hitTest(_ x: CGFloat, scale: TimelineScale) -> [Keyframe] {
        let keys = tracks.flatMap(\.keys)
        guard let nearest = keys.min(by: { abs(scale.x($0.frame) - x) < abs(scale.x($1.frame) - x) }),
            abs(scale.x(nearest.frame) - x) < 7
        else { return [] }
        return keys.filter { $0.frame == nearest.frame }
    }
}

/// Frame-to-pixel conversion shared by drawing and pointer hit testing.
struct TimelineScale: Equatable {
    let width: CGFloat
    let duration: Int
    let start: Double
    let span: Double

    private let margin: CGFloat = 23
    var unit: CGFloat { max(1, width - 2 * margin) / span }
    func x(_ frame: Int) -> CGFloat { x(Double(frame)) }
    func x(_ frame: Double) -> CGFloat { margin + (frame - start) * unit }
    func frame(at x: CGFloat) -> Int {
        max(0, min(duration, Int((start + (x - margin) / unit).rounded())))
    }

    var interval: Int {
        let target = max(1, 57 / unit)
        let base = pow(10, floor(log10(target)))
        for step in [1, 2, 5, 10] where Double(step) * base >= target {
            return step * Int(base)
        }
        return 1
    }

    func ticks(every step: Int) -> StrideThrough<Int> {
        let first = max(0, Int(start - margin / unit)) / step * step
        let last = min(duration, Int(ceil(start + span + margin / unit)))
        return stride(from: first, through: last, by: step)
    }

    func drawRuler(_ context: inout GraphicsContext, height: CGFloat) {
        let major = interval
        let minor = major % 5 == 0 ? major / 5 : max(1, major / 2)
        var ticks = Path()
        for frame in self.ticks(every: minor) {
            let pos = x(frame).rounded() + 0.5
            let isMajor = frame % major == 0
            if isMajor {
                let text = Text(String(frame)).font(.system(size: 10, design: .monospaced)).foregroundStyle(
                    UI.muted)
                context.draw(text, at: CGPoint(x: pos, y: 10.5))
            }
            ticks.move(to: CGPoint(x: pos, y: height - (isMajor ? 8 : 4)))
            ticks.addLine(to: CGPoint(x: pos, y: height))
        }
        context.stroke(ticks, with: .color(UI.muted.opacity(0.53)), lineWidth: 1)
    }
}

struct TimelineGrid: View, Equatable {
    let rows: [TimelineRow]
    let scale: TimelineScale
    let layers: Set<ID>
    let selection: Set<ID>
    let offset: Int
    let copy: Bool

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for frame in scale.ticks(every: scale.interval) {
                let x = scale.x(frame).rounded() + 0.5
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(grid, with: .color(.white.opacity(0.065)), lineWidth: 1)
            for (i, row) in rows.enumerated() {
                let top = CGFloat(i) * TimelineRow.height
                let rect = CGRect(x: 0, y: top, width: size.width, height: TimelineRow.height)
                if layers.contains(row.layerId) {
                    context.fill(Path(rect), with: .color(UI.accent.opacity(row.property == nil ? 0.115 : 0.055)))
                }
                let edge = CGRect(x: 0, y: rect.maxY - 1, width: size.width, height: 1)
                context.fill(Path(edge), with: .color(.white.opacity(0.05)))
                draw(row, y: rect.midY, in: &context)
            }
        }
        .clipped()
    }

    private struct Marker {
        var active: Bool
        var hold: Bool
    }

    private func draw(_ row: TimelineRow, y: Double, in context: inout GraphicsContext) {
        var markers: [Int: Marker] = [:]
        func mark(_ key: Keyframe, at frame: Int, active: Bool) {
            let prev = markers[frame]
            markers[frame] = Marker(
                active: active || prev?.active == true,
                hold: key.easing == .hold && prev?.hold != false)
        }
        for track in row.tracks {
            for key in track.keys {
                let active = selection.contains(key.id)
                if active && copy && offset != 0 { mark(key, at: key.frame, active: false) }
                mark(key, at: key.frame + (active ? offset : 0), active: active)
            }
        }
        guard let first = markers.keys.min(), let last = markers.keys.max() else { return }
        let nested = row.property != nil
        let barHeight: CGFloat = nested ? 2 : 4
        let bar = CGRect(
            x: scale.x(first), y: y - barHeight / 2,
            width: scale.x(last) - scale.x(first), height: barHeight)
        let selected = layers.contains(row.layerId)
        let tint = selected ? Color(hex: "C6ACFF") : Color(hex: "AA93EF")
        context.fill(Path(bar), with: .color(tint.opacity(nested ? 0.19 : 0.30)))
        for (frame, marker) in markers {
            let x = scale.x(frame)
            guard (-8...scale.width + 8).contains(x) else { continue }
            let r: CGFloat = (nested ? 4 : 5.5) + (marker.active ? 1 : 0)
            var shape = Path()
            if marker.hold {
                let box = CGRect(x: x - r * 0.8, y: y - r * 0.8, width: r * 1.6, height: r * 1.6)
                shape.addRoundedRect(in: box, cornerSize: CGSize(width: 1.5, height: 1.5))
            } else {
                shape.move(to: CGPoint(x: x, y: y - r))
                shape.addLine(to: CGPoint(x: x + r, y: y))
                shape.addLine(to: CGPoint(x: x, y: y + r))
                shape.addLine(to: CGPoint(x: x - r, y: y))
                shape.closeSubpath()
            }
            context.fill(shape, with: .color(marker.active ? .white : tint))
            context.stroke(
                shape, with: .color(marker.active ? UI.accent : UI.panel),
                style: StrokeStyle(lineWidth: marker.active ? 1.5 : 1, lineJoin: .round))
        }
    }
}

struct TimelineNeedle: View {
    var x: CGFloat
    var body: some View {
        Canvas { context, size in
            guard (-8...size.width + 8).contains(x) else { return }
            var head = Path()
            head.move(to: CGPoint(x: x - 6, y: 17))
            head.addLine(to: CGPoint(x: x + 6, y: 17))
            head.addLine(to: CGPoint(x: x + 6, y: 24))
            head.addLine(to: CGPoint(x: x, y: 30))
            head.addLine(to: CGPoint(x: x - 6, y: 24))
            head.closeSubpath()
            context.fill(
                Path(CGRect(x: x - 0.75, y: 25, width: 1.5, height: size.height)),
                with: .color(UI.accent))
            context.fill(head, with: .color(UI.accent))
        }
        .clipped().allowsHitTesting(false)
    }
}
#endif

import Foundation

enum LayoutAlignment: String, Codable, CaseIterable, Sendable {
    case start, center, end, stretch
}

struct LayoutContainer: Codable, Hashable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case row, column, grid, stack
    }

    enum Distribution: String, Codable, CaseIterable, Sendable {
        case start, center, end, spaceBetween, spaceAround, spaceEvenly
    }

    var mode: Mode = .row
    var gap: Double = 12
    var padding: Double = 16
    var justify: Distribution = .start
    var align: LayoutAlignment = .center
    var wrap = false
    var columns: Int = 2
    var crossGap: Double?
    var top: Double?
    var right: Double?
    var bottom: Double?
    var left: Double?

    var isFlow: Bool { mode == .row || mode == .column }
    var lineGap: Double { crossGap ?? gap }
    var horizontalPadding: Double { (left ?? padding) + (right ?? padding) }
    var verticalPadding: Double { (top ?? padding) + (bottom ?? padding) }
}

struct LayoutItem: Codable, Hashable, Sendable {
    enum Sizing: String, Codable, CaseIterable, Sendable {
        case fixed, fill, percent, hug
    }

    var width: Sizing = .fixed
    var height: Sizing = .fixed
    var widthPercent: Double = 100
    var heightPercent: Double = 100
    var grow: Double = 1
    var minWidth: Double = 0
    var maxWidth: Double?
    var minHeight: Double = 0
    var maxHeight: Double?
    var horizontal: LayoutAlignment?
    var vertical: LayoutAlignment?
    var absolute = false
    var margin: LayoutEdges?
}

struct LayoutEdges: Codable, Hashable, Sendable {
    var top: Double = 0
    var right: Double = 0
    var bottom: Double = 0
    var left: Double = 0
}

enum LayoutSolver {
    private struct InvalidLayout: LocalizedError {
        let errorDescription: String?
        init(_ name: String, _ reason: String) { errorDescription = "“\(name)” \(reason)." }
    }

    static func validate(_ layers: [Layer]) throws {
        let length = 0.0...1_000_000_000
        for layer in layers {
            if let group = layer.layout {
                guard layer.type == .group else {
                    throw InvalidLayout(layer.name, "must be a group to arrange children")
                }
                let lengths = [
                    group.gap, group.padding, group.crossGap, group.top, group.right, group.bottom, group.left,
                ]
                guard (1...256).contains(group.columns), lengths.allSatisfy({ $0.map(length.contains) ?? true })
                else { throw InvalidLayout(layer.name, "has invalid layout spacing or column count") }
            }
            if let item = layer.layoutItem {
                let margin = item.margin ?? LayoutEdges()
                guard (0...100).contains(item.widthPercent), (0...100).contains(item.heightPercent),
                    (0.001...1_000_000).contains(item.grow),
                    [margin.top, margin.right, margin.bottom, margin.left].allSatisfy(length.contains),
                    length.contains(item.minWidth), length.contains(item.minHeight),
                    item.maxWidth.map({ length.contains($0) && item.minWidth <= $0 }) ?? true,
                    item.maxHeight.map({ length.contains($0) && item.minHeight <= $0 }) ?? true
                else { throw InvalidLayout(layer.name, "has invalid layout sizing or limits") }
            }
        }
    }
}

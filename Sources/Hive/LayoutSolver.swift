import CoreText
import Foundation

extension LayoutSolver {
    /// Work on a sampled pose. The source document keeps its authored positions and dimensions.
    static func solve(_ layers: inout [Layer], width: Double, height: Double) {
        guard layers.contains(where: { $0.layout != nil || $0.layoutItem != nil }) else { return }
        let frames = LayoutPass(layers, width: width, height: height).frames
        for i in layers.indices where frames[i].changed {
            let frame = frames[i]
            layers[i].x = frame.x
            layers[i].y = frame.y
            // Paths have their own coordinate space. Adjust the transform so hit tests,
            // clipping and painting all continue to use the same local bounds.
            if layers[i].type == .path {
                if layers[i].width > 0 { layers[i].scaleX *= frame.width / layers[i].width }
                if layers[i].height > 0 { layers[i].scaleY *= frame.height / layers[i].height }
            } else {
                layers[i].width = frame.width
                layers[i].height = frame.height
            }
        }
    }
}

private struct Frame {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var changed = false

    init(_ layer: Layer) {
        x = layer.x
        y = layer.y
        width = max(0, layer.width)
        height = max(0, layer.height)
    }
}

private struct Dimension {
    let sizing: LayoutItem.Sizing
    let fraction: Double
    let minimum: Double
    let maximum: Double
    let before: Double
    let after: Double
    let alignment: LayoutAlignment?

    init(_ item: LayoutItem, horizontal: Bool) {
        let margin = item.margin ?? LayoutEdges()
        sizing = horizontal ? item.width : item.height
        fraction = (horizontal ? item.widthPercent : item.heightPercent) / 100
        minimum = horizontal ? item.minWidth : item.minHeight
        maximum = (horizontal ? item.maxWidth : item.maxHeight) ?? .infinity
        alignment = horizontal ? item.horizontal : item.vertical
        before = horizontal ? margin.left : margin.top
        after = horizontal ? margin.right : margin.bottom
    }

    var margins: Double { before + after }

    func clamp(_ value: Double) -> Double { min(maximum, max(minimum, value)) }

    func basis(_ natural: Double, within space: Double) -> Double {
        sizing == .fill ? minimum : resolve(natural, within: space, align: .start)
    }

    func resolve(_ natural: Double, within space: Double, align: LayoutAlignment) -> Double {
        let available = max(0, space - margins)
        if align == .stretch || sizing == .fill { return clamp(available) }
        if sizing == .percent { return clamp(available * fraction) }
        return clamp(natural)
    }

    func center(_ length: Double, within space: Double, align: LayoutAlignment) -> Double {
        let slack = space - margins - length
        switch align {
        case .start: return before + length / 2
        case .end: return before + length / 2 + slack
        case .center, .stretch: return before + length / 2 + slack / 2
        }
    }
}

/// Resolve preferred sizes from leaves to roots, then assign the actual frames from
/// roots to leaves. The frame array keeps layer data and sibling order untouched.
private struct LayoutPass {
    let layers: [Layer]
    let children: [ID?: [Int]]
    var frames: [Frame]

    init(_ source: [Layer], width: Double, height: Double) {
        layers = source
        frames = source.map(Frame.init)
        children = Dictionary(grouping: source.indices.filter { !source[$0].hidden }) { source[$0].parentId }
        let roots = children[nil] ?? []
        var order = roots
        var cursor = 0
        while cursor < order.count {
            guard order.count <= source.count else { return }
            if let next = children[source[order[cursor]].id] { order.append(contentsOf: next) }
            cursor += 1
        }
        for i in order.reversed() {
            guard let item = source[i].layoutItem,
                item.width == .hug || item.height == .hug
            else { continue }
            if let layout = source[i].layout {
                let natural = measure(i, layout)
                if item.width == .hug { frames[i].width = natural.width }
                if item.height == .hug { frames[i].height = natural.height }
            } else if source[i].type == .text {
                let size = textSize(source[i])
                if item.width == .hug { frames[i].width = size.width }
                if item.height == .hug { frames[i].height = size.height }
            }
        }
        let artboard = CGRect(x: 0, y: 0, width: width, height: height)
        for i in roots where source[i].layoutItem != nil {
            place(i, in: artboard, horizontal: .center, vertical: .center)
        }
        for i in order {
            guard let layout = source[i].layout, let list = children[source[i].id] else { continue }
            let frame = frames[i]
            let bounds = CGRect(
                x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
            let content = CGRect(
                x: bounds.minX + (layout.left ?? layout.padding),
                y: bounds.minY + (layout.top ?? layout.padding),
                width: max(0, bounds.width - layout.horizontalPadding),
                height: max(0, bounds.height - layout.verticalPadding))
            let relative = list.filter { source[$0].layoutItem?.absolute != true }
            if layout.isFlow {
                flow(relative, layout, in: content)
            } else {
                cells(relative, layout, in: content)
            }
            for j in list where source[j].layoutItem?.absolute == true {
                place(j, in: bounds, horizontal: .center, vertical: .center)
            }
        }
    }

    private func textSize(_ layer: Layer) -> CGSize {
        let font = CTFontCreateWithName(layer.fontFamily as CFString, max(1, layer.fontSize), nil)
        let chosen =
            layer.fontWeight > 550
            ? CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .boldTrait, .boldTrait) ?? font : font
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: layer.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): chosen]))
        let rect = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return rect.isNull ? .zero : rect.size
    }

    /// Percent and fill depend on the parent's size. When the parent itself hugs,
    /// use those children's design dimensions as their intrinsic contribution.
    private func measure(_ index: Int, _ layout: LayoutContainer) -> CGSize {
        var width = 0.0, height = 0.0, count = 0
        for child in children[layers[index].id] ?? [] {
            let item = layers[child].layoutItem ?? LayoutItem()
            if item.absolute { continue }
            let x = Dimension(item, horizontal: true)
            let y = Dimension(item, horizontal: false)
            let w = x.clamp(frames[child].width) + x.margins
            let h = y.clamp(frames[child].height) + y.margins
            let gap = count == 0 ? 0 : layout.gap
            width = layout.mode == .row ? width + gap + w : max(width, w)
            height = layout.mode == .column ? height + gap + h : max(height, h)
            count += 1
        }
        if layout.mode == .grid && count > 0 {
            let columns = max(1, layout.columns)
            let rows = 1 + (count - 1) / columns
            width = width * Double(columns) + layout.gap * Double(columns - 1)
            height = height * Double(rows) + layout.lineGap * Double(rows - 1)
        }
        return CGSize(width: width + layout.horizontalPadding, height: height + layout.verticalPadding)
    }

    private mutating func place(
        _ i: Int, in rect: CGRect, horizontal: LayoutAlignment, vertical: LayoutAlignment
    ) {
        let item = layers[i].layoutItem ?? LayoutItem()
        let x = Dimension(item, horizontal: true)
        let y = Dimension(item, horizontal: false)
        let h = x.alignment ?? horizontal
        let v = y.alignment ?? vertical
        var frame = frames[i]
        if !item.absolute || x.alignment != nil {
            frame.width = x.resolve(frame.width, within: rect.width, align: h)
            frame.changed = true
        } else {
            frame.width = layers[i].width
        }
        if !item.absolute || y.alignment != nil {
            frame.height = y.resolve(frame.height, within: rect.height, align: v)
            frame.changed = true
        } else {
            frame.height = layers[i].height
        }
        if !item.absolute || x.alignment != nil {
            if x.sizing == .hug && h != .stretch,
                let width = wrappedExtent(i, row: false, length: frame.height)
            {
                frame.width = x.clamp(width)
            }
            frame.x = rect.minX + x.center(frame.width, within: rect.width, align: h)
        }
        if !item.absolute || y.alignment != nil {
            if y.sizing == .hug && v != .stretch,
                let height = wrappedExtent(i, row: true, length: frame.width)
            {
                frame.height = y.clamp(height)
            }
            frame.y = rect.minY + y.center(frame.height, within: rect.height, align: v)
        }
        frames[i] = frame
    }

    private mutating func cells(_ list: [Int], _ layout: LayoutContainer, in rect: CGRect) {
        guard !list.isEmpty else { return }
        let grid = layout.mode == .grid
        let columns = grid ? max(1, layout.columns) : 1
        let rows = grid ? 1 + (list.count - 1) / columns : 1
        let w = max(0, rect.width - layout.gap * Double(columns - 1)) / Double(columns)
        let h = max(0, rect.height - layout.lineGap * Double(rows - 1)) / Double(rows)
        let horizontal: LayoutAlignment =
            layout.justify == .start ? .start : (layout.justify == .end ? .end : .center)
        for (offset, i) in list.enumerated() {
            let x = rect.minX + Double(offset % columns) * (w + layout.gap)
            let y = rect.minY + Double(grid ? offset / columns : 0) * (h + layout.lineGap)
            place(i, in: CGRect(x: x, y: y, width: w, height: h), horizontal: horizontal, vertical: layout.align)
        }
    }
}

private struct FlowItem {
    let index: Int
    let main: Dimension
    let cross: Dimension
    let weight: Double
    var length: Double
    var breadth: Double

    var occupied: Double { length + main.margins }
    var thickness: Double { breadth + cross.margins }
    var capacity: Double { main.maximum - length }
}

private extension LayoutPass {
    /// A wrapped group's Hug dimension depends on the other axis after its
    /// parent assigns space. Measure line breaks with the same minimum fill basis.
    func wrappedExtent(_ index: Int, row: Bool, length: Double) -> Double? {
        guard let layout = layers[index].layout, layout.wrap,
            layout.mode == (row ? .row : .column)
        else { return nil }
        let limit = max(0, length - (row ? layout.horizontalPadding : layout.verticalPadding))
        var total = row ? layout.verticalPadding : layout.horizontalPadding
        var line = 0.0, extent = 0.0
        var first = true
        for child in children[layers[index].id] ?? [] {
            let item = layers[child].layoutItem ?? LayoutItem()
            if item.absolute { continue }
            let main = Dimension(item, horizontal: row)
            let cross = Dimension(item, horizontal: !row)
            let w = row ? frames[child].width : frames[child].height
            let h = row ? frames[child].height : frames[child].width
            let occupied = main.margins + main.basis(w, within: limit)
            if !first && line + layout.gap + occupied > limit {
                total += extent + layout.lineGap
                extent = 0
                line = 0
            } else if !first {
                line += layout.gap
            }
            first = false
            line += occupied
            extent = max(extent, cross.clamp(h) + cross.margins)
        }
        return total + extent
    }

    mutating func flow(_ list: [Int], _ layout: LayoutContainer, in rect: CGRect) {
        let row = layout.mode == .row
        let length = row ? rect.width : rect.height
        let breadth = row ? rect.height : rect.width
        var origin = row ? rect.minY : rect.minX
        var line = [FlowItem]()
        var used = 0.0

        for i in list {
            let item = layers[i].layoutItem ?? LayoutItem()
            let main = Dimension(item, horizontal: row)
            let cross = Dimension(item, horizontal: !row)
            let w = row ? frames[i].width : frames[i].height
            let h = row ? frames[i].height : frames[i].width
            var entry = FlowItem(
                index: i, main: main, cross: cross, weight: item.grow,
                length: main.basis(w, within: length),
                breadth: layout.wrap && cross.sizing == .fill
                    ? cross.clamp(h)
                    : cross.resolve(
                        h, within: breadth, align: layout.wrap ? .start : (cross.alignment ?? layout.align)))
            if main.sizing == .hug, let size = wrappedExtent(i, row: !row, length: entry.breadth) {
                entry.length = main.clamp(size)
            }
            if layout.wrap && !line.isEmpty && used + layout.gap + entry.occupied > length {
                let extent = arrange(&line, layout, in: rect, origin: origin, slack: max(0, length - used))
                origin += extent + layout.lineGap
                line.removeAll(keepingCapacity: true)
                used = 0
            }
            if !line.isEmpty { used += layout.gap }
            line.append(entry)
            used += entry.occupied
        }
        if !line.isEmpty {
            _ = arrange(&line, layout, in: rect, origin: origin, slack: max(0, length - used))
        }
    }

    /// Reserve minima first. Freeze children at their maxima in ascending order
    /// of available capacity per unit of weight, sharing any remainder once.
    func distribute(_ line: inout [FlowItem], _ available: Double) -> Double {
        var slack = available
        var weight = 0.0
        var capped = [Int]()
        for i in line.indices where line[i].main.sizing == .fill {
            weight += line[i].weight
            if line[i].main.maximum.isFinite { capped.append(i) }
        }
        guard weight > 0, slack > 0 else { return slack }
        capped.sort { line[$0].capacity / line[$0].weight < line[$1].capacity / line[$1].weight }
        for i in capped {
            let cap = line[i].capacity
            if cap > slack * line[i].weight / weight { break }
            weight -= line[i].weight
            slack -= cap
            line[i].length = line[i].main.maximum
        }
        guard weight > 0 else { return slack }
        for i in line.indices where line[i].main.sizing == .fill && line[i].capacity > 0 {
            line[i].length = line[i].main.clamp(line[i].length + slack * line[i].weight / weight)
        }
        return 0
    }

    mutating func arrange(
        _ line: inout [FlowItem], _ layout: LayoutContainer, in rect: CGRect, origin: Double, slack: Double
    ) -> Double {
        let row = layout.mode == .row
        let extra = distribute(&line, slack)
        let count = Double(line.count)
        var cursor = row ? rect.minX : rect.minY
        var gap = layout.gap
        switch layout.justify {
        case .start: break
        case .center: cursor += extra / 2
        case .end: cursor += extra
        case .spaceBetween: if count > 1 { gap += extra / (count - 1) }
        case .spaceAround:
            gap += extra / count
            cursor += extra / count / 2
        case .spaceEvenly:
            gap += extra / (count + 1)
            cursor += extra / (count + 1)
        }
        for i in line.indices where line[i].cross.sizing == .hug {
            if let size = wrappedExtent(line[i].index, row: row, length: line[i].length) {
                line[i].breadth = line[i].cross.clamp(size)
            }
        }
        let extent = layout.wrap ? line.reduce(0) { max($0, $1.thickness) } : (row ? rect.height : rect.width)
        for entry in line {
            let axis = entry.cross
            let alignment = axis.alignment ?? layout.align
            let stretch = alignment == .stretch || axis.sizing == .fill
            let breadth = stretch ? axis.clamp(extent - axis.margins) : entry.breadth
            let along = cursor + entry.main.before + entry.length / 2
            let across = origin + axis.center(breadth, within: extent, align: alignment)
            frames[entry.index].x = row ? along : across
            frames[entry.index].y = row ? across : along
            frames[entry.index].width = row ? entry.length : breadth
            frames[entry.index].height = row ? breadth : entry.length
            frames[entry.index].changed = true
            cursor += entry.occupied + gap
        }
        return extent
    }
}

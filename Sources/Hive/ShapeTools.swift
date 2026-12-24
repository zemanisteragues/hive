#if os(macOS)
import CoreText
import SwiftUI

enum ShapeOperation: String, CaseIterable {
    case union = "Union"
    case subtract = "Subtract Front"
    case intersect = "Intersect"
    case exclude = "Exclude"

    func apply(_ base: CGPath, _ next: CGPath) -> CGPath {
        switch self {
        case .union: base.union(next)
        case .subtract: base.subtracting(next)
        case .intersect: base.intersection(next)
        case .exclude: base.symmetricDifference(next)
        }
    }
}

/// Converts the same Core Text line used for SVG placement. Run positions carry
/// kerning, ligatures and bidirectional shaping. Fallback runs have their own font.
private func outlinedText(_ layer: Layer) -> CGPath? {
    let line = svgTextLine(layer)
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    guard !ink.isNull, !ink.isEmpty else { return nil }
    let combined = CGMutablePath()
    let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    for run in runs {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let value = attributes[kCTFontAttributeName] else { return nil }
        let font = value as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for i in glyphs.indices {
            guard let outline = CTFontCreatePathForGlyph(font, glyphs[i], nil), !outline.isEmpty else {
                // Spaces can be skipped. A visible bitmap-only glyph cannot be
                // converted, so leave the entire text layer intact.
                let box = CTFontGetBoundingRectsForGlyphs(font, .default, [glyphs[i]], nil, 1)
                if !box.isEmpty { return nil }
                continue
            }
            let p = positions[i]
            let matrix = CGAffineTransform(
                a: 1, b: 0, c: 0, d: -1,
                tx: p.x - ink.midX, ty: ink.midY - p.y)
            combined.addPath(outline, transform: matrix)
        }
    }
    return combined.isEmpty ? nil : combined
}

private extension Layer {
    var vectorPath: CGPath? { type == .text ? outlinedText(self) : shape }

    func replacingGeometry(_ path: CGPath, preserveBounds: Bool = false) -> Layer? {
        let box = path.boundingBoxOfPath
        guard !box.isNull, !box.isEmpty, !box.isInfinite else { return nil }
        var result = self
        result.type = .path
        result.radius = 0
        if type == .text {
            // The canvas draws text with its solid fill only.
            result.text = ""
            result.stroke = "none"
            result.strokeWidth = 0
            result.gradient = nil
        }
        if preserveBounds {
            result.d = SVGPath.serialize(path)
            return result
        }
        let cx = box.midX, cy = box.midY
        var move = CGAffineTransform(translationX: -cx, y: -cy)
        guard let centered = path.copy(using: &move) else { return nil }
        result.d = SVGPath.serialize(centered)
        result.width = box.width
        result.height = box.height
        // Keep the pivot fixed in parent coordinates. The opposite translation
        // of the new origin preserves every vertex under scale, skew and rotation.
        result.x += cx
        result.y += cy
        result.pivotX -= cx
        result.pivotY -= cy
        if var g = result.gradient {
            g.x1 = ((g.x1 - 0.5) * width - cx) / box.width + 0.5
            g.y1 = ((g.y1 - 0.5) * height - cy) / box.height + 0.5
            g.x2 = ((g.x2 - 0.5) * width - cx) / box.width + 0.5
            g.y2 = ((g.y2 - 0.5) * height - cy) / box.height + 0.5
            result.gradient = g
        }
        return result
    }
}

/// Layers are collected in paint order, regardless of selection order. All
/// geometry is computed before changing the document so failures are atomic.
struct ShapeSelection {
    let layers: [Layer]
    let editable: Bool

    init(_ board: Artboard, ids: [ID]) {
        if ids.isEmpty { layers = []; editable = false; return }
        let selected = Set(ids)
        layers = board.layers.filter { selected.contains($0.id) }
        let scene = Scene(board.layers, board: board)
        editable =
            !layers.isEmpty && layers.count == selected.count
            && layers.allSatisfy { layer in
                [.rect, .ellipse, .polygon, .star, .path, .text].contains(layer.type)
                    && layer.mesh == nil && layer.script == nil && layer.layoutItem == nil
                    && scene[layer.parentId]?.layout == nil
                    && scene.children[layer.id] == nil && abs(layer.scaleX * layer.scaleY) > 1e-10
                    && scene.lineage(layer.id).allSatisfy { id in
                        guard let ancestor = scene[id] else { return false }
                        return !ancestor.locked && !ancestor.hidden
                    }
            } && !board.clips.contains { clip in clip.tracks.contains { selected.contains($0.layerId) } }
            && !board.machine.listeners.contains { $0.layerId.map(selected.contains) == true }
            && !board.machine.bindings.contains { selected.contains($0.layerId) }
            && !board.layers.contains { l in
                guard let rule = l.constraint else { return false }
                return selected.contains(l.id) || selected.contains(rule.targetId)
            }
    }

    var canConvert: Bool { editable && layers.contains { $0.type != .path } }
    var canCombine: Bool {
        editable && layers.count > 1 && layers.allSatisfy { $0.parentId == layers.first?.parentId }
    }

    func converted() -> [Layer]? {
        guard canConvert else { return nil }
        var result: [Layer] = []
        for layer in layers {
            if layer.type == .path { result.append(layer); continue }
            // A layer clip is tied to its original rectangular bounds.
            guard let path = layer.vectorPath,
                let converted = layer.replacingGeometry(path, preserveBounds: layer.clip)
            else { return nil }
            result.append(converted)
        }
        return result
    }

    func combined(_ operation: ShapeOperation) -> Layer? {
        guard canCombine, let base = layers.first else { return nil }
        let inverse = base.transform.inverted()
        var combined: CGPath?
        for layer in layers {
            guard let geometry = layer.vectorPath else { return nil }
            var outline = geometry.normalized(using: layer.evenOdd ? .evenOdd : .winding)
            if layer.clip {
                outline = outline.intersection(CGPath(rect: layer.bounds, transform: nil))
            }
            guard !outline.isEmpty, !outline.boundingBoxOfPath.isEmpty else { return nil }
            if let current = combined {
                var relative = layer.transform.concatenating(inverse)
                guard let placed = outline.copy(using: &relative) else { return nil }
                combined = operation.apply(current, placed)
            } else {
                combined = outline
            }
        }
        guard let combined, var result = base.replacingGeometry(combined) else { return nil }
        result.name = operation.rawValue
        result.clip = false
        result.evenOdd = false
        return result
    }
}

extension Editor {
    func combineShapes(_ operation: ShapeOperation) {
        let shapes = ShapeSelection(board, ids: selection)
        guard shapes.canCombine else { return }
        guard let result = shapes.combined(operation) else {
            notify("No filled area remains. The original layers are unchanged.")
            return
        }
        let removed = Set(shapes.layers.dropFirst().map(\.id))
        stop()
        mutateBoard { board in
            guard let index = board.layers.firstIndex(where: { $0.id == result.id }) else { return }
            board.layers[index] = result
            board.layers.removeAll { removed.contains($0.id) }
        }
        select([result.id])
    }

    func convertToPaths() {
        let shapes = ShapeSelection(board, ids: selection)
        guard shapes.canConvert else { return }
        guard let converted = shapes.converted() else {
            notify("One or more layers have no vector outline.")
            return
        }
        let replacements = Dictionary(uniqueKeysWithValues: converted.map { ($0.id, $0) })
        stop()
        mutateBoard { board in
            for i in board.layers.indices {
                if let replacement = replacements[board.layers[i].id] { board.layers[i] = replacement }
            }
        }
    }
}

struct ShapeActions: View {
    let editor: Editor

    var body: some View {
        let shapes = ShapeSelection(editor.board, ids: editor.selection)
        let text = !shapes.layers.isEmpty && shapes.layers.allSatisfy { $0.type == .text }
        Button(text ? "Outline Text" : "Convert to Path") { editor.convertToPaths() }
            .disabled(!shapes.canConvert)
        Menu("Combine Shapes") {
            ForEach(ShapeOperation.allCases, id: \.self) { operation in
                Button(operation.rawValue) { editor.combineShapes(operation) }
            }
        }
        .disabled(!shapes.canCombine)
    }
}
#endif

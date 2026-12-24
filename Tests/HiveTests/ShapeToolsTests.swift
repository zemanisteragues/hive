import CoreGraphics
import Foundation
import Testing

@testable import Hive

@Suite struct ShapeToolsTests {
    private func contains(_ layer: Layer, _ point: CGPoint) -> Bool {
        layer.shape.contains(
            point.applying(layer.transform.inverted()), using: layer.evenOdd ? .evenOdd : .winding)
    }

    @Test func booleanRegionsAndStacking() throws {
        let a = Layer(
            name: "Base", type: .rect, x: 40, y: 25, width: 60, height: 40,
            opacity: 0.65, fill: "#DDBB77", stroke: "#112233", strokeWidth: 2)
        let b = Layer(name: "Top", type: .rect, x: 70, y: 25, width: 60, height: 40)
        let selection = ShapeSelection(Artboard(layers: [a, b]), ids: [b.id, a.id])
        let expected: [ShapeOperation: [Bool]] = [
            .union: [true, true, true],
            .intersect: [false, true, false],
            .subtract: [true, false, false],
            .exclude: [true, false, true],
        ]
        for operation in ShapeOperation.allCases {
            let result = try #require(selection.combined(operation))
            #expect(result.id == a.id && result.type == .path)
            #expect(result.opacity == a.opacity && result.fill == a.fill)
            #expect(result.stroke == a.stroke && result.strokeWidth == a.strokeWidth)
            let hits = [20, 55, 85].map { contains(result, CGPoint(x: $0, y: 25)) }
            #expect(hits == expected[operation])
            #expect(!contains(result, CGPoint(x: 0, y: 0)))
        }
    }

    @Test func arbitraryTransformsPreserveWorldSpaceAndGradient() throws {
        let parent = Layer(name: "Parent", type: .group, x: 150, y: 250, rotation: 10, scaleX: 1.7)
        let gradient = PaintGradient(
            stops: [
                .init(offset: 0, color: "#000000"),
                .init(offset: 1, color: "#FFFFFF"),
            ], x1: 0.1, y1: 0.2)
        let base = Layer(
            name: "Oval", type: .ellipse, parentId: parent.id, x: -20, y: 35, width: 80, height: 40,
            rotation: -18, scaleX: 1.3, scaleY: 0.8, gradient: gradient, skewX: 12,
            pivotX: -8, pivotY: 11)
        let other = Layer(
            name: "Box", type: .rect, parentId: parent.id, x: 20, y: 30,
            width: 50, height: 60, rotation: 16, scaleX: -1, radius: 4)
        let board = Artboard(layers: [parent, base, other])
        let selected = ShapeSelection(board, ids: [other.id, base.id])
        let result = try #require(selected.combined(.union))
        #expect(result.parentId == parent.id)
        #expect(abs(base.x + base.pivotX - result.x - result.pivotX) < 1e-6)
        #expect(abs(base.y + base.pivotY - result.y - result.pivotY) < 1e-6)
        let newGradient = try #require(result.gradient)
        let oldPoint = CGPoint(x: (gradient.x1 - 0.5) * base.width, y: (gradient.y1 - 0.5) * base.height)
            .applying(Scene(board.layers).world(base.id))
        let newPoint = CGPoint(x: (newGradient.x1 - 0.5) * result.width, y: (newGradient.y1 - 0.5) * result.height)
            .applying(Scene([parent, result]).world(result.id))
        #expect(abs(oldPoint.x - newPoint.x) < 1e-6 && abs(oldPoint.y - newPoint.y) < 1e-6)
        for point in [CGPoint(x: -22, y: 31), CGPoint(x: 0, y: 32), CGPoint(x: 30, y: 15), CGPoint(x: 30, y: 80)] {
            #expect(contains(result, point) == (contains(base, point) || contains(other, point)))
        }
    }

    @Test func compoundHolesAndNaryUnion() throws {
        let ring = Layer(
            name: "Ring", type: .path, width: 100, height: 100,
            d: "M-50 -50h100v100h-100z M-30 -30h60v60h-60z", evenOdd: true)
        let small = Layer(name: "Center", type: .ellipse, width: 20, height: 20)
        let right = Layer(name: "Edge", type: .rect, x: 55, width: 30, height: 20)
        let layers = [ring, small, right]
        let selection = ShapeSelection(Artboard(layers: layers), ids: layers.map(\.id))
        let result = try #require(selection.combined(.union))
        #expect(contains(result, .zero))
        #expect(!contains(result, CGPoint(x: 20, y: 0)))
        #expect(contains(result, CGPoint(x: 40, y: 0)))
        #expect(contains(result, CGPoint(x: 65, y: 0)))
        #expect(selection.combined(.intersect) == nil)
    }

    @Test func convertPrimitiveAndOutlineText() throws {
        let text = Layer(
            name: "Title", type: .text, x: 12, y: 20, rotation: 12, fill: "#FFFFFF",
            text: "Hello office", fontSize: 64, fontWeight: 700)
        let star = Layer(
            name: "Shape", type: .star, x: 31, y: 92, width: 65, height: 72,
            rotation: 33, scaleY: 1.2, skewX: 12, pivotY: 5)
        let selected = ShapeSelection(Artboard(layers: [text, star]), ids: [text.id, star.id])
        let results = try #require(selected.converted())
        try #require(results.count == 2)
        #expect(results.allSatisfy { $0.type == .path && !$0.d.isEmpty })
        let label = results[0]
        let bounds = svgTextMetrics(text).bounds
        // Core Text line metrics can be rounded to a subpixel, unlike path extrema.
        #expect(abs(label.width - bounds.width) < 0.5)
        #expect(abs(label.height - bounds.height) < 0.5)
        #expect(label.id == text.id && label.fill == text.fill && label.text.isEmpty)
        #expect(label.d.contains("Q") || label.d.contains("C"))
        var oldMatrix = star.transform
        var newMatrix = results[1].transform
        let old = try #require(star.shape.copy(using: &oldMatrix)?.boundingBoxOfPath)
        let new = try #require(results[1].shape.copy(using: &newMatrix)?.boundingBoxOfPath)
        #expect(abs(old.minX - new.minX) < 1e-6 && abs(old.maxY - new.maxY) < 1e-6)
        #expect(abs(old.width - new.width) < 1e-6 && abs(old.height - new.height) < 1e-6)
        var blank = text
        blank.text = "   "
        let invalid = ShapeSelection(Artboard(layers: [blank, star]), ids: [blank.id, star.id])
        #expect(invalid.converted() == nil)
    }

    @Test func textOutlinesMatchCanvasPixels() throws {
        let text = Layer(
            name: "Label", type: .text, x: 230, y: 100, rotation: -12, fill: "#FFFFFF",
            text: "Hello office", fontSize: 64, fontWeight: 700)
        let board = Artboard(width: 460, height: 200, background: "none", layers: [text])
        let path = try #require(ShapeSelection(board, ids: [text.id]).converted()?.first)
        func coverage(_ layer: Layer) throws -> Set<Int> {
            // At 2× the line's font hinting has less effect on the thresholded edges.
            let width = 920, height = 400
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 2, y: -2)
            Renderer().draw(context, board: board, scene: Scene([layer]))
            let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
            return Set((0..<(width * height)).filter { pixels[4 * $0 + 3] > 127 })
        }
        let before = try coverage(text), after = try coverage(path)
        let overlap = Double(before.intersection(after).count) / Double(before.union(after).count)
        #expect(overlap > 0.9)
    }

    @Test func unsupportedSelectionsAreProtected() {
        let a = Layer(name: "A", type: .rect)
        let b = Layer(name: "B", type: .ellipse)
        let parent = Layer(name: "Group", type: .group)
        var board = Artboard(layers: [a, b, parent])
        func selection() -> ShapeSelection { ShapeSelection(board, ids: [a.id, b.id]) }
        #expect(selection().canCombine)
        board.layers[1].locked = true
        #expect(!selection().editable)
        board.layers[1].locked = false
        board.layers[1].parentId = parent.id
        #expect(!selection().canCombine)
        board.layers[2].locked = true
        #expect(!selection().editable)
        board.layers = [a, b, Layer(name: "Child", type: .ellipse, parentId: a.id)]
        #expect(!selection().editable)
        board.layers = [a, b]
        board.clips.append(Clip(name: "Other", tracks: [Track(layerId: b.id, prop: .x, keys: [])]))
        #expect(!selection().editable)
        board.clips.removeLast()
        board.machine.listeners = [MachineListener(layerId: b.id, inputId: "unused")]
        #expect(!selection().editable)
        board.machine.listeners = []
        board.machine.bindings = [MachineBinding(inputId: "input", layerId: a.id, prop: .opacity)]
        #expect(!selection().editable)
    }

    @Test @MainActor func singleUndoAndEmptyResult() throws {
        let a = Layer(name: "A", type: .rect, width: 40, height: 40)
        let b = Layer(name: "B", type: .ellipse, x: 120, width: 42, height: 40)
        let untouched = Layer(name: "Middle", type: .text, text: "Keep")
        let original = Project(boards: [Artboard(layers: [a, untouched, b])])
        let editor = Editor(project: original)
        editor.recoveryEnabled = false
        editor.select([b.id, a.id])
        editor.combineShapes(.intersect)
        #expect(editor.project == original && !editor.canUndo)
        editor.combineShapes(.union)
        #expect(editor.board.layers.map(\.id) == [a.id, untouched.id])
        #expect(editor.board.layers[1] == untouched)
        #expect(editor.selection == [a.id])
        try editor.project.validate()
        editor.undo()
        #expect(editor.project == original && !editor.canUndo)
        editor.select([untouched.id])
        editor.convertToPaths()
        #expect(editor.selected?.type == .path)
        editor.undo()
        #expect(editor.project == original)
    }
}

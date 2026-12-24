import Foundation
import Testing

@testable import Hive

struct LayoutTests {
    private func group(
        _ layout: LayoutContainer, width: Double = 320, height: Double = 120, item: LayoutItem? = nil
    ) -> Layer {
        Layer(
            id: "g", name: "Group", type: .group, x: 160, y: 60, width: width, height: height, layout: layout,
            layoutItem: item)
    }

    private func box(
        _ id: String, width: Double = 40, height: Double = 20, item: LayoutItem? = nil
    ) -> Layer {
        Layer(id: id, name: id, type: .rect, parentId: "g", width: width, height: height, layoutItem: item)
    }

    @Test func rowSharesFreeSpaceAndRedistributesAtCaps() {
        let flow = LayoutContainer(mode: .row, gap: 10, padding: 10, align: .stretch)
        let layers = [
            group(flow),
            box("a", width: 70),
            box("b", item: LayoutItem(width: .fill, grow: 1, minWidth: 10, maxHeight: 60)),
            box("c", item: LayoutItem(width: .fill, grow: 3)),
        ]
        let scene = Scene(layers)
        #expect(scene["a"]?.x == -115)
        #expect(scene["a"]?.height == 100)
        #expect(scene["b"]?.width == 60)
        #expect(scene["b"]?.height == 60)
        #expect(scene["b"]?.y == 0)
        #expect(scene["c"]?.width == 150)
        #expect(scene["c"]?.x == 75)
        var capped = layers
        capped[3].layoutItem?.maxWidth = 80
        #expect(Scene(capped)["b"]?.width == 130)
        #expect(Scene(capped)["c"]?.width == 80)
    }

    @Test func columnHonorsAsymmetricPaddingMarginsAndPercent() {
        let flow = LayoutContainer(
            mode: .column, gap: 6, padding: 10, justify: .spaceBetween, align: .end, left: 30)
        let item = LayoutItem(width: .percent, widthPercent: 50, margin: LayoutEdges(top: 3, right: 20))
        let scene = Scene([group(flow), box("a", item: item), box("b", item: LayoutItem(horizontal: .start))])
        #expect(scene["a"]?.width == 130)
        #expect(scene["a"]?.x == 65)
        #expect(scene["a"]?.y == -37)
        #expect(scene["b"]?.x == -110)
        #expect(scene["b"]?.y == 40)
    }

    @Test func nestedGridFillsResizedArtboardWhenParentComesLast() {
        let outer = group(
            LayoutContainer(mode: .grid, gap: 20, padding: 10, columns: 2, crossGap: 10),
            item: LayoutItem(width: .fill, height: .fill))
        let fill = LayoutItem(width: .fill, height: .fill)
        let inner = Layer(
            id: "inner", name: "Nested stack", type: .group, parentId: "g",
            layout: LayoutContainer(mode: .stack, padding: 4, justify: .center), layoutItem: fill)
        let layers = [
            Layer(id: "bg", name: "Backdrop", type: .rect, parentId: "inner", layoutItem: fill),
            Layer(id: "dot", name: "Marker", type: .ellipse, parentId: "inner", width: 12, height: 12),
            inner, box("b", item: fill), box("c", item: fill), outer,
        ]
        let board = Artboard(width: 440, height: 230, layers: layers)
        let scene = Scene(layers, board: board)
        #expect(scene["g"]?.x == 220)
        #expect(scene["inner"]?.width == 200)
        #expect(scene["inner"]?.height == 100)
        #expect(scene["b"]?.x == 110)
        #expect(scene["c"]?.y == 55)
        #expect(scene["bg"]?.width == 192)
        #expect(scene["bg"]?.height == 92)
        #expect(scene.hit(CGPoint(x: 110, y: 60)) == "dot")
        #expect(scene.hit(CGPoint(x: 100, y: 60)) == "bg")
        var resized = board
        resized.width = 640
        #expect(Scene(layers, board: resized)["bg"]?.width == 292)
        #expect(board.layers == layers)
    }

    @Test func wrapMeasuresHugAtAssignedWidthAndSkipsHiddenLayers() {
        let flow = LayoutContainer(mode: .row, gap: 10, padding: 5, wrap: true, crossGap: 6)
        var layers = [
            group(flow, item: LayoutItem(width: .fill, height: .hug)),
            box("a"), box("b"), box("c"), box("d"),
        ]
        layers[2].hidden = true
        let board = Artboard(width: 100, height: 200)
        let scene = Scene(layers, board: board)
        #expect(scene["g"]?.height == 56)
        #expect(scene["a"]?.x == -25)
        #expect(scene["c"]?.x == 25)
        #expect(scene["d"]?.x == -25)
        #expect(scene["d"]?.y == 13)
        #expect(scene["b"]?.x == 0)
        layers[0].layout?.mode = .column
        layers[0].layoutItem = LayoutItem(width: .hug, height: .fixed)
        layers[0].height = 60
        let column = Scene(layers)
        #expect(column["g"]?.width == 96)
        #expect(column["d"]?.x == 23)
    }

    @Test func absoluteCanPinOrStayFreeWithoutTakingSpace() {
        let badge = LayoutItem(
            horizontal: .end, vertical: .start, absolute: true, margin: LayoutEdges(top: 7, right: 12))
        let background = LayoutItem(
            horizontal: .stretch, vertical: .stretch, absolute: true, margin: LayoutEdges(left: 6))
        let layers = [
            group(LayoutContainer(gap: 8, padding: 12, justify: .center)),
            box("background", item: background),
            box("free", item: LayoutItem(absolute: true)),
            box("dot"), box("badge", item: badge),
        ]
        let scene = Scene(layers)
        #expect(scene["background"]?.width == 314)
        #expect(scene["background"]?.x == 3)
        #expect(scene["badge"]?.x == 128)
        #expect(scene["badge"]?.y == -43)
        #expect(scene["free"] == layers[2])
        #expect(scene["dot"]?.x == 0)
    }

    @Test func hugUsesCoreTextAndNestedContent() throws {
        let hug = LayoutItem(width: .hug, height: .hug)
        var layers = [
            group(LayoutContainer(gap: 10, padding: 4), item: hug),
            Layer(id: "word", name: "Word", type: .text, parentId: "g", text: "M", fontSize: 18, layoutItem: hug),
            box("icon", width: 12, height: 12),
        ]
        let before = Scene(layers)
        let width = try #require(before["word"]?.width)
        #expect(width > 0 && width < 30)
        #expect(before["g"]?.width == width + 30)
        layers[1].text = "Much longer"
        let after = try #require(Scene(layers)["g"])
        #expect(after.width > width + 30)
    }

    @Test func oversizedFixedItemsAndMinimaStayFiniteWithZeroSpace() {
        let layers = [
            group(LayoutContainer(gap: 10, padding: 40, align: .stretch), width: 10, height: 0),
            box("a", width: 55), box("b", item: LayoutItem(width: .fill, minWidth: 8)),
        ]
        let scene = Scene(layers)
        #expect(scene["a"]?.width == 55)
        #expect(scene["b"]?.width == 8)
        #expect(scene["b"]?.height == 0)
        #expect(scene.layers.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(Scene(layers, solve: false).layers == layers)
    }

    @Test func packRoundTripAndValidation() throws {
        let item = LayoutItem(width: .percent, widthPercent: 40, minWidth: 20, margin: LayoutEdges(bottom: 8))
        let project = Project(boards: [Artboard(layers: [group(LayoutContainer()), box("a", item: item)])])
        let bytes = try ProjectArchive.encode(project)
        #expect(try ProjectArchive.decode(bytes) == project)
        var invalid = project
        invalid.boards[0].layers[0].layout?.columns = 0
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = project
        invalid.boards[0].layers[1].layoutItem?.maxWidth = 18
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = project
        invalid.boards[0].layers[1].layout = LayoutContainer()
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = project
        invalid.boards[0].layers[0].layout?.top = .nan
        #expect(throws: (any Error).self) { try invalid.validate() }
    }

    @Test @MainActor func editorHistoryAndTimelineReflow() {
        let layers = [group(LayoutContainer(gap: 0, padding: 0)), box("a"), box("b")]
        let clip = Clip(
            name: "Grow",
            tracks: [Track(layerId: "a", prop: .width, keys: [Keyframe(frame: 20, value: 80)])])
        let editor = Editor(project: Project(boards: [Artboard(layers: layers, clips: [clip])]))
        editor.recoveryEnabled = false
        editor.setMode(.design)
        #expect(editor.scene["b"]?.x == -100)
        editor.updateLayer("g") { $0.layout?.gap = 20 }
        #expect(editor.scene["b"]?.x == -80)
        editor.undo()
        #expect(editor.scene["b"]?.x == -100)
        editor.setMode(.animate)
        editor.scrub(20)
        #expect(editor.scene["b"]?.x == -60)
        #expect(editor.board.layers == layers)
    }
}

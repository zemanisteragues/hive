#if os(macOS)
import SwiftUI

struct Stage: NSViewRepresentable {
    var editor: Editor
    var scene: Scene
    private let focus: CanvasFocus
    // AppKit drawing runs outside SwiftUI's observation scope. Read all display
    // options here so selection and canvas-only changes invalidate the NSView.
    private var display: Display
    private struct Display {
        var selected: [ID]
        var tool: Tool
        var zoom: Double
        var pan: CGSize
        var grid: Bool
        var onion: Bool
        var active: Bool
        var preview: Bool
        var board: Artboard
    }
    init(editor: Editor, scene: Scene, focus: CanvasFocus) {
        self.focus = focus
        self.editor = editor
        self.scene = scene
        display = Display(
            selected: editor.selection, tool: editor.tool, zoom: editor.zoom, pan: editor.pan,
            grid: editor.grid, onion: editor.onion, active: editor.playing || editor.machineActive,
            preview: editor.preview, board: editor.board)
    }
    func makeNSView(context: Context) -> StageCanvas {
        StageCanvas(editor, focus: focus)
    }
    func updateNSView(_ view: StageCanvas, context: Context) {
        if !editor.machineActive { view.previewIndex = nil }
        view.scene = scene
        view.tool = editor.tool
        view.needsDisplay = true
    }
}

@MainActor
final class StageCanvas: NSView {
    let editor: Editor
    let boardId: ID
    private let focus: CanvasFocus
    let renderer = Renderer()
    var scene: Scene {
        didSet { if let id = editID, scene[id]?.mesh != nil { editID = nil } }
    }
    var tool: Tool = .select {
        didSet {
            if oldValue != tool { vertices = []; editID = nil; window?.invalidateCursorRects(for: self) }
        }
    }
    var previewIndex: Int?
    private var tracking: NSTrackingArea?
    private var hovered: [ID] = []
    private var inside = false
    private var start = CGPoint.zero
    private var cursor = CGPoint.zero
    private var downTargets: [ID] = []
    private var pressedInside = false
    private var originals: [Layer] = []
    private var vertices: [CGPoint] = []
    private var editID: ID?
    private var drawing: Layer?
    private var marquee: CGRect?
    private enum Drag { case none, pan, selection, size(Int), rotate, draw, node(Int), box }
    private var drag = Drag.none

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    init(_ editor: Editor, focus: CanvasFocus) {
        self.editor = editor
        self.boardId = editor.boardId
        self.focus = focus
        self.scene = editor.scene
        super.init(frame: .zero)
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("Hive.canvas")
        focus.view = self
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focus.focusPreviewIfReady()
    }
    required init?(coder: NSCoder) { nil }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 4, dy: 4) }
    override func drawFocusRingMask() { focusRingMaskBounds.fill() }
    override func accessibilityLabel() -> String? { "\(editor.board.name) artboard" }
    override func accessibilityValue() -> Any? { canvasValue }
    override func accessibilityHelp() -> String? {
        if editor.machineActive {
            return "Use the bracket keys to choose a control and Return to activate it. Escape stops preview."
        }
        return
            "Use the bracket keys to select layers, arrow keys to move, or choose a shape tool and press Return to insert at center."
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { canvasActions }
    override func accessibilityPerformPress() -> Bool {
        if performCanvasAction() { return true }
        return window?.makeFirstResponder(self) ?? false
    }
    var factor: Double {
        let inset: Double = editor.preview ? 50 : 136
        return max(
            0.01, min((bounds.width - 66) / editor.board.width, (bounds.height - inset) / editor.board.height))
            * editor.zoom
    }
    var offset: CGPoint {
        CGPoint(
            x: bounds.midX - editor.board.width * factor / 2 + editor.pan.width,
            y: bounds.midY - editor.board.height * factor / 2 + editor.pan.height + (editor.preview ? 0 : 12))
    }
    var rect: CGRect {
        CGRect(
            origin: offset, size: CGSize(width: editor.board.width * factor, height: editor.board.height * factor))
    }
    func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: (p.x - offset.x) / factor, y: (p.y - offset.y) / factor)
    }
    func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * factor + offset.x, y: p.y * factor + offset.y) }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let board = editor.board
        c.setFillColor(NSColor(hex: "141417").cgColor)
        c.fill(bounds)
        c.setFillColor(NSColor(hex: "303036").cgColor)
        if !editor.preview {
            for x in stride(from: 10.0, to: bounds.width, by: 20) {
                for y in stride(from: 10.0, to: bounds.height, by: 20) {
                    c.fillEllipse(in: CGRect(x: x, y: y, width: 1.45, height: 1.45))
                }
            }
            let label = board.name as NSString
            label.draw(
                at: CGPoint(x: rect.minX, y: rect.minY - 19),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: NSColor(hex: "A6A6B1"),
                ])
        }
        c.saveGState()
        c.setShadow(
            offset: CGSize(width: 0, height: -5), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        c.setFillColor(NSColor(hex: "29292E").cgColor)
        c.fill(rect)
        c.restoreGState()
        c.saveGState()
        c.translateBy(x: offset.x, y: offset.y)
        c.scaleBy(x: factor, y: factor)
        renderer.draw(c, board: board, scene: scene, bones: !editor.preview && !editor.machineActive)
        if editor.grid && !editor.preview {
            c.setLineWidth(0.6 / factor)
            c.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
            let step = factor < 0.3 ? 100.0 : 20.0
            for x in stride(from: 0.0, to: board.width, by: step) {
                c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: board.height))
            }
            for y in stride(from: 0.0, to: board.height, by: step) {
                c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: board.width, y: y))
            }
            c.strokePath()
        }
        if editor.onion && editor.isAnimating && !editor.playing {
            for delta in [-8.0, 8.0] {
                let layers = editor.poseLayers(editor.clip, frame: editor.frame + delta)
                var ghostBoard = board
                ghostBoard.background = "none"
                let graph = Scene(layers, board: board)
                let targets = graph.subtree(editor.selection).union(editor.selection.flatMap { graph.lineage($0) })
                let filtered = graph.layers.filter { targets.contains($0.id) }
                c.saveGState()
                c.setAlpha(0.24)
                c.beginTransparencyLayer(auxiliaryInfo: nil)
                renderer.draw(c, board: ghostBoard, scene: Scene(filtered, solve: false))
                c.endTransparencyLayer()
                c.restoreGState()
            }
        }
        if let drawing {
            var b = board
            b.background = "none"
            renderer.draw(c, board: b, scene: Scene([drawing]), bones: true)
        }
        c.restoreGState()
        if editor.preview || editor.machineActive || editor.playing { return }
        drawHandles(c)
    }

    func handles(_ l: Layer) -> [CGPoint] {
        let r = l.bounds
        let t = scene.world(l.id)
        var points = [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
        ].map { screen($0.applying(t)) }
        let mid = CGPoint(x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2)
        let angle = atan2(points[1].y - points[0].y, points[1].x - points[0].x)
        points.append(CGPoint(x: mid.x + sin(angle) * 19, y: mid.y - cos(angle) * 19))
        return points
    }
    private func drawHandles(_ c: CGContext) {
        let accent = NSColor(hex: "B499FF")
        c.setStrokeColor(accent.cgColor)
        c.setFillColor(NSColor.white.cgColor)
        c.setLineWidth(1.25)
        if let marquee {
            c.setFillColor(accent.withAlphaComponent(0.15).cgColor)
            c.fill(marquee)
            c.stroke(marquee)
        }
        for id in editor.selection {
            guard let l = scene[id], !l.hidden else { continue }
            if editID == id {
                let t = scene.world(id)
                let nodes = PathNodes(l.shape)
                for segment in nodes.links {
                    c.move(to: screen(nodes.points[segment.0].applying(t)))
                    c.addLine(to: screen(nodes.points[segment.1].applying(t)))
                    c.strokePath()
                }
                for (i, p) in nodes.points.enumerated() {
                    let s = screen(p.applying(t))
                    let r = CGRect(x: s.x - 3, y: s.y - 3, width: 6, height: 6)
                    if nodes.controls.contains(i) {
                        c.fillEllipse(in: r); c.strokeEllipse(in: r)
                    } else {
                        c.fill(r); c.stroke(r)
                    }
                }
                continue
            }
            let p = handles(l)
            c.addLines(between: Array(p.prefix(4)))
            c.closePath()
            c.strokePath()
            if !l.locked && tool == .select {
                c.move(to: CGPoint(x: (p[0].x + p[1].x) / 2, y: (p[0].y + p[1].y) / 2))
                c.addLine(to: p[4])
                c.strokePath()
                for i in 0...4 {
                    let r = CGRect(x: p[i].x - 3, y: p[i].y - 3, width: 6, height: 6)
                    if i == 4 { c.fillEllipse(in: r); c.strokeEllipse(in: r) } else { c.fill(r); c.stroke(r) }
                }
            }
        }
        if vertices.count > 0 {
            let points = vertices.map(screen)
            c.addLines(between: points)
            if tool == .pen { c.addLine(to: screen(cursor)) }
            c.strokePath()
            if tool == .pen {
                for p in points { c.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)) }
            }
        }
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: tool == .hand ? .openHand : tool == .select ? .arrow : .crosshair)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseExited(with event: NSEvent) {
        if !hovered.isEmpty { editor.send(.pointerLeave, hovered); hovered = [] }
        if inside { editor.send(.pointerLeave, []); inside = false }
    }
    func eventTargets(_ p: CGPoint) -> [ID] {
        scene.lineage(scene.hit(p, includeLocked: true, bones: false))
    }
    override func mouseMoved(with event: NSEvent) {
        cursor = location(event)
        if tool == .pen { needsDisplay = true }
        guard editor.machineActive else { hovered = []; inside = false; return }
        let active = rect.contains(screen(cursor))
        if active != inside { editor.send(active ? .pointerEnter : .pointerLeave, []); inside = active }
        let current = active ? eventTargets(cursor) : []
        let leaving = hovered.filter { !current.contains($0) }
        let entering = current.filter { !hovered.contains($0) }
        if !leaving.isEmpty { editor.send(.pointerLeave, leaving) }
        if !entering.isEmpty { editor.send(.pointerEnter, entering) }
        hovered = current
    }
    override func magnify(with event: NSEvent) { editor.changeZoom(editor.zoom * (1 + event.magnification)) }
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
            editor.changeZoom(editor.zoom * exp(event.scrollingDeltaY * 0.03))
        } else {
            editor.pan.width += event.scrollingDeltaX
            editor.pan.height += event.scrollingDeltaY
        }
    }
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        let step = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
        let editing = !editor.preview && !editor.machineActive
        switch event.keyCode {
        case 53:
            vertices = []
            editID = nil
            editor.tool = .select
            editor.stop()
            needsDisplay = true
        case 36, 76:
            if editing && editor.tool == .pen {
                finishPath(closed: false)
            } else if !event.isARepeat {
                performCanvasAction()
            }
        case 123 where editing: editor.nudge(-step, 0)
        case 124 where editing: editor.nudge(step, 0)
        case 125 where editing: editor.nudge(0, step)
        case 126 where editing: editor.nudge(0, -step)
        case 115 where editing: editor.scrub(0)
        case 119 where editing: editor.scrub(Double(editor.clip.duration))
        default:
            let key = event.charactersIgnoringModifiers?.lowercased()
            switch key {
            case "[": moveCanvasSelection(by: -1)
            case "]": moveCanvasSelection(by: 1)
            case " ": if !event.isARepeat { editor.togglePlay() }
            case "1" where editing: editor.setMode(.design)
            case "2" where editing: editor.setMode(.animate)
            case "3" where editing: editor.setMode(.interact)
            case "," where editing: editor.scrub(editor.frame - step)
            case "." where editing: editor.scrub(editor.frame + step)
            default:
                if editing, let tool = Tool.allCases.first(where: { $0.shortcut == key }) {
                    editor.stop()
                    editor.tool = tool
                } else {
                    super.keyDown(with: event)
                }
            }
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        start = location(event)
        cursor = start
        drag = .none
        if editor.machineActive || editor.preview {
            pressedInside = rect.contains(screen(start))
            if pressedInside {
                downTargets = eventTargets(start)
                editor.send(.pointerDown, downTargets)
            }
            return
        }
        if editor.playing { editor.stop() }
        if tool == .hand { drag = .pan; return }
        if tool == .pen {
            if let p = vertices.first, vertices.count >= 3, distance(p, start) * factor < 8 {
                finishPath(closed: true)
            } else if event.clickCount > 1 {
                finishPath(closed: false)
            } else {
                vertices.append(start)
            }
            needsDisplay = true
            return
        }
        if tool == .pencil { vertices = [start]; drag = .draw; return }
        if tool != .select { drag = .draw; return }
        if let id = editor.selection.last, let l = scene[id], !l.locked {
            originals = [l]
            if editID == id {
                let t = scene.world(id)
                if let i = PathNodes(l.shape).points.firstIndex(where: {
                    distance($0.applying(t), start) * factor < 7
                }) {
                    drag = .node(i)
                    editor.beginGesture()
                    return
                }
                editID = nil
            } else if let i = handles(l).firstIndex(where: { distance($0, screen(start)) < 7 }) {
                drag = i == 4 ? .rotate : .size(i)
                editor.beginGesture()
                return
            }
        }
        guard let hit = scene.hit(start) else {
            editor.selection = []
            drag = .box
            needsDisplay = true
            return
        }
        let lineage = scene.lineage(hit)
        let id =
            event.modifierFlags.contains(.command) || event.clickCount > 1
            ? hit : lineage.first(where: { editor.selection.contains($0) }) ?? lineage.last ?? hit
        if event.clickCount > 1 && scene[id]?.type == .path && scene[id]?.mesh == nil { editID = id }
        if event.modifierFlags.contains(.shift) {
            editor.toggleSelection(id, extending: true)
        } else if !editor.selection.contains(id) {
            editor.select([id])
        }
        originals = editor.selection.compactMap { scene[$0] }.filter { !$0.locked }
        drag = .selection
        editor.beginGesture()
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        let p = location(event)
        let shift = event.modifierFlags.contains(.shift)
        let snap = editor.snapping && !event.modifierFlags.contains(.option)
        switch drag {
        case .pan:
            editor.pan.width += (p.x - start.x) * factor
            editor.pan.height += (p.y - start.y) * factor
        case .selection:
            var changes: [ID: [AnimProp: Double]] = [:]
            for l in originals {
                let t = scene.world(l.parentId).inverted()
                let v = p.applying(t), o = start.applying(t)
                var x = l.x + (v.x - o.x), y = l.y + (v.y - o.y)
                if shift { if abs(v.x - o.x) > abs(v.y - o.y) { y = l.y } else { x = l.x } }
                if snap {
                    let step = editor.grid ? 20.0 : 1.0
                    x = (x / step).rounded() * step; y = (y / step).rounded() * step
                    if l.parentId == nil && abs(x - editor.board.width / 2) * factor < 4 {
                        x = editor.board.width / 2
                    }
                    if l.parentId == nil && abs(y - editor.board.height / 2) * factor < 4 {
                        y = editor.board.height / 2
                    }
                }
                changes[l.id] = [.x: x, .y: y]
            }
            editor.setProperties(changes)
        case .size:
            guard let l = originals.first else { return }
            let t = l.transform.concatenating(scene.world(l.parentId)).inverted()
            let a = start.applying(t), b = p.applying(t)
            let sx = max(0.01, abs(b.x) / max(abs(a.x), 0.01))
            let sy = max(0.01, abs(b.y) / max(abs(a.y), 0.01))
            editor.setProperties([
                l.id: [
                    .scaleX: l.scaleX * (shift ? max(sx, sy) : sx), .scaleY: l.scaleY * (shift ? max(sx, sy) : sy),
                ]
            ])
        case .rotate:
            guard let l = originals.first else { return }
            let center = CGPoint(x: l.x + l.pivotX, y: l.y + l.pivotY).applying(scene.world(l.parentId))
            var angle =
                l.rotation
                + (atan2(p.y - center.y, p.x - center.x) - atan2(start.y - center.y, start.x - center.x)) * 180
                / .pi
            if shift { angle = (angle / 15).rounded() * 15 }
            editor.setProperties([l.id: [.rotation: angle]])
        case let .node(i):
            guard let l = originals.first else { return }
            var nodes = PathNodes(l.shape)
            nodes.points[i] = p.applying(scene.world(l.id).inverted())
            editor.updateLayer(l.id) { $0.d = SVGPath.serialize(nodes.path) }
        case .draw:
            if tool == .pencil {
                if distance(vertices.last ?? start, p) * factor > 2 { vertices.append(p) }
            } else {
                drawing = shape(from: start, at: p, square: shift, tool: tool)
            }
        case .box:
            marquee = boxBetween(screen(start), screen(p))
        case .none: break
        }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let p = location(event)
        if editor.machineActive, pressedInside {
            editor.send(.pointerUp, downTargets)
            if rect.contains(screen(p)), distance(start, p) * factor < 6 {
                let hits = Set(eventTargets(p))
                editor.send(.click, downTargets.filter { hits.contains($0) })
            }
        }
        pressedInside = false
        downTargets = []
        switch drag {
        case .draw:
            if tool == .pencil {
                finishPath(closed: false)
            } else {
                editor.insert([drawing ?? shape(from: start, at: p, square: false, tool: tool)])
            }
        case .box:
            if distance(start, p) * factor > 4 {
                let box = boxBetween(start, p)
                editor.select(
                    scene.layers.filter {
                        $0.parentId == nil && !$0.locked && !$0.hidden
                            && box.intersects($0.bounds.applying($0.transform))
                    }.map(\.id))
            }
        default: break
        }
        editor.endGesture()
        drawing = nil
        marquee = nil
        drag = .none
        needsDisplay = true
    }

    func shape(from start: CGPoint, at p: CGPoint, square: Bool, tool: Tool) -> Layer {
        let box = boxBetween(start, p)
        let kind = Layer.Kind(rawValue: tool.rawValue) ?? .rect
        let small = max(box.width, box.height) * factor < 4
        let w = small ? 120 : max(box.width, 1)
        let h = small ? 120 : max(box.height, 1)
        var l = Layer(name: tool.label, type: kind, x: box.midX, y: box.midY, width: w, height: square ? w : h)
        if kind == .text {
            l.width = max(w, 120); l.height = 59; l.text = "Text"; l.fill = "#FFFFFF"
        }
        if kind == .polygon { l.sides = 6 }
        if kind == .bone {
            l.width = max(10, distance(start, p))
            l.height = 16
            l.pivotX = -l.width / 2
            l.x = start.x + l.width / 2
            l.y = start.y
            l.rotation = atan2(p.y - start.y, p.x - start.x) * 180 / .pi
            l.stroke = "#FFFFFF"; l.strokeWidth = 2
        }
        return l
    }
    private func finishPath(closed: Bool) {
        defer { vertices = []; needsDisplay = true }
        guard vertices.count > 1 else { return }
        let path = CGMutablePath()
        path.addLines(between: vertices)
        if closed { path.closeSubpath() }
        editor.insert([
            .fromPath(path, name: "Path", fill: closed ? "#A78BFA" : "none", stroke: "#ECE9FF", weight: 3)
        ])
    }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
private func boxBetween(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}

private struct PathNodes {
    var points: [CGPoint] = []
    var types: [CGPathElementType] = []
    var controls = Set<Int>()
    var links: [(Int, Int)] = []
    init(_ path: CGPath) {
        var p: [CGPoint] = [], t: [CGPathElementType] = [], c = Set<Int>(), l: [(Int, Int)] = []
        path.applyWithBlock { element in
            let e = element.pointee
            t.append(e.type)
            let n =
                e.type == .closeSubpath
                ? 0 : e.type == .addCurveToPoint ? 3 : e.type == .addQuadCurveToPoint ? 2 : 1
            let i = p.count
            if n > 1 && i > 0 {
                c.formUnion(i..<(i + n - 1))
                l.append((i - 1, i))
                l.append((i + n - 2, i + n - 1))
            }
            for j in 0..<n { p.append(e.points[j]) }
        }
        points = p; types = t; controls = c; links = l
    }
    var path: CGPath {
        let path = CGMutablePath()
        var i = 0
        for type in types {
            switch type {
            case .moveToPoint: path.move(to: points[i]); i += 1
            case .addLineToPoint: path.addLine(to: points[i]); i += 1
            case .addCurveToPoint:
                path.addCurve(to: points[i + 2], control1: points[i], control2: points[i + 1]); i += 3
            case .addQuadCurveToPoint: path.addQuadCurve(to: points[i + 1], control: points[i]); i += 2
            case .closeSubpath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}
#endif

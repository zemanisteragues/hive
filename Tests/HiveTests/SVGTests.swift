import CoreGraphics
import Foundation
import Testing

@testable import Hive

@Suite struct SVGTests {
    @Test func relativeCommandsAndSmoothCurves() {
        let path = SVGPath.parse("m10 20 10-10h5v10q5-10 10 0t10 0c2 4 4 4 6 0s5-4 7 0z m-5.5e0.35")
        let expected =
            "M10 20 L20 10 L25 10 L25 20 Q30 10 35 20 Q40 30 45 20 "
            + "C47 24 49 24 51 20 C53 16 56 16 58 20 Z M4.5 20.35"
        #expect(SVGPath.serialize(path) == expected)
        #expect(SVGPath.serialize(SVGPath.parse(expected)) == expected)
        #expect(SVGPath.serialize(SVGPath.parse("M0 0L5 6L10")) == "M0 0 L5 6")
        #expect(SVGPath.parse("X bad").isEmpty)
    }

    @Test func ellipticalArcFlagsAndRadiusCorrection() {
        let top = SVGPath.parse("M0 50A25 25 0 01100 50")
        #expect(abs(top.boundingBoxOfPath.minY) < 0.001)
        #expect(abs(top.boundingBoxOfPath.width - 100) < 0.001)
        #expect(top.currentPoint == CGPoint(x: 100, y: 50))
        let bottom = SVGPath.parse("M0 50a50 50 0 0 0 100 0")
        #expect(abs(bottom.boundingBoxOfPath.maxY - 100) < 0.001)
        let tilted = SVGPath.parse("M1 2a12 4 60 1 0 12 15")
        #expect(tilted.currentPoint == CGPoint(x: 13, y: 17))
        #expect(SVGPath.parse(SVGPath.serialize(tilted)).boundingBoxOfPath == tilted.boundingBoxOfPath)
        #expect(SVGPath.serialize(SVGPath.parse("M0 0A0 4 0 0 0 4 4")) == "M0 0 L4 4")
    }

    @Test func groupsStylesAndViewport() throws {
        let svg = ##"""
            <svg width="2in" height="96" viewBox="10 10 48 48">
                <style>.spot { fill: rgb(100%,0%,0%); stroke-width: 2px; } rect.spot { opacity: .75 }</style>
                <g id="Logo" fill="blue" stroke="#fff" transform="translate(10,10) scale(2)" opacity="50%">
                    <rect class="spot" x="2" y="4" width="8" height="10" rx="2" />
                    <circle r="2" cx="20" cy="18" />
                </g>
            </svg>
            """##
        let layers = try SVGImporter.parse(Data(svg.utf8), name: "Icon")
        try #require(layers.count == 4)
        #expect(layers.map(\.type) == [.group, .group, .rect, .ellipse])
        #expect(layers[0].name == "Icon" && layers[0].width == 192 && layers[0].height == 96)
        #expect(layers[1].name == "Logo" && layers[1].opacity == 0.5)
        #expect(layers[2].parentId == layers[1].id)
        #expect(layers[2].fill == "#FF0000" && layers[2].stroke == "#FFFFFF")
        #expect(layers[2].opacity == 0.75 && layers[2].radius == 2 && layers[2].strokeWidth == 2)
        #expect(layers[3].fill == "#0000FF")
        let world = Scene(layers).world(layers[2].id)
        #expect(CGPoint.zero.applying(world) == CGPoint(x: -24, y: -12))
        #expect(world.a == 4 && world.d == 4)
    }

    @Test func matrixAndCenteredPath() throws {
        let svg = """
            <svg viewBox="0 0 100 100">
              <path transform="matrix(2 1 .5 -2 45 65)" d="M10 5h20v10h-20z"/>
            </svg>
            """
        let layers = try SVGImporter.parse(svg)
        let path = try #require(layers.last)
        #expect(path.shape.boundingBoxOfPath == CGRect(x: -10, y: -5, width: 20, height: 10))
        let matrix = Scene(layers).world(path.id)
        let first = CGPoint(x: -10, y: -5).applying(matrix)
        #expect(abs(first.x - 17.5) < 0.0001)
        #expect(abs(first.y - 15) < 0.0001)
        #expect(abs(matrix.a - 2) < 0.0001 && abs(matrix.b - 1) < 0.0001)
        #expect(abs(matrix.c - 0.5) < 0.0001 && abs(matrix.d + 2) < 0.0001)
    }

    @Test func gradientsAndLocalUse() throws {
        let svg = ##"""
            <svg width="100" height="100">
              <defs>
                <linearGradient id="base">
                  <stop stop-color="#f0a" />
                  <stop offset="100%" style="stop-color:hsl(120,100%,50%);stop-opacity:.5" />
                </linearGradient>
                <linearGradient id="ink" href="#base" gradientUnits="userSpaceOnUse"
                                x1="10" y1="20" x2="20" y2="40" />
                <rect id="tile" x="10" y="20" width="10" height="20" />
              </defs>
              <use href="#tile" fill="url(#ink)" />
              <use href="#tile" x="50" style="fill:rgba(0,0,255,.5)" />
            </svg>
            """##
        let layers = try SVGImporter.parse(svg)
        let tiles = layers.filter { $0.type == .rect }
        try #require(tiles.count == 2)
        #expect(tiles[0].id != tiles[1].id)
        let gradient = try #require(tiles[0].gradient)
        #expect(gradient.stops.map(\.color) == ["#FF00AA", "#00FF0080"])
        #expect(gradient.stops.map(\.offset) == [0, 1])
        #expect(gradient.x1 == 0 && gradient.y1 == 0 && gradient.x2 == 1 && gradient.y2 == 1)
        #expect(tiles[1].fill == "#0000FF80")
        #expect(Scene(layers).world(tiles[1].id).tx == 15)
    }

    @Test func nonRenderingNodesAreIgnored() throws {
        let svg = ##"""
            <svg>
              <defs><g id="cycle"><use href="#cycle"/></g></defs>
              <use href="#cycle"/>
              <image href="https://example.org/image.png" width="50" height="50" />
              <script>void 0</script>
              <text x="20" y="40">Hello <tspan>world</tspan></text>
              <polygon points="0,0 20,20 0,20" fill-rule="evenodd" />
            </svg>
            """##
        let layers = try SVGImporter.parse(svg)
        #expect(layers.map(\.type) == [.group, .text, .path])
        #expect(layers.first(where: { $0.type == .text })?.text == "Hello world")
        #expect(layers.last?.evenOdd == true)
        #expect(throws: SVGDocument.ImportError.self) { try SVGImporter.parse("<svg><path /></svg>") }
        #expect(throws: SVGDocument.ImportError.self) { try SVGImporter.parse("<bad>") }
    }

    @Test func symbolViewportAndLocalClip() throws {
        let svg = ##"""
            <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"
                 width="100" height="100" viewBox="0 0 100 100">
                <defs>
                    <clipPath id="bounds"><rect x="35" y="15" width="35" height="25"/></clipPath>
                    <symbol id="mark" viewBox="0 0 10 10">
                        <circle cx="5" cy="5" r="4" fill="currentColor"/>
                    </symbol>
                </defs>
                <g clip-path="url(#bounds)" color="#336699">
                    <use xlink:href="#mark" x="30" y="10" width="40" height="30"/>
                </g>
            </svg>
            """##
        let layers = try SVGImporter.parse(svg)
        try #require(layers.count == 5)
        let circle = layers[4]
        #expect(layers[1].clip && layers[1].width == 35 && layers[1].height == 25)
        #expect(circle.type == .ellipse && circle.fill == "#336699")
        let world = Scene(layers).world(circle.id)
        #expect(world.a == 3 && world.d == 3)
        #expect(world.tx == 0 && world.ty == -25)
    }
}

@Suite struct SVGExportTests {
    @Test func embeddedBitmapStaysLocal() throws {
        let png = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
        )
        let image = Layer(name: "Dot", type: .image, x: 8, y: 8, width: 16, height: 16, imageData: png)
        let board = Artboard(width: 16, height: 16, background: "none", layers: [image])
        let data = SVGExporter.data(board, layers: board.layers)
        let imported = try SVGImporter.parse(data)
        #expect(imported.last?.imageData == png)
        #expect(imported.last?.type == .image)
    }

    @Test func staticRoundTrip() throws {
        let group = Layer(
            name: "Panel", type: .group, x: 170, y: 110, width: 130, height: 95, rotation: 24,
            opacity: 0.8, blend: "Multiply", clip: true)
        let gradient = PaintGradient(stops: [
            .init(offset: 0, color: "#FFEE1199"), .init(offset: 1, color: "#112233"),
        ])
        let rect = Layer(
            name: "Shape A&B", type: .rect, parentId: group.id, x: 8, y: -5, width: 80, height: 34,
            rotation: -20, gradient: gradient, stroke: "#BE1234CC", strokeWidth: 3,
            radius: 5, pivotX: 10)
        let text = Layer(
            name: "Text", type: .text, x: 225, y: 173, fill: "#FFAABB",
            text: "Hello <script> & \"🌕\"", fontSize: 18)
        let path = Layer.fromPath(
            SVGPath.parse("M12 10Q14 7 20 10L20 18Z"),
            name: "Tab", fill: "#AABBCC")
        let board = Artboard(
            name: "A < B", width: 320, height: 200, background: "none",
            layers: [group, rect, text, path])
        let data = SVGExporter.data(board, layers: board.layers)
        let xml = String(decoding: data, as: UTF8.self)
        #expect(!xml.contains("<script>"))
        #expect(!xml.contains("<animate"))
        let imported = try SVGImporter.parse(data)
        let parent = try #require(imported.first(where: { $0.name == group.name }))
        #expect(parent.opacity == 0.8 && parent.blend == "Multiply")
        #expect(parent.clip && parent.width == group.width && parent.height == group.height)
        let shape = try #require(imported.first(where: { $0.name == rect.name }))
        #expect(shape.gradient == gradient)
        #expect(shape.stroke == rect.stroke && shape.strokeWidth == rect.strokeWidth)
        #expect(shape.radius == rect.radius)
        let label = try #require(imported.first(where: { $0.name == text.name }))
        #expect(label.text == text.text)
        let tab = try #require(imported.first(where: { $0.name == path.name }))
        #expect(tab.d == path.d)
        for (original, copy) in [(rect, shape), (text, label), (path, tab)] {
            let before = Scene(board.layers).world(original.id)
            let after = Scene(imported).world(copy.id)
            #expect(abs(before.tx - board.width / 2 - after.tx) < 0.00001)
            #expect(abs(before.ty - board.height / 2 - after.ty) < 0.00001)
            #expect(abs(before.a - after.a) < 0.00001 && abs(before.b - after.b) < 0.00001)
        }
    }

    @Test func scriptFreeMotionAndPlaybackModes() throws {
        let layer = Layer(name: "Moving", type: .rect, x: 35, y: 20, width: 24, height: 30, pivotX: 5)
        let board = Artboard(width: 100, height: 100, background: "none", layers: [layer])
        func track(_ prop: AnimProp, to value: Double, curve: Easing = .linear) -> Track {
            Track(
                layerId: layer.id, prop: prop,
                keys: [
                    .init(frame: 0, value: layer[prop], easing: curve),
                    .init(frame: 60, value: value),
                ])
        }
        var clip = Clip(
            name: "Travel", fps: 60, duration: 60, loop: .pingpong,
            tracks: [
                track(.x, to: 70, curve: .easeIn), track(.rotation, to: 72),
                track(.width, to: 18), track(.height, to: 45), track(.opacity, to: 0.3),
            ])
        let data = SVGExporter.animatedData(board, clip: clip)
        let xml = String(decoding: data, as: UTF8.self)
        #expect(!xml.contains("<script"))
        #expect(xml.contains(#"type="translate" dur="2s""#))
        #expect(xml.contains(#"values="35 0;70 0;35 0""#))
        #expect(xml.contains(#"keySplines="0.42 0 1 1;0 0 0.58 1""#))
        #expect(xml.contains(#"keyTimes="0;0.5;1""#))
        #expect(xml.contains(#"values="1;0.3;1""#))
        #expect(xml.contains(#"attributeName="width""#))
        #expect(xml.contains(#"attributeName="height""#))
        #expect(xml.contains(#"repeatCount="indefinite""#))
        let imported = try SVGImporter.parse(data)
        let shape = try #require(imported.last)
        #expect(abs(Scene(imported).world(shape.id).tx + 15) < 0.001)
        clip.loop = .once
        let once = String(decoding: SVGExporter.animatedData(board, clip: clip), as: UTF8.self)
        #expect(once.contains(#"dur="1s" fill="freeze""#))
        #expect(!once.contains("repeatCount"))
        clip.loop = .loop
        let loop = String(decoding: SVGExporter.animatedData(board, clip: clip), as: UTF8.self)
        #expect(loop.contains(#"dur="1s""#) && loop.contains("repeatCount"))
    }

    @Test func complexCurvesAndGeometry() throws {
        let star = Layer(
            name: "Star", type: .star, width: 20, height: 15,
            gradient: PaintGradient(
                type: .radial,
                stops: [
                    .init(offset: 0, color: "#000000"),
                    .init(offset: 1, color: "#FFFFFF"),
                ]),
            stroke: "#123456", strokeWidth: 2)
        let board = Artboard(background: "none", layers: [star])
        let clip = Clip(
            name: "Pulse", fps: 24, duration: 12,
            tracks: [
                Track(
                    layerId: star.id, prop: .width,
                    keys: [
                        .init(frame: 0, value: 20, easing: .cubic(0.4, -0.3, 0.6, 1.2)),
                        .init(frame: 12, value: 28),
                    ]),
                Track(
                    layerId: star.id, prop: .height,
                    keys: [
                        .init(frame: 0, value: 15, easing: .hold),
                        .init(frame: 8, value: 24),
                    ]),
            ])
        let data = SVGExporter.animatedData(board, clip: clip)
        let xml = String(decoding: data, as: UTF8.self)
        #expect(xml.contains(#"attributeName="d""#))
        #expect(xml.contains(#"attributeName="r""#))
        #expect(xml.contains(#"stroke-width="2""#))
        #expect(!xml.contains("NaN"))
        let imported = try SVGImporter.parse(data)
        let path = try #require(imported.last)
        #expect(path.type == .path && path.gradient?.type == .radial)
    }
}

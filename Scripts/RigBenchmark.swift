// Called from benchmark-rig.sh. This synthetic scene has no external assets.
import CoreGraphics
import CryptoKit
import Foundation

@testable import Hive

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let width = 960, height = 600, frames = 60
let jointCount = 16

func angle(_ rig: Int, _ joint: Int, _ frame: Int) -> Double {
    5 * sin(2 * .pi * (Double(frame) / 60 - Double(joint) / 16 + Double(rig) / 11))
}

func fixture(_ count: Int) throws -> Artboard {
    var clip = Clip(id: "wave", name: "Wave", fps: frames, duration: frames)
    var layers = [
        Layer(
            id: "grid", name: "Grid", type: .group,
            layout: LayoutContainer(mode: .grid, gap: 0, padding: 0, justify: .center, columns: min(count, 10)),
            layoutItem: LayoutItem(width: .fill, height: .fill))
    ]
    for i in 0..<count {
        let id = "rig\(i)"
        layers.append(Layer(id: id, name: id, type: .group, parentId: "grid", width: 84, height: 52))
        layers.append(
            Layer(
                id: id + "cloth", name: "Flag", type: .rect, parentId: id, width: 64, height: 14,
                fill: i.isMultiple(of: 2) ? "#82EED8" : "#FFC055", radius: 4))
        for j in 0..<jointCount {
            let bone = id + "-\(j)"
            layers.append(
                Layer(
                    id: bone, name: bone, type: .bone, parentId: j == 0 ? id : id + "-\(j-1)",
                    x: j == 0 ? -32 : 4, width: 4, height: 2, hidden: true,
                    script: j == 0 ? "rotation = rotation + input(\"Wind\")" : nil))
            let keys = stride(from: 0, through: frames, by: 6).map { t in
                Keyframe(id: bone + "-\(t)", frame: t, value: angle(i, j, t), easing: .linear)
            }
            clip.tracks.append(Track(id: bone, layerId: bone, prop: .rotation, keys: keys))
        }
    }
    var board = Artboard(
        id: "stress", name: "Wind", width: Double(width), height: Double(height),
        background: "#1C2440", layers: layers, clips: [clip])
    board.machine.inputs = [MachineInput(id: "wind", name: "Wind", type: .number)]
    let rest = Scene(layers, board: board)
    for i in 0..<count {
        let id = "rig\(i)"
        var mesh = MeshDeformation(columns: 8, rows: 8)
        for j in 0..<jointCount {
            precondition(mesh.bind(bone: id + "-\(j)", to: id + "cloth", in: rest))
        }
        for vertex in mesh.offsets.indices {
            let left = min(14, 2 * (vertex % 9))
            let rightWeight = 0.35 + 0.3 * Double(vertex / 9) / 8
            mesh.setWeight(1 - rightWeight, for: id + "-\(left)", at: vertex)
            mesh.setWeight(rightWeight, for: id + "-\(left+1)", at: vertex)
        }
        board.layers[rest.index[id + "cloth"]!].mesh = mesh
    }
    try Project(boards: [board]).validate()
    return board
}

func sample(_ sampler: PoseSampler, _ board: Artboard, _ frame: Int, _ wind: Double) -> Scene {
    Scene(sampler.pose(board, clip: board.clips[0], frame: Double(frame), inputs: ["wind": wind]), board: board)
}

// A scalar forward kinematics reference independent of Hive's affine transforms,
// animation sampler, bind matrices and skinning pass.
func expected(_ rig: Int, _ frame: Int, _ wind: Double) -> [CGPoint] {
    var x = -32.0, y = 0.0, degrees = wind
    var joints: [(Double, Double, Double, Double)] = []
    let a = frame / 6 * 6, t = Double(frame % 6) / 6
    for j in 0..<jointCount {
        degrees += (1 - t) * angle(rig, j, a) + t * angle(rig, j, a + 6)
        let c = cos(degrees * .pi / 180), s = sin(degrees * .pi / 180)
        joints.append((x, y, c, s))
        x += 4 * c
        y += 4 * s
    }
    return (0..<81).map { point in
        let col = point % 9, row = point / 9, first = min(col * 2, 14)
        let w = 0.35 + 0.3 * Double(row) / 8
        func transformed(_ j: Int) -> CGPoint {
            let (ax, ay, c, s) = joints[j]
            let dx = Double(8 * col - 4 * j), dy = 14 * Double(row) / 8 - 7
            return CGPoint(x: ax + dx * c - dy * s, y: ay + dx * s + dy * c)
        }
        let l = transformed(first), r = transformed(first + 1)
        return CGPoint(x: l.x + w * (r.x - l.x), y: l.y + w * (r.y - l.y))
    }
}

func verify(_ board: Artboard, _ count: Int) -> Double {
    let sampler = PoseSampler()
    var error = 0.0
    for frame in 0..<frames {
        let wind = 5 * sin(2 * .pi * Double(frame) / 60)
        let pose = sample(sampler, board, frame, wind)
        for i in 0..<count {
            let cloth = pose["rig\(i)cloth"]!
            let points = cloth.mesh!.vertices(in: cloth.bounds)
            precondition(points.count == 81 && cloth.mesh!.isDeformed)
            for (p, q) in zip(points, expected(i, frame, wind)) {
                let distance = hypot(p.x - q.x, p.y - q.y)
                precondition(distance < 1e-6, "Unexpected skinning error \(distance)")
                error = max(error, distance)
            }
        }
    }
    return error
}

func canvas() -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func pixels(_ board: Artboard, _ frame: Int, _ wind: Double) -> Data {
    let ctx = canvas()
    Renderer().draw(ctx, board: board, scene: sample(PoseSampler(), board, frame, wind))
    ctx.flush()
    return Data(bytes: ctx.data!, count: width * height * 4)
}

func checkDelivery(_ board: Artboard) throws -> [String: Any] {
    let project = Project(boards: [board])
    let pack = try ProjectArchive.encode(project)
    let copy = try ProjectArchive.decode(pack).boards[0]
    let pose = pixels(board, 0, 0)
    precondition(pixels(copy, 0, 0) == pose && pixels(copy, 15, 0) != pose && pixels(copy, 0, 12) != pose)
    var wide = board
    wide.width = 1440
    precondition(sample(PoseSampler(), wide, 0, 0).world("rig0cloth").tx == 720)

    let riv = try RivCodec.encode(project)
    let imported = try RivCodec.decode(riv.data).project.boards[0]
    let js = try WebExport.data(board, clip: board.clips[0], format: .module)
    let source = String(decoding: js, as: UTF8.self)
    let json = source.components(separatedBy: "\nconst asset = ")[1].components(separatedBy: ";\n")[0]
    let data = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
    let svg = (data["timelines"] as! [[String: Any]])[0]["svg"] as! String
    precondition(svg.contains(#"attributeName="d" calcMode="discrete""#))
    let sampler = PoseSampler()
    func containsPath(_ frame: Int, _ wind: Double) -> Bool {
        let layer = sample(sampler, board, frame, wind)["rig0cloth"]!
        return svg.contains(SVGPath.serialize(layer.shape, compact: true))
    }
    // Counts literal paths in the file only. A live rotation is supplied at
    // playback time. Scripts/check-live-rig.sh checks that transformed outline.
    let matches = (0..<frames).count { containsPath($0, 0) }
    let changed = (0..<frames).count { containsPath($0, 12) }
    try pack.write(to: output.appending(path: "Wind.hivepack"))
    try riv.data.write(to: output.appending(path: "Wind.riv"))
    try js.write(to: output.appending(path: "Wind.js"))
    return [
        "nativePoseChanges": true, "nativeInputChangesPose": true, "nativeResizeRecenters": true,
        "jsDefaultPathsMatched": matches, "jsWind12PathsMatched": changed,
        "rivWarnings": riv.warnings, "reimportedMeshCount": imported.layers.count { $0.mesh != nil },
        "reimportedPixelsChange": pixels(imported, 0, 0) != pixels(imported, 15, 0),
    ]
}

func timeFrames(_ board: Artboard) -> [String: Any] {
    let ctx = canvas(), sampler = PoseSampler(), renderer = Renderer()
    var times = [Double]()
    for i in -12..<(3 * frames) {
        let frame = (i + frames) % frames
        let wind = 5 * sin(2 * .pi * Double(frame) / 60)
        let start = DispatchTime.now().uptimeNanoseconds
        autoreleasepool {
            let scene = sample(sampler, board, frame, wind)
            renderer.draw(ctx, board: board, scene: scene)
            ctx.flush()
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        if i >= 0 { times.append(elapsed) }
    }
    times.sort()
    return [
        "medianMs": (times[89] + times[90]) / 2, "p95Ms": times[170],
        "over60HzBudget": times.count { $0 > 1000.0 / 60 }, "over30HzBudget": times.count { $0 > 1000.0 / 30 },
    ]
}

/// Browser correctness check, independent of the timing run and its output.
/// The Wind fixture has exactly one closed, piecewise linear outline per pose.
func writeLiveReference(_ board: Artboard) throws {
    let sampler = PoseSampler()
    var cases = [[String: Any]]()
    var maxVertexError = 0.0
    for frame in 0..<frames {
        for wind in [0, 12, -33.25, 45] {
            let scene = sample(sampler, board, frame, wind)
            let flag = scene["rig0cloth"]!
            let points = flag.mesh!.vertices(in: flag.bounds)
            precondition(points.count == 81)
            for (point, reference) in zip(points, expected(0, frame, wind)) {
                maxVertexError = max(maxVertexError, hypot(point.x - reference.x, point.y - reference.y))
            }
            let world = scene.world(flag.id)
            var outline = [[Double]]()
            flag.shape.applyWithBlock { element in
                switch element.pointee.type {
                case .moveToPoint, .addLineToPoint:
                    let p = element.pointee.points[0].applying(world)
                    outline.append([p.x, p.y])
                case .closeSubpath: outline.append(outline[0])
                default: preconditionFailure("Unexpected curve in Wind reference")
                }
            }
            cases.append(["frame": frame, "wind": wind, "outline": outline])
        }
    }
    precondition(maxVertexError < 1e-6)
    let reference: [String: Any] = [
        "fps": board.clips[0].fps, "cases": cases, "maxVertexError": maxVertexError,
    ]
    try JSONSerialization.data(withJSONObject: reference).write(to: output.appending(path: "reference.json"))
    try ProjectArchive.encode(Project(boards: [board])).write(to: output.appending(path: "Wind.hivepack"))
    try WebExport.data(board, clip: board.clips[0], format: .module).write(to: output.appending(path: "Wind.js"))
    try WebExport.data(board, clip: board.clips[0]).write(to: output.appending(path: "Wind.html"))
}

if CommandLine.arguments.last == "--live-only" {
    try writeLiveReference(fixture(1))
    exit(0)
}

// Hash a separate untimed pass through the same renderer for pixel comparisons.
func pixelDigest(_ board: Artboard) -> String {
    let ctx = canvas(), sampler = PoseSampler(), renderer = Renderer()
    var hash = SHA256()
    for frame in 0..<frames {
        let wind = 5 * sin(2 * .pi * Double(frame) / 60)
        renderer.draw(ctx, board: board, scene: sample(sampler, board, frame, wind))
        ctx.flush()
        hash.update(bufferPointer: UnsafeRawBufferPointer(start: ctx.data!, count: ctx.bytesPerRow * height))
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
}

let nativeOnly = CommandLine.arguments.last == "--native-only"
var rows = [[String: Any]]()
var report: [String: Any] = [
    "platform": "macOS offscreen Core Graphics", "width": width, "height": height,
    "build": "Swift -O whole-module optimization, C++ release",
    "verifiedFrames": frames, "warmupFrames": 12, "timedFrames": 3 * frames,
    "bonesPerMesh": jointCount, "verticesPerMesh": 81, "influencesPerVertex": 2,
]
for count in [1, 10, 50, 100] {
    let board = try fixture(count)
    if count == 1 && !nativeOnly { report["delivery"] = try checkDelivery(board) }
    var result: [String: Any] = [
        "meshes": count, "bones": count * jointCount, "layers": board.layers.count,
        "maxVertexError": verify(board, count),
    ]
    result.merge(timeFrames(board)) { _, new in new }
    if nativeOnly { result["renderSHA256"] = pixelDigest(board) }
    print(result)
    rows.append(result)
}
report["rows"] = rows
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(
    to: output.appending(path: "rig.json"), options: .atomic)

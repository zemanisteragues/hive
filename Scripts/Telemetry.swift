// A small reaction game for numeric inputs, a speed dial, a live overlay and UI states.
import Foundation

@testable import Hive

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let mint = "#6EF7BD", white = "#F3F3FF", coral = "#FF7969", lavender = "#BAA7FA"
var art: [Layer] = []
@MainActor func bar(
    _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: String, _ angle: Double = 0
) {
    art.append(
        Layer(
            id: name, name: name, type: .rect, x: x, y: y, width: w, height: h, rotation: angle,
            fill: fill, radius: min(w, h) / 2))
}
@MainActor func label(_ name: String, _ x: Double, _ y: Double, _ text: String, _ size: Double, _ color: String) {
    art.append(
        Layer(
            id: name, name: name, type: .text, x: x, y: y, width: 280, height: size * 1.6,
            fill: color, text: text, fontSize: size, fontWeight: 700))
}
art.append(
    Layer(
        id: "base", name: "Panel", type: .rect, x: 360, y: 165, width: 720, height: 330, fill: "#1F2035",
        radius: 26))
for i in 0...40 {
    let angle = -110 + Double(i) * 5.5
    let a = angle * Double.pi / 180
    bar(
        "mark\(i)", 182 + 125 * sin(a), 198 - 125 * cos(a), 5, i % 5 == 0 ? 25 : 13,
        (16...24).contains(i) ? mint : "#747598", angle)
}
art.append(Layer(id: "needle", name: "Speed", type: .group, x: 182, y: 198, width: 200, height: 200))
art.append(
    Layer(
        id: "tip", name: "Tip", type: .rect, parentId: "needle", x: 0, y: -49, width: 8, height: 110, fill: white,
        radius: 4))
art.append(Layer(id: "pin", name: "Pin", type: .ellipse, x: 182, y: 198, width: 26, height: 26, fill: lavender))
label("target", 182, 264, "TARGET    40 – 60", 16, mint)
for (i, id) in ["clock", "score", "boost"].enumerated() {
    let y = 76.0 + Double(i) * 71
    label(id + "-label", 511, y - 23, ["TIME", "SCORE", "BOOST"][i], 14, white)
    bar(id + "-rail", 511, y, 280, 15, "#393B56")
    bar(id, 511, y, 280, 15, [lavender, mint, "#FFBF68"][i])
}
let modes = ["Ready", "Hit", "Miss"]
for (i, mode) in modes.enumerated() {
    label(mode, 511, 272, ["LOCK IN", "HIT", "MISS"][i], 23, [lavender, mint, coral][i])
}
let clips = modes.map { mode in
    Clip(
        id: "clip" + mode, name: mode,
        tracks: modes.map { id in
            Track(
                id: mode + id, layerId: id, prop: .opacity,
                keys: [Keyframe(id: mode + id + "0", frame: 0, value: id == mode ? 1 : 0)])
        })
}
let properties = ["Speed", "Time", "Score", "Boost"]
let action = MachineCondition(inputId: "Lock")
let range = [
    MachineCondition(inputId: "Speed", comparison: .atLeast, value: 40),
    MachineCondition(inputId: "Speed", comparison: .atMost, value: 60),
]
var bindings = [
    MachineBinding(inputId: "Speed", layerId: "needle", prop: .rotation, multiplier: 2.2, offset: -110)
]
for (id, input) in zip(["clock", "score", "boost"], properties.dropFirst()) {
    bindings.append(MachineBinding(inputId: input, layerId: id, prop: .width, multiplier: 280))
    bindings.append(MachineBinding(inputId: input, layerId: id, prop: .x, multiplier: 140, offset: 371))
}
let machine = MachineData(
    states: modes.map { MachineState(id: $0, name: $0, clipId: "clip" + $0) }, entry: "Ready",
    inputs: properties.map { MachineInput(id: $0, name: $0, type: .number) }
        + ["Lock", "Reset"].map { MachineInput(id: $0, name: $0, type: .trigger) },
    transitions: [
        MachineTransition(from: "Ready", to: "Hit", conditions: [action] + range, exit: 0, duration: 0),
        MachineTransition(
            from: "Ready", to: "Miss", conditions: [MachineCondition(inputId: "Lock")], exit: 0, duration: 0),
        MachineTransition(
            from: "Hit", to: "Ready", conditions: [MachineCondition(inputId: "Reset")], exit: 0, duration: 0),
        MachineTransition(
            from: "Miss", to: "Ready", conditions: [MachineCondition(inputId: "Reset")], exit: 0, duration: 0),
    ], bindings: bindings)
let board = Artboard(
    name: "Lock in", width: 720, height: 330, background: "none", layers: art, clips: clips, machine: machine)
let project = Project(name: "Lock in", boards: [board])
let pack = try ProjectArchive.encode(project)
let player = try HivePlayer(data: pack)
var hits = 0, misses = 0
for i in 0..<3600 {
    let speed = Double(i % 101)
    let fraction = Double(i % 100) / 100
    let values = [speed, 1 - fraction, fraction, Double(i % 25) / 25]
    for (input, value) in zip(properties, values) { precondition(player.set(input, to: value)) }
    if i % 60 == 0 { precondition(player.fire("Lock")) }
    if i % 60 == 30 { precondition(player.fire("Reset")) }
    player.advance(seconds: 1.0 / 60)
    if i % 60 == 0 {
        let hit = (40...60).contains(speed)
        precondition(player.stateName == (hit ? "Hit" : "Miss"))
        if hit { hits += 1 } else { misses += 1 }
    }
    if i % 60 == 30 { precondition(player.stateName == "Ready") }
    let scene = player.scene
    precondition(abs(scene["needle"]!.rotation - (2.2 * speed - 110)) < 0.001)
    for (id, v) in zip(["clock", "score", "boost"], values.dropFirst()) {
        precondition(abs(scene[id]!.width - 280 * v) < 0.001)
        precondition(abs(scene[id]!.x - 371 - 140 * v) < 0.001)
    }
}
let riv = try RivCodec.encode(project)
let data: [String: Any] = [
    "frames": 3600, "checks": 3600 * 7, "hits": hits, "misses": misses, "reset": 60, "warnings": riv.warnings,
]
try JSONSerialization.data(withJSONObject: data, options: .prettyPrinted).write(
    to: out.appending(path: "telemetry.json"))
try pack.write(to: out.appending(path: "Lock.hivepack"))
try riv.data.write(to: out.appending(path: "Lock.riv"))
try WebExport.data(board, clip: clips[0], format: .module).write(to: out.appending(path: "Lock.js"))

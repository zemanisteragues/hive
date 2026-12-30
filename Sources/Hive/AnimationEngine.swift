import Foundation
import HiveEngine

private extension Keyframe {
    var compiled: HiveKey {
        let points: (Double, Double, Double, Double)
        var kind: Int32 = 2
        switch easing {
        case .linear: kind = 0; points = (0, 0, 1, 1)
        case .hold: kind = 1; points = (0, 0, 1, 1)
        case .ease: points = (0.25, 0.1, 0.25, 1)
        case .easeIn: points = (0.42, 0, 1, 1)
        case .easeOut: points = (0, 0, 0.58, 1)
        case .easeInOut: points = (0.42, 0, 0.58, 1)
        case let .cubic(a, b, c, d): points = (a, b, c, d)
        }
        return HiveKey(
            frame: Double(frame), value: value, x1: points.0, y1: points.1,
            x2: points.2, y2: points.3, kind: kind)
    }
}

/// Contiguous key storage, compiled once after a document edit and reused for every frame.
struct AnimationEngine {
    private var keys: [HiveKey] = []
    private var ranges: [HiveRange] = []
    private var targets: [(Int, AnimProp)] = []
    private var values: [Double] = []

    private let fps: Int
    private let duration: Int
    private var scripts: [(index: Int, code: MotionScript, base: Layer)] = []
    private var inputDefaults: [String: Double] = [:]
    private var inputSources: [(ID, String)] = []
    var drivenProperties: [(ID, Set<AnimProp>)] {
        scripts.map { ($0.base.id, $0.code.outputs) }
    }

    init(layers: [Layer], clip: Clip, inputs: [MachineInput] = []) {
        fps = clip.fps
        duration = clip.duration
        for i in layers.indices {
            guard let source = layers[i].script, let code = try? MotionScript(source) else { continue }
            scripts.append((i, code, layers[i]))
        }
        if !scripts.isEmpty {
            for input in inputs where inputDefaults[input.name] == nil {
                inputDefaults[input.name] = input.type == .trigger ? 0 : input.initial
                inputSources.append((input.id, input.name))
            }
        }
        let indices = Dictionary(layers.indices.map { (layers[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        for track in clip.tracks where !track.keys.isEmpty {
            guard let index = indices[track.layerId] else { continue }
            ranges.append(HiveRange(offset: keys.count, count: track.keys.count))
            targets.append((index, track.prop))
            keys.append(contentsOf: track.keys.sorted { $0.frame < $1.frame }.map(\.compiled))
        }
        values = Array(repeating: 0, count: ranges.count)
    }

    mutating func apply(frame: Double, to layers: inout [Layer], inputs: [ID: Double] = [:]) {
        // Streaming exporters reuse this array. Always sample against the authored pose.
        for script in scripts where layers.indices.contains(script.index) {
            for prop in script.code.outputs { layers[script.index][prop] = script.base[prop] }
        }
        hive_sample(keys, keys.count, ranges, ranges.count, frame, &values)
        for i in targets.indices {
            let (index, prop) = targets[i]
            if layers.indices.contains(index), values[i].isFinite { layers[index][prop] = values[i] }
        }
        if !scripts.isEmpty {
            var environment = inputDefaults
            if !inputs.isEmpty {
                for (id, name) in inputSources {
                    if let value = inputs[id] { environment[name] = value }
                }
            }
            for script in scripts where layers.indices.contains(script.index) {
                script.code.apply(
                    to: &layers[script.index], frame: frame, fps: fps, duration: duration, inputs: environment)
            }
        }
    }

    static func sample(_ layer: Layer, clip: Clip, frame: Double) -> Layer {
        // Inspector values and newly inserted keys precede scripted offsets.
        var result = [layer]
        result[0].script = nil
        var engine = AnimationEngine(layers: result, clip: clip)
        engine.apply(frame: frame, to: &result)
        result[0].script = layer.script
        return result[0]
    }

    static func setKey(_ clip: inout Clip, layerId: ID, prop: AnimProp, frame: Int, value: Double) {
        let frame = min(max(0, frame), clip.duration)
        let key = Keyframe(frame: frame, value: value)
        guard let i = clip.tracks.firstIndex(where: { $0.layerId == layerId && $0.prop == prop }) else {
            clip.tracks.append(Track(layerId: layerId, prop: prop, keys: [key]))
            return
        }
        if let j = clip.tracks[i].keys.firstIndex(where: { $0.frame == frame }) {
            clip.tracks[i].keys[j].value = value
        } else {
            clip.tracks[i].keys.append(key)
            clip.tracks[i].keys.sort { $0.frame < $1.frame }
        }
    }

    static func playbackFrame(_ time: Double, clip: Clip) -> Double {
        guard time.isFinite, time > 0 else { return 0 }
        let length = Double(max(1, clip.duration))
        switch clip.loop {
        case .once: return min(length, max(0, time))
        case .loop:
            // A round trip through seconds or milliseconds can land a handful
            // of ULPs before the exact seam, displaying the last pose for a tick.
            let frame = time.truncatingRemainder(dividingBy: length)
            return length - frame <= min(1e-7, 4 * time.ulp) ? 0 : frame
        case .pingpong: return length - abs(time.truncatingRemainder(dividingBy: length * 2) - length)
        }
    }
}

/// An instance belongs to a single artboard revision. Never reuse a compiled index
/// across a structural edit or an artboard change.
final class PoseSampler {
    private var compiled: [ID: AnimationEngine] = [:]
    func reset() { compiled.removeAll(keepingCapacity: true) }

    func pose(_ board: Artboard, clip: Clip, frame: Double, inputs: [ID: Double] = [:]) -> [Layer] {
        var layers = board.layers
        if compiled[clip.id] == nil {
            compiled[clip.id] = AnimationEngine(layers: layers, clip: clip, inputs: board.machine.inputs)
        }
        compiled[clip.id]?.apply(frame: frame, to: &layers, inputs: inputs)
        return layers
    }

    func pose(_ board: Artboard, player: MachinePlayer) -> [Layer] {
        guard let state = machinePose(board.machine, player, board.clips) else { return board.layers }
        var layers = pose(board, clip: state.clip, frame: state.frame, inputs: player.inputs)
        if let previous = state.previous, state.mix < 1 {
            let prior = pose(board, clip: previous.clip, frame: previous.frame, inputs: player.inputs)
            let animated = state.clip.tracks + previous.clip.tracks
            let indices = Dictionary(uniqueKeysWithValues: layers.indices.map { (layers[$0].id, $0) })
            var blended: [ID: Set<AnimProp>] = [:]
            for (id, props) in compiled[state.clip.id]?.drivenProperties ?? [] {
                guard let i = indices[id] else { continue }
                blended[id] = props
                for prop in props {
                    layers[i][prop] = prior[i][prop] * (1 - state.mix) + layers[i][prop] * state.mix
                }
            }
            for track in animated {
                guard let i = indices[track.layerId],
                    blended[track.layerId, default: []].insert(track.prop).inserted
                else { continue }
                layers[i][track.prop] = prior[i][track.prop] * (1 - state.mix) + layers[i][track.prop] * state.mix
            }
        }
        applyBindings(board.machine, player, &layers)
        return layers
    }
}

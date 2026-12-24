#if os(macOS)
import AppKit
import SwiftUI

struct TimelineCommands {
    let delete: () -> Void
    let copy: () -> Void
    let paste: () -> Void
    let duplicate: () -> Void
}

private struct TimelineCommandKey: FocusedValueKey {
    typealias Value = TimelineCommands
}

extension FocusedValues {
    var timelineCommands: TimelineCommands? {
        get { self[TimelineCommandKey.self] }
        set { self[TimelineCommandKey.self] = newValue }
    }
}

/// Edits are committed once per gesture. A key dragged onto another key replaces it.
enum TimelineEditing {
    static func subset(_ clip: Clip, ids: Set<ID>) -> [Track] {
        clip.tracks.compactMap { track in
            var result = track
            result.keys.removeAll { !ids.contains($0.id) }
            return result.keys.isEmpty ? nil : result
        }
    }

    static func remove(_ ids: Set<ID>, from clip: inout Clip) {
        for i in clip.tracks.indices {
            clip.tracks[i].keys.removeAll { ids.contains($0.id) }
        }
        clip.tracks.removeAll { $0.keys.isEmpty }
    }

    static func insert(_ tracks: [Track], into clip: inout Clip, offset: Int, copy: Bool) -> Set<ID> {
        var changed: Set<ID> = []
        for track in tracks {
            let keys = track.keys.compactMap { input -> Keyframe? in
                let (frame, overflow) = input.frame.addingReportingOverflow(offset)
                guard !overflow, (0...clip.duration).contains(frame), input.value.isFinite else { return nil }
                var key = input
                key.frame = frame
                if copy { key.id = uid() }
                changed.insert(key.id)
                return key
            }
            guard !keys.isEmpty else { continue }
            let frames = Set(keys.map(\.frame))
            if let i = clip.tracks.firstIndex(where: { $0.layerId == track.layerId && $0.prop == track.prop }) {
                clip.tracks[i].keys.removeAll { frames.contains($0.frame) }
                clip.tracks[i].keys += keys
                clip.tracks[i].keys.sort { $0.frame < $1.frame }
            } else {
                clip.tracks.append(Track(layerId: track.layerId, prop: track.prop, keys: keys))
            }
        }
        return changed
    }

    static func move(_ ids: Set<ID>, in clip: inout Clip, by offset: Int, copy: Bool) -> Set<ID> {
        let tracks = subset(clip, ids: ids)
        let frames = tracks.flatMap(\.keys).map(\.frame)
        guard let first = frames.min(), let last = frames.max() else { return [] }
        let amount = min(clip.duration - last, max(-first, offset))
        guard amount != 0 else { return ids }
        if !copy {
            for i in clip.tracks.indices {
                clip.tracks[i].keys.removeAll { ids.contains($0.id) }
            }
        }
        return insert(tracks, into: &clip, offset: amount, copy: copy)
    }

    static func retime(_ clip: inout Clip, duration: Int) {
        let ratio = Double(duration) / Double(max(1, clip.duration))
        for i in clip.tracks.indices {
            // With short durations two keys may round to the same frame. Keep the latter.
            var keys: [Int: Keyframe] = [:]
            for var key in clip.tracks[i].keys {
                key.frame = Int((Double(key.frame) * ratio).rounded())
                keys[key.frame] = key
            }
            clip.tracks[i].keys = keys.values.sorted { $0.frame < $1.frame }
        }
        clip.duration = duration
    }
}

@MainActor
enum TimelineClipboard {
    private static let format = NSPasteboard.PasteboardType("app.hive.animation.keyframes")

    static func copy(_ tracks: [Track]) {
        guard !tracks.isEmpty, let bytes = try? JSONEncoder().encode(tracks) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(bytes, forType: format)
    }

    static func read() -> [Track] {
        guard let bytes = NSPasteboard.general.data(forType: format),
            let items = try? JSONDecoder().decode([Track].self, from: bytes)
        else { return [] }
        return items
    }
}

extension Clip.Loop {
    var timelineTitle: String {
        switch self {
        case .once: "Play once"
        case .loop: "Loop"
        case .pingpong: "Ping-pong"
        }
    }
    var timelineSymbol: String {
        switch self {
        case .once: "arrow.right"
        case .loop: "repeat"
        case .pingpong: "arrow.left.arrow.right"
        }
    }
}

struct TimelineSettings: View {
    let clip: Clip
    let apply: (Clip) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var frames: Int
    @State private var fps: Int
    @State private var mode: Clip.Loop
    @State private var retime = false

    init(clip: Clip, apply: @escaping (Clip) -> Void) {
        self.clip = clip
        self.apply = apply
        _name = State(initialValue: clip.name)
        _frames = State(initialValue: clip.duration)
        _fps = State(initialValue: clip.fps)
        _mode = State(initialValue: clip.loop)
    }

    private var strandsKeys: Bool {
        clip.tracks.contains { $0.keys.contains { $0.frame > frames } }
    }

    private var valid: Bool {
        (1...1_000_000).contains(frames) && (1...240).contains(fps)
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!strandsKeys || retime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Animation settings").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Name")
                    TextField("Animation", text: $name)
                }
                GridRow {
                    Text("Duration")
                    HStack {
                        TextField("Frames", value: $frames, format: .number.grouping(.never))
                        Text("frames").foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text("Frame rate")
                    HStack {
                        TextField("FPS", value: $fps, format: .number)
                        Text("fps").foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text("Playback")
                    Picker("Playback", selection: $mode) {
                        ForEach(Clip.Loop.allCases, id: \.self) { loop in
                            Text(loop.timelineTitle).tag(loop)
                        }
                    }.labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)
            if !clip.tracks.isEmpty {
                Toggle("Scale keyframes to fit duration", isOn: $retime)
                if strandsKeys && !retime {
                    Text("Scale the keys or choose a longer duration.").foregroundStyle(.orange)
                } else if retime && frames < clip.duration {
                    Text("Keys that land on the same frame will merge.").foregroundStyle(.secondary)
                }
            }
            if !(1...240).contains(fps) || !(1...1_000_000).contains(frames) {
                Text("Use 1–1,000,000 frames and 1–240 fps.").foregroundStyle(.orange)
            }
            HStack {
                Text(String(format: "%.2f s", Double(frames) / Double(max(fps, 1))))
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    var next = clip
                    next.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    next.fps = fps
                    next.loop = mode
                    if retime { TimelineEditing.retime(&next, duration: frames) }
                    next.duration = frames
                    apply(next)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }
        .font(.system(size: 12)).padding(18).frame(width: 300)
    }
}
#endif

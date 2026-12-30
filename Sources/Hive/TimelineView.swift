#if os(macOS)
import AppKit
import SwiftUI

struct AnimationTimeline: View {
    let board: Artboard
    let clip: Clip
    let frame: Double
    let playing: Bool
    let selected: [ID]
    let onSelect: ([ID]) -> Void
    let onFrame: (Double) -> Void
    let onPlay: (Bool) -> Void
    let onClip: (ID) -> Void
    let mutateBoard: ((inout Artboard) -> Void) -> Void

    @State private var expanded: Set<ID> = []
    @State private var selection: Set<ID> = []
    @State private var filterSelection = false
    @State private var settings = false
    @State private var confirmDeletion = false
    @State private var easeEditor = false
    @State private var goToFrame = false
    @State private var zoom = 1.0
    @State private var firstFrame = 0.0
    @State private var drag: KeyDrag?
    @State private var marquee: CGRect?
    @State private var offset = 0
    @FocusState private var focused: Bool

    private enum KeyDrag {
        case scrub
        case range(Set<ID>)
        case keys(origin: Int, min: Int, max: Int, copy: Bool)

        var copying: Bool {
            if case let .keys(_, _, _, copy) = self { return copy }
            return false
        }
    }

    private var current: Int { min(clip.duration, max(0, Int(frame.rounded()))) }
    private var span: Double { max(1, Double(clip.duration) / zoom) }
    private var selectedLayers: [Layer] { board.layers.filter { selected.contains($0.id) && !$0.locked } }
    private var commands: TimelineCommands {
        TimelineCommands(
            delete: { remove(selection) },
            copy: { TimelineClipboard.copy(TimelineEditing.subset(clip, ids: selection)) },
            paste: paste, duplicate: duplicateKeys)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            UI.line.frame(height: 1)
            GeometryReader { geo in
                let rows = TimelineRow.build(
                    board: board, clip: clip, expanded: expanded,
                    filter: filterSelection ? Set(selected) : nil)
                let scale = TimelineScale(
                    width: max(1, geo.size.width - UI.left),
                    duration: clip.duration, start: firstFrame, span: span)
                tracks(rows, scale: scale, height: geo.size.height)
            }
        }
        .background(UI.panel)
        .foregroundStyle(UI.text)
        .font(.system(size: 12))
        .onChange(of: clip.id) {
            selection.removeAll()
            expanded.removeAll()
            drag = nil
            marquee = nil
            offset = 0
            firstFrame = 0
            zoom = 1
        }
        .onChange(of: clip.tracks) { pruneSelection() }
        .onChange(of: selected) { pruneSelection() }
        .onChange(of: zoom) { old, new in
            let anchor = max(0, min(1, (frame - firstFrame) * old / Double(max(1, clip.duration))))
            firstFrame = clampStart(frame - anchor * span)
        }
        .onChange(of: clip.duration) { firstFrame = clampStart(firstFrame) }
        .onChange(of: frame) {
            if drag == nil && (frame < firstFrame || frame > firstFrame + span) {
                firstFrame = clampStart(frame - span * 0.25)
            }
        }
        .alert("Delete “\(clip.name)”?", isPresented: $confirmDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: deleteClip)
        } message: {
            Text("This removes its keyframes and any states and transitions that use it.")
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                clipMenu
                icon("plus", "New animation") { addClip(copy: false) }
                icon("slider.horizontal.3", "Animation settings", action: showSettings)
                    .popover(isPresented: $settings) {
                        TimelineSettings(clip: clip) { updated in
                            edit { $0 = updated }
                            onFrame(min(frame, Double(updated.duration)))
                        }
                    }
            }
            .padding(.leading, 13).padding(.trailing, 8)
            .frame(width: UI.left)
            .overlay(alignment: .trailing) { UI.line.frame(width: 1) }

            HStack(spacing: 5) {
                transport
                separator
                timeDisplay
                Spacer(minLength: 0)
                keyControls
                separator
                zoomControls
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 44)
        .background(UI.header)
    }

    private var separator: some View {
        UI.line.frame(width: 1, height: 20).padding(.horizontal, 7)
    }

    private var clipMenu: some View {
        Menu {
            ForEach(board.clips) { entry in
                Button {
                    onPlay(false); onClip(entry.id)
                } label: {
                    if entry.id == clip.id {
                        Label(entry.name, systemImage: "checkmark")
                    } else {
                        Text(entry.name)
                    }
                }
            }
            Divider()
            Button("New animation", systemImage: "plus") { addClip(copy: false) }
            Button("Duplicate animation", systemImage: "plus.square.on.square") { addClip(copy: true) }
            Button("Animation settings…", systemImage: "slider.horizontal.3", action: showSettings)
            Button("Delete animation…", systemImage: "trash", role: .destructive) {
                confirmDeletion = true
            }.disabled(board.clips.count < 2)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "film").font(.system(size: 14)).foregroundStyle(UI.accent)
                Text(clip.name).fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(
                    UI.muted)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Switch or manage animations")
    }

    private var transport: some View {
        HStack(spacing: 2) {
            icon("backward.end.fill", "First frame") { seek(0) }
            icon("backward.frame.fill", "Previous frame") { seek(current - 1) }
            Button {
                onPlay(!playing)
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .offset(x: playing ? 0 : 1)
                    .foregroundStyle(Color(hex: "211933"))
                    .frame(width: 28, height: 28)
                    .background(UI.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .help(playing ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(playing ? "Pause" : "Play")
            .padding(.horizontal, 3)
            icon("forward.frame.fill", "Next frame") { seek(current + 1) }
            icon("forward.end.fill", "Last frame") { seek(clip.duration) }
            Menu {
                ForEach(Clip.Loop.allCases, id: \.self) { mode in
                    Button {
                        edit { $0.loop = mode }
                    } label: {
                        Label(
                            mode.timelineTitle, systemImage: mode == clip.loop ? "checkmark" : mode.timelineSymbol)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: clip.loop.timelineSymbol).font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .frame(width: 34, height: 24)
                .foregroundStyle(clip.loop == .once ? UI.muted : UI.accent)
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize().padding(.leading, 5)
            .help(clip.loop.timelineTitle)
            .accessibilityLabel("Playback mode").accessibilityValue(clip.loop.timelineTitle)
        }
    }

    private var timeDisplay: some View {
        let fps = max(1, clip.fps)
        let seconds = current / fps
        let timecode = String(format: "%02d:%02d:%02d", seconds / 60, seconds % 60, current % fps)
        return HStack(spacing: 11) {
            Button {
                onPlay(false); goToFrame = true
            } label: {
                Text(timecode).font(.system(size: 12, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 9).frame(height: 25)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain).help("Frame \(current) of \(clip.duration) • Go to frame")
            .accessibilityLabel("Go to frame").accessibilityValue("Frame \(current) of \(clip.duration)")
            .popover(isPresented: $goToFrame) {
                FrameEntry(value: current, duration: clip.duration) {
                    seek($0); goToFrame = false
                }
            }
            Button("\(fps) fps", action: showSettings)
                .buttonStyle(.plain).foregroundStyle(UI.muted).font(.system(size: 11, weight: .medium))
                .help("Change frame rate and duration")
        }.fixedSize()
    }

    private var keyControls: some View {
        let ease = easingTargets.first?.easing ?? .easeInOut
        return HStack(spacing: 7) {
            Menu {
                Button("Tracked properties") { insert() }
                Button("Transform") { insert(props: [.x, .y, .rotation, .scaleX, .scaleY]) }
                Divider()
                ForEach(AnimProp.allCases, id: \.self) { prop in
                    Button(prop.label) { insert(props: [prop]) }
                }
            } label: {
                Image(systemName: "plus.diamond").font(.system(size: 15)).frame(width: 24, height: 25)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .disabled(selectedLayers.isEmpty)
            .help("Insert a keyframe on the selected layers")
            .accessibilityLabel("Insert keyframe")
            Button {
                onPlay(false)
                easeEditor = true
            } label: {
                HStack(spacing: 7) {
                    TimelineEasingSymbol(easing: ease)
                    Text(selection.isEmpty ? "Easing" : ease.timelineLabel)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8).frame(height: 25)
                .background(UI.field, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain).fixedSize()
            .disabled(easingTargets.isEmpty)
            .help("Select keys to adjust interpolation")
            .popover(isPresented: $easeEditor) {
                TimelineEasingEditor(initial: ease, apply: applyEasing)
            }
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 4) {
            icon("minus.magnifyingglass", "Zoom out") { zoom = max(1, zoom / 1.5) }
            Slider(value: $zoom, in: 1...12)
                .controlSize(.mini).frame(width: 76).tint(UI.accent)
                .accessibilityLabel("Timeline zoom")
            icon("plus.magnifyingglass", "Zoom in") { zoom = min(12, zoom * 1.5) }
        }
    }

    private func icon(
        _ name: String, _ hint: String, active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24).contentShape(Rectangle())
                .foregroundStyle(active ? UI.accent : Color(hex: "C7C7D1"))
        }
        .buttonStyle(TimelineIconStyle()).help(hint).accessibilityLabel(hint)
    }

    private func tracks(_ rows: [TimelineRow], scale: TimelineScale, height: CGFloat) -> some View {
        let rowHeight = max(CGFloat(rows.count) * TimelineRow.height, height - 29 - (zoom > 1 ? 13 : 0))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                trackHeader
                Canvas { context, size in
                    scale.drawRuler(&context, height: size.height)
                }
                .frame(width: scale.width)
                .contentShape(Rectangle())
                .overlay {
                    TimelineMouseSurface(onDrag: { point in
                        focused = true
                        selection.removeAll()
                        seek(scale.frame(at: point.location.x))
                    })
                }
                .help("Drag to scrub")
            }
            .frame(width: UI.left + scale.width, height: 28, alignment: .leading)
            UI.line.frame(height: 1)
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(rows) { row in rowLabel(row) }
                    }
                    .frame(width: UI.left, height: rowHeight, alignment: .top)
                    .background(UI.panel)
                    .overlay(alignment: .trailing) { UI.line.frame(width: 1) }
                    lanes(rows, scale: scale, height: rowHeight)
                }
            }
            .frame(width: UI.left + scale.width, alignment: .leading)
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(hex: "19191D"))
        }
        .frame(width: UI.left + scale.width, alignment: .leading)
        .overlay(alignment: .trailing) {
            TimelineNeedle(x: scale.x(frame)).frame(width: scale.width).allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if zoom > 1 {
                let handle = scale.width * span / Double(clip.duration)
                HStack(spacing: 0) {
                    Spacer().frame(width: UI.left)
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.2)
                        Capsule().fill(UI.muted.opacity(0.48)).frame(width: handle, height: 6)
                            .offset(x: firstFrame * scale.width / Double(clip.duration))
                    }
                    .frame(height: 13).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { value in
                            firstFrame = clampStart(
                                value.location.x * Double(clip.duration) / scale.width - span / 2)
                        }
                    )
                    .help("Pan the timeline")
                }
            }
        }
    }

    private var trackHeader: some View {
        let groups = Set(clip.tracks.map(\.layerId))
        return HStack(spacing: 3) {
            Text("Tracks").font(.system(size: 11, weight: .semibold)).foregroundStyle(UI.muted)
            Text(String(groups.count)).font(.system(size: 10, weight: .medium))
                .foregroundStyle(UI.muted).padding(.horizontal, 5).padding(.vertical, 1)
                .background(UI.field, in: RoundedRectangle(cornerRadius: 4))
                .padding(.leading, 3)
            Spacer()
            icon("line.3.horizontal.decrease.circle", "Show selected layers only", active: filterSelection) {
                filterSelection.toggle()
            }
            let allOpen = groups.isSubset(of: expanded)
            icon(allOpen ? "chevron.up" : "chevron.down", allOpen ? "Collapse all" : "Expand all") {
                expanded = allOpen ? [] : groups
            }.disabled(groups.isEmpty)
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(width: UI.left)
        .overlay(alignment: .trailing) { UI.line.frame(width: 1) }
    }

    private func rowLabel(_ row: TimelineRow) -> some View {
        let active = selected.contains(row.layerId)
        let nested = row.property != nil
        let here = row.tracks.compactMap { $0.keys.first { $0.frame == current }?.id }
        let full = here.count == row.tracks.count
        return HStack(spacing: 0) {
            if nested {
                Color.clear.frame(width: 38)
            } else {
                Button {
                    if !expanded.insert(row.layerId).inserted { expanded.remove(row.layerId) }
                } label: {
                    Image(systemName: expanded.contains(row.layerId) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(UI.muted)
                        .frame(width: 26, height: 25).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Show or hide property tracks")
                .accessibilityLabel((expanded.contains(row.layerId) ? "Collapse " : "Expand ") + row.name)
            }
            Button {
                selection.removeAll()
                onSelect([row.layerId])
                focused = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: row.symbol)
                        .font(.system(size: nested ? 10 : 12)).frame(width: 14)
                        .foregroundStyle(active ? UI.accent : UI.muted)
                    Text(row.name).lineLimit(1)
                        .foregroundStyle(nested ? UI.muted : UI.text)
                        .font(.system(size: nested ? 11 : 12, weight: nested ? .regular : .medium))
                    Spacer(minLength: 0)
                }.frame(height: TimelineRow.height).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.name).accessibilityAddTraits(active ? .isSelected : [])
            Button {
                if full { remove(Set(here)) } else { insert(layerId: row.layerId, props: row.tracks.map(\.prop)) }
            } label: {
                let symbol = row.locked ? "lock" : (full ? "diamond.fill" : "diamond")
                Image(systemName: symbol).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(here.isEmpty || row.locked ? UI.muted : UI.accent)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .disabled(row.locked)
            .buttonStyle(TimelineIconStyle())
            .help(full ? "Remove key at current frame" : "Insert key at current frame")
            .accessibilityLabel((full ? "Remove " : "Insert ") + row.name + " key at frame \(current)")
        }
        .padding(.leading, 4).padding(.trailing, 8)
        .frame(width: UI.left, height: TimelineRow.height)
        .background(active ? UI.accent.opacity(nested ? 0.06 : 0.15) : Color.clear)
        .overlay(alignment: .bottom) { Color.white.opacity(0.05).frame(height: 1) }
    }

    private func lanes(_ rows: [TimelineRow], scale: TimelineScale, height: CGFloat) -> some View {
        TimelineGrid(
            rows: rows, scale: scale, layers: Set(selected), selection: selection,
            offset: offset, copy: drag?.copying == true
        )
        .equatable()
        .frame(width: scale.width, height: height)
        .overlay(alignment: .topLeading) {
            if let marquee {
                Rectangle().fill(UI.accent.opacity(0.1)).border(UI.accent)
                    .frame(width: marquee.width, height: marquee.height)
                    .offset(x: marquee.minX, y: marquee.minY)
            }
        }
        .overlay {
            if rows.isEmpty {
                Text(
                    filterSelection
                        ? "No animated tracks in this selection"
                        : "Select a layer and use the diamond button to add keyframes."
                )
                .font(.system(size: 12)).foregroundStyle(UI.muted)
            }
        }
        .contentShape(Rectangle())
        .overlay {
            TimelineMouseSurface(
                onDrag: { point in
                    updateDrag(point, rows: rows, scale: scale)
                }, onEnd: endDrag,
                onDoubleClick: { location in
                    let i = Int(location.y / TimelineRow.height)
                    guard rows.indices.contains(i), !rows[i].locked else { return }
                    let row = rows[i]
                    if !row.hitTest(location.x, scale: scale).isEmpty {
                        easeEditor = true
                    } else {
                        insert(
                            layerId: row.layerId, props: row.tracks.map(\.prop), at: scale.frame(at: location.x))
                    }
                })
        }
        .contextMenu {
            Button("Copy keyframes", action: commands.copy).disabled(selection.isEmpty)
            Button("Paste keyframes", action: paste)
            Button("Duplicate keyframes", action: duplicateKeys).disabled(selection.isEmpty)
            Button("Edit easing…") { easeEditor = true }.disabled(easingTargets.isEmpty)
            Divider()
            Button("Delete keyframes", role: .destructive, action: commands.delete)
                .disabled(selection.isEmpty)
        }
        .focusable().focused($focused)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clip.name) timeline")
        .accessibilityValue("Frame \(current) of \(clip.duration), \(selection.count) selected keys")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: seek(current + 1)
            case .decrement: seek(current - 1)
            @unknown default: break
            }
        }
        .focusedValue(\.timelineCommands, commands)
        .onKeyPress(.leftArrow) {
            seek(current - 1); return .handled
        }
        .onKeyPress(.rightArrow) {
            seek(current + 1); return .handled
        }
        .onKeyPress(.escape) {
            selection.removeAll(); return .handled
        }
        .help(
            "Drag keys to move. Option-drag to copy. Shift-drag to select. Double-click to add a key or edit easing."
        )
    }

    private func updateDrag(_ value: TimelinePointer, rows: [TimelineRow], scale: TimelineScale) {
        let start = value.startLocation
        if drag == nil {
            focused = true
            let flags = NSEvent.modifierFlags
            let add = flags.contains(.shift) || flags.contains(.command)
            let index = Int(start.y / TimelineRow.height)
            let row = rows.indices.contains(index) ? rows[index] : nil
            let hit = row?.hitTest(start.x, scale: scale) ?? []
            if let row, let key = hit.first, !row.locked {
                seek(key.frame)
                let ids = Set(hit.map(\.id))
                if add && ids.isSubset(of: selection) {
                    selection.subtract(ids)
                    drag = .range(selection)
                    return
                }
                if add { selection.formUnion(ids) } else if !ids.isSubset(of: selection) { selection = ids }
                let moving = TimelineEditing.subset(clip, ids: selection)
                let frames = moving.flatMap(\.keys).map(\.frame)
                selectTracks(moving)
                drag = .keys(
                    origin: key.frame, min: frames.min() ?? key.frame, max: frames.max() ?? key.frame,
                    copy: flags.contains(.option))
            } else if add {
                drag = .range(selection)
            } else {
                selection.removeAll()
                drag = .scrub
            }
        }
        switch drag {
        case .scrub:
            seek(scale.frame(at: value.location.x))
        case let .keys(origin, first, last, _):
            let shifted = Int((value.translation.width / scale.unit).rounded())
            offset = max(-first, min(clip.duration - last, shifted))
            seek(origin + offset)
        case .range(let prior):
            let rect = CGRect(origin: start, size: value.translation).standardized
            guard rect.width > 2 || rect.height > 2 else { return }
            marquee = rect
            var next = prior
            for (i, row) in rows.enumerated() where !row.locked {
                let y = (CGFloat(i) + 0.5) * TimelineRow.height
                guard y >= rect.minY && y <= rect.maxY else { continue }
                for key in row.tracks.flatMap(\.keys) where rect.contains(CGPoint(x: scale.x(key.frame), y: y)) {
                    next.insert(key.id)
                }
            }
            selection = next
        case nil: break
        }
    }

    private func endDrag() {
        if offset != 0 {
            let copy = drag?.copying == true
            edit { selection = TimelineEditing.move(selection, in: &$0, by: offset, copy: copy) }
        } else if marquee != nil {
            selectTracks(TimelineEditing.subset(clip, ids: selection))
        }
        drag = nil
        offset = 0
        marquee = nil
    }

    private func seek(_ to: Int) {
        if playing { onPlay(false) }
        onFrame(Double(max(0, min(clip.duration, to))))
    }

    private func clampStart(_ value: Double) -> Double {
        max(0, min(Double(clip.duration) - span, value))
    }

    private func showSettings() {
        onPlay(false)
        settings = true
    }

    private func edit(_ mutate: (inout Clip) -> Void) {
        mutateBoard { board in
            guard let index = board.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            mutate(&board.clips[index])
        }
    }

    private func addClip(copy: Bool) {
        onPlay(false)
        var next = Clip(name: "Animation \(board.clips.count + 1)", fps: clip.fps, duration: clip.duration)
        if copy {
            next.name = clip.name + " copy"
            next.loop = clip.loop
            _ = TimelineEditing.insert(clip.tracks, into: &next, offset: 0, copy: true)
        }
        let base = next.name
        var suffix = 2
        while board.clips.contains(where: { $0.name == next.name }) {
            next.name = "\(base) \(suffix)"
            suffix += 1
        }
        mutateBoard { $0.clips.append(next) }
        onClip(next.id)
    }

    private func deleteClip() {
        guard let replacement = board.clips.first(where: { $0.id != clip.id }) else { return }
        onPlay(false)
        mutateBoard { board in
            board.clips.removeAll { $0.id == clip.id }
            board.machine = reconcileMachine(board.machine, board.clips, board.layers)
        }
        onClip(replacement.id)
    }

    private func insert(layerId: ID? = nil, props: [AnimProp]? = nil, at time: Int? = nil) {
        let layers = layerId.map { id in board.layers.filter { $0.id == id && !$0.locked } } ?? selectedLayers
        guard !layers.isEmpty else { return }
        let target = time ?? current
        seek(target)
        var ids: Set<ID> = []
        edit { next in
            for layer in layers {
                let pose = AnimationEngine.sample(layer, clip: clip, frame: Double(target))
                var properties = props ?? clip.tracks.filter { $0.layerId == layer.id }.map(\.prop)
                if properties.isEmpty { properties = [.x, .y, .rotation, .scaleX, .scaleY] }
                for prop in properties {
                    AnimationEngine.setKey(&next, layerId: layer.id, prop: prop, frame: target, value: pose[prop])
                }
                for track in next.tracks where track.layerId == layer.id && properties.contains(track.prop) {
                    if let key = track.keys.first(where: { $0.frame == target }) { ids.insert(key.id) }
                }
            }
        }
        selection = ids
        onSelect(layers.map(\.id))
        focused = true
    }

    private func selectTracks(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        var ids: [ID] = []
        for track in tracks where !ids.contains(track.layerId) { ids.append(track.layerId) }
        if Set(ids) != Set(selected) { onSelect(ids) }
    }

    private func pruneSelection() {
        guard !selection.isEmpty else { return }
        let allowed = Set(selectedLayers.map(\.id))
        selection.formIntersection(clip.tracks.filter { allowed.contains($0.layerId) }.flatMap(\.keys).map(\.id))
    }

    private func remove(_ ids: Set<ID>) {
        guard !ids.isEmpty else { return }
        onPlay(false)
        edit { TimelineEditing.remove(ids, from: &$0) }
        selection.subtract(ids)
    }

    private func duplicateKeys() {
        let keys = TimelineEditing.subset(clip, ids: selection).flatMap(\.keys).map(\.frame)
        guard let first = keys.min(), let last = keys.max() else { return }
        let delta = last - first + 1
        let amount = last + delta <= clip.duration ? delta : (first >= delta ? -delta : 1)
        if last + amount > clip.duration { return }
        edit { selection = TimelineEditing.move(selection, in: &$0, by: amount, copy: true) }
        seek(first + amount)
    }

    private func paste() {
        var tracks = TimelineClipboard.read()
        if Set(tracks.map(\.layerId)).count == 1, let layer = selectedLayers.first, selectedLayers.count == 1 {
            for i in tracks.indices { tracks[i].layerId = layer.id }
        }
        let valid = Set(board.layers.filter { !$0.locked }.map(\.id))
        tracks.removeAll { !valid.contains($0.layerId) }
        let frames = tracks.flatMap(\.keys).map(\.frame)
        guard let first = frames.min(), let last = frames.max(), first >= 0 else { return }
        let target = max(0, min(current, clip.duration - (last - first)))
        edit { selection = TimelineEditing.insert(tracks, into: &$0, offset: target - first, copy: true) }
        selectTracks(tracks)
        seek(target)
    }

    private var easingTargets: [Keyframe] {
        if !selection.isEmpty { return TimelineEditing.subset(clip, ids: selection).flatMap(\.keys) }
        let ids = Set(selectedLayers.map(\.id))
        return clip.tracks.filter { ids.contains($0.layerId) }.compactMap { track in
            track.keys.first { $0.frame == current }
        }
    }

    private func applyEasing(_ ease: Easing) {
        let targets = Set(easingTargets.map(\.id))
        guard !targets.isEmpty else { return }
        edit { next in
            for i in next.tracks.indices {
                for j in next.tracks[i].keys.indices where targets.contains(next.tracks[i].keys[j].id) {
                    next.tracks[i].keys[j].easing = ease
                }
            }
        }
        selection = targets
        focused = true
    }
}

private struct TimelineIconStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                .white.opacity(configuration.isPressed ? 0.15 : hovering ? 0.08 : 0),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .onHover { hovering = $0 }
    }
}

private struct FrameEntry: View {
    @State var value: Int
    let duration: Int
    let apply: (Int) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text("Frame")
            TextField("Frame", value: $value, format: .number.grouping(.never))
                .focused($focused).frame(width: 72)
                .onSubmit { apply(value) }
            Text("/ \(duration)").foregroundStyle(.secondary)
            Button("Go") { apply(value) }.keyboardShortcut(.defaultAction)
        }
        .padding(14).onAppear { focused = true }
    }
}
#endif

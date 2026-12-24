#if os(macOS)
import SwiftUI
import WebKit

struct GameSection: View {
    @Bindable var editor: Editor

    var body: some View {
        if let game = editor.board.game {
            VStack(alignment: .leading, spacing: 10) {
                Label("Runner game", systemImage: "gamecontroller.fill")
                    .fontWeight(.semibold)
                HStack {
                    Label(
                        game.levels.count == 1 ? "1 level" : "\(game.levels.count) levels",
                        systemImage: "flag.checkered")
                    Spacer()
                    Label(game.lives == 1 ? "1 life" : "\(game.lives) lives", systemImage: "heart.fill")
                }
                .foregroundStyle(UI.muted)
                HStack {
                    Button("Play game", action: editor.previewScene)
                        .buttonStyle(.borderedProminent)
                    Button("Edit courses…") {
                        editor.stop()
                        editor.editingCourse = true
                    }
                }
                Text("Export an interactive web page or JavaScript module to share the game.")
                    .foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(15)
            .overlay(alignment: .bottom) { UI.line.frame(height: 1) }
            .sheet(isPresented: $editor.editingCourse) {
                CourseEditor(draft: game) { rules in
                    editor.mutateBoard { $0.game = rules }
                }
            }
        }
    }
}

private struct CourseEditor: View {
    // Keep all edits local. Applying the entire course is one undoable edit.
    @State var draft: RunnerGame
    let apply: (RunnerGame) -> Void
    @State private var selection = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Course editor", systemImage: "flag.checkered").font(.title2.bold())
                Spacer()
                Image(systemName: "heart.fill").foregroundStyle(Color(hex: "F18CA7"))
                Stepper("Starting lives   \(draft.lives)", value: $draft.lives, in: 1...5)
                    .monospacedDigit().fixedSize()
            }
            .padding(20)
            Divider()
            HStack(spacing: 0) {
                levels.frame(width: 202)
                Divider()
                if draft.levels.indices.contains(selection) {
                    levelPanel(draft.levels[selection], at: selection).id(selection)
                        .id(draft.levels.count)
                }
            }
            Divider()
            HStack {
                if let index = draft.levels.firstIndex(where: {
                    $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.name.count > 32
                }) {
                    Label(
                        "Level \(index + 1) needs a name of 1–32 characters.",
                        systemImage: "exclamationmark.circle"
                    )
                    .foregroundStyle(.orange)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply changes") {
                    guard draft.isValid else { return }
                    apply(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid)
            }
            .padding(16)
        }
        .frame(width: 750, height: 540)
        .background(UI.panel)
    }

    private var levels: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Levels").font(.headline)
                Spacer()
                Text("\(draft.levels.count) of 8").foregroundStyle(UI.muted)
            }
            .padding(.horizontal, 6)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(draft.levels.enumerated()), id: \.offset) { i, level in
                            Button {
                                selection = i
                            } label: {
                                HStack(spacing: 10) {
                                    Text("\(i + 1)").font(.headline).foregroundStyle(UI.accent)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(level.name.isEmpty ? "Untitled" : level.name)
                                            .fontWeight(.medium).lineLimit(1)
                                        Text(
                                            "\(level.speed) px/s · \(level.beats.count) \(level.beats.count == 1 ? "beat" : "beats")"
                                        )
                                        .foregroundStyle(UI.muted).font(.caption)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .background(
                                    selection == i ? UI.selected : .clear, in: RoundedRectangle(cornerRadius: 7)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selection == i ? .isSelected : [])
                            .id(i)
                        }
                    }
                }
                .onChange(of: selection) { scroll.scrollTo(selection) }
            }
            HStack {
                Button {
                    guard draft.levels.count < 8 else { return }
                    draft.levels.append(
                        .init(name: "Level \(draft.levels.count + 1)", speed: 300, beats: [.star, .jump, .slide]))
                    selection = draft.levels.count - 1
                } label: {
                    Label("Add level", systemImage: "plus")
                }
                .disabled(draft.levels.count >= 8)
                Spacer()
                Button(role: .destructive) {
                    guard draft.levels.count > 1 else { return }
                    draft.levels.remove(at: selection)
                    selection = min(selection, draft.levels.count - 1)
                } label: {
                    Label("Delete level", systemImage: "trash").labelStyle(.iconOnly)
                }
                .help("Delete this level")
                .disabled(draft.levels.count == 1)
            }
        }
        .padding(12)
        .background(UI.stage)
    }

    // A disappearing text field can still deliver its last edit when deleting
    // a level. Only write into the level currently being edited.
    private func field<Value>(_ i: Int, _ property: WritableKeyPath<RunnerGame.Level, Value>, fallback: Value)
        -> Binding<Value>
    {
        let count = draft.levels.count
        return Binding(
            get: { draft.levels.count == count ? draft.levels[i][keyPath: property] : fallback },
            set: { value in
                guard selection == i, draft.levels.count == count else { return }
                draft.levels[i][keyPath: property] = value
            })
    }

    private func levelPanel(_ level: RunnerGame.Level, at i: Int) -> some View {
        let speed = field(i, \.speed, fallback: level.speed)
        let beats = field(i, \.beats, fallback: level.beats)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Name").frame(width: 52, alignment: .leading)
                TextField("Level name", text: field(i, \.name, fallback: level.name))
                    .textFieldStyle(.roundedBorder)
                Text("\(level.name.count)/32").monospacedDigit().foregroundStyle(UI.muted)
            }
            HStack {
                Text("Speed").frame(width: 52, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(speed.wrappedValue) }, set: { speed.wrappedValue = Int($0.rounded()) }),
                    in: 200...440, step: 1
                )
                .accessibilityLabel("Speed in pixels per second")
                Stepper("\(level.speed) px/s", value: speed, in: 200...440)
                    .fixedSize().monospacedDigit()
            }
            Divider()
            HStack {
                Text("Beats").font(.headline)
                Text("\(level.beats.count) of 40").foregroundStyle(UI.muted)
                Spacer()
                Menu {
                    ForEach(RunnerGame.Beat.allCases, id: \.self) { beat in
                        Button {
                            guard beats.wrappedValue.count < 40 else { return }
                            beats.wrappedValue.append(beat)
                        } label: {
                            beat.label
                        }
                    }
                } label: {
                    Label("Add beat", systemImage: "plus")
                }
                .fixedSize().disabled(level.beats.count >= 40)
            }
            Text("Collect stars, jump over pumpkins and slide under bats. A rest leaves an empty stretch.")
                .foregroundStyle(UI.muted).fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(level.beats.indices, id: \.self) { index in
                            beatMenu(level.beats[index], beats: beats, index: index).id(index)
                        }
                    }
                    .padding(.trailing, 6)
                }
                .onChange(of: level.beats.count) { old, new in
                    if old < new { scroll.scrollTo(new - 1) }
                }
            }
        }
        .padding(20)
    }

    private func beatMenu(_ beat: RunnerGame.Beat, beats: Binding<[RunnerGame.Beat]>, index: Int) -> some View {
        HStack(spacing: 5) {
            Text("\(index + 1)").monospacedDigit().foregroundStyle(UI.muted)
            Menu {
                ForEach(RunnerGame.Beat.allCases, id: \.self) { choice in
                    Button {
                        guard beats.wrappedValue.indices.contains(index) else { return }
                        beats.wrappedValue[index] = choice
                    } label: {
                        choice.label
                    }
                }
            } label: {
                beat.label
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel("Beat \(index + 1), \(beat.rawValue)")
            Button {
                guard beats.wrappedValue.count > 1, beats.wrappedValue.indices.contains(index) else { return }
                beats.wrappedValue.remove(at: index)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(UI.muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove beat \(index + 1)")
            .help("Remove beat")
            .disabled(beats.wrappedValue.count == 1)
        }
        .padding(.horizontal, 9).frame(height: 34)
        .background(UI.field, in: RoundedRectangle(cornerRadius: 6))
    }
}

private extension RunnerGame.Beat {
    var label: some View {
        let icon: String =
            switch self {
            case .star: "star.fill"
            case .jump: "arrow.up"
            case .slide: "arrow.down"
            case .rest: "minus"
            }
        let color: Color =
            switch self {
            case .star: Color(hex: "FFCC68")
            case .jump: Color(hex: "8BDECC")
            case .slide: Color(hex: "C5ABFF")
            case .rest: UI.muted
            }
        return Label {
            Text(rawValue.capitalized)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
    }
}

struct GamePreview: View {
    let board: Artboard
    let clip: Clip
    let close: () -> Void
    @State private var page: String?
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(board.name, systemImage: "gamecontroller.fill")
                    .font(.headline).lineLimit(1)
                Spacer()
                Button("Back to editor", action: close)
            }
            .padding(.horizontal, 16).frame(height: 48)
            Group {
                if let page {
                    GameWebView(page: page)
                } else if let errorText {
                    ContentUnavailableView(
                        "Unable to play", systemImage: "exclamationmark.triangle", description: Text(errorText))
                } else {
                    ProgressView("Loading game…")
                }
            }
            .frame(width: 960, height: 540)
            .background(UI.stage)
        }
        .background(UI.panel)
        // The player uses Escape for pause and resume.
        .interactiveDismissDisabled()
        .task {
            let board = board, clip = clip
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    try WebExport.data(board, clip: clip, format: .page)
                }.value
                guard !Task.isCancelled else { return }
                page = String(decoding: bytes, as: UTF8.self)
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

private struct GameWebView: NSViewRepresentable {
    let page: String

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.window?.makeFirstResponder(webView)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.loadHTMLString(page, baseURL: nil)
        return webView
    }

    // SwiftUI updates must leave the running simulation and keyboard focus intact.
    func updateNSView(_ webView: WKWebView, context: Context) {}

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.evaluateJavaScript("window.hive?.destroy()")
    }
}
#endif

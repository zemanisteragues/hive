#if os(macOS)
import SwiftUI

struct ReviewSession {
    let store: ReviewStore
    var log: ReviewLog
    var base: UUID
}

struct ReviewPanel: View {
    let editor: Editor
    @AppStorage("reviewAuthor") private var author = ""
    @State private var message = ""
    @State private var comment = ""
    @State private var reply: UUID?
    @State private var busy = false
    @State private var status: String?
    @State private var syncError: String?
    @State private var tab = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Project review", systemImage: "person.2").font(.title2.bold())
                Spacer()
                TextField("Display name", text: $author).frame(width: 175)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            if let session = editor.review {
                connected(session)
            } else {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "folder.badge.person.crop").font(.system(size: 38)).foregroundStyle(
                        UI.accent)
                    Text("Work together in a shared folder").font(.title3.bold())
                    Text(
                        "Start a review to save a compact copy of this project. Teammates can join using the same folder, comment on frames and publish revisions."
                    )
                    .frame(maxWidth: 410).multilineTextAlignment(.center).foregroundStyle(UI.muted)
                    HStack {
                        Button("Join review…") { connect(create: false) }
                        Button("Start review…") { connect(create: true) }
                            .buttonStyle(.borderedProminent).disabled(empty(author))
                    }
                    Text(
                        "Use one mounted folder with file locking. Everyone with access can read and change the review."
                    )
                    .font(.caption).foregroundStyle(UI.muted)
                }.frame(maxWidth: .infinity)
                Spacer()
            }
            if let note = status ?? syncError {
                Text(note).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24).frame(width: 670, height: 530).background(UI.panel)
        .disabled(busy).interactiveDismissDisabled(busy)
        .overlay { if busy { ProgressView() } }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let session = editor.review, !busy else { continue }
                do {
                    let log = try await Task.detached { try session.store.read(expected: session.log.id) }.value
                    syncError = nil
                    if !busy, editor.review?.log == session.log, log != session.log { editor.review?.log = log }
                } catch { if !busy { syncError = error.localizedDescription } }
            }
        }
    }

    @ViewBuilder
    private func connected(_ session: ReviewSession) -> some View {
        HStack {
            Text(session.store.folder.path).lineLimit(1).truncationMode(.middle).foregroundStyle(UI.muted)
            Spacer()
            Button("Leave") {
                editor.review = nil
                syncError = nil
                status = nil
                reply = nil
                message = ""
                comment = ""
            }
        }
        Picker("Review", selection: $tab) {
            Text("Discussion · \(session.log.threads.filter { !$0.resolved }.count) open").tag(0)
            Text("History · \(session.log.revisions.count) revisions").tag(1)
        }.pickerStyle(.segmented).labelsHidden()
        if session.log.revisions.last?.id != session.base {
            Label(
                "A new revision is available. Publish to merge independent edits or report conflicts.",
                systemImage: "arrow.triangle.2.circlepath"
            )
            .foregroundStyle(UI.accent)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if tab == 0 {
                    if session.log.threads.isEmpty {
                        Text("Select a layer or scrub the timeline before opening review to pin a comment.")
                            .foregroundStyle(UI.muted).padding(.vertical, 8)
                    }
                    ForEach(session.log.threads.reversed()) { thread in
                        discussion(thread, session: session)
                    }
                } else {
                    ForEach(session.log.revisions.reversed()) { revision in
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(revision.message).fontWeight(.medium)
                                Text("\(revision.author) · \(revision.date.formatted())").foregroundStyle(UI.muted)
                            }
                            Spacer()
                            if revision.id == session.base { Text("Base").foregroundStyle(UI.accent) }
                            Button(revision.id == session.log.revisions.last?.id ? "Open latest" : "Restore copy")
                            {
                                restore(revision.id, session)
                            }
                        }.padding(12).background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if tab == 0 {
            HStack {
                if reply != nil {
                    Button("Cancel reply") { reply = nil }
                } else {
                    Text("\(editor.selected?.name ?? editor.board.name) · f\(editor.currentFrame)").lineLimit(1)
                        .frame(maxWidth: 160, alignment: .leading)
                }
                TextField("Write a comment", text: $comment)
                Button(reply == nil ? "Post" : "Reply") { post(session) }.disabled(empty(comment) || empty(author))
            }
        }
        Divider()
        HStack {
            TextField("Describe your changes", text: $message)
            Button("Publish revision") { publish(session) }
                .buttonStyle(.borderedProminent).disabled(empty(author) || empty(message))
        }
    }

    private func discussion(_ thread: ReviewLog.Thread, session: ReviewSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("\(thread.target) · f\(thread.frame)") { jump(thread) }
                    .buttonStyle(.link).lineLimit(1)
                Spacer()
                Button("Reply") { reply = thread.id }
                Button(thread.resolved ? "Reopen" : "Resolve") {
                    run {
                        try session.store.resolve(
                            review: session.log.id, thread: thread.id, resolved: !thread.resolved)
                    } done: {
                        editor.review?.log = $0
                    }
                }
            }
            ForEach(thread.notes) { note in
                Text("\(note.author) · \(note.date.formatted())").foregroundStyle(UI.muted)
                Text(note.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(12).background(UI.field, in: RoundedRectangle(cornerRadius: 8)).opacity(
            thread.resolved ? 0.65 : 1)
    }

    private func empty(_ value: String) -> Bool { value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func run<T: Sendable>(_ operation: @escaping @Sendable () throws -> T, done: @escaping (T) -> Void) {
        status = nil
        busy = true
        Task {
            defer { busy = false }
            do { done(try await Task.detached(priority: .userInitiated, operation: operation).value) } catch {
                status = error.localizedDescription
            }
        }
    }

    private func connect(create: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = create
        panel.message =
            create ? "Hive will create a Hive Review directory here." : "Choose the folder containing Hive Review."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let selectingReview = !create && folder.lastPathComponent == "Hive Review"
        let store = ReviewStore(in: selectingReview ? folder.deletingLastPathComponent() : folder)
        let project = editor.project, author = self.author
        run {
            try create ? store.create(project: project, author: author) : store.join()
        } done: { checkout in
            guard let head = checkout.log.revisions.last?.id else { return }
            if !create {
                guard editor.canReplace() else { return }
                editor.replace(checkout.project)
            }
            editor.review = ReviewSession(store: store, log: checkout.log, base: head)
        }
    }

    private func publish(_ session: ReviewSession) {
        let local = editor.project, author = self.author, message = self.message
        run {
            try session.store.publish(
                local, review: session.log.id, base: session.base, author: author, message: message)
        } done: { checkout in
            guard let head = checkout.log.revisions.last?.id, editor.review?.log.id == session.log.id else {
                return
            }
            guard editor.project == local else {
                status = "Your local copy changed while publishing. Reopen history to inspect the latest revision."
                return
            }
            if head == session.base, checkout.project == local {
                status = "There are no changes to publish."
                return
            }
            if checkout.project != local {
                editor.change { $0 = checkout.project }
            }
            editor.review = ReviewSession(store: session.store, log: checkout.log, base: head)
            self.message = ""
            tab = 1
        }
    }

    private func restore(_ revision: UUID, _ session: ReviewSession) {
        run {
            try session.store.project(revision)
        } done: { project in
            let alert = NSAlert()
            alert.messageText = "Load this revision into the editor?"
            alert.informativeText =
                "This replaces your local edits. You can undo it. Publishing will add a new revision and preserve the history."
            alert.addButton(withTitle: "Load revision")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            editor.stop()
            editor.change { $0 = project }
            editor.review?.base = session.log.revisions.last?.id ?? revision
            dismiss()
        }
    }

    private func post(_ session: ReviewSession) {
        let board = editor.board, layer = editor.selected, frame = editor.currentFrame, clip = editor.clip.id
        let author = self.author, comment = self.comment, reply = self.reply
        run {
            try session.store.comment(
                review: session.log.id, author: author, text: comment, board: board, layer: layer,
                clip: clip, frame: frame, reply: reply)
        } done: { log in
            editor.review?.log = log
            self.comment = ""
            self.reply = nil
        }
    }

    private func jump(_ thread: ReviewLog.Thread) {
        guard let board = editor.project.boards.first(where: { $0.id == thread.board }),
            board.clips.contains(where: { $0.id == thread.clip }),
            thread.layer.map({ id in board.layers.contains { $0.id == id } }) ?? true
        else { status = "This target is missing in the current revision."; return }
        editor.switchBoard(thread.board)
        editor.setMode(.animate)
        editor.setClip(thread.clip)
        editor.scrub(Double(thread.frame))
        if let layer = thread.layer { editor.select([layer]) }
        dismiss()
    }
}
#endif

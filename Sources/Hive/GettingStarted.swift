#if os(macOS)
import SwiftUI

struct GettingStarted: View {
    let preview: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                HiveMark().frame(width: 26, height: 26).accessibilityHidden(true)
                Text("Getting Started").font(.title.bold()).accessibilityAddTraits(.isHeader)
            }
            Divider()
            lesson("play.circle", "Try an interaction") {
                Text(
                    "Choose **Preview Pip** below to open the example. Press **Return** or click Pip to jump. Press **Escape** to return to editing."
                )
            }
            lesson("timeline.selection", "Animate a rectangle") {
                Text(
                    "Choose **File → New project**, then **Tools → Focus artboard**. Press **R**, then **Return** to add a rectangle."
                )
                Text(
                    "Press **2** for Animate. Click frame 30 on the timeline ruler and drag the rectangle. Hive adds keys at frames 0 and 30. Press **Space** to play or pause."
                )
            }
            lesson("square.and.arrow.up", "Save and share") {
                Text("Choose **File → Save** to keep an editable .hive project.")
                Text(
                    "For SwiftUI, choose **Export → Compact Hive project** and add the .hivepack to your app target."
                )
                Text(
                    "For the web, choose **Export → Interactive web page** to open locally or **JavaScript module** to embed in a site."
                )
            }
            Divider()
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Preview Pip", action: preview).keyboardShortcut(.defaultAction)
            }
        }
        .font(.body)
        .padding(24)
        .frame(width: 520)
        .background(UI.panel)
    }

    private func lesson<Content: View>(
        _ symbol: String, _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(UI.accent)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                content().fixedSize(horizontal: false, vertical: true)
            }
            .lineSpacing(2)
        }
    }
}
#endif

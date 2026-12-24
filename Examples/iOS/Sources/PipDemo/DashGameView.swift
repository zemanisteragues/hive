import SwiftUI
import WebKit

/// A trusted, bundled Hive web export. Gameplay remains in the page's JavaScript.
struct DashGameView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 0) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close game")
            .foregroundStyle(.white)
            GamePage(url: url)
        }
        .background(Color(red: 23 / 255, green: 18 / 255, blue: 41 / 255).ignoresSafeArea())
        .statusBarHidden()
    }
}

private struct GamePage: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        view.isOpaque = false
        view.loadFileURL(url, allowingReadAccessTo: url)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard ProcessInfo.processInfo.arguments.contains("--dash-smoke") else { return }
            Task {
                do {
                    webView.window?.windowScene?.requestGeometryUpdate(
                        .iOS(interfaceOrientations: .landscapeRight))
                    try await Task.sleep(for: .seconds(1))
                    let result = try await webView.evaluateJavaScript(SmokeTest.dash)
                    guard let result = result as? String else { throw SmokeTest.Failure("No game report") }
                    // Capture the landscape viewport after WebKit commits the results panel.
                    try await Task.sleep(for: .milliseconds(350))
                    let snapshot = try await webView.takeSnapshot(configuration: nil)
                    guard snapshot.size.width > snapshot.size.height, let png = snapshot.pngData() else {
                        throw SmokeTest.Failure("Missing landscape snapshot")
                    }
                    try png.write(to: URL.documentsDirectory.appending(path: "dash.png"), options: .atomic)
                    try SmokeTest.report(result, name: "dash.txt")
                } catch {
                    try? SmokeTest.report("FAIL \(error)", name: "dash.txt")
                }
            }
        }
    }
}

// Run from the project root with xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html
import AppKit
import WebKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Pip WebKit check failed. \(message)\n".utf8))
    exit(1)
}

@MainActor
final class PipCheck: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let destination = URL(fileURLWithPath: ".build/snapshots/Pip-WebKit.png")

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        super.init()
        view.navigationDelegate = self
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        fail(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                try await check()
                exit(0)
            } catch {
                let reason = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                fail(reason ?? error.localizedDescription)
            }
        }
    }

    func snapshot(write: Bool = false) async throws -> [UInt32] {
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        let image = try await view.takeSnapshot(configuration: config)
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let context = CGContext(
                data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let bytes = context.data?.assumingMemoryBound(to: UInt32.self)
        else { fail("Missing bitmap") }
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: 128, height: 128))
        let pixels = Array(UnsafeBufferPointer(start: bytes, count: 128 * 128))
        guard pixels.count(where: { $0 != pixels[0] }) > 1500 else { fail("The player rendered a blank frame") }
        if write {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            guard let data = NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]) else {
                fail("Could not encode snapshot")
            }
            try data.write(to: destination, options: .atomic)
        }
        return pixels
    }

    func check() async throws {
        _ = try await view.evaluateJavaScript(
            """
            hive.pause()
            hive.reset()
            if (!hive.paused || hive.state !== "Hello") throw new Error("Unexpected initial state")
            """)
        let start = try await snapshot()
        _ = try await view.evaluateJavaScript("hive.advance(0.85)")
        let wave = try await snapshot(write: true)
        let changed = zip(start, wave).count { $0.0 != $0.1 }
        guard changed > 150 else { fail("The greeting did not animate") }
        _ = try await view.evaluateJavaScript(
            """
            (() => {
              function expectState(name, seconds = 0) {
                hive.advance(seconds)
                if (hive.state !== name) throw new Error("Expected " + name + ", got " + hive.state)
              }
              hive.set("Hover", true)
              expectState("Listen")
              hive.fire("Jump")
              expectState("Hop")
              if (Number(document.getElementById("stage").firstElementChild.style.opacity) !== 1)
                throw new Error("Interrupted transition became transparent")
              expectState("Listen", 1.2)
              expectState("Listen", 0.3)
              hive.fire("Jump")
              expectState("Hop")
              expectState("Hop", 0.5)
              expectState("Listen", 0.61)
              hive.set("Hover", false)
              expectState("Hello")
              expectState("Hello", 0.3)
              const stage = document.getElementById("stage")
              if (stage.childElementCount !== 1) throw new Error("Crossfade left a stale clip")
              const data = JSON.parse(document.getElementById("hive-data").textContent)
              const root = stage.lastElementChild.shadowRoot
              const pip = root.querySelector('[data-hive-index="' + data.layers.indexOf("pip") + '"]')
              pip.dispatchEvent(new MouseEvent("click", { bubbles: true, composed: true }))
              expectState("Hop")
              expectState("Hello", 1.2)
            })()
            """)
        print("WebKit rendered Pip with \(changed) changed samples. Hover, jump, return and click passed.")
        print(destination.path)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let url = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Examples/Pip/Pip.html")
    guard FileManager.default.isReadableFile(atPath: url.path) else { fail("Cannot open \(url.path)") }
    let check = PipCheck()
    check.view.loadFileURL(url, allowingReadAccessTo: url)
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { fail("Timed out waiting for WebKit") }
    withExtendedLifetime(check) { app.run() }
}

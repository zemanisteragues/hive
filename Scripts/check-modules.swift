// Run from the repository root with xcrun swift Scripts/check-modules.swift
import AppKit
import Network
import WebKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Module check failed. \(message)\n".utf8))
    exit(1)
}

let page = """
    <!doctype html><meta charset="utf-8">
    <style>
      body { margin:0; display:flex }
      section { width:320px; height:320px; position:relative }
    </style>
    <section><span hidden>Keep me</span></section><section></section><section></section>
    <section style="height:180px"></section>
    <script>
      window.addEventListener("error", e => window.failure = e.message || "Module import failed")
    </script>
    <script type="module">
      import mountPip from "./Pip/Pip.js"
      import mountKite from "./Kite/Kite.js"
      import mountChase from "./Chase/Chase.js"

      const [one, two, three, four] = document.querySelectorAll("section")
      const original = one.firstElementChild
      const a = mountPip(one, { autoplay:false, label:"Pip A" })
      const b = mountPip(two, { autoplay:false, label:"Pip B" })
      const k = mountKite(three, { autoplay:false, label:"Kite" })
      const c = mountChase(four, { autoplay:false, label:"Midnight Sprint" })
      function check(condition, reason) { if (!condition) throw new Error(reason) }
      check([a,b,k,c].every(p => p.paused && p.time === 0), "Paused start failed")
      check(c.clips.includes("The chase"), "Missing chase clip")
      check(a.inputs.includes("Jump") && a.inputs.includes("Hover"), "Pip inputs missing")
      check(a.clips.includes("Hop") && k.clips.includes("Sea breeze"), "Clip lists missing")
      check(a.state === "Hello" && b.state === "Hello", "Wrong entry state")
      check(!("hive" in window), "The module created a global player")
      check(one.firstElementChild === original && one.childElementCount === 2, "Host content changed")
      check(one.querySelector('[aria-label="Pip A"]'), "Missing player label")

      window.advancePlayers = () => {
        a.advance(0.85)
        k.advance(0.5)
        c.advance(4.2)
        check(c.time === 4.2 && c.paused, "Chase scrub failed")
        check(b.time === 0 && a.time === 0.85 && k.time === 0.5, "Shared playback clock")
      }
      window.syncPlayers = () => b.advance(a.time)
      window.checkPlayers = () => {
        a.set("Hover", true)
        a.advance(0)
        check(a.state === "Listen" && b.state === "Hello", "Hover leaked between instances")
        a.fire("Jump")
        a.advance(0)
        check(a.state === "Hop" && b.state === "Hello", "Trigger leaked between instances")
        b.play()
        check(!b.paused && a.paused && k.paused, "Shared playback flag")
        b.pause()
        b.clip("Listen")
        check(b.paused && b.state === "Listen" && a.state === "Hop", "Clip isolation failed")
        b.reset()
        check(b.state === "Hello" && b.time === 0, "Reset failed")
        a.destroy()
        a.destroy()
        check(one.firstChild === original && one.childNodes.length === 1, "Destroy lost existing content")
        const next = mountPip(one)
        check(!next.paused && next.state === "Hello", "Default autoplay or remount failed")
        next.destroy()
        check(one.firstChild === original && one.childNodes.length === 1, "Remount lost existing content")
        b.advance(0.25)
        check(b.time === 0.25 && k.time === 0.5, "Destroy affected another instance")
        b.destroy()
        k.destroy()
        c.destroy()
        check([two,three,four].every(host => !host.childNodes.length), "Stale players remain")
      }
    </script>
    """

/// Serve the in-memory page and its modules on an ephemeral loopback port.
func serve(_ connection: NWConnection, files: [String: Data], received: Data = Data()) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, done, error in
        guard let data, error == nil else { connection.cancel(); return }
        let request = received + data
        if request.range(of: Data("\r\n\r\n".utf8)) == nil {
            if !done && request.count < 16384 {
                serve(connection, files: files, received: request)
            } else {
                connection.cancel()
            }
            return
        }
        let parts = String(decoding: request, as: UTF8.self).split(separator: " ", maxSplits: 2)
        let path = parts.count == 3 && parts[0] == "GET" ? String(parts[1]) : ""
        let body = files[path] ?? Data()
        let status = files[path] == nil ? "404 Not Found" : "200 OK"
        let type = path.hasSuffix(".js") ? "text/javascript" : "text/html"
        let header =
            "HTTP/1.1 \(status)\r\nContent-Type: \(type); charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(
            content: Data(header.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }
}

@MainActor
final class ModuleCheck: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let server: NWListener

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 320), configuration: config)
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        do { server = try NWListener(using: options) } catch { fail(error.localizedDescription) }
        super.init()
        view.navigationDelegate = self
    }

    func start(_ files: [String: Data]) {
        server.newConnectionHandler = { connection in
            connection.start(queue: .main)
            serve(connection, files: files)
        }
        server.stateUpdateHandler = { state in
            if case let .failed(error) = state { fail(error.localizedDescription) }
            if case .ready = state {
                Task { @MainActor in
                    guard let port = self.server.port, let url = URL(string: "http://127.0.0.1:\(port)/") else {
                        fail("Missing loopback URL")
                    }
                    self.view.load(URLRequest(url: url))
                }
            }
        }
        server.start(queue: .main)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        fail(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                if let failure = try await webView.evaluateJavaScript("window.failure") as? String {
                    fail(failure)
                }
                let start = try await snapshot()
                _ = try await webView.evaluateJavaScript("advancePlayers()")
                let next = try await snapshot()
                let changes = zip(start, next).map { pair in zip(pair.0, pair.1).count { $0.0 != $0.1 } }
                guard changes[0] > 100, changes[1] == 0, changes[2] > 100, changes[3] > 100 else {
                    fail("Unexpected changes \(changes) in the two Pip views, Kite and Chase")
                }
                _ = try await webView.evaluateJavaScript("syncPlayers()")
                let synced = try await snapshot()
                let moved = zip(next[1], synced[1]).count { $0.0 != $0.1 }
                var error = 0
                for (a, b) in zip(synced[0], synced[1]) {
                    for bit in [0, 8, 16] {
                        error += abs(Int((a >> bit) & 255) - Int((b >> bit) & 255))
                    }
                }
                let mean = Double(error) / Double(synced[0].count * 3)
                guard moved > 100, mean < 3 else {
                    fail("Second Pip moved \(moved) pixels with RGB error \(mean)")
                }
                print("Second Pip moved \(moved) pixels with RGB error \(mean)")
                _ = try await webView.evaluateJavaScript("checkPlayers()")
                server.cancel()
                print(
                    "ES modules passed in WebKit. Changed pixel samples in Pip A, Pip B, Kite and Chase were \(changes)."
                )
                exit(0)
            } catch {
                fail(
                    (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                        ?? error.localizedDescription)
            }
        }
    }

    func snapshot() async throws -> [[UInt32]] {
        let settings = WKSnapshotConfiguration()
        settings.afterScreenUpdates = true
        let image = try await view.takeSnapshot(configuration: settings)
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let context = CGContext(
                data: nil, width: 384, height: 96, bitsPerComponent: 8, bytesPerRow: 1536,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let bytes = context.data?.assumingMemoryBound(to: UInt32.self)
        else { fail("Missing bitmap") }
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: 384, height: 96))
        var views = [[UInt32]](repeating: [], count: 4)
        for i in 0..<(384 * 96) { views[(i % 384) / 96].append(bytes[i]) }
        for view in views where Set(view).count < 24 { fail("A player was blank") }
        return views
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Examples")
    var files = ["/": Data(page.utf8)]
    for name in ["Pip", "Kite", "Chase"] {
        let path = "\(name)/\(name).js"
        do { files["/" + path] = try Data(contentsOf: folder.appending(path: path)) } catch {
            fail("Could not load \(path). \(error.localizedDescription)")
        }
    }
    let check = ModuleCheck()
    check.start(files)
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { fail("Timed out waiting for WebKit") }
    withExtendedLifetime(check) { app.run() }
}

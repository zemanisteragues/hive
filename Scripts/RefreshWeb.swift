// Called by refresh-web.sh. Rebuild players from the actual distributed packs,
// keeping the gallery's transparent Pip separate from the standalone example.
import Foundation

@testable import Hive

private struct RefreshError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private func board(_ path: String) throws -> Artboard {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    return try ProjectArchive.decode(data).boards[0]
}

private func exportPlayers() throws -> [String: Data] {
    var files: [String: Data] = [:]
    for name in ["Pip", "Kite", "Chase", "Wind", "Dash"] {
        let path = "Examples/\(name)/\(name)"
        let art = try board(path + ".hivepack")
        let module = try WebExport.data(art, clip: art.clips[0], format: .module)
        files[path + ".js"] = module
        if name == "Chase" { files["web/players/Chase.js"] = module }
        if name == "Wind" {
            let source = String(decoding: module, as: UTF8.self)
            let template = try String(contentsOfFile: "Scripts/WindControls.html", encoding: .utf8)
            guard !source.localizedCaseInsensitiveContains("</script"), template.contains("/* HIVE_MODULE */")
            else {
                throw RefreshError("Cannot embed the Wind module.")
            }
            files[path + ".html"] = Data(template.replacingOccurrences(of: "/* HIVE_MODULE */", with: source).utf8)
        } else if name != "Kite" {
            files[path + ".html"] = try WebExport.data(art, clip: art.clips[0])
        }
    }

    let runtime = try WebExport.sharedRuntime()
    for (input, output) in [("Examples/Piplo/art", "Examples/Piplo/src/hive"), ("web/samples", "web/players")] {
        files[output + "/runtime.js"] = runtime
        for pack in try FileManager.default.contentsOfDirectory(atPath: input) where pack.hasSuffix(".hivepack") {
            let art = try board(input + "/" + pack)
            let name = String(pack.dropLast(".hivepack".count))
            files[output + "/" + name + ".js"] = try WebExport.data(art, clip: art.clips[0], format: .sharedModule)
        }
    }
    // Keep the existing metadata order and formatting.
    for (path, key) in [
        ("Examples/Piplo/src/hive/assets.json", "runtime"), ("web/samples/measurements.json", "runtimeBytes"),
    ] {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        let prefix = "\"\(key)\": "
        guard let range = text.range(of: prefix + "[0-9]+", options: .regularExpression) else {
            throw RefreshError("Missing \(key) in \(path)")
        }
        files[path] = Data(text.replacingCharacters(in: range, with: prefix + String(runtime.count)).utf8)
    }
    return files
}

do {
    let files = try exportPlayers()
    let write = CommandLine.arguments.dropFirst().first == "--write"
    var stale = false
    for path in files.keys.sorted() {
        let url = URL(fileURLWithPath: path)
        guard let data = files[path], (try? Data(contentsOf: url)) != data else { continue }
        if write {
            try data.write(to: url, options: .atomic)
            print("Updated \(path) (\(data.count) bytes)")
        } else {
            print("Out of date: \(path)")
            stale = true
        }
    }
    if stale { throw RefreshError("Run Scripts/refresh-web.sh --write and review the updated files.") }
    print("Verified \(files.count) web assets.")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}

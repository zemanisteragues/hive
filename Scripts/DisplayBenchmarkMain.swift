import AppKit

@main
struct DisplayBenchmarkMain {
    @MainActor static func main() async {
        do {
            try await measure()
        } catch {
            FileHandle.standardError.write(Data("Display benchmark failed. \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    @MainActor private static func measure() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        var reports: [DisplayBenchmark.Report] = []
        for (name, width, height) in [("Pip", 640, 640), ("Chase", 960, 540)] {
            let url = URL(fileURLWithPath: "Examples/\(name)/\(name).hivepack")
            let benchmark = try DisplayBenchmark(
                scene: name, project: Data(contentsOf: url), width: width, height: height)
            reports.append(try await benchmark.run())
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(reports), as: UTF8.self))
        if !reports.allSatisfy(\.passed) { exit(EXIT_FAILURE) }
    }
}

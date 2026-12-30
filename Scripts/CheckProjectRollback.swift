import Foundation

@testable import Hive

// Compile this file twice, once against each version of the model and codec.
// Never write to the project directory, including when testing an older reader.
@main
struct ProjectRollback {
    enum Failure: Error { case unexpectedModel(String), acceptedUnsupportedScript, invalidInvocation }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 4 else { throw Failure.invalidInvocation }
        let folder = URL(fileURLWithPath: args[2], isDirectory: true)
        let mode = args[1]
        let prefix = "Rollback check · "
        let incompatible = folder.appending(path: "spring.hivepack")
        for (index, path) in args.dropFirst(3).enumerated() {
            let original = try ProjectArchive.decode(Data(contentsOf: URL(fileURLWithPath: path)))
            for ext in ["hive", "hivepack"] {
                let input = folder.appending(path: "current-\(index).\(ext)")
                let output = folder.appending(path: "previous-\(index).\(ext)")
                func write(_ project: Project, to url: URL) throws {
                    let data = try ext == "hive" ? JSONEncoder().encode(project) : ProjectArchive.encode(project)
                    try data.write(to: url, options: .atomic)
                }
                switch mode {
                case "stage":
                    try write(original, to: input)
                case "edit":
                    var loaded = try ProjectArchive.decode(Data(contentsOf: input))
                    guard loaded == original else { throw Failure.unexpectedModel(path) }
                    loaded.name = prefix + loaded.name
                    try write(loaded, to: output)
                case "verify":
                    var expected = original
                    expected.name = prefix + expected.name
                    guard try ProjectArchive.decode(Data(contentsOf: output)) == expected,
                        try ProjectArchive.decode(Data(contentsOf: input)) == original
                    else {
                        throw Failure.unexpectedModel(path)
                    }
                default: throw Failure.invalidInvocation
                }
            }
        }
        if mode == "stage" {
            var layer = Layer(name: "New motion", type: .rect)
            layer.script = "x = spring(time, 2, 0.8)"
            let project = Project(boards: [Artboard(layers: [layer])])
            try ProjectArchive.encode(project).write(to: incompatible, options: .atomic)
        }
        let bytes = try Data(contentsOf: incompatible)
        if mode == "edit" {
            if (try? ProjectArchive.decode(bytes)) != nil { throw Failure.acceptedUnsupportedScript }
        } else {
            let project = try ProjectArchive.decode(bytes)
            guard project.boards.first?.layers.first?.script == "x = spring(time, 2, 0.8)" else {
                throw Failure.unexpectedModel("spring")
            }
        }
        print("PASS \(mode) on \(args.count - 3) projects in both formats plus the spring compatibility check.")
    }
}

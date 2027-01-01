import Hive
import SwiftUI

let arguments = Array(CommandLine.arguments.dropFirst())
if let command = arguments.first, HiveCommandLine.commands.contains(command) {
    exit(HiveCommandLine.run(arguments))
} else if arguments.elementsEqual(["--check-installation"]) {
    do {
        try HiveInstallationCheck.run()
    } catch {
        FileHandle.standardError.write(
            Data("Hive installation check failed. \(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
} else {
    HiveApp.main()
}

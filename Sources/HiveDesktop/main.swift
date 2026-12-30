import Hive
import SwiftUI

if CommandLine.arguments.dropFirst().elementsEqual(["--check-installation"]) {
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

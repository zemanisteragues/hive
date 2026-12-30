# HiveKit starter for Mac

From the repository root, run `./hive demo`. A window should show Pip and the current state. Press **Jump**, choose **½×**, and jump again. Pause, then press **Play**. With Reduce Motion enabled the example starts paused. The buttons work without pointing at the artwork.

Run `./hive check` for the public API check without opening a window. To work from this folder directly, run `swift run HiveStarter` or `swift run HiveStarter --check`.

## Bring the view into your app

1. Add the repository root as a local Swift package. Link **HiveKit** and write `import Hive`.
2. Copy `Sources/HiveStarter/Pip.hivepack` into the **app** target. Check that Copy Bundle Resources lists the file once.
3. Copy [StarterView.swift](Sources/HiveStarter/StarterView.swift). Change `bundle: .module` to `bundle: .main` when your app owns the file. Show `StarterView()` from your existing SwiftUI view. Leave [main.swift](Sources/HiveStarter/main.swift) here. It starts the demo and runs command-line checks.
4. Replace Pip with your own file. From the checkout, run `./hive inspect "/path/to/Your File.hivepack"` and update the name, inputs, labels and accessible controls. Keep your master project outside this sample. Regenerating Pip updates the sample resource.

This package resolves Hive at `../..`. If you move the package, change the dependency path in [Package.swift](Package.swift) to point to the checkout. SwiftPM copies the bundled resource at build time. A file sitting beside the executable is insufficient.

[First project](../../Docs/GettingStarted.md) · [SwiftUI and iOS](../../Docs/iOS.md) · [Playback recipes](../../Docs/Playback.md) · [Troubleshooting](../../Docs/Troubleshooting.md)

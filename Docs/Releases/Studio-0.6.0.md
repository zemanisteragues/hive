# Hive Studio 0.6.0 preview

[Open the current browser editor](https://hive.vimanyusharma.com/studio) or extract the Windows x64 ZIP and launch `HiveStudio.exe`. This is an unsigned test build for Windows 11 x64 with .NET Framework 4.8+ and WebView2 Evergreen.

- Create, switch, duplicate and rename artboards and timelines. Save the whole project and export the active scene.
- Edit cubic Bézier handles or enter precise values. Bake a damped spring into ordinary keyframes for compatibility with the native Mac player.
- Import PNG, JPEG, WebP or static SVG via the Hive menu or drag and drop. Studio embeds a PNG copy in the project. Keep original vector files for editing.
- Measure cold launch, process CPU and memory, and changes to animated SVG transforms using the [Windows measurement guide](../../Windows/PhysicalQA.md). This does not measure presented FPS.

Earlier Studio previews cannot open multi-board, multi-timeline or image projects. Keep a separate original when testing. Hardware performance, ARM64 runtime and trusted installation remain unverified.

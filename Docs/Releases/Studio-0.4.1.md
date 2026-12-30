# Hive Studio 0.4.1 preview

[Open the editor](https://hive.vimanyusharma.com/studio) or extract the entire Windows x64 ZIP and launch `HiveStudio.exe`. The web link always opens the current Studio version. This release's attached ZIP preserves 0.4.1.

- Windows waits for the exact saved revision before clearing the unsaved warning. Ctrl+S reuses the destination after the first save during that session. Ctrl+Shift+S opens Save As.
- Windows stages project writes next to the destination. Hive checks for changes by another writer and keeps the previous revision at `project.hive.bak`. If a drive cannot replace files safely, save a copy on a local disk.
- On Windows and web, choose **Hive → Recover versions** to open recent local snapshots. A web download cannot confirm a completed disk write, so Studio still asks before replacing an edited scene.

This is an unsigned Windows 11 x64 test build. Requires .NET Framework 4.8 or later and WebView2 Evergreen. Keep system protections enabled. The automated Windows check uses a temporary destination. Interactive dialogs, physical PCs, OneDrive and network shares still need validation. Use copies of existing projects. Mac 0.4.0 is unchanged.

# Hive Studio 1.0.0 preview

[Open the current web editor](https://hive.vimanyusharma.com/studio) or use the attached Windows x64 ZIP. **This is an unsigned test release.** On Windows 11 with .NET Framework 4.8 or later and WebView2 Evergreen, extract the entire archive to a new folder and launch `HiveStudio.exe`. The editor files are included for offline use. Keep Windows protections enabled. If Windows blocks launch, use the browser editor.

## What changed since 0.8.0

- Press **?** for an expanded offline guide to editing, animation and recovery.
- The release workflow now requires an interactive Windows test of the native file dialogs, including cancellation, unsaved changes, overwriting, backup contents and reopening.
- Two independent processes race to save the same project. The check requires one winner and a backup of the preceding revision.
- The portable rollback rehearsal exercises 0.8.0, the new ZIP and 0.8.0 again in isolated profiles. Each run checks playback, editing, saving, reopening and export.

## Try a project

Open the example, press **Play**, pause and move a shape with Auto-key enabled. Save to a new `.hive` file, reopen it and export an animated SVG. See the [Studio guide](https://github.com/zemanisteragues/hive/blob/studio-v1.0.0-preview/Docs/Studio.md) for artboards, timelines, easing, interactions, mesh animation and video.

Keep original files and save separate copies when switching versions. Earlier editors can reject newer project features. To roll back, close Studio and extract the [0.8.0 archive](https://github.com/zemanisteragues/hive/releases/tag/studio-v0.8.0-preview) into another folder. Open a compatible project copy. Rolling back the app does not convert a project.

## Hosted measurements

In [one hosted Windows x64 run](https://github.com/zemanisteragues/hive/actions/runs/52748158326) the editor reported ready after 2.26 seconds, above the proposed 2.00 second target. Idle CPU averaged 0.31% of the VM. Sampled SVG transforms changed at 59.98 Hz with 24 layers and 42.57 Hz with 240 layers. The heavy scene had a 26.6 ms p95 update interval and private memory grew by 16.85 MiB over 15 seconds.

These measurements are informational. The probe samples an SVG property each animation callback. It cannot establish displayed FPS, energy efficiency or long-term memory use. Repeat on physical hardware before drawing conclusions about device performance.

## Preview limits

- Imported SVG artwork is flattened to an embedded PNG. Keep the vector original. Reattach local audio after reopening. MP4 and WebM encoding depend on available codecs.
- Use the Mac editor for advanced scripts, constraints and unsupported rigs. The Mac release remains 0.4.0.
- Windows automation runs on hosted x64 virtual machines. [Physical Windows 11 testing](https://github.com/zemanisteragues/hive/blob/studio-v1.0.0-preview/Windows/PhysicalQA.md), Narrator, pen input, shared storage and ARM64 execution remain open. The ZIP has no automatic updater. A trusted installer and Store distribution require [publisher signing and additional checks](https://github.com/zemanisteragues/hive/blob/studio-v1.0.0-preview/Windows/Distribution.md).

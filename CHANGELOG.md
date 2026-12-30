# Hive release notes

## 0.4.0 · Build 4 · Web and source · 30 December 2026

The [web and source release](Docs/Releases/0.4.0.md) includes the web starter and benchmark data. The editor targets Apple silicon Macs running macOS 14 or later. The SwiftUI player also supports iOS 17 or later. The public Mac preview remains at 0.3.0. The 0.4.0 Mac application still needs Developer ID signing, notarization and final archive verification.

### Editor

- Open **Help → Getting Started** to preview Pip, then follow [Your first project](Docs/GettingStarted.md) to animate a shape. The editor prompts you about unsaved work before switching projects.
- Press Shift–Command–F to focus the artboard. [Keyboard controls](Docs/Accessibility.md) support adding shapes, selecting layers, setting position keys and activating preview controls.
- Choose **MP4 video with audio** to add a local WAV, AIFF, MP3 or M4A file. The recording begins at frame zero and is trimmed to the movie’s duration. It applies only to that export.
- Use [`spring(seconds, hz, damping)`](Docs/Scripting.md) to animate a layer property with a damped spring.

### For developers

- Run `./hive doctor` to check prerequisites and `./hive check` to verify a standalone SwiftUI client. Run `./hive inspect Examples/Pip/Pip.hivepack` to see artboards, timelines, inputs and example Swift calls.
- Load an app resource with `try HivePlayer(resource: "Pip")`. Control playback speed, drive a view from your own clock or seek to a specific time on a standalone timeline. Interactive state machines continue to use inputs and triggers. See the [playback examples](Docs/Playback.md).
- Try the [SwiftUI starter](Examples/Starter/README.md) with `./hive demo` or the [web starter](Examples/Web/README.md) with `./hive web`. The [offline handbook](Docs/Handbook.html) includes searchable integration recipes and [troubleshooting](Docs/Troubleshooting.md).

### Reliability and compatibility

- Each editing session keeps a separate recovery draft. Choose **File → Open recovery draft…** after an interruption. If the saved file changed elsewhere, use **Save As** to preserve local edits.
- Keyframe retiming handles half-frame ties consistently. If two keys land on the same frame while shortening a timeline, the later key wins. Looping clips now wrap consistently at the end of a cycle.
- Shared reviews distinguish a busy folder from a content conflict. Conflicting edits to runner rules and course order require manual resolution.
- Re-export existing web players to pick up playback fixes for transitions and reduced motion. Keep a backup when opening projects with an earlier editor. The 0.3.0 preview predates `spring()` and cannot evaluate scripts that use it.

### Website

- Try [the new benchmarks](https://hive.vimanyusharma.com/benchmarks) and the [earlier multi-engine comparison](https://hive.vimanyusharma.com/benchmarks/expanded). Both include downloadable measurements and a description of the methods.
- Repeated interactive characters can now switch to Canvas together. The [synchronized grid](Docs/Web.md#draw-a-synchronized-grid) repeats one timeline across one surface. Pip Patrol uses lower idle updates while keeping its active target at 60 Hz.
- Each animation guide and blog article has its own page and social preview. Existing bookmarks still open the corresponding guide or article. The homepage includes sample downloads and file comparisons without JavaScript. See [website maintenance and verification](Docs/Website.md).

### Local verification

From a clean checkout in a logged-in Mac session, run `Scripts/package-app.sh --candidate`. It builds in a new directory, checks the ZIP and launches the extracted app twice in a temporary home. The resulting `dist/candidate-<version>-<build>-<revision>/` contains the local ZIP, its SHA-256 checksum, the source revision and private debugging symbols. Keep this directory local. Follow the [distribution checklist](Docs/Operations.md#prepare-a-release) for a public build.

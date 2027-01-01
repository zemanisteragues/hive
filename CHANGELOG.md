# Hive release notes

## 1.0.0 · Build 5 · Mac preview, web and source · 1 January 2027

The [1.0.0 release](Docs/Releases/1.0.0.md) includes the Mac editor preview, command-line tools for scripted projects and a faster web player. The [Mac download](https://hive.vimanyusharma.com/#download) is a locally signed, unnotarized test build for Apple silicon Macs running macOS 14 or later. macOS may block it. The project format is unchanged, so 0.4.0 projects open as they are.

### Editor

- Hive for Mac returns to the project file that was open when you last quit. Choose **File → Open Recent** for the ten projects last opened or saved. A new or example project leaves nothing to reopen.
- Hive Studio lists up to eight **recent projects** in the Hive menu and keeps the latest state of each on the device. Its error messages name the layer, timeline and track that failed.
- Studio's timeline moves its playhead without restyling every row. At 240 layers the editor page spent about 63% less main-thread time per playback update in paired runs on an Apple M1.

### For developers

- Run `./hive lint My.hive` to check a project. Errors name the artboard, timeline, layer and frame. Warnings cover tracks that never change and layers that can never be seen. `--strict` fails on warnings.
- Run `./hive render My.hive` to write a contact sheet, a single frame or a folder of frames as PNG. It uses the Mac renderer and opens no window.
- Build a project from a short Node script with [`lib/scene.mjs`](lib/scene.mjs). `./hive spec` prints the format on one page. See [scripted animations](Docs/Agents.md), [`llms.txt`](llms.txt) and the [agent skill](skills/hive/SKILL.md).

### Web player

- The Canvas player composes each shape's transform itself and no longer saves and restores canvas state for every group. Automatic playback stops drawing while a player or grid is outside the viewport and keeps its clock running.
- In paired runs against 0.4.0 in headless Chrome on an Apple M1, 100 independently timed players used about 28% less CPU time and players scrolled off screen about 73% less. One visible player, 100 synchronized players and a 1,000-player crowd were level or within a few percent. See the [results and raw data](https://hive.vimanyusharma.com/benchmarks#update).
- Re-export existing modules, or deploy the new shared `runtime.js` with its matching asset modules, to pick up these changes.

### Website

- The homepage adds a summary of features, three steps, code examples for the web, SwiftUI and scripts, and answers to common questions. Its headline numbers are generated from the published files.
- The benchmarks page adds the update results, a comparison with Rive in Chrome and a table of paired changes across repeated runs.

### Compatibility and verification

- Hive Studio for Windows remains version 1.0.1. Its download predates the Studio changes above, which are live in the browser editor.
- The Mac preview was packaged with `Scripts/package-app.sh --candidate` from a clean checkout. That step launches the extracted app twice in a temporary home and checks save, reopen and export.

## 0.4.0 · Build 4 · Mac preview, web and source · 30 December 2026

The [0.4.0 release](Docs/Releases/0.4.0.md) includes the Mac editor preview, web starter and benchmark data. The [Mac download](https://hive.vimanyusharma.com/#download) is a locally signed, unnotarized test build for Apple silicon Macs running macOS 14 or later. macOS may block it. The SwiftUI player also supports iOS 17 or later.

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

# Hive architecture

One editable project feeds two playback paths. Native apps load the project and solve each pose in Swift. A web export converts an artboard into browser artwork and a controller ahead of time. This distinction explains why changing an input can reflow a layout in SwiftUI while the same input on the web may only move a rendered shape.

Use [Runtime flows](RuntimeFlows.md) to trace an edit, frame, publication or browser interaction. The [data dictionary](DataDictionary.md) describes the stored values. The [entity relationships](EntityRelationships.md) show how identifiers connect them.

## Components and ownership

```mermaid
flowchart TD
    Desktop["HiveDesktop · macOS"] --> Editor["SwiftUI workspace and Editor"]
    Files[".hive or .hivepack"] --> Archive["ProjectArchive and validation"]
    Archive --> Model["Project and artboards"]
    Editor <-->|edits| Model
    Editor <-->|checkouts and publications| Review["ReviewStore · shared folder"]
    Model --> Player["HivePlayer · macOS and iOS"]
    Editor --> Pose["PoseSampler and MachineRuntime"]
    Player --> Pose
    Pose --> Engine["AnimationEngine"]
    Engine -->|key buffers| Native["HiveEngine · C++20"]
    Native -->|values| Engine
    Pose --> Scene["Scene · layout, constraints, mesh"]
    Scene --> Draw["Core Graphics Renderer"]
    Draw --> Stage["AppKit stage or SwiftUI HiveView"]
    Model --> Export["macOS exporters"]
    Export --> Media["SVG, raster, video and Rive files"]
    Export --> Web["Interactive page or ES module"]
    Web --> Browser["Animation player or game runner"]
```

[Package.swift](../Package.swift) defines a Swift 6.2 package. It targets macOS 14 and iOS 17 or later. The executable product is **Hive**. Consumers link the library product **HiveKit** and write `import Hive`. Several editor and export sources in that module compile only on macOS.

| Boundary | Owns | Main entry points |
| --- | --- | --- |
| Desktop shell | Single window, commands and application lifecycle | [main.swift](../Sources/HiveDesktop/main.swift) calls `HiveApp.main()`. [HiveApp](../Sources/Hive/HiveApp.swift) holds one editor in SwiftUI state and installs its commands. |
| Authoring | Current project, selection, playhead, open file, history and review session | [Workspace](../Sources/Hive/Workspace.swift), [Editor](../Sources/Hive/Editor.swift), [Stage](../Sources/Hive/Stage.swift) |
| Shared domain | Value types for artboards, layers and clips, graph rules and document invariants | [Model](../Sources/Hive/Model.swift), [MachineRuntime](../Sources/Hive/MachineRuntime.swift), [ProjectValidation](../Sources/Hive/ProjectValidation.swift) |
| Native playback | Per-player clock and inputs, compiled clips, solved geometry, hit testing and painting | [HivePlayer and HiveView](../Sources/Hive/HivePlayer.swift), [AnimationEngine](../Sources/Hive/AnimationEngine.swift), [Geometry](../Sources/Hive/Geometry.swift), [Renderer](../Sources/Hive/Renderer.swift) |
| Native numeric kernel | One scalar sample per track per invocation | [C header](../Sources/HiveEngine/include/HiveEngine.h), [C++ implementation](../Sources/HiveEngine/Engine.cpp) |
| Web delivery | Serialized artwork, graph payload, host controls, rendering and optional game loop | [WebExport](../Sources/Hive/WebExport.swift), [player.js](../Sources/Hive/Web/player.js), [crowd.js](../Sources/Hive/Web/crowd.js), [runner.js](../Sources/Hive/Web/runner.js) |

## Editor and project storage

`Editor` is observable and main-actor isolated. Its `project` is the authored value. Selection, zoom, playback and undo history belong to the editing session. [Stage](../Sources/Hive/Stage.swift) bridges SwiftUI to an AppKit `StageCanvas`. The bridge reads display options in SwiftUI’s observation scope so selection or zoom changes can invalidate the canvas even when the project is unchanged.

[LayerEditing](../Sources/Hive/LayerEditing.swift), [TimelineEditing](../Sources/Hive/TimelineEditing.swift) and the [machine inspector](../Sources/Hive/MachineInspector.swift) modify the project through editor transactions. Keep layer IDs stable across reordering. The parent ID determines ancestry and array order determines sibling painting order. Rebuilding the scene index and resetting the sampler after an edit keeps compiled track offsets aligned with the new layers.

| Storage | Reader and writer | Lifetime and failure behavior |
| --- | --- | --- |
| Editable `.hive` | [DocumentStore](../Sources/Hive/DocumentStore.swift) validates and atomically saves up to 256 MiB of sorted-key JSON. | Hive coordinates the revision check and write with other cooperating applications. When file contents have changed or disappeared, Save leaves local edits intact so the user can save a separate copy. |
| Compact `.hivepack` | [ProjectArchive](../Sources/Hive/ProjectArchive.swift) wraps project JSON in a versioned zlib stream. | The decoder checks the header, decoded length, complete stream and project invariants. A pack can be up to 257 MiB on disk and must decode to at most 256 MiB of JSON. The editor opens a pack as a copy. |
| Recovery draft | [Editor.scheduleRecovery](../Sources/Hive/Editor.swift) cancels pending work and waits 650 ms after the last edit. [RecoveryStore](../Sources/Hive/DocumentStore.swift) serializes atomic writes and removal for this editor. | Each editing session has a separate `Draft-<name>-<UUID>.hive` under `~/Library/Application Support/Hive/`. Opening a draft creates an unsaved copy. Save and Discard retire only the current session’s own draft. |
| Shared review | [ReviewStore](../Sources/Hive/ReviewStore.swift) stores `Hive Review/Review.json` and one complete pack per revision. | [ReviewPanel](../Sources/Hive/ReviewPanel.swift) keeps the checkout base in the editor session. Publishing and saving a local file are independent actions. |

`Project.validate()` checks format version, required boards and timelines, IDs, parent depth, references, numeric and paint limits, script syntax, layout, meshes, constraints, game rules and graph validity. Decoding completes these checks before a player or editor indexes the project. The editor also applies targeted checks while editing. A new field may need changes in validation, copying, ID remapping, review merging and exporters as well as in its Codable type.

[Project review](Review.md) uses a shared filesystem with working advisory locks. Display names identify contributions in the UI. Filesystem permissions govern access to every revision and embedded asset. The panel refreshes the log while open. Users explicitly publish, open or restore a project. There is no hosted service or live cursor protocol.

## Native playback and geometry

The [public player](../Sources/Hive/HivePlayer.swift) accepts `HivePlayer(data:artboard:animation:)`. Supplying only data selects the first board and its machine, falling back to the first clip if the machine has no states. A named animation selects a standalone clip. Missing names throw `unknownArtboard` or `unknownAnimation`. Archive and validation errors also propagate.

Call the player on the main actor. Read `size`, `inputs` and `stateName` to inspect it. Use `set(_:to:)` for numeric or Boolean values and `fire(_:)` for triggers. Both return whether the player accepted the write. An accepted trigger can still fail a transition guard. Set `paused` to suspend the clock or call `reset()` to start over.

Keep one player per independently controlled view. `HiveView(player:preferredFramesPerSecond:)` fits the board inside the available area, maps gestures back to board coordinates and paints through a SwiftUI Canvas. The [iOS sample](../Examples/iOS/Sources/PipDemo/PipDemo.swift) uses the same native player. Its [game view](../Examples/iOS/Sources/PipDemo/DashGameView.swift) loads a separate HTML game in WebKit. See [iOS integration](iOS.md) for the bundle setup.

The editor and embedded player share [DisplayClock](../Sources/Hive/DisplayClock.swift). Each active view attaches its own `CADisplayLink` on the main run loop. The default request is 120 Hz. A host can pass `HiveView(player: player, preferredFramesPerSecond: 60)` for a lower target. Requests are clamped to 10–120 Hz. The [sample iOS host](../Examples/iOS/Info.plist) enables `CADisableMinimumFrameDurationOnPhone`. Actual callback cadence depends on the system and display. The [frame sequence](RuntimeFlows.md#2-from-input-to-native-pixels) shows how callbacks drive sampling.

| Stage | Responsibility and limits |
| --- | --- |
| Sample | [PoseSampler](../Sources/Hive/AnimationEngine.swift) caches one compiled engine per clip ID for one board revision. Swift sorts keys and owns the `HiveKey`, `HiveRange`, output and target arrays. `hive_sample` borrows buffers for a synchronous call. C++ searches each range, clamps at the endpoints and evaluates linear, hold or cubic easing. Its inner loop requires no heap allocation. |
| Apply motion | [MotionScript](../Sources/Hive/MotionScript.swift) executes bounded numeric assignments against the sampled pose. Variables last one evaluation. Nonfinite intermediate results cancel that layer’s script for the frame. [MachineRuntime](../Sources/Hive/MachineRuntime.swift) supplies state, blend timing and input bindings. See [scripting](Scripting.md). |
| Arrange | [LayoutSolver](../Sources/Hive/LayoutSolver.swift) computes positions and sizes using the board dimensions. [Layout](Layout.md) covers rows, columns, uniform grids, stacks and anchored children. Fixed sizes can overflow. |
| Constrain | [ConstraintSolver](../Sources/Hive/Constraints.swift) resolves follow, rotation, aim and two-bone IK dependencies. Its plan rejects invalid targets, conflicting ownership and cycles. |
| Deform | [MeshSolver](../Sources/Hive/Mesh.swift) uses rest transforms and vertex weights to skin the solved pose. The [mesh format](Mesh.md) supports grids up to 8 by 8 cells and 16 bone influences per mesh. Runtime vertices stay out of the saved model. |
| Draw and interact | [Scene](../Sources/Hive/Geometry.swift) indexes layers and children. It tests hits in reverse sibling order. [Renderer](../Sources/Hive/Renderer.swift) draws forward with Core Graphics, Core Text and ImageIO, caching paths, colors, images and reusable mesh outlines. Vector curves are approximated when warped. Raster cells draw as textured triangles. |

## Export boundaries

[Editor.export](../Sources/Hive/Documents.swift) captures value snapshots after the user chooses a destination. Conversion runs in detached work. UI notifications, conversion decisions and errors return to the main actor. Choose the output according to which state must survive.

| Source | Destination and implementation | What survives |
| --- | --- | --- |
| Entire project | `.hivepack` via [ProjectArchive](../Sources/Hive/ProjectArchive.swift) | All editable boards, artwork, timelines and rules. |
| Evaluated scene | PNG via [RasterExport](../Sources/Hive/RasterExport.swift) and SVG via [SVGExporter](../Sources/Hive/SVGExporter.swift) | The current pose. The editor bakes mesh offsets and clears solved rules on its copy to avoid applying them twice. |
| Selected clip | GIF via [RasterExport](../Sources/Hive/RasterExport.swift), MP4 via [VideoExport](../Sources/Hive/VideoExport.swift), animated SVG via [SVGExporter](../Sources/Hive/SVGExporter.swift) | A timeline. GIF sampling is capped at 25 fps. MP4 uses H.264. [Optional audio](../Sources/Hive/MovieAudio.swift) is streamed as AAC during export and stays outside the project. SVG bakes driven tracks into bounded samples. [MeshSVG](../Sources/Hive/MeshSVG.swift) limits path data. Raster meshes retain the opening warp. |
| Interactive artboard | HTML or ES module via [WebExport](../Sources/Hive/WebExport.swift) | Each clip becomes an SVG timeline with metadata. The graph, layer IDs and selected clip travel with it. [LiveRig](../Sources/Hive/LiveRig.swift) can convert eligible input-driven root rotations to live bindings. |
| Runner artboard | [GameExport](../Sources/Hive/GameExport.swift), [runner.js](../Sources/Hive/Web/runner.js) and [runner.css](../Sources/Hive/Web/runner.css) | The game template, courses, motions and controls. Export requires the expected board dimensions, groups and clips. [GamePanel](../Sources/Hive/GamePanel.swift) previews the same runner in WebKit. |
| Supported Rive content | [RivBinary](../Sources/Hive/RivBinary.swift), [RivImport](../Sources/Hive/RivImport.swift), [RivExport](../Sources/Hive/RivExport.swift) and [RivMachine](../Sources/Hive/RivMachine.swift) | Experimental v7 runtime interchange. Conversion may reject files or drop features with warnings. Keep the original and a Hive master. See [interchange limits](Riv.md). |

The editor also imports artwork through [SVGImporter](../Sources/Hive/SVGImporter.swift) and [Documents](../Sources/Hive/Documents.swift). Artwork becomes layers on the current board. Opening a supported `.riv` creates a separate editable project.

## Browser delivery and Piplo

The web sources under [Sources/Hive/Web](../Sources/Hive/Web) ship as Swift package resources. The generated page includes a player and exposes `window.hive`. A standalone animation module exports `mount(container, options)`. A shared module imports `createHiveMount` from an adjacent `runtime.js` generated by `WebExport.sharedRuntime()`. Importing the same runtime URL gives the modules one scheduler and compatible clip caches. Every mounted player still owns its own graph state, clock and input values.

Browser playback needs a DOM and SVG support. The module loads precomputed artwork. Script evaluation, general mesh skinning, constraints and layout remain native operations. [Live rotation](LiveRig.md) is a limited exception. See [web playback](Web.md) for the host API and [runtime flows](RuntimeFlows.md#4-browser-playback) for renderer selection.

[Piplo](../Examples/Piplo/README.md) is a React and TypeScript consumer. [The exporter script](../Scripts/export-piplo.sh) invokes Swift export tests for [Pip and the shared runtime](../Tests/HiveTests/PiploTests.swift), [Cafe](../Tests/HiveTests/PiploCafeTests.swift) and the [tour](../Tests/HiveTests/PiploTourTests.swift) and [journey](../Tests/HiveTests/PiploJourneyTests.swift) artwork. The editable packs live in [art](../Examples/Piplo/art). Generated modules and [raw byte counts](../Examples/Piplo/src/hive/assets.json) live in [src/hive](../Examples/Piplo/src/hive). Change source artwork or the runtime generator and regenerate those files together.

[main.tsx](../Examples/Piplo/src/main.tsx) owns the profile and chooses the dashboard, live inspector or lazy-loaded [tour](../Examples/Piplo/src/Tour.tsx). [Course logic](../Examples/Piplo/src/course.ts) owns progress, answers and rewards. Browser storage keeps the profile local to the current origin. The dashboard and tour forward input through [Animation](../Examples/Piplo/src/Animation.tsx), [TourCharacter](../Examples/Piplo/src/TourCharacter.tsx) and [Journey](../Examples/Piplo/src/Journey.tsx). [useCharacter](../Examples/Piplo/src/useCharacter.ts) controls mount, visibility and cleanup. [Vite](../Examples/Piplo/vite.config.ts) can also bundle the app into one offline page.

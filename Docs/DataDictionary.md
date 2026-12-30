# Hive data dictionary

Use this guide when reading a project, generating an asset or interpreting performance results. The [relationship diagrams](EntityRelationships.md) show which records own or refer to each other. [Pip.hive](../Examples/Pip/Pip.hive) is a readable project fixture.

| To inspect | Start with | Lifetime |
| --- | --- | --- |
| [Artwork and animation](#project-files) | `.hive` JSON or `.hivepack` | An entire editable project |
| [Input and transition data](#state-machines) | `Artboard.machine` | Saved rules, one machine per board |
| [Review history](#project-review) | `Hive Review/Review.json` and its revision files | Shared folder, separate from a normal save |
| [Playback](#player-and-export-data) | Swift player, exported JS module or web page | Player state lasts for one instance |
| [Learning progress](#piplo) | `localStorage` key `piplo:profile:1` | One browser storage area |
| [Measurements](#benchmark-results) | JSON snapshots in `Docs/` | One experiment per report, sometimes with multiple workloads |

## Project files

[Boards](#project-and-artboard) · [Layers](#layers-and-paints) · [Rigging](#constraints-and-meshes) · [Layout](#layout) · [Timelines](#clips-and-tracks) · [Runner](#runner-rules)

[Documents.swift](../Sources/Hive/Documents.swift) writes sorted-key UTF-8 JSON atomically. [ProjectArchive.swift](../Sources/Hive/ProjectArchive.swift) recognizes a compact file by its first six bytes and otherwise decodes the bytes as JSON. Both paths decode the same `Project` and run [project validation](../Sources/Hive/ProjectValidation.swift). Compact files open as editable copies in the editor.

| HivePack v1 byte range | Encoding | Meaning |
| --- | --- | --- |
| 0–5 | ASCII | `HIVEPK` |
| 6–7 | Big-endian UInt16 | Archive format version `1` |
| 8–11 | Big-endian UInt32 | Decoded JSON length, 1 through 268,435,456 bytes |
| 12–end | One zlib stream | Sorted-key project JSON with unescaped slashes |

The reader checks the compressed length against zlib’s `compressBound`, requires the declared decoded size and rejects trailing bytes. Both plain JSON and the decoded compact stream are limited to 256 MiB. The encoded pack may occupy up to 257 MiB, including zlib overhead. The archive version and `Project.version` are separate checks. See [archive tests](../Tests/HiveTests/ProjectArchiveTests.swift).

Other local copies have narrower roles.

- [Recovery](../Sources/Hive/Editor.swift) writes an individual project JSON snapshot to `Hive/Draft-<name>-<UUID>.hive` under the user’s Application Support directory. Each new edit restarts a 650 ms delay. The UUID keeps sessions separate even if their project names match. These drafts and the legacy `Hive/Draft.hive` open as unsaved copies.
- The macOS general pasteboard carries JSON for [layer fragments](../Sources/Hive/LayerEditing.swift) under `app.hive.layers`, with `layers` and filtered `clips` arrays, or [selected tracks](../Sources/Hive/TimelineEditing.swift) under `app.hive.animation.keyframes` as `[Track]`.
- Selection, playhead position, undo history, compiled scripts, sampled poses and display caches stay outside the project document.

### Reading the tables

Types follow the [Swift model](../Sources/Hive/Model.swift). `T?` means optional, normally absent when nil. `[T]` is an ordered array. `Data` uses a base64 JSON string. Tables list **construction defaults**. Swift’s synthesized decoder generally requires nonoptional fields even when the Swift declaration has a default. `MachineData.bindings` has an explicit fallback for older files. Preserve the listed field names and enum spelling.

An `ID` is a nonempty string. `uid()` generates a UUID string, but fixtures also use descriptive IDs. Artboards, layers, clips, tracks, keys and the individual machine records listed below carry `id: ID` with that default. Names are display labels and need not be unique. Host calls that select by name can resolve the first match, so keep externally addressed names unique.

| Scope | Unique within this scope |
| --- | --- |
| Project | Artboard IDs |
| Artboard | Layer IDs and clip IDs, each in its own collection |
| Clip | Track IDs, every keyframe ID across its tracks, and the pair `(layerId, prop)` |
| Track | Integer frame positions |
| Artboard’s machine | Separate ID sets for states, inputs, transitions, listeners and bindings. Binding targets `(layerId, prop)` are also unique |
| Transition | Condition IDs |

References resolve in their containing scope. A layer ID in another board cannot satisfy a missing local reference. Array order matters for painting, transitions and review merges. See the [validation fixtures](../Tests/HiveTests/ProjectValidationTests.swift).

### Project and artboard

| Record and fields | Type and default | Rules |
| --- | --- | --- |
| `Project.version` | Int = 1 | Only project schema version 1 is accepted |
| `Project.name` | String = `Untitled` | The project has no persisted project ID |
| `Project.boards` | [Artboard] = one default board | At least one |
| `Artboard.name` | String = `Artboard 1` | Identifiable within the project |
| `width`, `height` | Double = 960, 600 | Each 1–1,000,000 artboard units |
| `background` | String = `#FFFFFF` | Color or `none` |
| `layers` | [Layer] = [] | Flat list with parent references |
| `clips` | [Clip] = one `Timeline 1` | At least one clip |
| `machine` | MachineData = empty graph | New Project in the editor also creates an entry state for the first clip |
| `game` | RunnerGame? | Optional [runner rules](#runner-rules) |

### Layers and paints

[Geometry.swift](../Sources/Hive/Geometry.swift) centers local bounds at the origin. The origin of the artboard is at the upper left. X increases to the right and Y increases downward. Child coordinates are in the parent’s space. One artboard unit can span several display pixels.

| Layer fields | Type and default | Meaning and limits |
| --- | --- | --- |
| `name`, `type` | String, Kind, required | `rect`, `ellipse`, `path`, `star`, `polygon`, `text`, `image`, `group` or `bone` |
| `parentId` | ID? | Nil for roots. Parent chains must resolve without cycles, at most 128 layers including the leaf |
| `x`, `y`, `pivotX`, `pivotY` | Double = 0 | Position and local pivot offsets in artboard units |
| `width`, `height` | Double = 100 | Nonnegative dimensions |
| `rotation`, `skewX` | Double = 0 | Degrees |
| `scaleX`, `scaleY` | Double = 1 | Multipliers. Negative values mirror artwork |
| `opacity` | Double = 1 | 0–1 |
| `hidden`, `locked` | Bool = false | Visibility and editor locking |
| `fill`, `stroke` | String = `#A78BFA`, `none` | `none`, RGB hex or RGBA hex, six or eight digits with optional leading `#`. Alpha is last |
| `gradient` | PaintGradient? | Optional gradient fill |
| `strokeWidth`, `radius`, `blur` | Double = 0 | Nonnegative lengths. Radius applies to rounded rectangles |
| `blend` | String = `Normal` | [Native rendering](../Sources/Hive/Renderer.swift) also recognizes `Multiply`, `Screen`, `Overlay` and `Add` |
| `lineCap`, `lineJoin` | String = `round` | Stroke endpoint and join styles |
| `evenOdd`, `clip` | Bool = false | Alternate fill rule and clipping to this layer’s bounds |
| `d`, `text` | String = empty | Local SVG path instructions or text content |
| `fontSize`, `fontWeight`, `fontFamily` | Double = 48, Double = 500, String = `Helvetica Neue` | Size 0–1,000,000. A font name does not embed the font |
| `imageData` | Data? | Embedded image bytes |
| `sides`, `innerRadius` | Int = 5, Double = 0.46 | 3–256 polygon sides or star points. Star inner radius is a 0–1 ratio |
| `constraint`, `mesh` | LayerConstraint?, MeshDeformation? | Optional [rig data](#constraints-and-meshes) |
| `layout`, `layoutItem` | LayoutContainer?, LayoutItem? | Optional [layout rules](#layout) |
| `script` | String? | Source for [motion expressions](Scripting.md) |

The numeric coordinate check requires finite magnitudes at most 1,000,000,000 for animated layer properties, font weight, gradient endpoints, key values and graph positions. Tighter field ranges above still apply. Textual style fields such as `blend` are strings in the document. The renderer can support a narrower set of styles than the decoder accepts.

`PaintGradient.type` defaults to `linear` and can also be `radial`. `x1`, `y1`, `x2`, `y2` are Double endpoints relative to local bounds, defaulting to `(0.5, 0)` and `(0.5, 1)`. Coordinates may extend beyond the shape. `stops: [Stop]` requires at least two entries. Each stop contains `offset: Double` in 0–1 and `color: String`. Offsets are nondecreasing and may repeat.

### Constraints and meshes

A [LayerConstraint](../Sources/Hive/Constraints.swift) has `targetId: ID`, `kind`, `strength: Double = 1` in 0–1 and `flip: Bool = false`. The stored kinds are `Follow position`, `Copy rotation`, `Aim` and `Two-bone IK`. The last lives on a lower bone whose parent is a bone. It drives both bones and `flip` chooses the bend direction. Constraints cannot compete for a driven layer or create a cycle with parent and target dependencies.

[MeshDeformation](../Sources/Hive/Mesh.swift) supports images, paths, rectangles, ellipses, stars and polygons. The saved lattice describes the rest pose.

| Record and fields | Type and default | Meaning and limits |
| --- | --- | --- |
| `MeshDeformation.columns`, `rows` | Int = 2 each | 1–8 cells on each axis |
| `offsets` | [CGPoint] = zero offsets | Exactly `N = (columns + 1) × (rows + 1)` pairs `[x, y]`, in row order from the top left. Components are fractions of layer width and height with magnitude ≤ 10⁹ |
| `bindings` | [Binding] = [] | At most 16 distinct bones from the same artboard |
| `Binding.bone` | ID | Layer with `type = bone` |
| `layerToBone` | CGAffineTransform | Bind-time matrix `[a, b, c, d, tx, ty]`. Component magnitudes ≤ 10¹² and absolute determinant > 10⁻¹² |
| `weights` | [Double] | N entries in 0–1. Newly bound bones have zero weight at every vertex |

Use the same index for offsets and all weight arrays. At each vertex the solver allows a total weight up to 1.00000001 for rounding. Any unassigned fraction follows the artwork. Each cell splits along the top-left to bottom-right diagonal. Posed vertices are transient. See the [Kite fixture](../Examples/Kite/Kite.hivepack) and [mesh guide](Mesh.md).

### Layout

[Layout.swift](../Sources/Hive/Layout.swift) validates the settings. [LayoutSolver.swift](../Sources/Hive/LayoutSolver.swift) evaluates them against a pose. Lengths below are Doubles in artboard units from 0 through 10⁹. Alignment values are `start`, `center`, `end` and `stretch`.

| Record | Fields and defaults | Constraints and fallback |
| --- | --- | --- |
| `LayoutContainer` | `mode = row`, `wrap: Bool = false`, `columns: Int = 2` | Only on a group. Modes are `row`, `column`, `grid`, `stack`. Columns 1–256 |
| | `gap = 12`, `padding = 16`, optional `crossGap` and `top`, `right`, `bottom`, `left` | Missing line gap uses `gap`. Missing edge insets use `padding` |
| | `justify = start`, `align = center` | Justification also accepts `center`, `end`, `spaceBetween`, `spaceAround`, `spaceEvenly` |
| `LayoutItem` | `width`, `height` default to `fixed` | Each can use `fixed`, `fill`, `percent` or `hug` |
| | `widthPercent`, `heightPercent` = 100, `grow` = 1 | Percentages 0–100. Growth weight 0.001–1,000,000 |
| | `minWidth`, `minHeight` = 0, optional `maxWidth`, `maxHeight` | Each maximum must reach at least its minimum |
| | Optional `horizontal`, `vertical` alignment, `absolute: Bool = false`, `margin: LayoutEdges?` | Absolute items leave normal flow. Missing margins act as zero |
| `LayoutEdges` | `top`, `right`, `bottom`, `left` = 0 | Individual margins |

### Clips and tracks

| Record and fields | Type and default | Meaning and limits |
| --- | --- | --- |
| `Clip.name`, `tracks` | String required, [Track] = [] | A clip may be empty |
| `fps`, `duration` | Int = 60, Int = 120 | 1–240 frames/s, 1–1,000,000 frames. Forward duration in seconds is `duration / fps` |
| `loop` | Loop = `loop` | `once` holds the end, `loop` repeats, `pingpong` mirrors a return pass |
| `Track.layerId`, `prop` | ID, AnimProp | One target layer and property |
| `keys` | [Keyframe] | Empty allowed. The sampler sorts by frame |
| `Keyframe.frame`, `value` | Int, Double | Frame 0 through duration inclusive and a finite value in property units |
| `easing` | Easing = `easeInOut` | Curve from this key to the next |

The exact `AnimProp` values are `x`, `y`, `width`, `height`, `rotation`, `scaleX`, `scaleY`, `opacity`, `strokeWidth`, `radius`, `blur`, `skewX`, `pivotX` and `pivotY`. Key value validation checks the coordinate range. It does not apply every authored layer limit to key values.

`Easing` uses a tagged Codable object. Simple tags are `linear`, `hold`, `ease`, `easeIn`, `easeOut` and `easeInOut`, each with an empty object as its value. For `cubic`, `_0` to `_3` mean `x1, y1, x2, y2`. X coordinates must be in 0–1. Y uses the general coordinate range. This key comes from [Pip](../Examples/Pip/Pip.hive).

```json
{
  "id": "pip.y.12",
  "frame": 12,
  "value": 334,
  "easing": { "cubic": { "_0": 0.33, "_1": 0.67, "_2": 0.67, "_3": 1 } }
}
```

[AnimationEngine.swift](../Sources/Hive/AnimationEngine.swift) compiles tracks and passes contiguous key ranges to the [C++ sampler](../Sources/HiveEngine/Engine.cpp). [MotionScript](../Sources/Hive/MotionScript.swift) then evaluates a layer’s assignments using `frame`, `time` in seconds, `progress = frame / duration` and named inputs. A script allows at most 4,096 UTF-8 bytes and 512 tokens. It must assign a property. Missing inputs read as zero. A nonfinite intermediate discards that script’s result for the frame.

## State machines

[MachineRuntime.swift](../Sources/Hive/MachineRuntime.swift) defines the authored graph and the transient machine state. Every artboard contains one `MachineData` value. Its `states`, `inputs`, `transitions`, `listeners` and `bindings` arrays default to empty. `entry: ID` is the empty string when there are no states. Otherwise it must resolve to a state. Older graphs with absent or null `bindings` decode with an empty array.

| Record | Fields and construction defaults | References, units and limits |
| --- | --- | --- |
| `MachineState` | `name: String`, `clipId: ID`, `x` and `y: Double = 0` | One board clip. X and Y position the graph node, independent of the actor’s pose |
| `MachineInput` | `name: String`, `type: Kind`, `initial: Double = 0` | Exact kind strings are `Trigger`, `Boolean` and `Number` |
| `MachineTransition` | `from: ID`, `to: ID`, `conditions: [MachineCondition] = []` | Both ends resolve to states. All conditions must hold |
| | `exit: Double = 1`, `duration: Double = 120` | Earliest exit in forward clip lengths and crossfade in milliseconds. Both are finite and nonnegative |
| `MachineCondition` | `inputId: ID`, `comparison = "="`, `value: Double = 1` | Compares the current input to a constant with `=`, `≠`, `<`, `>`, `≤` or `≥` |
| `MachineListener` | `event = "Click"`, `layerId: ID?`, `inputId: ID`, `value: Double = 1`, `toggle: Bool = false` | Absent layer means board-wide. Other event strings are `Pointer enter`, `Pointer leave`, `Pointer down` and `Pointer up`. Only booleans may toggle |
| `MachineBinding` | `inputId: ID`, `layerId: ID`, `prop: AnimProp`, `multiplier: Double = 1`, `offset: Double = 0` | Numeric or boolean source. Finite factors. The mapped value is `input × multiplier + offset` |

Numeric initial values, conditions and listener values must be finite. Boolean and trigger values must be 0 or 1. Runtime triggers start at zero and clear after each step. The first eligible transition in list order wins, with at most one transition per step. An exit of 1 on a 120-frame clip at 60 fps becomes eligible after two seconds, even for ping-pong. Native property bindings apply after blending, skip nonfinite outputs and clamp to the target range. See [machine tests](../Tests/HiveTests/MachineRuntimeTests.swift).

For a concrete trace, [Pip’s graph](../Sources/Hive/Pip.swift) receives `fire("Jump")` through input ID `jump`. From state `hi` the first edge `e1` checks `jump = 1`, allows immediate exit, and enters `up` over 90 ms. State `up` references clip `hop`. Replacing any of those IDs requires updating its references. Renaming the public input also requires updating the host call.

## Runner rules

[RunnerGame.swift](../Sources/Hive/RunnerGame.swift) stores courses as ordered values. There are no persisted level or beat IDs.

| Field | Type and default | Meaning and limits |
| --- | --- | --- |
| `lives` | Int = 3 | 1–5 |
| `levels` | [Level] = three built-in courses | 1–8 courses in play order |
| `Level.name` | String | At most 32 characters, nonempty after trimming |
| `Level.speed` | Int | 200–440 artboard units/s |
| `Level.beats` | [Beat] | 1–40 values from `star`, `jump`, `slide`, `rest` |

[GameExport.swift](../Sources/Hive/GameExport.swift) additionally requires a 960 × 540 board with root layer IDs `runner`, `zombie`, `pumpkin`, `bat`, `token` and clip IDs `run`, `jump`, `slide`, `fall`. Passing project validation alone does not guarantee a playable runner export.

The [browser runner](../Sources/Hive/Web/runner.js) advances in 1/120-second steps. Its live snapshot includes `phase`, zero-based `level`, `lives`, `score`, `stars`, simulation `clock` in seconds, speed, distance and the next encounter when available. A win or loss can write an improved numeric best score under `"hive.dash.best." + JSON.stringify(data.rules)` in local storage. Rule changes can select a different record. The runner continues when storage fails.

## Project review

[ReviewStore.swift](../Sources/Hive/ReviewStore.swift) owns `Hive Review/Review.json` and one complete `<revision UUID>.hivepack` for each published revision. Review UUIDs are independent of string IDs inside a project. Default Foundation JSON encoding uses UUID strings and numeric dates in seconds since 2001-01-01 00:00 UTC.

| Record | Fields | Rules |
| --- | --- | --- |
| `ReviewLog` | `version: Int`, `id: UUID`, `revisions: [Revision]`, `threads: [Thread] = []` | Version 1. At least one revision. Last revision is head. Revision IDs and thread IDs are each unique within the log |
| `Revision` | `id: UUID`, `author: String`, `date: Date`, `message: String` | The ID is also the snapshot filename stem. The first message is `First revision` |
| `Thread` | `id: UUID`, `board: String`, `layer: String?`, `clip: String`, `frame: Int`, `target: String` | Board, optional layer and clip are project IDs. `target` copies the layer or board name. Frame is a playhead index |
| | `notes: [Note]`, `resolved: Bool = false` | At least one note. Replies append and reopen the thread |
| `Note` | `id: UUID`, `author: String`, `date: Date`, `text: String` | Note IDs are unique within the thread |

New authors, revision messages and notes must have 1–80, 1–280 and 1–2,000 characters respectively after trimming. Display names carry no authentication. The [review panel](../Sources/Hive/ReviewPanel.swift) stores `reviewAuthor` as a local string preference. The current checkout base is session state. A thread has no revision foreign key. Its IDs can stop resolving if the target is deleted or the user opens another revision.

The store serializes mutations with a nonblocking directory lock and atomically replaces the manifest. A publication writes a new snapshot without overwriting an existing one. Publishing unchanged content creates no revision. The manifest limit is 8 MiB. Reading a snapshot first checks a 257 MiB file limit and then applies the archive checks. The store rejects symlink manifests and snapshot files.

**Concurrent edits.** When the base is behind the head, a three-way merge compares board, layer and clip ID order. A changed ordering makes its array a single conflict unit. With stable order, it compares each layer, each clip and the whole machine separately, plus individual board metadata fields. Runner rules and their ordered courses (`Artboard.game`) merge together. Independent edits survive and competing changes to the rules raise a conflict. [Review tests](../Tests/HiveTests/ReviewTests.swift) cover the shared-folder workflow.

## Player and export data

### Native values in memory

[HivePlayer](../Sources/Hive/HivePlayer.swift) consumes one decoded artboard. A named animation runs a single clip. Otherwise the player uses the graph when available and falls back to the first clip. `advance(seconds:)` accepts finite, nonnegative seconds and respects `paused`. The [display clock](../Sources/Hive/DisplayClock.swift) uses positive target timestamp deltas up to 250 ms. The SwiftUI view requests 120 Hz by default and clamps preferences to 10–120 Hz. The system chooses the actual display cadence independently of the authored `Clip.fps`.

| Value | Fields | Lifetime |
| --- | --- | --- |
| `MachinePlayer` | `stateId: ID`, `elapsedMs: Double = 0`, `inputs: [ID: Double]`, optional `blend` | Current graph state and input values per player |
| `MachinePlayer.Blend` | `stateId`, `transitionId`, `elapsedMs`, `duration` | Outgoing state, transition, outgoing clock and fade duration in milliseconds |
| `MachinePose` | `clip`, fractional `frame`, optional previous clip/frame, `mix: Double` | One evaluation. Mix 1 means fully in the new pose |
| `HiveKey` | Double `frame`, `value`, `x1`, `y1`, `x2`, `y2` and Int32 `kind` | Compiled linear (0), hold (1) or cubic (2) key |
| `HiveRange` | `offset`, `count` as `size_t` | Slice of the contiguous keys for one track. The [C interface](../Sources/HiveEngine/include/HiveEngine.h) borrows the buffers for the call |

### Browser animation payload

[WebExport.swift](../Sources/Hive/WebExport.swift) serializes one artboard’s prepared data into the page’s `hive-data` JSON or a module’s `asset` constant. The JSON encoder escapes less-than signs before embedding. The shared-module variant imports `createHiveMount` from the adjacent `runtime.js`. It passes the aspect ratio and canvas eligibility outside the payload. Ordinary standalone modules include their own player.

| Field | Type | Meaning |
| --- | --- | --- |
| `timelines` | [Timeline] | One entry for each board clip |
| `Timeline.id`, `name` | String | Clip ID and public name |
| `Timeline.seconds`, `svg` | Double, String | Forward duration and complete animated SVG markup |
| `machine` | MachineData | Transitions, listeners, inputs, states and bindings for this export |
| `layers` | [ID] | Ordered lookup for numeric `data-hive-index` attributes used in event handling and bindings |
| `selected` | ID | Clip used when there is no machine entry |

[LiveRig](../Sources/Hive/LiveRig.swift) may add wrapper layers and bindings to the export copy. Match DOM indices against this payload’s layer array. Scripts, layout, constraints and most mesh motion are evaluated at export. The browser receives sampled artwork. The native scene can recompute those relationships as inputs change.

The [browser player](../Sources/Hive/Web/player.js) exposes `state`, `clips` and `inputs` as names, `time` as elapsed seconds in the current clip, `paused` as a boolean, `renderer` as `svg` or `canvas`, and `updates` as an advance count. `frameRate` is the current update cap in Hz. Zero can mean paused or uncapped. `setFrameRates(idle, active = idle)` accepts nonnegative finite rates and the initial rates are zero. Input changes, a crossfade or a nonentry state use the active rate. Direct `advance(seconds)` bypasses those caps and can step a paused instance. Neither a callback nor a pose update proves a displayed frame.

`mount` defaults to autoplay and renderer `auto`. The [canvas cache](../Sources/Hive/Web/crowd.js) shares compatible clip work. Some clips require SVG even when the caller requests canvas. A shared runtime has one scheduler, while each mount has its own clock and inputs. See [web playback](Web.md).

### Game and interchange outputs

A game board uses a dedicated runner payload. `title: String`, `rules: RunnerGame`, `svg: String` and `style: String` provide its presentation and course data. `ids: [ID]` indexes the compact `data-i` attributes. `motions` maps each required clip ID to one motion.

A motion stores `ids` for animated actor parts, `count` samples, `channels: [[Double]]` and `indices: [[Int]]`. Each part references seven channels in the order `a, b, c, d, tx, ty, opacity`. Identical channels share storage. Constant channels need one value. Values round to four decimals. The exporter samples at most 120 poses per motion and rejects more than 25,000 part-sample pairs.

A [Rive v7 export](Riv.md) is a conversion of the project using the [supported binary fields](../Sources/Hive/RivBinary.swift). Local component indices, omitted features and sampled transforms limit round trips. Still PNG and SVG capture a selected pose. Animated SVG, GIF and MP4 capture a selected clip. Preserve the editable project for further rig or timeline work.

## Piplo

[course.ts](../Examples/Piplo/src/course.ts) defines one browser profile at `piplo:profile:1`. The key suffix identifies this storage layout. The [React app](../Examples/Piplo/src/main.tsx) serializes the whole profile after changes. A different host, scheme or port uses a different storage area. Storage for an offline file depends on browser policy. No server receives this profile.

| Profile field | Type and initial value | Meaning |
| --- | --- | --- |
| `name` | String = `Alex` | Local display name |
| `language` | Language = `es` | Key of the active course. Other keys are `fr` and `it` |
| `progress` | Record of integer counts, `es = 2`, `fr = it = 0` | Completed prefix of the lesson list per language. A count of 2 unlocks the third lesson |
| `chests` | Record of booleans, all false | One claim flag for each language |
| `xp`, `gems` | Number = 20, 420 | Cumulative experience and currency across courses |
| `hearts` | Number = 5 | Life counter in 0–5. Zero does not block play |
| `correct`, `completed` | Number = 3, 2 | Successful answers including reviews, and first-time completions |
| `motion` | Boolean or null = null | Null follows the system reduced-motion preference. A boolean overrides that preference |
| `frameRate` | Number = 120 | Preferred interaction cap of 60 or 120 updates/s. A missing, null or invalid value falls back to 120 while preserving an otherwise valid profile |

The loader requires a progress count from 0 through `lessons.length` and a chest boolean for every language. Shared counters must be nonnegative safe integers. Missing, unreadable or invalid profile data falls back to the sample profile. Failed writes leave state in memory. Resetting demo progress keeps the motion and rate preferences. [Course tests](../Examples/Piplo/test/course.test.mjs) exercise these rules.

- `courses` maps each language key to a title, flag icon key and greeting. `lessons` is an ordered array of five entries with `title`, `en`, `es`, `fr` and `it` strings. A zero-based index identifies a phrase across languages. Reordering lessons changes the interpretation of saved progress.
- Completing the next lesson increments that course’s progress, `completed` and `correct` and earns 10 XP. Reviewing an earlier lesson increments `correct`, earns 5 XP and restores up to one heart. An incorrect answer removes up to one heart. At three completions in a language, its chest can pay 20 gems once.
- Quests derive from the shared counters. The sample streak, classmate scores, answer choices, current dialog and tour preview language have no separate persisted records. The profile contains no daily reset timestamp.
- [assets.json](../Examples/Piplo/src/hive/assets.json) is generated by the [export script](../Scripts/export-piplo.sh). Each named entry stores `pack` and `js` as raw byte counts for the editable archive and generated asset module. The sibling integer `runtime` is the shared JS size, counted once. The editable archives stay on disk when the browser loads the modules. For two assets the unbundled JS total is `Pip.js + Cafe.js + runtime` using those fields.
- Each [character host](../Examples/Piplo/src/useCharacter.ts) keeps its player reference in memory. A nearby stage can be mounted and paused. Piplo requests 30 updates/s at rest and applies the [interaction limit](../Examples/Piplo/src/Playback.tsx) to new and existing players. The active cap and measured callback frequency can differ.
- [Journey](../Examples/Piplo/src/Journey.tsx) fires the `Tap` trigger on the Library and Vault boards when a phrase changes or a reward is claimed. Pending animation cues have component lifetime. Only the underlying reward data survives a reload.

## Benchmark results

Treat each JSON file as an experiment snapshot. Start with its environment and workload. The report-specific keys below describe the checked-in data. There is no shared trial table or universal run identifier. Values from older exports can differ from today’s generated assets.

### Piplo refresh samples

[PiploRefresh.json](PiploRefresh.json) stores one [browser timing probe](RefreshRates.md). Each row represents a single actor and a single state over at least one second.

| Field | Type and units | Meaning |
| --- | --- | --- |
| `date`, `browser`, `platform` | Strings | ISO 8601 UTC start time, Chrome version, OS release and CPU model |
| `headed` | Boolean | True for a visible Chrome window, false for headless |
| `width`, `height` | Integers in CSS pixels | Size of the actor’s host |
| `samples[]` | Ordered array | One idle and one active window per actor and interaction limit |
| `asset`, `state`, `renderer` | Strings | Artboard, state machine state and rendering backend |
| `cap` | Number in updates/s | Interaction limit for the pair of samples. Idle targets 30 even in a pair labeled 120. |
| `elapsedMs`, `p95GapMs` | Numbers in ms | Elapsed sample duration and nearest-rank 95th percentile between callbacks |
| `callbacksHz`, `updatesPerSec` | Numbers per second | Browser callback frequency and player advances divided by observed duration |

### Piplo scroll comparison

[PiploScroll.json](PiploScroll.json) comes from [scroll.mjs](../Examples/Piplo/test/scroll.mjs). New runs write `.build/piplo-scroll/full/results.json` or the shorter `smoke` variant. The [HTML report](PiploScroll.html) summarizes a saved run. Use the asset set and player settings from that run when interpreting its transfer counts. The script writes intermediate results after trials, so check coverage before computing medians.

| Object or field | Type and units | Interpretation |
| --- | --- | --- |
| `environment` | Object | `chip`, `os`, `release`, `node`, `chrome`, `locale` and `reducedMotion` strings, `viewport.width` and `height` in CSS pixels, numeric `deviceScaleFactor` |
| `protocol` | Object | Integer `stops`, `travelMs`, `restMs` and `warmupMs`. The stored full protocol visits 12 stops with 600 ms travel, 800 ms rest and 2,500 ms warm-up |
| `references.duolingo` | URL string | Signed-out public comparison page. Its content can change |
| `runs[]` | Timed records | One per `(round, variant)`. The full snapshot has three rounds, each with `piplo`, `eager` and `duolingo` |
| `round`, `variant`, `seconds` | Integer, string, number | One-based trial round, page variant and measured wall time in seconds. Activity checks are separate |
| `cpuMsPerSec` | CPU ms/s | Chrome process CPU time summed across observed processes divided by wall time. 1,000 ms/s is one fully occupied core |
| `rendererCPU`, `graphicsProcessCPU` | CPU ms/s | Renderer and GPU-process CPU subsets. GPU-process CPU time excludes device execution time |
| `taskMsPerSec`, `scriptMsPerSec`, `exited` | ms/s, ms/s, count | Page task and script duration deltas, and disappeared processes. These durations overlap. Exited processes may leave incomplete CPU accounting |
| `height`, `finalHeight`, `end`, `positions[]` | CSS pixels | Initial and final document height, final scroll offset and sampled offsets by stop |
| `hz`, `gapP95`, `worst` | Callbacks/s, ms, ms | Browser animation callback frequency, nearest-rank 95th percentile gap and longest gap |
| `intervals`, `over25`, `over50` | Counts | Callback intervals and counts strictly over 25 and 50 ms |
| `bytes`, `requests`, `errors` | Counts | Sum of positive encoded lengths from completed Chrome network loads, number of those loads and uncaught page errors. Network accounting starts before navigation |
| `activity[variant][]` | One observation per stop | `y` is scroll offset. `visible` and `changed` count qualifying elements and the active subset. `activeTop` lists active elements’ top coordinates in document pixels. `offscreen` counts other active actors on local pages only |

The activity pass waits for each stop to settle and samples for 420 ms. It counts canvas clears or SVG time writes for local actors and mutations of SVG roots on the public page. It filters visible elements by viewport intersection and dimensions over 80 CSS pixels on each axis. These signals differ by page. Compare `piplo` and `eager` to study the combined effect of lazy mounting, scheduling and renderer selection on the same artwork. A comparison with the public site includes other differences in content and scripts.

### Other reports

| Records | How to read them |
| --- | --- |
| [Benchmarks.json](Benchmarks.json) | `files[name].bytes` and `gzip` are raw and individually compressed bytes. `results[]` contains `engine`, `firstUpdateMs`, `elapsedMs`, `updates`, `hz`, `p95GapMs`, `gapsOver25Ms`, CPU ms per second and update, and `rendererDeltaMiB`. `medians` groups results by engine. [Method](Benchmarks.md) |
| [GameLab.json](GameLab.json), [PatrolPilot.json](PatrolPilot.json) and [Lab.json](Lab.json) | Workload-specific `runs` or `results`. Grid rows include `engine`, `round`, instance count `n`, `medianHz` and `worstHz` from player clocks, `p95` in ms, `longPct` over 25 ms, `rssDelta` in MiB and `minChangedPixels`. Patrol adds answers, scores and confirmation times. Soak samples track growth across cycles. [Game methods](GameLab.md) and [lab methods](Lab.md) |
| [Performance.json](Performance.json) and [WebSpeed.json](WebSpeed.json) | `tests` groups per-workload runs with environments. Playback checks and file measurements are separate from timings. `advance.runs[].durations` records controlled update costs in ms. `lifetime.rows` records cycle, renderer, documents, nodes, listener count and JS heap bytes. [Web methods](WebSpeed.md) |
| [NativePerformance.json](NativePerformance.json) | Array by `meshes`. `before` and `after` hold `medianMs`, `p95Ms`, `maxVertexError` in board units and `over60HzBudget` counts. `renderSHA256` identifies compared rendered output. `speedup` is before median divided by after median. [Aggregation](../Scripts/compare-native.py) |
| [LiveRig.json](LiveRig.json) | `frames`, input angles, `samplesPerPose` and `tolerance` in board units define the geometry check. `js`, `html` and `previous` contain byte sizes and per-angle match counts. [Fixture](LiveRig.md) |
| [InteropChanges.json](InteropChanges.json) | `rows[]` stores each fixture’s URL, byte size, runtime load result, Hive import status, warnings, errors and structural counts. `summary` counts outcomes. [Compatibility notes](InteropChanges.md) |
| [Horse comparison script](../Scripts/bench-horse.mjs) | Each local `.build/horse-compare/run-*/` stores `results.json` with build assets, settings and raw runs, plus `summary.json` with per-build means. `all`, `launch` and `driving` group callback gaps in ms. These measurements include race logic and rendering |

Memory deltas, compressed bytes, CPU time, update frequency and visual checks answer different questions. Keep run-level data and the exact build, viewport and timing protocol together when comparing results.

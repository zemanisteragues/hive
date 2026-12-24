# Hive entity relationships

Each diagram covers one storage or runtime boundary. Solid lines show containment. Dashed lines show references, lookups or derived values. At either end, two bars mean exactly one, a circle and a bar mean zero or one, a circle and a fork mean zero or more, and a bar and a fork mean one or more. For example, `Project ||--|{ Artboard` means a project owns at least one artboard and every artboard has one owning project.

These are Swift values, files, JavaScript objects and in-memory instances. `PK` marks an identifier unique within the stated owner. `FK` marks a reference resolved by application code. Some nested values use array positions in place of IDs. See the [data dictionary](DataDictionary.md) for exact field types, defaults and validation limits.

[Project](#editable-project) · [Rigging](#appearance-layout-and-rigging) · [State machine](#state-machine-and-input-routing) · [Runner](#runner-courses) · [Review](#shared-review) · [Playback](#exported-artwork-and-mounted-players) · [Piplo](#piplo-profile-and-course-data) · [Benchmarks](#scroll-benchmark)

## Editable project

[Model.swift](../Sources/Hive/Model.swift) defines the tree stored in [plain and compact files](../Sources/Hive/ProjectArchive.swift). Every board must have a clip, including a board with no artwork.

```mermaid
erDiagram
    Project ||--|{ Artboard : boards
    Artboard ||--o{ Layer : layers
    Artboard ||--|{ Clip : clips
    Artboard ||--|| MachineData : machine
    Artboard ||--o| RunnerGame : game
    Layer |o..o{ Layer : parents
    Clip ||--o{ Track : tracks
    Layer ||..o{ Track : targetedBy
    Track ||--o{ Keyframe : keys

    Project {
        Int version
        String name
    }
    Artboard {
        ID id PK
        String name
        Double width
        Double height
    }
    Layer {
        ID id PK
        ID parentId FK "optional"
        String type
    }
    Clip {
        ID id PK
        Int duration "frames"
        Int fps
        String loop
    }
    Track {
        ID id PK
        ID layerId FK
        AnimProp prop
    }
    Keyframe {
        ID id PK "unique across the clip"
        Int frame
        Double value
        Easing easing
    }
```

- Each layer belongs directly to `Artboard.layers`. `parentId` builds a forest on that flat array. A parent can appear after its children. Relative array order controls sibling painting order. Cycles and chains deeper than 128 layers fail [validation](../Sources/Hive/ProjectValidation.swift).
- A track targets a single `(layerId, prop)` within its clip. Another clip can target the same pair. Keyframe IDs are unique across all tracks in a clip, but frame numbers are unique only within a track.
- Reordering layers leaves ID references intact. Rebuild [compiled sampling ranges](../Sources/Hive/AnimationEngine.swift) after structural edits because they cache array indices.

## Appearance, layout and rigging

[Paint](../Sources/Hive/Model.swift), [layout](../Sources/Hive/Layout.swift), [constraints](../Sources/Hive/Constraints.swift) and [deformation](../Sources/Hive/Mesh.swift) are optional layer values. The same layer can define how it participates in its parent’s layout and how it lays out its own children.

```mermaid
erDiagram
    Layer ||--o| PaintGradient : gradient
    PaintGradient ||--|{ Stop : stops
    Layer ||--o| LayoutContainer : layout
    Layer ||--o| LayoutItem : layoutItem
    LayoutItem ||--o| LayoutEdges : margin
    Layer ||--o| LayerConstraint : constraint
    Layer ||..o{ LayerConstraint : target
    Layer ||--o| MeshDeformation : mesh
    MeshDeformation ||--o{ MeshBinding : bindings
    Layer ||..o{ MeshBinding : bone

    Layer {
        ID id PK
        String type
    }
    LayerConstraint {
        ID targetId FK
        String kind
        Double strength
    }
    MeshDeformation {
        Int columns
        Int rows
        PointArray offsets
    }
    MeshBinding {
        ID bone FK
        Transform layerToBone
        NumberArray weights
    }
```

`MeshBinding` denotes `MeshDeformation.Binding`. Each binding refers to a bone layer on the same board. Pair `offsets[i]` with `weights[i]` for every binding. Both arrays have `(columns + 1) × (rows + 1)` entries. A mesh can reference zero to 16 distinct bones. One bone can drive several meshes. Gradients require at least two ordered stops.

The two links between `Layer` and `LayerConstraint` serve different roles. One layer owns the rule. Another layer supplies the target via `targetId`. A two-bone IK rule on the lower bone also drives its parent. Dependency cycles are invalid. [Scene construction](../Sources/Hive/Geometry.swift) solves layout, then constraints, then skinning. The resulting transforms and posed vertices belong to that scene.

## State machine and input routing

The [machine](../Sources/Hive/MachineRuntime.swift) owns all its nodes, edges, inputs, listeners and bindings. A transition owns its conditions. Each state points to a board clip. The same clip can back multiple states.

```mermaid
erDiagram
    MachineData ||--o{ MachineState : states
    MachineData ||--o{ MachineTransition : transitions
    MachineData ||--o{ MachineInput : inputs
    Clip ||..o{ MachineState : clipId
    MachineState ||..o{ MachineTransition : source
    MachineState ||..o{ MachineTransition : destination
    MachineTransition ||--o{ MachineCondition : conditions
    MachineInput ||..o{ MachineCondition : inputId

    MachineData {
        ID entry FK "empty for no states"
    }
    MachineState {
        ID id PK
        ID clipId FK
        String name
    }
    MachineTransition {
        ID id PK
        ID from FK
        ID to FK
        Double exit "clip lengths"
        Double duration "ms"
    }
    MachineCondition {
        ID id PK
        ID inputId FK
        String comparison
        Double value
    }
    MachineInput {
        ID id PK
        String name
        String type
        Double initial
    }
```

An empty graph has no entry state. A populated graph names exactly one of its states in `entry`. The first eligible edge wins, so transition order affects playback. A deleted input invalidates an edge that depends on it. During editing, `reconcileMachine` drops the whole edge to avoid making it unconditional.

```mermaid
erDiagram
    MachineData ||--o{ MachineListener : listeners
    MachineData ||--o{ MachineBinding : bindings
    Layer |o..o{ MachineListener : hitTarget
    MachineInput ||..o{ MachineListener : receivesAction
    MachineInput ||..o{ MachineBinding : suppliesValue
    Layer ||..o{ MachineBinding : propertyTarget

    MachineListener {
        ID id PK
        String event
        ID layerId FK "optional"
        ID inputId FK
        Double value
        Bool toggle
    }
    MachineBinding {
        ID id PK
        ID inputId FK
        ID layerId FK
        AnimProp prop
        Double multiplier
        Double offset
    }
```

A listener without a layer applies to the whole board. A binding must have a layer and a nontrigger input. Its target pair `(layerId, prop)` must be unique among bindings. A track may also animate that pair. Native binding output overrides the sampled and blended value. [Scripts](Scripting.md) look up inputs by name, so renaming an input can change a script even when all ID links validate.

## Runner courses

[RunnerGame](../Sources/Hive/RunnerGame.swift) stores stage definitions. The [game exporter](../Sources/Hive/GameExport.swift) derives indexed motion data from the board’s clips and actor layers.

```mermaid
erDiagram
    Artboard ||--o| RunnerGame : game
    RunnerGame ||--|{ Level : levels
    Level ||--|{ Beat : beats
    RunnerGame ||..o{ GamePayload : suppliesRules
    GamePayload ||--|{ Motion : motions
    Clip ||..o{ Motion : sampledFrom

    RunnerGame {
        Int lives
    }
    Level {
        String name
        Int speed
    }
    GamePayload {
        String title
        IDArray ids
        String svg
        String style
    }
    Motion {
        IDArray ids
        Int count
        NumberArrays channels
        IndexArrays indices
    }
```

A course has 1–8 levels and each level has 1–40 ordered beat values. `Beat` is an enum. `GamePayload` denotes `GameExport.Payload`. Each export copies the rules and samples four motions keyed by `run`, `jump`, `slide` and `fall`. Within each motion, `indices[i]` looks up the seven channels for part `ids[i]`. The [runner](../Sources/Hive/Web/runner.js) keeps live positions and score separately and keys the best score by serialized rules.

## Shared review

The [review store](../Sources/Hive/ReviewStore.swift) uses one manifest per directory. In this diagram `RevisionFile` represents the actual file named from `Revision.id`. A revision stores a full project snapshot. A note belongs to a thread shared across the review.

```mermaid
erDiagram
    ReviewLog ||--|{ Revision : revisions
    Revision ||..|| RevisionFile : names
    RevisionFile ||--|| Project : snapshot
    ReviewLog ||--o{ Thread : threads
    Thread ||--|{ Note : notes

    ReviewLog {
        UUID id PK
        Int version
    }
    Revision {
        UUID id PK
        String author
        Date date
        String message
    }
    Thread {
        UUID id PK
        ID board
        ID clip
        ID layer "optional"
        Int frame
        String target
        Bool resolved
    }
    Note {
        UUID id PK
        String author
        Date date
        String text
    }
```

Joining chooses the last revision in the ordered manifest. [ReviewSession](../Sources/Hive/ReviewPanel.swift) keeps the working base revision ID locally. Published revisions contain neither a parent pointer nor a duplicated thread list.

A thread records an artboard ID, clip ID, optional layer ID, frame and human-readable target label. There is no revision ID on a thread. The panel resolves those IDs against the open project when jumping to a comment. An old thread can remain after a target disappears. See [review storage and merge limits](DataDictionary.md#project-review).

## Exported artwork and mounted players

The [web exporter](../Sources/Hive/WebExport.swift) prepares one board per animation payload. A module can be mounted many times. Each mount gets independent state and a host element.

```mermaid
erDiagram
    Artboard ||..o{ WebPayload : generates
    WebPayload ||--|{ Timeline : timelines
    WebPayload ||--|| MachineData : machine
    Clip ||..o{ Timeline : suppliesArtwork
    WebPayload ||..o{ Player : mounts
    Runtime ||..o{ Player : schedules
    Player ||--o| Blend : crossfade

    WebPayload {
        ID selected FK
        IDArray layers
    }
    Timeline {
        ID id PK
        String name
        Double seconds
        String svg
    }
    Player {
        String state
        Double time
        Bool paused
        String renderer
        Number updates
        Number frameRate
    }
```

`WebPayload` is `WebExport.Payload`. The selected clip ID resolves against `timelines` when there is no entry state. During a browser crossfade the [player](../Sources/Hive/Web/player.js) holds the current view and one prior view. `Blend` denotes that temporary overlap. The native [HivePlayer](../Sources/Hive/HivePlayer.swift) instead holds a `MachinePlayer.Blend` and interpolates properties.

A shared module imports one runtime alongside the asset files. Multiple instances can share a scheduler and eligible [canvas cache entries](../Sources/Hive/Web/crowd.js). They retain separate inputs, elapsed times and pause flags. The [Piplo manifest](../Examples/Piplo/src/hive/assets.json) records one size per module and one runtime size for all modules.

## Piplo profile and course data

[Course data](../Examples/Piplo/src/course.ts) ships with the app. Only the profile is stored in local storage. `CourseProgress` below is a logical view joining `progress[language]` and `chests[language]` by the same language key.

```mermaid
erDiagram
    Profile ||--|{ CourseProgress : tracks
    Course ||..o{ CourseProgress : keyedBy
    Course ||..o{ Profile : activeCourse
    Course }|..|{ Lesson : translations

    Profile {
        String name
        String language FK
        Number xp
        Number gems
        Number hearts
        Number correct
        Number completed
        Boolean motion "nullable"
        Number frameRate
    }
    Course {
        String language PK "object key"
        String title
        String flag
        String greeting
    }
    CourseProgress {
        String language FK
        Int progress
        Bool chestClaimed
    }
    Lesson {
        String title
        String en
        String es
        String fr
        String it
    }
```

One stored profile has exactly one active language and three sets of progress values. For each language, `progress` counts the completed prefix of a shared lesson array. `lessons[index][language]` yields the answer. No answer history or per-learner lesson rows are stored. The [tour](../Examples/Piplo/src/Tour.tsx) maintains its own temporary preview language. [Playback settings](../Examples/Piplo/src/Playback.tsx) read the shared profile preference.

## Scroll benchmark

The [Piplo scroll report](PiploScroll.json) contains timed runs and separately sampled activity. The diagram uses `Variant` to name the strings that occur both in `runs[].variant` and as keys in `activity`.

```mermaid
erDiagram
    ScrollReport ||--|| Environment : environment
    ScrollReport ||--|| Protocol : protocol
    ScrollReport ||--|{ Run : runs
    ScrollReport ||--|{ ActivitySample : activity
    Variant ||..o{ Run : tested
    Variant ||..o{ ActivitySample : observed

    Protocol {
        Int stops
        Int travelMs
        Int restMs
        Int warmupMs
    }
    Run {
        Int round
        String variant
        Double seconds
        Double cpuMsPerSec
        Double hz
        Double gapP95
        Int bytes
    }
    ActivitySample {
        Int y
        Int visible
        Int changed
        Int offscreen "local pages only"
        IntArray activeTop
    }
```

A completed full report has one timed row per `(round, variant)`. Each variant also has one activity array indexed by stop position. The current snapshot has nine timed trials and 36 activity observations. Activity does not have a timed-run ID. Compare it by variant and stop without attributing those observations to a particular round. See [measurement definitions](DataDictionary.md#benchmark-results) and [the producer](../Examples/Piplo/test/scroll.mjs).

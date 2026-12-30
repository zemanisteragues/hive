# Hive runtime flows

Start with the [architecture map](Architecture.md) for component ownership. The [data dictionary](DataDictionary.md) gives field types and units, and the [entity relationships](EntityRelationships.md) describe the references used below. The diagrams follow the calls that change a document, select a pose or put pixels on screen.

## 1. Edit a layer and redraw

A drag in [Stage](../Sources/Hive/Stage.swift) and a numeric inspector edit converge on [Editor.setProperties](../Sources/Hive/LayerEditing.swift). The operation depends on the editor mode. Design edits the base value. Animate writes a key at the rounded playhead frame. On a new track starting after frame zero, Hive also inserts the original property at zero.

```mermaid
sequenceDiagram
    participant UI as Editor UI
    participant E as Editor
    participant S as PoseSampler
    participant D as Draft file
    UI->>E: beginGesture()
    loop Each value change
        UI->>E: setProperties(changes)
        E->>E: Check dependencies
        alt Accepted change
            E->>E: Apply and normalize
            E->>S: reset()
            UI->>E: Read scene
            E-->>UI: Evaluated scene
            UI->>UI: Redraw StageCanvas
        else Constraint conflict
            E-->>UI: Show warning
        end
    end
    UI->>E: endGesture()
    opt Project differs from gesture start
        E->>E: Record undo
        E-->>D: Schedule recovery after edits settle
    end
```

[Editor.change](../Sources/Hive/Editor.swift) ignores identical values. Without a gesture, each accepted change records its own history item. The undo stack holds up to 80 items. Undo and redo stop playback, restore the project, reset derived state and schedule recovery. A history item can restore its review base only in the matching review session.

Recovery runs off the main actor. After a 650 ms delay the editor validates and encodes the pending snapshot, then submits it to the [recovery store](../Sources/Hive/DocumentStore.swift). A new edit cancels pending work. The store serializes writes and cleanup so a slow earlier save cannot replace a newer snapshot. Use **File → Open recovery draft…** to choose a draft by project name and modification date. A successful manual save or explicit discard clears the active session’s draft. [Document lifecycle tests](../Tests/HiveTests/DocumentLifecycleTests.swift) cover recovery, conflicting saves and same-file reopen.

When layer or clip counts change, `mutateBoard` reconciles graph references. Removing an input drops transitions that depended on it, preventing an accidental unconditional edge. Layer count changes also reconcile mesh bindings and remove missing constraint targets. A structural editor operation that keeps the same count must still preserve or repair its IDs. [Editor tests](../Tests/HiveTests/EditorTests.swift) and [timeline tests](../Tests/HiveTests/TimelineTests.swift) exercise this boundary.

## 2. From input to native pixels

[Workspace](../Sources/Hive/Workspace.swift) attaches a [display clock](../Sources/Hive/DisplayClock.swift) while the editor runs a clip or machine. [HiveView](../Sources/Hive/HivePlayer.swift) attaches one after appearing, while its player is unpaused and its scene is outside the background phase. Disappearing removes the clock. Dismantling it invalidates the link. The [macOS lifecycle test](../Tests/HiveTests/DisplayLifecycleTests.swift) exercises this behavior in a hosted SwiftUI view.

`DisplayTiming.step(to:)` takes the first finite `CADisplayLink.targetTimestamp` as a baseline. It accepts positive deltas up to 250 ms. A larger gap establishes a fresh baseline without advancing playback. The request is bounded to 10–120 Hz. The clip’s `fps` converts elapsed seconds to authored frame coordinates, which can be fractional. Transition exits are measured in source clip cycles and crossfade durations in milliseconds. [Timing tests](../Tests/HiveTests/DisplayClockTests.swift) exercise suspension and changes in callback cadence using synthetic timestamps.

```mermaid
sequenceDiagram
    participant Host as App and view
    participant P as HivePlayer
    participant M as MachineRuntime
    participant S as PoseSampler
    participant C as HiveEngine
    Host->>P: fire("Jump")
    P->>M: Set input by ID
    Host->>P: advance(seconds)
    P->>M: stepMachine
    M-->>P: New MachinePlayer
    Host->>P: Read scene
    P->>S: Request machine pose
    S->>M: machinePose
    M-->>S: Frames and mix
    loop Current clip and any previous clip
        S->>C: hive_sample
        C-->>S: Track values
        S->>S: Evaluate scripts
    end
    S->>S: Blend then bind
    S-->>P: Pose layers
    P->>P: Solve scene
    P-->>Host: Solved scene
    Host->>Host: Renderer.draw
```

The engine separates **advancing time** from **sampling a pose**. A paused player can still receive input writes. `HivePlayer.advance(seconds:)` ignores calls while paused and rejects negative or nonfinite deltas. For deterministic stepping, use an unpaused player without a view driving its clock. `reset()` restores initial inputs, rewinds and clears the pause flag.

A named standalone clip bypasses state transitions. The player still supplies script inputs and applies bindings. `.once` pauses at the last frame, `.loop` wraps and `.pingpong` reflects at the endpoints. In the editor, Design uses the authored layers, Animate samples the selected clip, and an active machine takes priority. [AnimationEngine.sample](../Sources/Hive/AnimationEngine.swift) omits scripted offsets when reading values for editing.

### A concrete state machine

[Pip’s graph](../Sources/Hive/Pip.swift) has three states. Clicking Pip raises the `Jump` trigger. Pointer enter and leave set the Boolean `Hover`. A native hit starts with [Scene.hit](../Sources/Hive/Geometry.swift), then `lineage` includes ancestors so that a listener on Pip’s group can respond to a click on a child.

```mermaid
stateDiagram-v2
    [*] --> Hello
    Hello --> Hop: Jump
    Hello --> Listen: Hover on
    Listen --> Hop: Jump
    Listen --> Hello: Hover off
    Hop --> Listen: One cycle and Hover on
    Hop --> Hello: One cycle otherwise
```

[stepMachine](../Sources/Hive/MachineRuntime.swift) tests outgoing edges in stored order. It takes at most one eligible edge per update. All conditions must pass and the elapsed cycles must reach `exit`. In Hello, Jump takes precedence over Hover. In Hop, the Hover condition precedes the unconditional return. Triggers clear after the check even when no edge qualifies. An early trigger cannot wait for a future exit.

On a transition the destination starts at zero. A positive duration keeps the prior clip advancing during the blend. [PoseSampler](../Sources/Hive/AnimationEngine.swift) blends tracked and script-driven numeric properties, then applies bindings in order. The later binding wins for the same property. [Layout](../Sources/Hive/LayoutSolver.swift) and [constraints](../Sources/Hive/Constraints.swift) can subsequently reposition that layer. [Skinning](../Sources/Hive/Mesh.swift) uses the resulting transforms.

**When a value looks wrong**, inspect the track, script, transition blend, binding, layout and constraint in that order. Compare a solved pose with the source values. Edits to a script can affect the rendered pose while the inspector continues to show the original track value.

## 3. Publish a revision

[ReviewPanel](../Sources/Hive/ReviewPanel.swift) polls the manifest every two seconds while open and idle. Seeing a new head does not replace the local project. A publication sends a snapshot and its base revision to [ReviewStore.publish](../Sources/Hive/ReviewStore.swift).

```mermaid
sequenceDiagram
    participant E as Editor and review panel
    participant R as ReviewStore
    participant F as Shared folder
    E->>R: Publish local project, review ID and base
    R->>F: Try exclusive directory lock
    alt Busy or unsupported
        R-->>E: Report lock error
    else Lock held
        R->>F: Read manifest and latest revision
        opt Head differs from base
            R->>F: Read original base pack
            R->>R: Three-way merge and validate
        end
        alt Conflict or invalid data
            R-->>E: Report issue and keep local work
        else Merged project matches head
            R-->>E: Return existing checkout
        else New revision
            R->>F: Create new UUID pack without overwriting
            R->>F: Atomically replace Review.json
            R-->>E: Return checkout with updated log
        end
        Note over R,F: Closing the descriptor on exit releases the lock
    end
```

The store checks that the review ID matches and the base still exists. It compares matching boards field by field. Individual layers, entire clips and the state machine are separate merge units. A change to membership or ordering makes that array one unit. A conflict leaves the existing head in place. If writing the manifest fails after creating the pack, the store attempts to remove the new file. The two files are separate writes.

Runner rules and the ordered courses merge as a single field. An unrelated change keeps the other reviewer’s edits. Two different changes to that field report a conflict and preserve history.

Comments, replies and resolution changes use the same lock and reread the manifest. They update the log without publishing artwork. [Review tests](../Tests/HiveTests/ReviewTests.swift) cover shared-folder behavior.

## 4. Browser playback

[WebExport.data](../Sources/Hive/WebExport.swift) validates the artboard. A runner uses [GameExport](../Sources/Hive/GameExport.swift). For an animation, [LiveRig.preparing](../Sources/Hive/LiveRig.swift) handles eligible rotation inputs, then [SVGExporter.animatedData](../Sources/Hive/SVGExporter.swift) prepares each clip. The exporter serializes the timelines, graph, layer order and selected clip. Author text is JSON data, and motion scripts are evaluated during export.

```mermaid
flowchart TD
    Mount["Mount or switch to a clip"] --> Choice{"Try Canvas?"}
    Choice -->|No| SVG["Import SVG into an open shadow root"]
    Choice -->|Yes| Prepare{"Clip supported?"}
    Prepare -->|No| SVG
    Prepare -->|Yes| Draw["Use compiled Canvas 2D commands"]
    SVG --> SMIL["Pause SVG autoplay and set its current time"]
    Draw --> Match{"Matching pixels?"}
    Match -->|Yes| Copy["Copy an existing visible canvas"]
    Match -->|No| Paint["Paint paths and transforms"]
```

- [player.js](../Sources/Hive/Web/player.js) builds a controller per mount. The page exposes it as `window.hive`. A module returns it from `mount(element, { autoplay, label, renderer })`. Reset selects the machine entry or the exported clip when there is no machine. `clip(name)` selects a standalone timeline.
- [crowd.js](../Sources/Hive/Web/crowd.js) tests each candidate clip. Bindings prevent Canvas eligibility at export. Text, images, clipping paths, filters and group transparency are examples of reasons to use SVG. The default `auto` starts the first copy on SVG. When another copy mounts the same compatible clip on Canvas, the first switches to Canvas at its current time. The original host and pointer listeners stay in place. `canvas` requests Canvas immediately when compatible. `svg` always selects SVG. Check `player.renderer` after a state change.
- Canvas reuses commands by clip identity. A rendered canvas can supply pixels to a peer only for the same clip at the exact same time and backing pixel dimensions. Repainting, resizing or closing invalidates the source reference. Each instance keeps its own hit tests. The last user releases the clip cache entry.
- [Synchronized grids](Web.md#draw-a-synchronized-grid) draw one tile and repeat it over one visible canvas with a separate fill for a partial final row. They share the scheduler and have no per-cell graph, pointer handling or clocks.
- Browser transitions crossfade two rendered views. Native transitions interpolate property values. These operations can produce different intermediate silhouettes. During browser playback, input bindings can update supported SVG properties directly, including while paused. An input change does not generally recompute sampled scripts, meshes or layout.

### Controller timing

Each runtime schedules one `requestAnimationFrame` callback for its active players. `play()` establishes a new time origin for that player on its first tick. The scheduler limits gaps between browser callbacks to 250 ms. Each player advances by the sum of those intervals since its previous accepted update, including skipped callbacks at low frame rates. The last `pause()` or `destroy()` stops the shared callback when no active players remain. Destroying a player also aborts listeners and removes its stage.

`setFrameRates(idle, active)` sets optional update targets. Zero follows the browser callback rate. A changed input bypasses the time-slot check. Crossfades and non-entry states use the active target. The entry state normally uses idle. Direct JavaScript `advance(seconds)` steps once even while paused and bypasses the scheduler’s caps. This differs from Swift’s pause behavior. See [web controls](Web.md) and the [Pip sample](../Examples/Pip/README.md).

## 5. Piplo on a long scroll

[App](../Examples/Piplo/src/main.tsx) selects the learning dashboard or `?tour`. Both use [useMotion](../Examples/Piplo/src/Animation.tsx) to combine the saved override, system reduced-motion preference and page visibility. [useCharacter](../Examples/Piplo/src/useCharacter.ts) observes the individual host. This separates page-wide intent from the visibility of each character.

```mermaid
stateDiagram-v2
    [*] --> Waiting
    Waiting --> Prepared: Within 360 px of viewport
    Waiting --> Prepared: Already visible
    Prepared --> Playing: Visible and motion enabled
    Playing --> Prepared: Offscreen, page hidden or paused
    Prepared --> Released: Unmount
    Playing --> Released: Unmount
    Waiting --> Released: Unmount
    Released --> [*]
```

Preparation mounts once with `autoplay: false` and a Canvas preference. Two shared intersection observers handle the preload margin and actual viewport. A character that scrolls away stays mounted and paused, preserving its elapsed time. Without `IntersectionObserver`, the hook treats the host as visible. Cleanup unregisters observation, destroys the player and clears any dashboard reference.

[Playback context](../Examples/Piplo/src/Playback.tsx) carries the interaction limit from the [saved profile](../Examples/Piplo/src/course.ts). The hook calls `setFrameRates(30, rate)` when mounting and when the preference changes. Idle targets 30 updates per second. Interactions target 120 by default, with a 60 Hz option. Changing the limit preserves the existing player and its clip time. A 60 Hz browser cannot provide 120 distinct display callback slots per second.

[TourCharacter](../Examples/Piplo/src/TourCharacter.tsx) and [Animation](../Examples/Piplo/src/Animation.tsx) wrap the players in accessible controls. The wrapper sends `Jump` to Pip or `Tap` to other responsive actors. [Journey](../Examples/Piplo/src/Journey.tsx) also maps changes in the phrasebook and treasure cues to `Tap` on the Library and Vault scenes. The two modules download separately near the viewport. React retains the latest cue so it can reach a player mounted later. An early replay resets an active scene to Idle before sending `Tap`. Dialogs pause the dashboard players behind them, except when the inspector itself needs to observe playback. A greeting bubble and the lesson results belong to React. A click on a character can therefore show a response without changing the learner’s progress.

For instrumentation, separate the browser callback rate, the configured update target (`frameRate`) and the change in `updates` over a measured interval. None of these counts presented GPU frames. [The tour test](../Examples/Piplo/test/tour.mjs) exercises the integration. [The scroll harness](../Examples/Piplo/test/scroll.mjs) records a separate workload, with [published measurements](PiploScroll.html) tied to the build tested.

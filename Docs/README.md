# Hive documentation

[Project overview](../README.md) · [Offline engineering handbook](Handbook.html) · [Feature inventory](Coverage.md) · [Run the examples](../README.md#try-the-learning-app)

## Start with one task

- [Hive Studio](Studio.md) covers browser animation, keyboard controls, export and compatibility. See [Windows setup](../Windows/README.md) to run it offline.
- Try [rigging and effects](StudioRigs.md), [timeline interactions](StudioInteractions.md) and [media export](StudioMedia.md) in Studio.
- See the [Studio 1.0.1 preview notes](Releases/Studio-1.0.1.md), [Windows device checks](../Windows/PhysicalQA.md) and [packaging and signing guide](../Windows/Distribution.md) before testing a Windows release.
- [First project](GettingStarted.md) gets you from a fresh checkout to a moving shape, an app or a web page.
- [Scripted animations](Agents.md) builds a project from a short script, checks it with `./hive lint` and renders frames with `./hive render`. [Hive on one page](Spec.md) is the format reference for scripts and AI agents.
- [Native starter](../Examples/Starter/README.md) runs a standalone SwiftUI client with no third-party dependencies.
- [Embedding in Xcode](iOS.md) covers bundles, input discovery, UIKit and AppKit hosting.
- [Playback](Playback.md) covers speed, scrubbing and synchronization with a host clock.
- [Web starter](../Examples/Web/README.md) covers local serving and packaging. [Browser API](Web.md) covers integration and cleanup.
- [Troubleshooting](Troubleshooting.md) maps symptoms to checks, fixes and retests.

## Understand the system

| Question | Guide |
| --- | --- |
| Where does a change belong? | [Architecture](Architecture.md) maps the SwiftUI editor, HiveKit, C++ engine, file formats, exporters and web consumers. |
| How does an edit become a frame? | [Runtime flows](RuntimeFlows.md) traces editing, native sampling, state transitions, publication and browser scheduling. |
| What owns each record? | [Entity relationships](EntityRelationships.md) separates the project, review store, exported payloads, live players, Piplo profile and benchmark data. |
| What does a field mean? | [Data dictionary](DataDictionary.md) lists stored and derived fields, identifiers, defaults, units, validation limits and archive framing. |
| How do I verify 120 Hz playback? | [Refresh rates](RefreshRates.md) describes scheduling, measured browser results, simulation and device checks. |
| How do I maintain the main Hive website? | [Website and SEO](Website.md) covers pages, previews, crawler access, redirects and deployment checks. |
| How do I run the regression suite? | [Testing](Testing.md) describes deterministic cases, reference images, compatibility files, end-to-end flows and performance thresholds. |
| Can I edit and preview with the keyboard? | [Mac accessibility](Accessibility.md) lists shortcuts, native actions and manual VoiceOver checks. |
| How do I verify installation and timing? | [Device tests](DeviceTesting.md) cover relocation, display timing and the simulator. |
| Can a project survive an interrupted write? | [Storage tests](RecoveryTesting.md) cover crashes, shutdown, failed writes and a mounted review folder. |
| How do I build, test, upgrade or recover? | [Operations](Operations.md) covers setup, example regeneration, storage, recovery and release checks. |

The [offline handbook](Handbook.html) includes the first project, native and browser integration, troubleshooting and engineering chapters with searchable text and zoomable diagrams. Open it in a browser from the checkout. The Markdown sources also render in a Mermaid-enabled reader.

## Author, integrate and share

| Workflow | Reference | Example |
| --- | --- | --- |
| Layers, paths, timeline and interactions | [Controls](../README.md#controls) and [outputs](../README.md#outputs) | [Pip](../Examples/Pip/README.md), [Midnight Sprint](../Examples/Chase/README.md) |
| Bones, weighted vertices, responsive groups and expressions | [Mesh](Mesh.md), [layout](Layout.md), [scripting](Scripting.md) | [Breezy the Kite](../Examples/Kite/README.md), [Wind](../Examples/Wind/Wind.html) |
| Asynchronous review | [Revisions and comments](Review.md) | [Publication flow](RuntimeFlows.md#3-publish-a-revision) |
| JavaScript and React | [Browser API](Web.md), [sharing and caching](WebChanges.md) | [Web starter](../Examples/Web/README.md), [Piplo](../Examples/Piplo/README.md) |
| SwiftUI | [HiveKit and iOS](iOS.md) | [PipDemo](../Examples/iOS/Sources/PipDemo) |
| Games | [Game lab](GameLab.md), [Horse V2 integration](../README.md#play-the-games) | [Graveyard Dash](../Examples/Dash/README.md), [Pip Patrol](../Examples/PipPatrol/README.md) |
| Rive interchange | [Supported subset](Riv.md), [import checks](InteropChanges.md) | [Searchable parity report](Parity.html) |

## Evaluate performance

| Scope | Method | Results |
| --- | --- | --- |
| Interactive browser timing | [Refresh probe](RefreshRates.md) | [Visible Chrome samples](PiploRefresh.json) |
| Scrolling and offscreen work | [Piplo protocol](../Examples/Piplo/README.md#repeat-the-scroll-comparison) | [Earlier four-artboard tour](PiploScroll.html) · [JSON](PiploScroll.json) |
| Web delivery, shared frames and player memory | [Web speed](WebSpeed.md) | [Explorer](WebSpeed.html) · [JSON](WebSpeed.json) |
| Mesh and runner optimization | [Native performance](NativePerformance.md) | [Explorer](Performance.html) · [Native samples](NativePerformance.json) · [Game and mesh data](Performance.json) |
| Live rig inputs | [Rig delivery](LiveRig.md) | [JSON](LiveRig.json) |
| Game grids and interactive patrol | [Game workloads](GameLab.md) | [Explorer](GameLab.html) · [JSON](GameLab.json) |
| Characters, bindings, phones and interoperability | [Runtime lab](Lab.md) | [Explorer](Lab.html) · [JSON](Lab.json) |
| Chase playback and visual comparisons | [Benchmark methods](Benchmarks.md) | [Explorer](Benchmarks.html) · [JSON](Benchmarks.json) |

Each report captures a particular workload, environment and build. Inspect the raw measurements and limitations before comparing runtimes.

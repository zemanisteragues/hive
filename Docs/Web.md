# JavaScript and offline web playback

## Import one character

Choose **Export → JavaScript module**. The resulting `.js` contains its own player, vector timelines, embedded artwork and interactions for the current artboard. Import it as a browser ES module. It has no external runtime dependency. Each call mounts a separate instance inside an existing HTML element. Give the element a width and height or an aspect ratio.

```html
<div id="character" style="width:240px; aspect-ratio:1"></div>
<button id="jump">Jump</button>
<script type="module">
  import mountPip from "./Pip.js"
  const pip = mountPip(document.querySelector("#character"), { label: "Pip" })
  document.querySelector("#jump").onclick = () => pip.fire("Jump")
</script>
```

Copy [Pip.js](../Examples/Pip/Pip.js) next to your page to try this snippet. Use [Kite.js](../Examples/Kite/Kite.js) for a scripted kite with an animated mesh. Serve the files over HTTP with the JavaScript MIME type or import them through a bundler. See the [vanilla JavaScript and React examples](../Examples/Web/README.md) for the full setup. To build the standalone offline playground and source ZIP, run `python3 Scripts/build-web-demo.py` from the repository root.

Pass `{ autoplay: false }` to mount paused. Read `player.clips` and `player.inputs` to discover available controls. Call `player.destroy()` on unmount to cancel animation frames, release listeners and remove only this character. The player exposes the host controls below without creating a global variable.

If you mount several copies from the same module, the player can [share vector paths and frames](WebChanges.md) for compatible clips. Active players use one display callback and keep their own clocks, pointer targets and inputs. The default uses SVG for the first copy of each clip. Pass `{ renderer: "canvas" }` to use canvas from the first copy when supported, or `{ renderer: "svg" }` to keep a separate SVG tree for every clip. Unsupported effects always use SVG. See [measured CPU and memory use](WebSpeed.html).

These modules target browsers and compatible WebViews with DOM and SVG support. Use [HiveKit](iOS.md) for native Apple views. The JavaScript modules need browser APIs, so plain Node.js and React Native without a WebView cannot render them. The module contains sampled artwork and does not load arbitrary HivePack files.

## Control playback cost

New web exports accept `player.setFrameRates(30, 120)`. This targets 30 updates per second in the entry state and up to 120 for other states and transitions. Use `player.setFrameRates(30, 60)` for a lower interaction limit. Both settings preserve clip duration. [Piplo’s measurements](RefreshRates.md) distinguish browser callback frequency from actual player advances. Input changes wake the player on the next display callback. Each character keeps its own elapsed time even if display callbacks arrive irregularly. Direct `advance(seconds)` calls bypass the caps. Omit the call or pass zero to follow the display rate.

Read `player.updates` for the cumulative count of animation advances, `player.frameRate` for the current cap and `player.renderer` for the active backend. The update count does not measure presented frames. Older self-contained exports must be regenerated to use these controls.

Multi-asset integrations can use the Swift exporter’s `.sharedModule` format. Write `WebExport.sharedRuntime()` to `runtime.js` next to the generated modules. They share one browser scheduler and a cache for compatible Canvas clips. The [Piplo exporter](../Scripts/export-piplo.sh) demonstrates this workflow.

## Open an offline page

Choose **Export → Interactive web page**. Open the resulting HTML file locally to play the current artboard. Each page includes the timelines, pointer listeners, graph and a small JavaScript player. It requires no server or CDN. [Pip.html](../Examples/Pip/Pip.html) is a ready-to-open example. Hover over Pip to enter Listen, click to hop and move away to return to Hello.

## Host controls

Use the exported page directly or load it in an iframe. With same-origin access, use `iframe.contentWindow.hive` after the iframe loads. In the exported page's console, try this sequence.

```js
const player = window.hive
player.pause()
player.reset()
player.set("Hover", 1)
player.advance(0.02)
console.log(player.state) // Listen
player.fire("Jump")
player.advance(0.02)
console.log(player.state) // Hop
player.advance(0.45)
player.play()
```

- `state`, `time`, `paused` and `inputs` expose the current state name, elapsed seconds, pause flag and input names.
- `set(name, value)` updates a numeric or Boolean input. `fire(name)` sends a one-update trigger. Both return a success flag.
- With autoplay off, new exports apply a changed input immediately to just the SVG properties it controls. Repeated values skip redundant writes. The final binding to a property takes precedence. This lets a game drive a needle and charge bar from its own clock. Re-export existing modules to pick up this optimization.
- `pause()` stops the animation clock. `advance(seconds)` steps the graph once, including while paused. `play()` resumes display updates.
- `clip(name)` plays a single timeline without graph transitions. `reset()` restores the entry state and initial inputs. With no graph, the selected timeline starts by default.

## Pointer events

A press remembers its original layers across clip transitions. Releasing outside the scene, cancelling the pointer or switching windows sends **Pointer up** to those layers. A drag of six CSS pixels or more suppresses the click. Layers and groups with zero opacity let presses through to visible artwork underneath.

## Differences from native playback

Both web formats embed a separate SVG per timeline. This trades asset size for standalone playback. State changes use an opacity transition between images. The native player blends property values. The page supports pointer actions, transition guards, timing and simple transform, opacity, blur and shape bindings. Dynamic width and height work for rectangles, ellipses and images. Gradient coordinates, masks, layout, meshes and constraints are not recomputed when web inputs change.

Rig transforms, layout and script output are sampled at export time using the initial input values. For [fully weighted vector rigs](LiveRig.md), an additive rotation on the common root can respond to a numeric input even while paused. Vector mesh paths use discrete samples and raster meshes keep the first warp. The artboard scales to fit its viewport. Use the native SwiftUI player to load a compact archive directly or evaluate scripts and layouts at runtime.

The generator embeds escaped JSON and generated SVG. The fixed player handles that data without executing author-entered source. The page uses inline CSS and JavaScript, SVG animation, shadow DOM and pointer events. Site policies blocking inline code can prevent playback.

## Verify locally

```sh
Scripts/refresh-web.sh --check
npm ci --prefix Examples/Piplo
node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html
xcrun swift Scripts/check-modules.swift
```

The refresh check compares checked-in players against new exports from the editable packs. Run `Scripts/refresh-web.sh --write` after a player change to rebuild the standalone examples, gallery, Piplo runtime and offline game. Review any associated size tables before release. The Node suite uses Chrome and Piplo’s locked Playwright dependency to exercise pointer handling, opacity, slow playback caps, browser stalls and resuming offline playback.

The site tests read files in `web/` by default. They cover keyboard seeking, a phone-sized gallery, guide search, video seeking, and Pip's state changes. To check the published pages with read-only requests, run `HIVE_SITE_URL=https://hive.vimanyusharma.com node --test Scripts/check-site.mjs`.

The module check imports Pip, Kite and Chase in WebKit through a temporary loopback server. It verifies isolated clocks, input handling, scrubbing to the fall, destruction and remounting. The standalone WebKit check renders the page offscreen, compares animation frames and tests transitions and a click. Its snapshot is saved to `.build/snapshots/Pip-WebKit.png`. Other browser engines and host policies need separate testing.

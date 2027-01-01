# JavaScript and offline web playback

## Pick a starting point

| Goal | First step | Expected result |
| --- | --- | --- |
| See an animation without installing anything | Open [Pip.html](../Examples/Pip/Pip.html) in a browser. | Hover over Pip to listen, click to hop, move away to return to the greeting. |
| Edit an existing example | From the repository root run `./hive web` and visit [the playground](http://127.0.0.1:8000/Web/). | Three interactive scenes. Edit [main.js](../Examples/Web/main.js) and reload. Stop the server with Control-C. |
| Add motion to an existing site | Choose **Export → JavaScript module** in Hive or copy [Pip.js](../Examples/Pip/Pip.js). | One self-contained ES module for the current artboard. No runtime installation. |
| Integrate with React | Copy the [Mascot component](../Examples/Web/README.md#add-pip-to-a-react-screen). | One player per mounted component, disposed on unmount. |
| Render a Hive project directly in SwiftUI | Follow the [native integration guide](iOS.md). | Load a `.hive` or `.hivepack` from an app or package bundle. |

The local server command needs Python 3.7 or later. `./hive doctor web` checks that setup. To serve it directly without the shortcut, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory Examples` from the repository root. If you see “Port 8000 is in use” or “Address already in use”, try `./hive web 8100` and visit [the alternate port](http://127.0.0.1:8100/Web/).

## Import one character

Start with an empty directory. Save [Pip.js](../Examples/Pip/Pip.js) and this `index.html` side by side. From **that directory**, run `python3 -m http.server 8000 --bind 127.0.0.1` and open [http://127.0.0.1:8000/](http://127.0.0.1:8000/). If the port is busy, change it in both the command and URL.

```html
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>My first Hive character</title>
<div id="character" style="width:240px; aspect-ratio:1"></div>
<button id="jump">Jump</button>
<button id="pause">Pause</button>
<script type="module">
  import mountPip from "./Pip.js"

  const pip = mountPip(document.querySelector("#character"), {
    autoplay: false,
    label: "Pip the red panda"
  })
  console.log(pip.state, pip.clips, pip.inputs)
  document.querySelector("#jump").onclick = () => {
    if (pip.fire("Jump")) pip.play()
  }
  document.querySelector("#pause").onclick = () => pip.pause()
</script>
</html>
```

Pip appears still. The console shows **Hello**, the clips **Hello**, **Hop** and **Listen**, and the inputs **Jump** and **Hover**. Select **Jump** and watch for a hop followed by normal playback. **Pause** holds the current pose. Starting paused gives the user control over motion. A visible button also makes the action available from the keyboard.

To use your own export, replace the import path, match the artboard's aspect ratio and give the scene a meaningful label. Use the input names printed by your export. The default export is a mount function. It requires an existing `HTMLElement`. Calling it twice appends two stages. Store the returned instance and call `destroy()` during teardown, before removing or reusing the host.

## Understand the two clocks

For automatic playback, omit the `autoplay` option or call `play()`. To drive the player yourself, pause it and pass **elapsed seconds** between poses to `advance`. A 30 fps host can step one frame with `advance(1 / 30)`. Calling both on the same player advances it twice.

For a predictable pose in a single timeline, pause, call `clip("Hop")` and advance by the desired time. Each successful `clip` call starts that timeline at zero and bypasses the graph. Use the [Midnight Sprint example](../Examples/Web/README.md#put-one-animation-in-your-page) to see repeatable frame selection. To reproduce a state-machine path, reset the graph and replay inputs in order. Each advance evaluates one transition, so a single large step cannot stand in for a sequence of events.

## Choose the deployment format

- **One file to open locally.** Choose **Export → Interactive web page**. It includes the graph, timelines and pointer listeners. No server or CDN is required.
- **One artboard to embed in a page.** Import an exported JavaScript module over HTTP or use a bundler. The module contains sampled artwork. It cannot load arbitrary HivePack files.
- **Three scenes and source to share.** Run `python3 Scripts/build-web-demo.py` from the repository root. Open `dist/Playground.html` offline or extract `dist/Hive-Web.zip` and read `Web/README.md`. Use `--output-dir "path/to/folder"` for a separate destination. Rebuild after editing the source.
- **Multiple scenes in one app.** The repository’s [Piplo exporter](../Scripts/export-piplo.sh) uses the internal Swift exporter’s `.sharedModule` format. Its generated modules import an adjacent `runtime.js`. Ship them together to share a scheduler and a cache for compatible Canvas clips.

## Control playback cost

Each mounted copy has independent timing, inputs and pointer targets. Copies from one module share one display callback. A single automatic player starts on SVG. When a second player mounts the same compatible clip, both [share Canvas paths and frames](WebChanges.md). The first player keeps its clock, inputs and current pose, even when paused. It stays on Canvas when its peer leaves. Set `renderer: "canvas"` to try Canvas immediately or `renderer: "svg"` to keep a separate SVG tree. Unsupported effects fall back to SVG. Check `player.renderer` again after a peer mounts or a state changes.

Current web exports accept `player.setFrameRates(30, 120)`. This targets 30 updates per second in the entry state and up to 120 for other states and transitions. Use `player.setFrameRates(30, 60)` for a lower interaction limit. Both settings preserve clip duration during normal playback. [Piplo’s measurements](RefreshRates.md) distinguish browser callback frequency from actual player advances. Input changes wake the player on the next display callback. Each character keeps its own elapsed time. After a stall the scheduler limits a single display callback gap to 250 ms, so playback can lag wall time. Use a host clock for synchronization with external media. Direct `advance(seconds)` calls bypass the caps. Omit the call or pass zero to follow the display rate.

Automatic playback skips drawing while a player or grid is outside the viewport, including a margin of 100 CSS pixels, or inside a hidden container. Its clock, inputs and transitions continue, and the current pose is drawn when the stage returns. A direct `advance(seconds)` call always draws. Browsers without `IntersectionObserver` draw every update.

Read `player.updates` for the cumulative count of animation advances, `player.frameRate` for the current cap and `player.renderer` for the active backend. The update count does not measure presented frames. Older self-contained exports must be regenerated to use these controls.

### Draw a synchronized grid

Use `mount.grid` for a repeating background or a crowd that moves in unison. Hive draws one tile per update and repeats it across a single visible canvas. The group has one clock and one accessible image label. Use separate `mount` calls for individual pointer targets, inputs, transitions or timing.

```html
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>Waving red pandas</title>
<button id="toggle">Play</button>
<div id="crowd" style="width:100%"></div>
<script type="module">
    import mount from "./Pip.js"
    const crowd = mount.grid(document.querySelector("#crowd"), {
        count: 1000, columns: 40, clip: "Hello", label: "Waving red pandas",
        autoplay: !matchMedia("(prefers-reduced-motion: reduce)").matches
    })
    const toggle = document.querySelector("#toggle")
    function refresh() { toggle.textContent = crowd.paused ? "Play" : "Pause" }
    toggle.onclick = () => {
        if (crowd.paused) crowd.play()
        else crowd.pause()
        refresh()
    }
    refresh()
</script>
</html>
```

Give the host a width. The canvas follows that width and calculates height from the artboard and number of rows. A partial last row leaves its unused cells transparent. `count` must be a positive integer. Omit `columns` for the square root of `count` rounded up, or supply an integer from 1 through `count`. Each axis supports up to 4,096 cells. The backing bitmap is limited to 4,096 pixels per axis, so very large displays can look softer.

The grid plays the selected export timeline by default. `clip` selects a timeline by name and bypasses the state machine. `autoplay` defaults to true. Read `time` in seconds or step a paused grid with `advance(seconds)`. `destroy()` stops playback, removes the canvas and disconnects its resize observer.

Check `typeof mount.grid === "function"` for older exports and SVG-only modules. An unsupported clip (for example Pip’s **Listen**) or missing Canvas support throws before mounting. Use individual players for the SVG fallback. Try the [Pip parade demo](../Examples/Pip/README.md#try-a-synchronized-crowd) locally.

## Host controls

The standalone interactive page exposes `window.hive`. If you embed it in a same-origin iframe, read `iframe.contentWindow.hive` after the iframe loads. A module returns the instance directly and creates no global. The multi-scene playground keeps its players local to [main.js](../Examples/Web/main.js).

Open [Pip.html](../Examples/Pip/Pip.html) and try this sequence in its browser console.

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

- `state`, `time`, `paused`, `clips` and `inputs` expose the active state name, elapsed seconds since entering it, pause flag, timeline names and input names. Elapsed time keeps increasing across loops. A transition starts a new elapsed clock.
- `set(name, value)` updates a numeric or Boolean input. `fire(name)` sends a one-update trigger. Both return a success flag.
- While paused, current exports apply a changed input immediately to just the SVG properties it controls. Repeated values skip redundant writes. The final binding to a property takes precedence. This lets a game drive a needle and charge bar from its own clock. Re-export existing modules to pick up this optimization.
- `pause()` stops the animation clock. `advance(seconds)` steps the graph once, including while paused. `play()` resumes display updates.
- `clip(name)` selects a single timeline without graph transitions. It returns false for an unknown name. `reset()` restores the entry state and initial inputs. With no graph, the selected timeline starts by default.

## Pointer events

A press remembers its original layers across clip transitions. Releasing outside the scene, cancelling the pointer or switching windows sends **Pointer up** to those layers. A drag of six CSS pixels or more suppresses the click. Layers and groups with zero opacity let presses through to visible artwork underneath.

## Differences from native playback

Both web formats embed a separate SVG per timeline. This trades asset size for standalone playback. State changes use an opacity transition between images. The native player blends property values. The page supports pointer actions, transition guards, timing and simple transform, opacity, blur and shape bindings. Dynamic width and height work for rectangles, ellipses and images. Gradient coordinates, masks, layout, meshes and constraints are not recomputed when web inputs change.

Rig transforms, layout and script output are sampled at export time using the initial input values. For [fully weighted vector rigs](LiveRig.md), an additive rotation on the common root can respond to a numeric input even while paused. Vector mesh paths use discrete samples and raster meshes keep the first warp. The artboard scales to fit its viewport. Use the native SwiftUI player to load a compact archive directly or evaluate scripts and layouts at runtime.

The generator embeds escaped JSON and generated SVG. The fixed player handles that data without executing author-entered source. The page uses inline CSS and JavaScript, SVG animation, shadow DOM and pointer events. Site policies blocking inline code can prevent playback.

## Troubleshoot by symptom

| Symptom | Diagnosis and recovery |
| --- | --- |
| A blank area or missing controls | Open the Network panel. Check that the page and each module returned 200, and the module response contains JS. A dev server can return a 200 HTML fallback. Check filename case and the directory being served. |
| Module import blocked, CORS or incorrect MIME type | For local ES modules use a loopback HTTP server. Serve JavaScript as `text/javascript` and load the entry with `type="module"`. If another origin hosts the module, configure that server to allow the page’s origin. For offline playback use the self-contained page. |
| “Pass the host element to mount().” | Inspect the selector result. Mount after the element exists. A module script in the HTML or a React effect provides a reliable mount point. |
| The stage exists but the character is invisible | Check `host.getBoundingClientRect()`. A zero-height or hidden parent can leave no drawing area. Set width and height or width and aspect ratio. |
| No `window.hive` or a missing `runtime.js` | Use the return value of the module mount function. Shared modules need the matching runtime beside them. Standalone JS exports contain their own player. |
| `fire` returns false or a successful call shows no motion | Check case and type. Only trigger inputs accept `fire`. If paused, call `advance(0)` to process the queued input, then advance time to display the motion. A valid trigger may be consumed without a matching transition. Call `reset()` to exit standalone clip mode. |
| Restart jumps back to an unexpected pose | `reset()` restores initial inputs and the entry clip. A prior `clip()` selection is lost. Reapply the clip after reset. Both operations preserve the web player's pause state. |
| Progress is too fast or the same screen slows down after navigation | Give each player one clock. Cancel custom animation callbacks and call `destroy()` in router or component cleanup. Repeated mounts leave extra players until explicitly destroyed. |
| Node or React Native reports a missing DOM API | Mount on a client that provides DOM and SVG APIs, such as a browser or a WebView. Apple hosts can use [HiveKit](iOS.md). |
| Content security policy blocks the standalone page | Inspect the browser’s blocked resource message. Prefer a module imported from your app’s permitted JavaScript entry and verify styling and embedded asset policies during deployment. |
| An older export lacks `setFrameRates` | Regenerate the module from its editable master. Check for stale asset caches and deploy matching shared modules and runtime together. |

## Verify locally

To verify the developer examples, use Python 3, Node 24 and Chrome. From the repository root, run these commands. They build a temporary ZIP, serve its contents on loopback, open the offline page with networking disabled and run the documented HTML and React examples.

```sh
npm ci --prefix Examples/Piplo
node --test Scripts/check-web-starter.mjs
```

For the broader suite on a Mac with Xcode, use the same installation and run the following.

```sh
Scripts/refresh-web.sh --check
node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html
xcrun swift Scripts/check-modules.swift
```

The refresh check compares checked-in players against new exports from the editable packs. Run `Scripts/refresh-web.sh --write` after a player change to rebuild the standalone examples, gallery, Piplo runtime and offline game. Review any associated size tables before release. The Node suite uses Chrome and Piplo’s locked Playwright dependency to exercise pointer handling, opacity, slow playback caps, browser stalls and resuming offline playback.

The site tests read files in `web/` by default. They cover keyboard seeking, a phone-sized gallery, guide search, video seeking, and Pip's state changes. To check the published pages with read-only requests, run `HIVE_SITE_URL=https://hive.vimanyusharma.com node --test Scripts/check-site.mjs`.

The module check imports Pip, Kite and Chase in WebKit through a temporary loopback server. It verifies isolated clocks, input handling, scrubbing to the fall, destruction and remounting. The standalone WebKit check renders the page offscreen, compares animation frames and tests transitions and a click. Its snapshot is saved to `.build/snapshots/Pip-WebKit.png`. Other browser engines and host policies need separate testing.

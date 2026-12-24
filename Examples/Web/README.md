# Hive JavaScript starter

Open **Playground.html** from the extracted ZIP to try all three animations offline. Each JavaScript file includes one scene and the browser player. No package installation or API token is needed.

## Embed Midnight Sprint

The wide scene follows a zombie chasing a runner past a pumpkin. Click the scene to pause or resume. Drag the timeline to inspect a frame, then press **Play** to continue or **Restart** to replay from the beginning. **Pause all** stops all three players. If your device requests reduced motion, the playground starts paused.

Copy **Chase.js** from the Chase folder beside your page. The module contains one 6.4-second loop called **The chase** at 30 fps. It uses no state machine inputs.

```html
<div id="scene" style="width:100%; aspect-ratio:16/9"></div>
<button id="replay">Replay</button>
<script type="module">
  import mountChase from "./Chase.js"

  const chase = mountChase(document.querySelector("#scene"), {
    autoplay: !matchMedia("(prefers-reduced-motion: reduce)").matches,
    label: "A zombie chases a runner and trips over a pumpkin."
  })
  document.querySelector("#replay").addEventListener("click", () => {
    chase.reset()
    chase.play()
  })
</script>
```

To display an exact pose, call `chase.pause()`, `chase.reset()` and then `chase.advance(2.5)`. The last call advances by 2.5 seconds. Call `chase.play()` to resume and `chase.destroy()` when removing the player.

## Use a character in your page

Copy **Pip.js** from the Pip folder beside your page. In a web project, use the following HTML.

```html
<div id="pet" style="width:240px; aspect-ratio:1"></div>
<button id="jump">Jump</button>
<script type="module">
  import mountPip from "./Pip.js"

  const pip = mountPip(document.querySelector("#pet"), { label: "Pip the red panda" })
  document.querySelector("#jump").addEventListener("click", () => pip.fire("Jump"))
</script>
```

For Breezy, import **Kite.js** instead. It has one clip called **Sea breeze**. Use `kite.pause()`, `kite.play()` and `kite.reset()` to control the flight. The Jump trigger belongs to Pip. Each player lists its own `clips` and `inputs`.

The [working example](main.js) mounts all three scenes with independent playback controls. To run the separate source files, serve the extracted ZIP directory or the repository's Examples directory over HTTP.

```sh
python3 -m http.server 8000 --bind 127.0.0.1
```

Open [the playground](http://127.0.0.1:8000/Web/). Browsers can restrict imports between local files. The standalone **Playground.html** includes its own modules to work offline.

## React in the browser

Copy Pip.js beside the component. Mount after the DOM element exists and dispose when the component unmounts.

```jsx
import { useEffect, useRef } from "react"
import mountPip from "./Pip.js"

export default function Mascot() {
  const host = useRef(null)
  const player = useRef(null)
  useEffect(() => {
    const pip = mountPip(host.current, { label: "Pip the red panda" })
    player.current = pip
    return () => {
      pip.destroy()
      player.current = null
    }
  }, [])
  return (
    <>
      <div ref={host} style={{ width: 240, aspectRatio: "1" }} />
      <button onClick={() => player.current?.fire("Jump")}>Jump</button>
    </>
  )
}
```

The module targets browser DOM, SVG and animation APIs. In a native app, use an embedded browser with JavaScript enabled or an appropriate native player. A headless Node process and React Native views alone do not supply those browser APIs.

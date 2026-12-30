# Hive JavaScript starter

Try three animations with ordinary HTML and JavaScript. A browser is enough for the offline demo. To edit the source, use a local HTTP server. The player needs no package install, account or API key.

## Get a working page

| Starting point | What to do |
| --- | --- |
| Downloaded `Hive-Web.zip` | Extract it and double-click `Playground.html`. This file works offline and can be moved on its own. |
| Source checkout | From the repository root, run `./hive web`. With Python alone use `python3 -m http.server 8000 --bind 127.0.0.1 --directory Examples`. |
| Editing the extracted ZIP | In the folder containing `Playground.html`, run `python3 -m http.server 8000 --bind 127.0.0.1`. |

For either server, visit [http://127.0.0.1:8000/Web/](http://127.0.0.1:8000/Web/). Stop the server with Control-C. If the terminal reports “Port 8000 is in use” or “Address already in use”, choose another port. For example, run `./hive web 8100` from the checkout and visit [http://127.0.0.1:8100/Web/](http://127.0.0.1:8100/Web/).

You should see **Midnight Sprint**, **Pip the red panda** and **Breezy the kite**. Reduced motion starts them paused. Try the following steps.

1. Press **Pause all** if the scenes are running. Tab to the Midnight Sprint slider. End selects frame 191 at 6.37 seconds and Home selects frame 0. The loop lasts 6.40 seconds.
2. Press **Jump**. Pip should hop and continue playing while the other two scenes stay paused.
3. Change the text of the Jump control in [index.html](index.html) and reload the served page. Trace the button handler in [main.js](main.js). The offline page is a standalone snapshot. Edits to these files only affect the served source.

The `Web`, `Chase`, `Pip` and `Kite` folders are siblings. Serve their parent directory so the imports in `Web/main.js` can reach all three modules. If you see the setup instructions instead of artwork, check that each file in the browser's Network panel returns JavaScript with a successful status. Opening the source `Web/index.html` via `file:` can block imports.

For a synchronized crowd, open [Pip parade](http://127.0.0.1:8000/Pip/Grid.html) on the same server. Choose 100, 500 or 1,000 copies. The [source](../Pip/Grid.html) uses `mount.grid` to repeat one animated drawing across one canvas. Use separate `mount` calls when each character needs independent controls.

## Put one animation in your page

Copy [Chase.js](../Chase/Chase.js) next to a new `index.html`. Paste this into the page and serve that folder over HTTP. Open [the root of the server](http://127.0.0.1:8000/) for this two-file example.

```html
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>My first Hive timeline</title>
<div id="scene" style="width:100%; aspect-ratio:16/9"></div>
<button id="replay">Replay</button>
<button id="freeze">Show frame 75</button>
<script type="module">
  import mountChase from "./Chase.js"

  const chase = mountChase(document.querySelector("#scene"), {
    autoplay: false,
    label: "A zombie chases a runner and trips over a pumpkin."
  })
  document.querySelector("#replay").onclick = () => {
    chase.reset()
    chase.play()
  }
  document.querySelector("#freeze").onclick = () => {
    chase.pause()
    chase.reset()
    chase.advance(75 / 30)
  }
</script>
</html>
```

The player starts paused. **Show frame 75** displays the pose at 2.5 seconds. `advance` is relative, so resetting first makes repeated clicks land on the same pose. **Replay** restarts the 30 fps loop. In a single-page app, call `chase.destroy()` when removing the component.

## Choose a character

| Module | Timeline names | Try this |
| --- | --- | --- |
| [Pip.js](../Pip/Pip.js) | Hello, Hop, Listen | Set Hover to 1 to listen or fire Jump for a hop. Set Hover to 0 to return to Hello after the hop. |
| [Kite.js](../Kite/Kite.js) | Sea breeze | Pause, reset and advance to inspect the animated tail. |
| [Chase.js](../Chase/Chase.js) | The chase | Use the slider in [main.js](main.js) to seek across the loop without remounting. |

Use the editor’s **Export → JavaScript module** to generate your own file. Change the import, set the host's aspect ratio to match your artboard and update the accessible label. Log `player.clips` and `player.inputs` to find the exact names. A trigger such as Jump belongs to a particular state machine. A timeline with no inputs still supports playback and manual stepping.

## Add Pip to a React screen

In a React app that builds JSX, put [Pip.js](../Pip/Pip.js) beside this `Mascot.jsx` component. Import the default export and render `<Mascot />` in a client-side screen.

```jsx
import { useEffect, useRef } from "react"
import mountPip from "./Pip.js"

export default function Mascot() {
  const host = useRef(null)
  const player = useRef(null)

  useEffect(() => {
    const pip = mountPip(host.current, { autoplay: false, label: "Pip the red panda" })
    player.current = pip
    return () => {
      pip.destroy()
      player.current = null
    }
  }, [])

  function jump() {
    const pip = player.current
    if (pip?.fire("Jump")) pip.play()
  }

  return (
    <>
      <div ref={host} style={{ width: 240, aspectRatio: "1" }} />
      <button onClick={jump}>Jump</button>
      <button onClick={() => player.current?.pause()}>Pause</button>
    </>
  )
}
```

The effect creates one player after the host element exists. The cleanup closes that instance even if React mounts the component again. Keep the player in a ref across renders. In a framework with server components, mark the component as client-side. For a character list, give each item its own component and stable key.

## Diagnose the first failure

- **No image**. Confirm the import path and filename case. Inspect the host element's width and height. Both must be positive.
- **Visible but motionless**. Check `player.paused`. Call `play()` to animate or `advance(seconds)` to step by hand.
- **Jump does nothing**. Check the return value of `player.fire("Jump")`. A false result means this asset has no matching trigger. A true result queues input for the next update. A manually selected clip bypasses transitions until `reset()`.
- **Multiple images**. Mount once per host and destroy the old player before replacing it. An ordinary DOM removal alone leaves the player clock running.
- **No DOM in the host**. The web player uses browser APIs. A Node process or React Native view alone cannot draw the character. Use a browser, a WebView with JavaScript enabled or the SwiftUI player in an Apple app.

# Live rotation on a web rig

[Open Wind](../Examples/Wind/Wind.html) locally and move the slider. Pause to hold the wave still, then steer the flag through the same pose. This example uses a 16-bone chain, 81 mesh vertices and two influences per vertex.

The [editable HivePack](../Examples/Wind/Wind.hivepack) opens in Hive. The [JavaScript module](../Examples/Wind/Wind.js) runs in a browser with SVG support. Serve it beside an HTML file and give the host element a size.

```html
<div id="flag" style="width:100%;aspect-ratio:8/5"></div>
<input type="range" min="-45" max="45" value="0" aria-label="Wind angle">
<script type="module">
  import mount from "./Wind.js"
  const flag = mount(document.querySelector("#flag"))
  document.querySelector("input").addEventListener("input", event => {
    flag.set("Wind", event.target.valueAsNumber)
  })
</script>
```

The example page magnifies the center of the 960 × 600 stress-test artboard. The module alone shows the whole board. On Apple platforms, `HivePlayer.set("Wind", to: 12)` also works on standalone timelines. A state graph is optional.

## Authoring limits

1. Create a **Number** input. Put the [mesh](Mesh.md) on a solid vector leaf layer and place its root bone beside it under the same free-positioned parent. A layout may position the parent itself.
2. Weight every point to 100% across bones in that one tree. Key the joints as usual. Keep the root's position and pivot fixed across all clips.
3. Use one assignment on the root, such as `rotation = rotation + input("Wind")` or `rotation = rotation - 2 * input("Wind")`. A numeric factor can go on either side of the multiplication. Use ordinary angles in degrees within Hive's geometry limits.
4. Export the artboard as **JavaScript module** or **Interactive web page**. In a standalone page use `window.hive.set("Wind", 12)`. A paused player updates immediately. During playback the change is visible on the next step.

Hive evaluates the wave at the input's initial value. Each fully weighted vertex is a weighted sum of points in a common rotating frame. Rotating that sum around the root pivot gives the same result as rotating all its contributing points. The exporter adds a rotation binding for the change from the initial angle. It leaves the original project intact and embeds no executable author script.

The live rotation applies to the eligible mesh. Other artwork attached to a bone, arbitrary script expressions and changes to individual joints still use exported samples. Partial weights, multiple roots, conflicting property bindings, scripts on the mesh or intermediate bones, constraints on the board, image meshes, clipped artwork and gradients also fall back to sampled output. Path sampling retains [the existing size and step limits](Mesh.md). The native runtime remains the option for full script evaluation and mesh solving.

## Measured result

In [Chrome 159](LiveRig.json), both new exports matched the reference at every tested angle on all 60 frames. The earlier JavaScript module matched only at zero. Each column counts frames within 0.01 artboard units at all 32 outline samples.

| Export | 0° | +12° | −33.25° | +45° | Largest error | Bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Earlier Wind.js | 60 | 0 | 0 | 0 | 49.0311 | 118,970 |
| Current Wind.js | 60 | 60 | 60 | 60 | 0.00006815 | 120,792 |
| Current Wind.html before adding controls | 60 | 60 | 60 | 60 | 0.00006815 | 120,638 |

This check compares Hive's browser geometry with its native output for one rig. It measures neither rendering speed nor performance against another runtime.

## Reproduce the check

Use macOS, the project's Swift toolchain, Node.js and an installed Google Chrome. From the repository root, install Playwright Core if the web benchmark dependencies are absent.

```sh
npm install --prefix .build/web-bench --no-save playwright-core@1.65.2
swift test --filter LiveRigTests
Scripts/check-live-rig.sh
```

The script builds a fresh Wind fixture. It checks native vertices against independent scalar forward kinematics. In headless Chrome it measures the displayed SVG path and its complete transform stack, converting screen coordinates back to artboard units. Each pose uses 32 evenly spaced points along the outline. The pass limit is 0.01 artboard units at each sampled point. The test also checks a playing update, reset, invalid input and disposal.

Results are in `.build/live-rig/metrics.json`. To compare a **trusted** earlier Wind module, pass its path as the second argument after the dependency directory. For example, run `Scripts/check-live-rig.sh .build/web-bench .build/comparison/Wind.js` if that earlier build still exists. The old file is read only. The older rig benchmark counted literal paths in the asset, which cannot measure the effect of a runtime transform.

Run `node Scripts/build-wind-demo.mjs` after a passing check to refresh the three files in `Examples/Wind`. The controls are defined in [WindControls.html](../Scripts/WindControls.html).

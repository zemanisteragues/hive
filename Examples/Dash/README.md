# Graveyard Dash

[Play offline](Dash.html) or [open the source](Dash.hivepack) in Hive. Nia has to reach the gate before Moss catches her. Jump over pumpkins, duck under bats and collect every star along the way. No connection or additional assets are needed.

[![Nia and Moss racing in Graveyard Dash](Dash.png)](Dash.html)

## Play

| Action | Keyboard | Pointer or touch |
| --- | --- | --- |
| Start or continue | Space or Return | Play, Resume or Next stage |
| Jump | Space, ↑ or W | Jump or tap the road |
| Slide | ↓ or S | Slide |
| Pause or resume | P or Escape | Pause or Resume |
| Start over | R | Restart from pause |

Aim to press a little under half a second before you reach an obstacle. Slide in the air to land quickly. A collision costs a heart. You recover one heart between stages, up to your starting total. Stars start at 100 points and increase by 10 for each consecutive pickup in a stage, up to 200. Passing an obstacle adds 50. Each heart left at the gate earns another 250. The default course has 36 stars and a perfect score of 9,150. Best scores use local browser storage where available.

## Make your own course

1. In Hive choose **File → Open Graveyard Dash game**. Select the artboard in Layers. Click **Edit courses…** in the inspector.
2. Adjust lives, name a level and set its speed. Change an encounter to **Jump**, **Slide**, **Star** or **Rest**. You can add or remove encounters and levels. **Apply changes** creates a single undo step.
3. Use **Play game** to try your course. The timeline controls separately preview **Run**, **Jump**, **Slide** and **Tumble**. Save a compact project to keep everything editable.
4. Export **Interactive web page** for a single offline file or **JavaScript module** for your site.

The template accepts 1–5 lives, 1–8 levels, 1–40 encounters per level and speeds of 200–440 artboard pixels per second. Encounters are 390 pixels apart. Keep the original 960 × 540 artboard, actor groups, obstacle groups and four clips. Collision zones and movement are part of the runner. Resizing or reposing artwork does not resize its collision zone. Character transforms and opacity are sampled from the clips with up to 120 samples per clip. Scrolling, repeat positions and controls come from the player. Generic state machines, scripts, per-frame geometry changes and gameplay in .riv or video exports are outside this template.

## Embed

Serve the exported module from the same site as your page.

```html
<div id="game"></div>
<script type="module">
  import mount from "./Dash.js"
  const game = mount(document.querySelector("#game"), {
    onEvent(event) {
      if (event.type === "won") console.log(event.state.score)
    }
  })
  // Call game.destroy() before removing the host.
</script>
```

An embed listens for keys while focused. Select Play to focus it. The standalone page listens at the window and exposes the player as `window.hive`. Read `game.state` for a frozen snapshot. Call `game.action("play")`, `"jump"`, `"slide"`, `"pause"` or `"restart"` to drive it. For tests, mount with `{manual:true}` and call `game.advance(seconds)` in steps of up to 10 seconds. Losing focus pauses live play. The editor uses a temporary WebKit session.

## Rebuild and test

From the repository root, with the dependencies in [the benchmark setup](../../Docs/Benchmarks.md#repeat-the-measurements), run the following.

```sh
Scripts/export-dash.sh
node Scripts/check-game.mjs
node Scripts/benchmark-game.mjs
```

The first command regenerates the three exports and runs the editor's WebKit preview check. The second checks the physics, controls, level progression, results and independent embeds. The last command plays the whole game in real time. See [the measurements](../../Docs/GameLab.md).

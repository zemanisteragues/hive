# Build animations from a script

Use this guide to generate a Hive project with code, or to let an AI agent do it. The agent writes a short script, checks the result and looks at rendered frames, without opening an editor. [Hive on one page](Spec.md) is the reference it needs. Print it with `./hive spec`.

| Step | Command | Result |
| --- | --- | --- |
| Build | `node bounce.mjs` | `Bounce.hive` |
| Check | `./hive lint Bounce.hive` | A report that names each problem and its layer |
| Look | `./hive render Bounce.hive` | `Bounce-sheet.png`, a contact sheet of 12 frames |
| Edit by hand | `./hive studio`, then drop the file on the editor | The same project, editable |

`lint` and `render` need macOS 14 and Swift 6.2, like `./hive edit`. The script needs Node 22 or newer.

## A first scene

Save this as `bounce.mjs` in the checkout and run `node bounce.mjs`.

```js
import { scene, linear } from './lib/scene.mjs'

const s = scene({ name: 'Bounce', width: 640, height: 360, fps: 30, frames: 60, background: '#10131A' })
s.rect('sky', 'Sky', { x: 320, y: 180, width: 640, height: 360,
  gradient: linear(0.5, 0, 0.5, 1, [[0, '#1B2A49'], [1, '#3F6C8C']]) })
s.path('floor', 'Floor', 'M0 320 L640 320 L640 360 L0 360 Z', { fill: '#0B0E14' })
const ball = s.ellipse('ball', 'Ball', { x: 320, y: 80, width: 60, height: 60, fill: '#F25C54' })
s.keys(ball, 'y', [[0, 80, 'easeIn'], [30, 290, 'easeOut'], [60, 80]])
s.keys(ball, 'scaleY', [[0, 1], [28, 1, 'linear'], [30, 0.8, 'linear'], [32, 1], [60, 1]])
console.log(s.save(new URL('Bounce.hive', import.meta.url)))
```

## The scene module

[`lib/scene.mjs`](../lib/scene.mjs) fills in every layer field, gives layers and keys stable identifiers, and validates the project before it is saved.

| Call | What it does |
| --- | --- |
| `scene({ name, width, height, fps, frames, background, artboard, timeline, loop })` | Starts a project with one artboard and one timeline. |
| `s.rect`, `s.ellipse`, `s.polygon`, `s.star(id, name, fields)` | Adds a shape. `x` and `y` are its centre. |
| `s.path(id, name, d, fields)` | Adds a path. Write `d` in the parent's coordinates with absolute `M`, `L`, `C`, `Q` and `Z`. The module centres it. |
| `s.text(id, name, text, fields)` | Adds one line of text. |
| `s.group(id, name, fields)` | Adds a group. Pass it as `parent` to place layers inside it. |
| `s.keys(layer, prop, [[frame, value, easing]])` | Keys one property. The easing shapes the move to the next key. |
| `s.shots(layer, prop, { start: [[offset, value, easing]] })` | Keys a property in blocks. Each block ends on a hold, so the next one begins on a cut. |
| `s.show(layer, from, until)` | Makes a layer visible between two frames. |
| `s.camera(group, { start: [[offset, centreX, centreY, zoom, easing]] })` | Treats a group as a camera. Each block is one shot. |
| `s.save(file)`, `s.project()` | Validates, then writes the file or returns the project. |
| `linear(x1, y1, x2, y2, [[offset, colour]])`, `mirror(d, axis)` | Makes a gradient. Flips path data left to right. |

Every shape takes `parent` and `pivot: [x, y]` beside the fields in the spec. The pivot is in the parent's coordinates, like `x` and `y`. Easings are `linear`, `hold`, `ease`, `easeIn`, `easeOut`, `easeInOut` or `[x1, y1, x2, y2]`.

## Read a lint report

```text
Bounce.hive · Bounce
Artboard 1 · 640 × 360 · 3 layers
  Timeline 1 · 60 frames at 30 fps (2.00 s) · 2 tracks · 8 keys · loop
error    Artboard 1 › Timeline 1 › “Ball” y: the key at frame 75 is outside the timeline (0–60).
warning  Artboard 1 › “Floor”: the layer never overlaps the artboard (640 × 360) in any timeline.
1 error, 1 warning
```

| Level | Meaning | Examples |
| --- | --- | --- |
| `error` | Hive will not open the file. | A value out of range, a colour that is not a colour, a missing parent, a key past the end, two keys on one frame, a track for a missing layer |
| `warning` | The file opens, but something can never be seen. | A track whose keys are all equal, a layer whose opacity stays at 0, a layer that never overlaps the artboard, a shape with no fill or stroke, an empty group |
| `note` | The project uses something Hive Studio cannot edit. | Radial gradients, constraints, layout, layer scripts, more than 500 layers |

When two layers share a name, the report adds the identifier, as in `“Eye” (right)`. Layers marked `hidden` are treated as deliberate and are not reported. Visibility is sampled at every key and between keys, with state machine inputs at their defaults.

## Render frames

| Command | Output |
| --- | --- |
| `./hive render Scene.hive` | `Scene-sheet.png` in the current folder: 12 evenly spaced frames, 480 pixels wide each, labelled with frame and time |
| `./hive render Scene.hive --frames 0,45,90 --out check.png` | A contact sheet of those frames |
| `./hive render Scene.hive --frames 45 --out frame.png` | That frame alone, at the artboard's size |
| `./hive render Scene.hive --every 10 --out frames` | One PNG per frame in `frames`, named `Scene-` and the frame number |

Use `--count N` for N evenly spaced frames, `--width PX` for the width of each frame, `--columns N` for the sheet, and `--artboard NAME` or `--timeline NAME` when a project has several. An `--out` that ends in `.png` gets one image. Any other `--out` is a folder of frames.

## Techniques

- **Shots.** Put the whole scene in one group and drive it with `s.camera`. A cut is a held key, so one file can hold a sequence of shots.
- **Swaps.** Colour, path shape and text cannot be keyed. Draw each variant as its own layer and switch them with `s.show`.
- **Parts that move together.** Give them a group and key the group. Set the group's `pivotX` and `pivotY` to the joint it turns about.
- **Soft shapes.** Hive Studio has no radial gradient, and `blur` is a glow. Stack a few shrinking, faint ellipses for mist or a soft light.
- **Loops.** End each track on the value it starts with, or let the last shot hold until the timeline restarts.

After each change, run `lint`, then `render` the frames around the change and look at the image. Rendering a contact sheet of a 28-second, 275-layer scene takes under two seconds.

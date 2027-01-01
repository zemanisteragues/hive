# Hive on one page

Print this page with `./hive spec`. It covers what a script or an AI agent needs to write a Hive animation, check it and look at it. The [agent guide](Agents.md) walks through an example, and the [data dictionary](DataDictionary.md) lists every field.

## The loop

```sh
node my-scene.mjs                      # build My.hive with lib/scene.mjs
./hive lint My.hive                    # what is wrong, and where
./hive render My.hive                  # My-sheet.png, 12 frames on one image
./hive render My.hive --frames 0,45,90 --out frames   # one PNG per frame
```

`lint` exits 1 when the project has errors. Add `--strict` to fail on warnings too. `render` needs a Mac. It draws with the same renderer as the editor and never opens a window.

## Project

A `.hive` file is JSON. A `.hivepack` is the same JSON, compressed.

```
project   { version: 1, name, boards: [artboard] }
artboard  { id, name, width, height, background, layers: [layer], clips: [timeline], machine }
timeline  { id, name, fps, duration, loop, tracks: [track] }
track     { id, layerId, prop, keys: [key] }
key       { id, frame, value, easing }
```

- `duration` is in frames, and keys may sit on frames `0` to `duration`. `loop` is `loop`, `once` or `pingpong`.
- Identifiers are unique within their artboard, and key identifiers within their timeline.
- Colours are `#RRGGBB`, `#RRGGBBAA` or `none`.
- A layer without a track keeps the value in the layer. Before a track's first key and after its last, the track holds that key's value.
- `machine` holds the state machine. Use `{ entry: "", states: [], inputs: [], transitions: [], listeners: [], bindings: [] }` for plain playback.

## Layers

`layers` is one flat list. Later layers paint over earlier ones. A layer with `parentId` is drawn inside its parent and moves, scales and fades with it. List a parent before its children.

| `type` | Draws | Uses |
| --- | --- | --- |
| `rect` | A rectangle | `width`, `height`, `radius` |
| `ellipse` | An ellipse | `width`, `height` |
| `polygon`, `star` | A regular shape | `width`, `height`, `sides`, `innerRadius` |
| `path` | SVG path data | `d` |
| `text` | One line, centred | `text`, `fontSize`, `fontFamily`, `fontWeight` |
| `image` | An embedded PNG | `imageData`, `width`, `height` |
| `group` | Nothing itself | Children |
| `bone` | Nothing when exported | Meshes bound to it |

- `x` and `y` place the **centre** of the layer in its parent's coordinates. The origin is the top left, and y grows downwards.
- Path data is relative to that centre. Keep `width` and `height` equal to the outline's box, because gradients use them.
- Transforms apply in this order: scale, then skew, then rotate (degrees, clockwise), about the point `pivotX`, `pivotY` measured from the centre.
- Paint: `fill`, `gradient`, `stroke`, `strokeWidth`, `lineCap` (`butt`, `square`, `round`), `lineJoin` (`round`, `bevel`, `miter`), `evenOdd`.
- `gradient` is `{ type: "linear", x1, y1, x2, y2, stops: [{ offset, color }] }`, with points as fractions of the layer's box. `radial` works in the Mac editor only.
- `opacity` runs from 0 to 1. `hidden` removes the layer. `blur` adds a glow in the fill colour. `clip` crops a layer and its children to its box.
- `blend` is `Normal`, `Multiply`, `Screen`, `Overlay` or `Add`.
- A file must give every layer all of these fields. `lib/scene.mjs` fills in the defaults.

## Motion

A track animates one of these properties on one layer:

`x` `y` `width` `height` `rotation` `scaleX` `scaleY` `skewX` `pivotX` `pivotY` `opacity` `strokeWidth` `radius` `blur`

Colour, path shape and text cannot be keyed. To change them, stack variants and switch their `opacity` with `hold` keys.

A key's `easing` shapes the move to the **next** key:

| Easing | JSON |
| --- | --- |
| Linear | `{ "linear": {} }` |
| Hold until the next key, then jump | `{ "hold": {} }` |
| Presets | `{ "ease": {} }`, `{ "easeIn": {} }`, `{ "easeOut": {} }`, `{ "easeInOut": {} }` |
| Cubic Bézier | `{ "cubic": { "_0": x1, "_1": y1, "_2": x2, "_3": y2 } }`, with x from 0 to 1 |

## Limits

| | Hive for Mac, players | Hive Studio |
| --- | --- | --- |
| Artboard side | 1,000,000 | 4,096 pixels |
| Layers per artboard | No fixed limit | 500 |
| Keys per timeline | No fixed limit | 20,000 |
| File size | 256 MiB | 8 MiB |
| Frame rate, duration | 1–240 fps, 1–1,000,000 frames | The same |

Studio also declines radial gradients, constraints, automatic layout, layer scripts and runner games. `./hive lint` adds a note for each.

---
name: hive
description: Build, check and render Hive 2D vector animations from a script. Use when asked to create or change a .hive animation, to find out why a Hive project will not open, or to see frames of one without opening an editor.
---

# Hive animations

Work from the root of a Hive checkout. A Hive project is one JSON file, `.hive`. Do not write that JSON by hand: every layer needs about 30 fields. Build it with `lib/scene.mjs`.

## Workflow

1. Run `./hive spec` once and read it. It is the whole format on one page.
2. Write a Node script that imports `./lib/scene.mjs`, adds layers and keys, and ends with `s.save(...)`. Run it with `node`.
3. Run `./hive lint FILE`. Fix every `error`. Read each `warning`: it names a layer or track that can never be seen.
4. Run `./hive render FILE --out sheet.png` and look at the image. For a closer look, pass `--frames 40,45,50`, or `--frames 45 --out frame.png` for one full-size frame.
5. Change the script and repeat from step 2. Never edit the `.hive` file directly.

`lint` and `render` need macOS with Swift 6.2. The first run compiles Hive and takes a few minutes. Later runs take seconds.

## Rules that prevent most mistakes

- `x` and `y` are the centre of a layer, in its parent's coordinates. y grows downwards.
- Later layers paint over earlier ones. Add a parent before its children.
- Write path data in the parent's coordinates with absolute `M`, `L`, `C`, `Q` and `Z`. `s.path` centres it.
- Rotation is in degrees, clockwise, about `pivot`.
- Only these can be keyed: `x`, `y`, `width`, `height`, `rotation`, `scaleX`, `scaleY`, `skewX`, `pivotX`, `pivotY`, `opacity`, `strokeWidth`, `radius`, `blur`. To change colour, shape or text, draw variants and switch them with `s.show`.
- A key's easing shapes the move to the next key. `hold` keeps the value, then jumps.
- For Hive Studio, stay within 500 layers, 20,000 keys and linear gradients.

## Example

```js
import { scene } from './lib/scene.mjs'

const s = scene({ name: 'Bounce', width: 640, height: 360, fps: 30, frames: 60, background: '#10131A' })
const ball = s.ellipse('ball', 'Ball', { x: 320, y: 80, width: 60, height: 60, fill: '#F25C54' })
s.keys(ball, 'y', [[0, 80, 'easeIn'], [30, 290, 'easeOut'], [60, 80]])
console.log(s.save(new URL('Bounce.hive', import.meta.url)))
```

See `Docs/Agents.md` for the full list of calls, how to read a lint report, and techniques for camera shots and swaps.

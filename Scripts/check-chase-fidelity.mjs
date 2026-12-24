// Compare full-resolution, opaque RGB buffers at each exact source frame.
// Run through check-chase-fidelity.sh to render the native PNGs first.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [, , modules, out] = process.argv;
const require = createRequire(resolve(modules, "package.json"));
const { createCanvas, Path2D, DOMMatrix, loadImage } = require("@napi-rs/canvas");
const { default: loadRive } = await import(pathToFileURL(require.resolve("@rive-app/canvas-advanced")));
globalThis.document = { createElement: () => createCanvas(1, 1) };
globalThis.Path2D = Path2D;
globalThis.DOMMatrix = DOMMatrix;
const rive = await loadRive({
  wasmBinary: readFileSync(require.resolve("@rive-app/canvas-advanced/rive.wasm")),
});
const file = await rive.load(new Uint8Array(readFileSync("Examples/Chase/Chase.riv")));
assert.equal(file.artboardCount(), 1);
const board = file.defaultArtboard();
const clip = board.animationByIndex(0);
const animation = new rive.LinearAnimationInstance(clip, board);
const width = 960, height = 540, fps = 30, count = 192;
assert.equal(board.bounds.maxX, width);
assert.equal(board.bounds.maxY, height);
assert.equal(clip.fps, fps);
assert.equal(clip.duration, count);

const canvas = createCanvas(width, height);
const native = createCanvas(width, height).getContext("2d");
const renderer = rive.makeRenderer(canvas);
const samples = [];
const pixelCount = width * height;
let absolute = 0, squared = 0, large = 0;
for (let frame = 0; frame < count; ++frame) {
  // Avoid accumulated clock error between the two engines.
  animation.time = frame / fps;
  animation.apply(1);
  board.advance(0);
  renderer.clear();
  board.draw(renderer);
  renderer.flush();
  rive.resolveAnimationFrame();
  const image = await loadImage(join(out, frame + ".png"));
  assert.equal(image.width, width);
  assert.equal(image.height, height);
  native.drawImage(image, 0, 0);
  const a = native.getImageData(0, 0, width, height).data;
  const b = canvas.getContext("2d").getImageData(0, 0, width, height).data;
  let sum = 0, high = 0, square = 0;
  for (let i = 0; i < a.length; i += 4) {
    if (a[i + 3] !== 255 || b[i + 3] !== 255) throw Error("Unexpected transparency");
    const r = Math.abs(a[i] - b[i]), g = Math.abs(a[i + 1] - b[i + 1]), blue = Math.abs(a[i + 2] - b[i + 2]);
    sum += r + g + blue;
    square += r * r + g * g + blue * blue;
    if (Math.max(r, g, blue) > 10) high++;
  }
  samples.push({ frame, mae: sum / (pixelCount * 3), pixelsOver10: high });
  absolute += sum;
  squared += square;
  large += high;
}
const pixels = count * pixelCount;
const summary = {
  rive: require("@rive-app/canvas-advanced/package.json").version,
  canvas: require("@napi-rs/canvas/package.json").version,
  width, height, fps, frames: count, pixels,
  meanAbsoluteChannelError: absolute / (3 * pixels),
  rootMeanSquaredChannelError: Math.sqrt(squared / (3 * pixels)),
  worstFrameByMAE: samples.reduce((a, b) => a.mae > b.mae ? a : b),
  percentPixelsAnyChannelDiffAbove10: 100 * large / pixels,
};
console.log(summary);
writeFileSync(join(out, "metrics.json"), JSON.stringify({ summary, samples }, null, 2) + "\n");
animation.delete();
renderer.delete();
board.delete();
file.delete();

// Optional check using the same Canvas Advanced installation as the pixel benchmark.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [, , modules, out] = process.argv;
const require = createRequire(resolve(modules, "package.json"));
const { createCanvas, Path2D, DOMMatrix } = require("@napi-rs/canvas");
const { default: loadRive } = await import(pathToFileURL(require.resolve("@rive-app/canvas-advanced")));
globalThis.document = { createElement: () => createCanvas(1, 1) };
globalThis.Path2D = Path2D;
globalThis.DOMMatrix = DOMMatrix;
const rive = await loadRive({
  wasmBinary: readFileSync(require.resolve("@rive-app/canvas-advanced/rive.wasm")),
});
const results = join(out, "rig.json");
const report = JSON.parse(readFileSync(results, "utf8"));
const { width, height, verifiedFrames } = report;
const file = await rive.load(new Uint8Array(readFileSync(join(out, "Wind.riv"))));
const board = file.defaultArtboard();
const clip = board.animationByIndex(0);
assert.equal(clip.duration, verifiedFrames);
assert.equal(clip.fps, 60);
assert.equal(board.bounds.maxX, width);
assert.equal(board.bounds.maxY, height);
const animation = new rive.LinearAnimationInstance(clip, board);
const canvas = createCanvas(width, height);
const renderer = rive.makeRenderer(canvas);
let first;
let changed = 0;
for (let i = 0; i < verifiedFrames; ++i) {
  animation.time = i / clip.fps;
  animation.apply(1);
  board.advance(0);
  renderer.clear();
  board.draw(renderer);
  renderer.flush();
  rive.resolveAnimationFrame();
  const pixels = Buffer.from(canvas.getContext("2d").getImageData(0, 0, width, height).data);
  if (!first) {
    const center = 4 * (height / 2 * width + width / 2);
    assert.notDeepEqual(pixels.subarray(center, center + 4), pixels.subarray(0, 4));
    first = pixels;
  }
  if (!first.equals(pixels)) ++changed;
}
report.delivery.riveCanvasVersion = require("@rive-app/canvas-advanced/package.json").version;
report.delivery.riveFramesComparedWithFirst = verifiedFrames - 1;
report.delivery.riveFramesDifferentFromFirst = changed;
writeFileSync(results, JSON.stringify(report, null, 2) + "\n");
animation.delete();
renderer.delete();
board.delete();
file.delete();

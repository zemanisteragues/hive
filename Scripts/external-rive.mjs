// Same independent Rive files on each side. Frame comparisons sample the first
// artboard's raw timelines. They do not substitute for interactive state tests.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [, , path, source, output] = process.argv;
const require = createRequire(resolve(".build/web-bench/package.json"));
const { createCanvas, loadImage, Path2D, DOMMatrix } = require("@napi-rs/canvas");
const { default: loadRive } = await import(pathToFileURL(require.resolve("@rive-app/canvas-advanced")));
globalThis.document = { createElement: () => createCanvas(1, 1) };
globalThis.Path2D = Path2D;
globalThis.DOMMatrix = DOMMatrix;
const rive = await loadRive({
  wasmBinary: readFileSync(require.resolve("@rive-app/canvas-advanced/rive.wasm")),
});

// Keep alpha differences visible and ignore RGB noise in transparent pixels.
function premultiply(canvas) {
  const bytes = canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height).data;
  for (let i = 0; i < bytes.length; i += 4) {
    if (bytes[i + 3] === 255) continue;
    const a = bytes[i + 3] / 255;
    for (let k = 0; k < 3; k++) bytes[i + k] *= a;
  }
  return bytes;
}

// Drive the inputs which are missing from these imported Hive artboards.
function exerciseMachine(board, file) {
  const machine = new rive.StateMachineInstance(board.stateMachineByIndex(0), board);
  const transitions = [];
  function step(seconds) {
    machine.advance(seconds);
    board.advance(seconds);
    for (let i = 0; i < machine.stateChangedCount(); ++i) {
      transitions.push(machine.stateChangedNameByIndex(i));
    }
  }
  try {
    step(0);
    const input = machine.input(0);
    if (file === "light_switch") {
      for (const value of [false, true]) {
        input.asBool().value = value;
        step(0.01);
        step(0.5);
      }
      assert.deepEqual(transitions, ["On", "Off", "On"]);
    } else {
      assert.equal(file, "state_machine_triggers");
      input.asTrigger().fire();
      step(0.01);
      assert.deepEqual(transitions, ["Timeline 1"]);
    }
    return { input: input.name, transitions };
  } finally {
    machine.delete();
  }
}

async function compareClip(file, index, row) {
  const board = file.artboardByIndex(0);
  const timeline = board.animationByIndex(index);
  const animation = new rive.LinearAnimationInstance(timeline, board);
  const { minX, minY, maxX, maxY } = board.bounds;
  const width = Math.ceil(maxX - minX), height = Math.ceil(maxY - minY);
  const canvas = createCanvas(width, height);
  const renderer = rive.makeRenderer(canvas);
  const clip = row.clips[index];
  const native = createCanvas(width, height);
  const ctx = native.getContext("2d");
  const samples = clip?.sampledFrames ?? [0, Math.floor(timeline.duration / 2), timeline.duration - 1];
  const stats = { name: timeline.name, fps: timeline.fps, duration: timeline.duration,
    samples: samples.length, riveChanged: 0 };
  if (clip) {
    assert.equal(clip.name, timeline.name);
    assert.equal(clip.fps, timeline.fps);
    assert.equal(clip.duration, timeline.duration);
    stats.hiveChanged = 0;
  }
  let previousRive, previousHive;
  let delta = 0, large = 0;
  for (const frame of samples) {
    animation.time = frame / timeline.fps;
    animation.apply(1);
    board.advance(0);
    renderer.clear();
    renderer.save();
    renderer.align(rive.Fit.fill, rive.Alignment.center, { minX: 0, minY: 0, maxX: width, maxY: height }, board.bounds);
    board.draw(renderer);
    renderer.restore();
    renderer.flush();
    rive.resolveAnimationFrame();
    const a = premultiply(canvas);
    if (previousRive && !Buffer.from(a.buffer).equals(Buffer.from(previousRive.buffer))) stats.riveChanged++;
    previousRive = a;
    if (!clip) continue;
    const image = await loadImage(join(path, row.file + "-" + index + "-" + frame + ".png"));
    assert.equal(image.width, width);
    assert.equal(image.height, height);
    ctx.clearRect(0, 0, width, height);
    ctx.drawImage(image, 0, 0);
    const b = premultiply(native);
    if (previousHive && !Buffer.from(b.buffer).equals(Buffer.from(previousHive.buffer))) stats.hiveChanged++;
    previousHive = b;
    for (let i = 0; i < a.length; i += 4) {
      const r = Math.abs(a[i] - b[i]), g = Math.abs(a[i+1] - b[i+1]);
      const blue = Math.abs(a[i+2] - b[i+2]), alpha = Math.abs(a[i+3] - b[i+3]);
      delta += r + g + blue + alpha;
      if (Math.max(r, g, blue, alpha) > 10) large++;
    }
  }
  if (clip) {
    const pixels = width * height * samples.length;
    stats.premultipliedRGBA_MAE = delta / (4 * pixels);
    stats.pixelsOver10Percent = 100 * large / pixels;
  }
  renderer.delete();
  animation.delete();
  board.delete();
  return stats;
}

const rows = JSON.parse(readFileSync(join(path, "imports.json"), "utf8"));
for (const row of rows) {
  row.url = source + "/tests/unit_tests/assets/" + row.file + ".riv";
  const bytes = readFileSync(join(path, row.file + ".riv"));
  row.bytes = bytes.length;
  const file = await rive.load(new Uint8Array(bytes));
  row.riveLoaded = !!file;
  row.hiveStatus = row.error ? "rejected" : row.warnings.length ? "warnings" : "clean";
  if (!file) continue;
  const board = file.artboardByIndex(0);
  row.riveMachines = board.stateMachineCount();
  if (["light_switch", "state_machine_triggers"].includes(row.file)) {
    row.riveInteraction = exerciseMachine(board, row.file);
  }
  row.timelines = [];
  for (let i = 0; i < board.animationCount(); i++) {
    row.timelines.push(await compareClip(file, i, row));
  }
  board.delete();
  file.delete();
}
const valid = rows.filter(r => r.riveLoaded);
const summary = {
  selected: rows.length, officialLoaded: valid.length,
  clean: valid.filter(r => r.hiveStatus === "clean").length,
  withWarnings: valid.filter(r => r.hiveStatus === "warnings").length,
  rejected: valid.filter(r => r.hiveStatus === "rejected").length,
  matchedClips: valid.reduce((n, r) => n + r.clips.length, 0),
  rive: require("@rive-app/canvas-advanced/package.json").version,
  canvas: require("@napi-rs/canvas/package.json").version,
  source, license: source + "/LICENSE",
};
console.log(summary);
writeFileSync(output, JSON.stringify({ summary, rows }, null, 2) + "\n");

// Optional interoperability test. Run the isolated setup in Docs/Riv.md.
// No sample files, media, browser, or network requests are used at runtime.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createCanvas, Path2D, DOMMatrix } from "@napi-rs/canvas";
import loadRive from "@rive-app/canvas-advanced";

globalThis.document = { createElement: () => createCanvas(1, 1) };
globalThis.Path2D = Path2D;
globalThis.DOMMatrix = DOMMatrix;
const rive = await loadRive({
  wasmBinary: readFileSync("node_modules/@rive-app/canvas-advanced/rive.wasm"),
});

async function testCharacter(path) {
  const bytes = readFileSync(path);
  const file = await rive.load(new Uint8Array(bytes));
  assert.equal(file.artboardCount(), 1);
  const board = file.defaultArtboard();
  assert.equal(board.name, "Pip");
  assert.equal(board.animationCount(), 3);
  assert.equal(board.stateMachineCount(), 1);
  assert.equal(board.bounds.maxX, 640);
  assert.equal(board.bounds.maxY, 640);
  const canvas = createCanvas(640, 640);
  const renderer = rive.makeRenderer(canvas);
  const machine = new rive.StateMachineInstance(board.stateMachineByIndex(0), board);
  assert.equal(machine.inputCount(), 2);
  assert.equal(machine.input(0).name, "Jump");
  assert.equal(machine.input(1).name, "Hover");
  assert.ok(rive.hasListeners(machine));

  function advance(seconds, expected) {
    machine.advance(seconds);
    board.advance(seconds);
    if (expected) {
      assert.equal(machine.stateChangedNameByIndex(0), expected);
    }
  }
  function render() {
    renderer.clear();
    board.draw(renderer);
    renderer.flush();
    rive.resolveAnimationFrame();
    const pixels = canvas.getContext("2d").getImageData(0, 0, 640, 640).data;
    assert.deepEqual([...pixels.subarray(0, 4)], [226, 246, 237, 255]);
    const middle = 4 * (320 * 640 + 320);
    assert.notDeepEqual([...pixels.subarray(middle, middle + 4)], [...pixels.subarray(0, 4)]);
    return pixels;
  }

  advance(0, "Hello");
  const resting = render();
  machine.pointerMove(300, 300, 1);
  advance(0.1, "Listen");
  advance(0.3);
  machine.pointerDown(300, 300, 1);
  advance(0.03);
  machine.pointerUp(300, 300, 1);
  advance(0.01, "Hop");
  advance(0.49);
  assert.ok(Math.abs(board.node("Pip pivot").y - 482) < 0.2);
  const jumping = render();
  let changed = 0;
  for (let i = 0; i < resting.length; i += 4) {
    if (Math.abs(resting[i] - jumping[i]) > 12) changed++;
  }
  assert.ok(changed > 10000, "Expected visible character motion");
  advance(0.65, "Listen");
  advance(0.3);
  machine.pointerMove(620, 620, 1);
  advance(0.1, "Hello");
  console.log(path, bytes.length, "bytes, 3 animations, 2 inputs, hover and click passed,", changed, "pixels changed");
  machine.delete();
  renderer.delete();
  board.delete();
  file.delete();
  return resting;
}

const original = await testCharacter("Pip.riv");
const copy = await testCharacter("Pip-copy.riv");
let difference = 0;
for (let i = 0; i < original.length; i++) difference += Math.abs(original[i] - copy[i]);
assert.ok(difference / original.length < 1, "Reimport changed the design significantly");
const file = await rive.load(new Uint8Array(readFileSync("Boards.riv")));
assert.equal(file.artboardCount(), 2);
const board = file.defaultArtboard();
const clip = board.animationByIndex(0);
assert.equal(clip.name, "Grow");
assert.equal(clip.fps, 24);
assert.equal(clip.loopValue, 2);
const grow = new rive.LinearAnimationInstance(clip, board);
grow.advance(0.1);
grow.apply(1);
board.advance(0);
assert.ok(Math.abs(board.node("Card").x - 0.48) < 0.001);
grow.delete();
board.delete();
file.delete();
console.log("Multiple artboards, clip timing and keyframe interpolation passed.");

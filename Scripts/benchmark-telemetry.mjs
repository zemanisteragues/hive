// Replays a one-minute, 60 Hz numerical feed, accelerated without wall-clock delays.
import assert from "node:assert/strict";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(resolve(".build/web-bench/package.json"));
const { chromium } = require("playwright-core");
const out = ".build/comparison/";
const report = JSON.parse(readFileSync(out + "telemetry.json"));
mkdirSync("dist", {recursive:true});
const source = readFileSync(out + "Lock.js", "utf8");
const html = readFileSync("Scripts/lock.html","utf8").replace("{{module}}",Buffer.from(source).toString("base64"));
writeFileSync("dist/Lock.html",html);
const browser = await chromium.launch({channel:"chrome"});
try {
  const page = await browser.newPage({viewport:{width:900,height:660},offline:true});
  await page.goto(pathToFileURL(resolve("dist/Lock.html")).href + "?test");
  await page.waitForFunction(() => !!window.hud);
  report.web = await page.evaluate(() => {
    const root = document.getElementById("board");
    let hits = 0, misses = 0, checks = 0, reset = 0;
    const verify = (a,b) => {
      if (!Number.isFinite(a) || Math.abs(a-b) > 0.001) throw Error("Binding mismatch " + [a,b]);
      checks++;
    };
    for (let i = 0; i < 3600; i++) {
      const speed = i % 101, f = (i%100)/100;
      const values = [speed, 1-f, f, (i%25)/25];
      for (const [j,name] of ["Speed","Time","Score","Boost"].entries()) hud.set(name,values[j]);
      if (i%60===0) hud.fire("Lock");
      if (i%60===30) hud.fire("Reset");
      hud.advance(1/60);
      const svg = root.firstChild.lastChild.shadowRoot.querySelector("svg");
      const shape = name => svg.querySelector('[data-name="' + name + '"]');
      const value = name => parseFloat(svg.querySelector('[data-binding="' + name + '"]').getAttribute("transform").split("(")[1]);
      verify(value(shape("Speed").dataset.hiveIndex + ".rotation"),2.2*speed-110);
      for (const [j,id] of ["clock","score","boost"].entries()) {
        const node = shape(id);
        verify(Number(node.getAttribute("width")),280*values[j+1]);
        verify(value(node.dataset.hiveIndex + ".x"),371+140*values[j+1]);
      }
      if (i%60===0) {
        const hit = speed>=40 && speed<=60;
        if (hud.state !== (hit ? "Hit":"Miss")) throw Error(hud.state);
        if (hit) hits++; else misses++;
      }
      if (i%60===30 && hud.state==="Ready") reset++;
    }
    return { checks, hits, misses, reset };
  });
  for (const [k,v] of Object.entries(report.web)) assert.equal(v,report[k]);
  await page.goto(pathToFileURL(resolve("dist/Lock.html")).href);
  await page.waitForFunction(() => !!window.hud);
  await page.click("button");
  await page.waitForFunction(() => hud.state !== "Ready");
  await page.screenshot({path:out+"lock.png"});
  await page.waitForFunction(() => hud.state === "Ready");
} finally { await browser.close(); }

const { createCanvas, Path2D, DOMMatrix } = require("@napi-rs/canvas");
const { default: loadRive } = await import(pathToFileURL(require.resolve("@rive-app/canvas-advanced")));
globalThis.document = { createElement: () => createCanvas(1,1) };
globalThis.Path2D = Path2D;
globalThis.DOMMatrix = DOMMatrix;
const rive = await loadRive({wasmBinary:readFileSync(require.resolve("@rive-app/canvas-advanced/rive.wasm"))});
const file = await rive.load(new Uint8Array(readFileSync(out+"Lock.riv")));
const board = file.defaultArtboard();
const machine = new rive.StateMachineInstance(board.stateMachineByIndex(0),board);
const inputs = {};
for(let i=0;i<machine.inputCount();i++) inputs[machine.input(i).name] = machine.input(i);
machine.advance(0);
board.advance(0);
const angles = new Set();
let hits=0,misses=0,reset=0,wrong=0, state="Ready";
for(let i=0;i<3600;i++) {
  const speed = i % 101, f = (i%100)/100;
  for (const [j,name] of ["Speed","Time","Score","Boost"].entries()) inputs[name].asNumber().value = [speed,1-f,f,i%25/25][j];
  if(i%60===0) inputs.Lock.asTrigger().fire();
  if(i%60===30) inputs.Reset.asTrigger().fire();
  machine.advance(1/60);
  board.advance(1/60);
  for(let j=0;j<machine.stateChangedCount();j++) state=machine.stateChangedNameByIndex(j);
  const angle = board.node("Speed").rotation;
  assert(Number.isFinite(angle));
  angles.add(angle);
  if(i%60===0){
    if(state==="Hit") hits++;
    if(state==="Miss") misses++;
    if(state!==(speed>=40 && speed<=60?"Hit":"Miss")) wrong++;
  }
  if(i%60===30 && state==="Ready") reset++;
}
report.rive={hits,misses,reset,wrong,distinctAngles:angles.size};
machine.delete(); board.delete(); file.delete();
writeFileSync(out+"telemetry.json",JSON.stringify(report,null,2)+"\n");
console.log(report);

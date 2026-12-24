// Run from the repository root. See Docs/Benchmarks.md for the isolated npm setup.
import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";
import {
  chromium, output, smoke, engines, files, server, origin, processes, environment, median,
} from "./benchmark-common.mjs";

// Executed inside the blank page. Both players use their normal autoplay loops.
// The probe tracks positive animation advances, not just browser refresh ticks.
async function start(engine) {
  const started = performance.now();
  window.advances = 0;
  if (engine === "hive") {
    const { default: mount } = await import("/Chase.js");
    const root = document.createElement("div");
    root.style.cssText = "width:960px;height:540px";
    document.body.append(root);
    window.player = mount(root);
    window.clock = () => player.time;
  } else {
    const script = new Promise((ok, fail) => {
      const s = document.createElement("script");
      s.onload = () => ok();
      s.onerror = fail;
      s.src = "/" + engine + ".js";
      document.head.append(s);
    });
    const fetchBytes = url => fetch(url).then(r => r.arrayBuffer());
    const [buffer, wasm] = await Promise.all([fetchBytes("/Chase.riv"), fetchBytes("/" + engine + ".wasm"), script]);
    rive.RuntimeLoader.setWasmBinary(wasm);
    const canvas = document.createElement("canvas");
    canvas.width = 960;
    canvas.height = 540;
    document.body.append(canvas);
    await new Promise((ok, fail) => {
      window.player = new rive.Rive({
        buffer, canvas, animations: "The chase", autoplay: true,
        onLoad: () => ok(), onLoadError: e => fail(new Error(e.data)),
        onAdvance: e => { if (e.data > 0) advances++; },
      });
    });
    window.clock = () => advances;
  }
  while (!clock()) {
    if (performance.now() - started > 5000) throw Error("No playback for " + engine);
    await new Promise(requestAnimationFrame);
  }
  return { firstUpdateMs: performance.now() - started,
    transfer: performance.getEntriesByType("resource").map(r => [new URL(r.name).pathname, r.encodedBodySize]) };
}

async function measure(duration) {
  const gaps = [];
  const first = await new Promise(requestAnimationFrame);
  let now = first, last = first, value = clock();
  do {
    now = await new Promise(requestAnimationFrame);
    const next = clock();
    if (next !== value) {
      gaps.push(now - last);
      last = now;
      value = next;
    }
  } while (now - first < duration);
  return { elapsedMs: now - first, gaps };
}

async function trial(engine, index) {
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  try {
    const session = await browser.newBrowserCDPSession();
    const gpu = (await session.send("SystemInfo.getInfo")).gpu;
    environment.chrome = browser.version();
    environment.gpu = gpu.devices[0].deviceString;
    environment.webgl = gpu.featureStatus.webgl;
    const page = await browser.newPage({ viewport: { width: 960, height: 540 }, deviceScaleFactor: 1 });
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    await page.goto(origin);
    await page.waitForTimeout(250);
    const blank = await processes(session);
    const { firstUpdateMs, transfer } = await page.evaluate(start, engine);
    const expected = engine === "hive" ? ["Chase.js"] : ["Chase.riv", engine + ".wasm", engine + ".js"];
    assert.deepEqual(transfer.sort(), expected.map(key => ["/" + key, files[key].gzip]).sort());
    await page.waitForTimeout(800);
    const before = await processes(session);
    const { elapsedMs, gaps } = await page.evaluate(measure, smoke ? 550 : 6400);
    const after = await processes(session);
    assert(gaps.length > 5, "Clock did not advance");
    assert.equal(after.renderers, blank.renderers, "Renderer process set changed");
    assert.equal(after.gpu, before.gpu, "GPU process changed");
    assert.deepEqual(errors, []);
    const cpuMs = Object.keys(after.cpu).reduce((ms, id) =>
      ms + (after.cpu[id] - (before.cpu[id] ?? 0)) * 1000, 0);
    gaps.sort((a, b) => a - b);
    if (index === 0) await page.screenshot({ path: output + "/" + engine + ".png" });
    const cpuMsPerSec = cpuMs * 1000 / (after.stamp - before.stamp);
    const hz = gaps.length * 1000 / elapsedMs;
    return { engine, firstUpdateMs, elapsedMs, updates: gaps.length, hz,
      p95GapMs: gaps[Math.ceil(0.95 * gaps.length) - 1], gapsOver25Ms: gaps.filter(g => g > 25).length,
      cpuMsPerSec, cpuMsPerUpdate: cpuMsPerSec / hz,
      rendererDeltaMiB: after.rssMiB - blank.rssMiB };
  } finally {
    await browser.close();
  }
}

const results = [];
const orders = [[0,1,2], [2,1,0], [1,2,0], [0,2,1], [2,0,1], [1,0,2]];
try {
  for (const [index, order] of orders.slice(0, smoke ? 1 : 6).entries()) {
    for (const i of order) {
      const row = await trial(engines[i], index);
      results.push(row);
      console.log(index + 1, JSON.stringify(row));
    }
  }
  const medians = {};
  for (const engine of engines) {
    const rows = results.filter(r => r.engine === engine);
    medians[engine] = Object.fromEntries(Object.keys(rows[0]).filter(k => k !== "engine")
      .map(k => [k, median(rows.map(r => r[k]))]));
  }
  const out = { environment, files, medians, results };
  writeFileSync(output + (smoke ? "/smoke.json" : "/results.json"), JSON.stringify(out, null, 2) + "\n");
  console.table(medians);
} finally {
  server.close();
}

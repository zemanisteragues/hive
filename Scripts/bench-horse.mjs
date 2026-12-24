// node Scripts/bench-horse.mjs (macOS, Node 24, Chrome, Hive's web benchmark dependencies).
// Use prebuilt ../redline and ../horse-v2, each served locally by its own play.mjs.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { cpus, totalmem } from "node:os";
import { join, resolve } from "node:path";
import { gzipSync } from "node:zlib";

const hive = resolve(import.meta.dirname, "..");
const require = createRequire(join(hive, ".build/web-bench/package.json"));
const { chromium } = require("playwright-core");
const root = join(hive, ".build/horse-compare");
mkdirSync(root, { recursive: true });
const output = mkdtempSync(join(root, "run-"));
const builds = { before: "../redline", after: "../horse-v2" };

const round = n => Math.round(n * 100) / 100;
const environment = {
  platform: process.platform, macOS: execFileSync("sw_vers", ["-productVersion"], { encoding: "utf8" }).trim(),
  processor: cpus()[0].model, cores: cpus().length, memoryGiB: totalmem() / 2 ** 30,
  node: process.version, playwright: require("playwright-core/package.json").version,
};
const settings = {
  environment, builds, viewport: { width: 1280, height: 720 }, scale: 1, headless: true,
  workload: "Default car and circuit, solo time trial, W held from countdown through four game seconds.",
  method: "Fresh Chrome per trial, two reversed pairs. Measure rAF gaps from countdown and Chrome CPU from keydown. Gzip estimates sum individual JS and CSS assets at level 9.",
  caveats: "rAF measures callback cadence. Displayed frames may differ. Chrome CPU includes WebGL and gameplay. Two short trials per build cannot establish a speedup.",
};

function assetInfo(dir) {
  const path = resolve(hive, dir, "dist/assets");
  const assets = readdirSync(path).filter(name => /\.(js|css)$/.test(name)).map(name => {
    const data = readFileSync(join(path, name));
    return { name, bytes: data.length, gzip: gzipSync(data, { level: 9 }).length };
  });
  const sum = (key, prefix = "") => assets.reduce((s, a) => s + (a.name.startsWith(prefix) ? a[key] : 0), 0);
  return { totalBytes: sum("bytes"), gzip: sum("gzip"), raceBytes: sum("bytes", "Race-"),
    raceGzip: sum("gzip", "Race-"), assets };
}

function waitForServer(child) {
  return new Promise((ready, reject) => {
    const timer = setTimeout(() => reject(Error("Horse server startup timed out")), 8000);
    function finish(url, error) {
      clearTimeout(timer);
      if (error) reject(error);
      else ready(url);
    }
    child.once("error", e => finish(null, e));
    child.once("exit", code => finish(null, Error("Horse server exited with code " + code)));
    let log = "";
    child.stdout.on("data", chunk => {
      log += chunk;
      const match = log.match(/http:\/\/127\.0\.0\.1:\d+(?=\s)/);
      if (match) finish(match[0]);
    });
  });
}

async function cpu(client) {
  const { processInfo } = await client.send("SystemInfo.getProcessInfo");
  return { now: performance.now(), counters: new Map(processInfo.map(p => [p.id, p.cpuTime])) };
}

// Run inside Chrome. Start observing before clicking so early gaps count too.
function observeRace() {
  const all = [], launch = [], driving = [];
  window.horseRun = new Promise((done, reject) => {
    const timeout = setTimeout(() => reject(Error("Race clock stalled")), 30000);
    function frame(t) {
      if (all.length || document.querySelector(".race .count")) {
        const gameTime = document.querySelector(".raceClock b").textContent;
        all.push(t);
        (gameTime === "00:00.000" ? launch : driving).push(t);
        if (gameTime >= "00:04.000") {
          clearTimeout(timeout);
          const speedKmh = Number(document.querySelector(".speed .readout b").textContent);
          const jsBytes = performance.getEntriesByType("resource").filter(r => /\.js$/.test(r.name))
            .reduce((sum, r) => sum + r.encodedBodySize, 0);
          return done({ all, launch, driving, gameTime, speedKmh, jsBytes });
        }
      }
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  });
}

function stats(times) {
  assert(times.length > 10, "Insufficient race samples");
  const gaps = times.slice(1).map((t, i) => t - times[i]).sort((a, b) => a - b);
  const elapsed = times.at(-1) - times[0];
  return {
    count: gaps.length, elapsedMs: round(elapsed), hz: round(1000 * gaps.length / elapsed),
    p95: round(gaps[Math.ceil(gaps.length * 0.95) - 1]), max: round(gaps.at(-1)),
    over25: gaps.filter(t => t > 25).length, over50: gaps.filter(t => t > 50).length,
  };
}

async function trial(build, pair) {
  const child = spawn(process.execPath, ["play.mjs"], {
    cwd: resolve(hive, builds[build]), stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, HOST: "127.0.0.1", PORT: "0" },
  });
  let browser;
  try {
    const url = await waitForServer(child);
    browser = await chromium.launch({ channel: "chrome", headless: settings.headless });
    const client = await browser.newBrowserCDPSession();
    const { gpu } = await client.send("SystemInfo.getInfo");
    Object.assign(environment, { chrome: browser.version(), adapter: gpu.devices[0].deviceString,
      webgl: gpu.featureStatus.webgl });
    const page = await browser.newPage({
      viewport: settings.viewport, deviceScaleFactor: settings.scale, reducedMotion: "no-preference",
    });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    page.on("response", r => { if (r.status() >= 400) errors.push(r.status() + " " + r.url()); });
    page.setDefaultTimeout(15000);
    await page.goto(url);
    const click = name => page.getByRole("button", { name, exact: true }).click();
    await click("Solo race");
    await click("Time trial");
    await page.evaluate(observeRace);
    const launchTime = performance.now();
    await click("Start race");
    await page.waitForSelector(".race .count", { state: "attached" });
    const firstCountMs = round(performance.now() - launchTime);
    const state = await page.evaluate(() => ({
      webgl: !!document.querySelector(".race > canvas")?.getContext("webgl2"),
      motion: document.querySelector(".race").dataset.motion,
      circuit: document.querySelector(".raceClock small").textContent,
    }));
    // Playwright CSS locators pierce Hive's open shadow roots. An empty
    // fallback container must not count as an active Hive instrument.
    state.start = await page.locator('[data-hive="start"] svg:has(path)').isVisible();
    state.telemetry = await page.locator('[data-hive="telemetry"] svg:has(path)').isVisible();
    assert(state.webgl && state.motion === "true", JSON.stringify(state));
    assert.equal(state.start, build === "after", "Unexpected Hive launch HUD");
    assert.equal(state.telemetry, build === "after", "Unexpected Hive telemetry HUD");
    await page.keyboard.down("w");
    const begin = await cpu(client);
    const { all, launch, driving, ...result } = await page.evaluate(() => window.horseRun);
    const end = await cpu(client);
    await page.keyboard.up("w");
    assert(result.speedKmh > 85, "Car failed to accelerate");
    assert.deepEqual(errors, []);
    let seconds = 0;
    for (const [id, value] of end.counters) seconds += value - (begin.counters.get(id) ?? 0);
    const elapsed = end.now - begin.now;
    return { build, round: pair, firstCountMs, ...state, ...result,
      all: stats(all), launch: stats(launch), driving: stats(driving),
      cpuMsPerSec: round(1e6 * seconds / elapsed), cpuWindowMs: round(elapsed) };
  } finally {
    child.kill();
    await browser?.close();
  }
}

const assets = { before: assetInfo(builds.before), after: assetInfo(builds.after) };
const runs = [], results = {};
console.log(output, builds, settings.workload);
for (const [i, build] of ["before", "after", "after", "before"].entries()) {
  const run = await trial(build, 1 + Math.floor(i / 2));
  runs.push(run);
  console.log(builds[build], run.round, run.speedKmh, "km/h", run.all.hz, "Hz, p95", run.all.p95,
    "ms, gaps >25 ms", run.all.over25, "CPU ms/s", run.cpuMsPerSec);
}
assert.equal(new Set(runs.map(r => r.circuit)).size, 1, "Circuit mismatch");
for (const build of Object.keys(builds)) {
  const trials = runs.filter(r => r.build === build);
  const { totalBytes, gzip, raceBytes, raceGzip } = assets[build];
  const mean = key => round(trials.reduce((sum, t) => sum + t[key], 0) / trials.length);
  results[build] = { totalBytes, gzip, raceBytes, raceGzip,
    meanCpuMsPerSec: mean("cpuMsPerSec"), meanFirstCountMs: mean("firstCountMs"),
    runs: trials.map(t => ({ round: t.round, start: t.start, telemetry: t.telemetry,
      firstCountMs: t.firstCountMs, speedKmh: t.speedKmh,
      gameTime: t.gameTime, jsBytes: t.jsBytes, cpuMsPerSec: t.cpuMsPerSec, ...t.all })) };
}
function save(name, data) {
  writeFileSync(join(output, name), JSON.stringify(data, null, 2) + "\n", { flag: "wx" });
}
save("results.json", { ...settings, assets, runs });
save("summary.json", { ...settings, results });
console.table(results, ["totalBytes", "gzip", "raceBytes", "raceGzip", "meanFirstCountMs", "meanCpuMsPerSec"]);
console.log("Change in JS + CSS bytes", results.after.totalBytes - results.before.totalBytes,
  "raw,", results.after.gzip - results.before.gzip, "estimated gzip");
console.log(settings.caveats);

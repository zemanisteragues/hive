// Compare actual SMIL path geometry and its complete transform stack in a browser.
// The Swift side validates the native mesh against independent forward kinematics.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [, , modules, out, previous] = process.argv;
const require = createRequire(resolve(modules, "package.json"));
const { chromium } = require("playwright-core");
const read = name => readFileSync(join(out, name));
const { cases, fps, maxVertexError } = JSON.parse(read("reference.json"));
const samples = 32;

// Sample equal fractions of the native outline and the browser's path length.
// This tolerates extra collinear vertices and SVG decimal rounding.
function reference({ frame, wind, outline }) {
  const cumulative = [0];
  for (let i = 1; i < outline.length; i++) {
    const [x, y] = outline[i], [px, py] = outline[i - 1];
    cumulative.push(cumulative.at(-1) + Math.hypot(x - px, y - py));
  }
  const points = Array.from({ length: samples }, (_, i) => {
    const distance = cumulative.at(-1) * i / samples;
    const j = cumulative.findIndex(d => d > distance);
    const t = (distance - cumulative[j - 1]) / (cumulative[j] - cumulative[j - 1]);
    return outline[j - 1].map((v, k) => v + t * (outline[j][k] - v));
  });
  return { frame, wind, points };
}

const poses = cases.map(reference);
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
  const report = {
    chromium: browser.version(), maxNativeVertexError: maxVertexError,
    frames: new Set(poses.map(p => p.frame)).size,
    inputs: [...new Set(poses.map(p => p.wind))], samplesPerPose: samples, tolerance: 0.01,
  };
  for (const format of previous ? ["js", "html", "previous"] : ["js", "html"]) {
    const source = format === "previous" ? readFileSync(previous) : read("Wind." + format);
    const page = await browser.newPage({ viewport: { width: 1060, height: 700 } });
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    if (format !== "html") {
      await page.setContent('<main id="container" style="width:95vw;height:80vh"></main>');
      await page.evaluate(async url => {
        const { default: mount } = await import(url);
        window.hive = mount(document.querySelector("#container"), { autoplay: false });
      }, "data:text/javascript;base64," + source.toString("base64"));
    } else {
      await page.goto(pathToFileURL(join(out, "Wind.html")).href);
    }
    const result = await page.evaluate(({ poses, fps, tolerance }) => {
      const player = window.hive;
      player.pause();
      player.reset();
      if (player.set("Wind", Infinity) || player.set("Unknown", 2)) throw Error("Bad input accepted");
      function measure(points) {
        const stage = document.querySelector("#stage") ?? document.querySelector("#container").firstElementChild;
        const svg = stage.lastElementChild.shadowRoot.querySelector("svg");
        const flag = svg.querySelector('path[data-name="Flag"]');
        const world = svg.getScreenCTM().inverse().multiply(flag.getScreenCTM());
        const length = flag.getTotalLength();
        return Math.max(...points.map(([x, y], i) => {
          const p = flag.getPointAtLength(length * i / points.length).matrixTransform(world);
          return Math.hypot(p.x - x, p.y - y);
        }));
      }
      let worst = { error: 0 };
      const matchingFrames = {};
      let lastFrame = -1;
      for (const { frame, wind, points } of poses) {
        // Sample just inside the intended discrete SMIL frame. All four inputs
        // must update visibly at the same paused time, without advancing it.
        if (lastFrame !== frame) player.advance((frame + 0.001) / fps - player.time);
        if (!player.set("Wind", wind)) throw Error("Wind was rejected");
        const error = measure(points);
        if (!Number.isFinite(error)) throw Error("Invalid geometry");
        matchingFrames[wind] = (matchingFrames[wind] ?? 0) + Number(error < tolerance);
        if (error > worst.error) worst = { frame, wind, error };
        lastFrame = frame;
      }
      player.reset();
      const resetError = measure(poses[0].points);
      player.play();
      player.set("Wind", poses[1].wind);
      player.advance(0);
      const playingError = measure(poses[1].points);
      player.destroy();
      if (player.set("Wind", 3)) throw Error("Disposed player accepted an input");
      return { poses: poses.length, matchingFrames, worst, resetError, playingError };
    }, { poses, fps, tolerance: report.tolerance });
    assert.deepEqual(errors, []);
    if (format !== "previous") {
      assert.ok(result.worst.error < report.tolerance, JSON.stringify({ format, ...result }));
      assert.ok(result.resetError < report.tolerance && result.playingError < report.tolerance);
    }
    report[format] = { bytes: source.length, ...result };
    await page.close();
  }
  const json = JSON.stringify(report, null, 2) + "\n";
  writeFileSync(join(out, "metrics.json"), json);
  process.stdout.write(json);
} finally {
  await browser.close();
}

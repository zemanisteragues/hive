// Compare independent, visible copies of the same animated character.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { pipEngines, median, output, processes, server, smoke } from "./benchmark-common.mjs";
import { startTest, record } from "./pip-lab.mjs";

const { createCanvas, loadImage } = createRequire(output + "/package.json")("@napi-rs/canvas");
const stagger = process.argv.includes("--stagger");
const interleaved = process.argv.includes("--interleaved");
const unique = process.argv.includes("--unique");
const large = process.argv.includes("--large");
const includeCanvas = process.argv.includes("--include-canvas");
if (includeCanvas && !process.argv.includes("--paired")) throw Error("Use --paired with --include-canvas");
const variants = includeCanvas ? [...pipEngines, "hive-canvas"] : pipEngines;
const offsetsEnabled = stagger || interleaved || unique;
if ([stagger, interleaved, unique, large].filter(Boolean).length > 1 ||
    ((interleaved || unique) && !process.argv.includes("--paired")))
  throw Error("Choose one grid. Use --paired with --unique or --interleaved");

// Deliberately defeat frame sharing between columns. Use the same public
// pause and play operations in all three engines and exclude setup from timing.
async function staggerStarts() {
  for (const card of lab.cards) card.player.pause();
  for (let column = 0; column < 10; column++) {
    await new Promise(done => setTimeout(done, 96));
    for (let i = column; i < lab.cards.length; i += 10) lab.cards[i].player.play();
  }
  await new Promise(done => setTimeout(done, 500));
}
async function pixels(page) {
  const image = await loadImage(await page.screenshot());
  const ctx = createCanvas(960, 960).getContext("2d");
  ctx.drawImage(image, 0, 0);
  return ctx.getImageData(0, 0, 960, 960).data;
}

async function pace(duration) {
  const clocks = lab.cards.map(card => card.clock());
  const first = await new Promise(requestAnimationFrame);
  const last = clocks.map(() => first), updates = clocks.map(() => 0), gaps = [];
  let now;
  do {
    now = await new Promise(requestAnimationFrame);
    for (let i = 0; i < clocks.length; i++) {
      const next = lab.cards[i].clock();
      if (clocks[i] === next) continue;
      gaps.push(now - last[i]);
      last[i] = now;
      updates[i]++;
      clocks[i] = next;
    }
  } while (now - first < duration);
  gaps.sort((a,b) => a - b);
  return { seconds: (now - first) / 1000, updates, p95: gaps[Math.ceil(gaps.length * 0.95) - 1],
    longPct: gaps.filter(g => g > 25).length * 100 / gaps.length };
}

async function run(engine, n, round) {
  const { page, session, blank, firstMs, errors, browser } = await startTest(engine, n);
  try {
    if (stagger) await page.evaluate(staggerStarts);
    if (interleaved || unique) await page.evaluate(async unique => {
      // Ten distinct phases in row order. Neighboring players always show
      // different times, even though those times recur in subsequent rows.
      lab.cards.forEach((card,i)=>card.player.advance(unique ? i*0.04 : (i%10)*0.125));
      await new Promise(resolve=>setTimeout(resolve,500));
      const distinct = new Set(lab.cards.map(c => c.clock())).size;
      if (distinct !== (unique ? 100 : 10)) throw Error("Incorrect number of independent times " + distinct);
    },unique);
    const before = await processes(session);
    const { updates, seconds, p95, longPct } = await page.evaluate(pace, smoke ? 500 : 4000);
    const after = await processes(session);
    assert.equal(after.renderers, blank.renderers);
    assert.equal(after.gpu, before.gpu);
    assert.equal(updates.length, n);
    assert(Math.min(...updates) > 2);
    const cpu = Object.keys(after.cpu).reduce((s, id) => s + after.cpu[id] - (before.cpu[id] ?? 0), 0);
    // Check real output independently of clock timing. No readbacks in the timed window.
    const gpuCpu = after.cpu[after.gpu] - before.cpu[before.gpu];
    const a = await pixels(page);
    await page.waitForTimeout(630);
    const b = await pixels(page);
    const changed = Array(n).fill(0);
    const offsets = Array(n).fill(0);
    for (let i = 0; i < n; i++) {
      const x0 = i % 10 * 96, y0 = Math.floor(i / 10) * 96;
      for (let y = y0; y < y0 + 96; y++) for (let x = x0; x < x0 + 96; x++) {
        const p = 4 * (960 * y + x);
        if (Math.abs(a[p] - b[p]) + Math.abs(a[p+1] - b[p+1]) + Math.abs(a[p+2] - b[p+2]) > 30) changed[i]++;
        if (offsetsEnabled && x0) {
          const q = p - 4 * x0;
          if (Math.abs(a[p] - a[q]) + Math.abs(a[p+1] - a[q+1]) + Math.abs(a[p+2] - a[q+2]) > 30) offsets[i]++;
        }
      }
    }
    assert.deepEqual(errors, []);
    const distinct = offsets.filter(v => v > 30).length;
    if (offsetsEnabled) assert(distinct >= n * 0.7, "Too few distinct poses " + distinct);
    assert(Math.min(...changed) > 30, "Static or missing tile " + JSON.stringify(changed));
    return { engine, n, round, seconds, firstMs, distinct: offsetsEnabled ? distinct : undefined, medianHz: median(updates) / seconds,
      gpuProcessCpuMsPerSec: gpuCpu * 1e6 / (after.stamp - before.stamp),
      worstHz: Math.min(...updates) / seconds, p95, longPct, minChangedPixels: Math.min(...changed),
      rssDelta: after.rssMiB - blank.rssMiB, cpuMsPerSec: cpu * 1e6 / (after.stamp - before.stamp) };
  } finally { await browser.close(); }
}

const runs = [];
try {
  for (let r = 0; r < (smoke ? 1 : 3); ++r) {
    for (const n of (smoke || offsetsEnabled || large ? [100] : [[10,50,100],[50,100,10],[100,10,50]][r])) {
      for (let j=0; j<variants.length; j++) {
        const row = await run(variants[(r+j)%variants.length],n,r+1);
        runs.push(row);
        console.log(JSON.stringify(row));
        record(stagger ? "stagger" : interleaved ? "interleaved" : unique ? "unique" : large ? "large" : "grid", { runs });
      }
    }
  }
} finally { server.close(); }

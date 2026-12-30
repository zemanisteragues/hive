// From the repository root with the dependencies in Docs/Benchmarks.md:
// HIVE_PIP_BASELINE=/path/to/previous/Pip.js node Scripts/benchmark-crowd-updates.mjs
// --smoke runs one short round. --matched drives all three variants at 10 Hz.
// --players-only excludes the grid. --capped compares ordinary players at
// a 10 Hz automatic target so the scheduled WebKit path participates.
// The batch shares one clock and surface for a synchronized scene. The other
// variants have independent players. Neither clock changes nor CPU measure
// displayed frames or energy use.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { chromium, environment, median, origin, output, processes, server, smoke } from "./benchmark-common.mjs";
import { record } from "./pip-lab.mjs";
import { launchWithCounters } from "./benchmark-processes.mjs";

const require = createRequire(output + "/package.json");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const { firefox, webkit } = require("playwright-core");
const target = process.env.HIVE_BROWSER ?? "chrome";
assert(["chrome", "firefox", "webkit"].includes(target), "Use chrome, firefox or webkit for HIVE_BROWSER");
const capped = process.argv.includes("--capped");
const playersOnly = capped || process.argv.includes("--players-only");
assert(!(capped && process.argv.includes("--matched")), "Choose capped autoplay or manual updates");
const settings = {
    count: 1000, columns: 32, side: 30, warmupMs: 500, sampleMs: smoke ? 600 : 3000,
    rounds: smoke ? 1 : 3, capHz: capped ? 10 : 0, manualHz: process.argv.includes("--matched") ? 10 : 0,
};
const viewport = {
    width: settings.columns * settings.side,
    height: Math.ceil(settings.count / settings.columns) * settings.side,
};
const variants = playersOnly ? ["baseline", "hive"] : ["baseline", "hive", "batch"];
const mode = capped ? "-capped" : (settings.manualHz ? "-matched" : "") + (playersOnly ? "-players" : "");
const name = "crowd-updates" + mode + (target === "chrome" ? "" : "-" + target);

function describe(file) {
    const source = readFileSync(file, "utf8");
    const asset = source.match(/^const asset = (.+);$/m)?.[1];
    assert(asset, "Expected a generated standalone Pip module");
    const digest = value => createHash("sha256").update(value).digest("hex");
    return { module: digest(source), asset: digest(asset) };
}

async function mountGrid({ engine, count, columns, side, manualHz, capHz }) {
    const { default: mount } = await import(engine === "baseline" ? "/previous.js" : "/Pip.js");
    const host = document.body.appendChild(document.createElement("div"));
    host.style.width = columns * side + "px";
    const autoplay = !manualHz;
    const players = window.players = [];
    if (engine === "batch") {
        players.push(mount.grid(host, { count, columns, autoplay }));
    } else {
        host.style.display = "grid";
        host.style.gridTemplateColumns = "repeat(" + columns + "," + side + "px)";
        for (let i = 0; i < count; i++) {
            const tile = host.appendChild(document.createElement("div"));
            tile.style.height = side + "px";
            const player = mount(tile, { autoplay });
            if (capHz && !player.setFrameRates(capHz)) throw Error("Could not set playback target");
            players.push(player);
        }
    }
    const renderers = {};
    for (const p of players) renderers[p.renderer] = (renderers[p.renderer] ?? 0) + 1;
    return renderers;
}

// Measure every playback clock, including the slowest. In matched mode issue
// exactly the same number of fixed advances, at most one per browser callback.
// Record achieved rates too, in case a variant cannot sustain the target.
async function sample({ duration, manualHz }) {
    const first = await new Promise(requestAnimationFrame);
    const times = players.map(p => p.time);
    const changes = times.map(() => 0);
    const steps = Math.round(duration * manualHz / 1000);
    let now = first, sent = 0;
    do {
        if (sent < steps && now - first + 0.5 >= sent * 1000 / manualHz) {
            for (const player of players) player.advance(1 / manualHz);
            sent++;
        }
        now = await new Promise(requestAnimationFrame);
        for (let i = 0; i < players.length; i++) {
            const t = players[i].time;
            if (!Number.isFinite(t)) throw Error("Invalid playback clock");
            if (t !== times[i]) changes[i]++;
            times[i] = t;
        }
    } while (now - first < duration || sent < steps);
    if (manualHz && changes.some(n => n !== steps)) throw Error("Unexpected manual clock changes");
    return { changes, seconds: (now - first) / 1000 };
}

// Read back the entire grid outside the timing window, including the partial last row.
async function verifyMotion(page) {
    const { width, height } = viewport;
    const { count, columns, side } = settings;
    const ctx = createCanvas(width, height).getContext("2d");
    async function pixels() {
        const image = await loadImage(await page.screenshot());
        assert.equal(image.width, width);
        assert.equal(image.height, height);
        ctx.drawImage(image, 0, 0);
        return ctx.getImageData(0, 0, width, height).data;
    }
    const a = await pixels();
    if (settings.manualHz) await page.evaluate(() => players.forEach(p => p.advance(0.63)));
    else await page.waitForTimeout(630);
    const b = await pixels();
    let minimum = side * side;
    for (let i = 0; i < count; i++) {
        const x0 = i % columns * side, y0 = Math.floor(i / columns) * side;
        let changed = 0;
        for (let y = y0; y < y0 + side; y++) for (let x = x0; x < x0 + side; x++) {
            const p = 4 * (y * width + x);
            if (Math.abs(a[p]-b[p]) + Math.abs(a[p+1]-b[p+1]) + Math.abs(a[p+2]-b[p+2]) > 30) changed++;
        }
        assert(changed > 10, "Static or missing tile " + i);
        minimum = Math.min(minimum, changed);
    }
    return minimum;
}

async function launch() {
    if (target !== "chrome") return launchWithCounters(target === "firefox" ? firefox : webkit);
    const browser = await chromium.launch({ channel: "chrome", headless: true });
    try {
        const session = await browser.newBrowserCDPSession();
        const { gpu } = await session.send("SystemInfo.getInfo");
        environment.gpu = gpu.devices[0].deviceString;
        return { browser, sample: () => processes(session), close: () => browser.close() };
    } catch (error) {
        await browser.close();
        throw error;
    }
}

async function run(engine, round) {
    const { browser, sample: counters, close } = await launch();
    try {
        environment[target] = browser.version();
        environment.cpuSource = target === "chrome" ? "Chrome DevTools Protocol" : "macOS ps";
        const page = await browser.newPage({ viewport, deviceScaleFactor: 1 });
        const errors = [];
        page.on("pageerror", e => errors.push(e.message));
        await page.goto(origin);
        await page.mouse.move(viewport.width - 1, viewport.height - 1);
        await page.waitForTimeout(200);
        const blank = target === "chrome" ? await counters() : null;
        const start = performance.now();
        const renderers = await page.evaluate(mountGrid, { ...settings, engine });
        const mountMs = performance.now() - start;
        await page.evaluate(() => new Promise(requestAnimationFrame));
        const firstCallbackMs = performance.now() - start;
        if (engine === "batch") assert.deepEqual(renderers, { canvas: 1 });
        if (engine === "hive") assert.deepEqual(renderers, { canvas: settings.count });
        const { manualHz, warmupMs, sampleMs } = settings;
        await page.evaluate(sample, { duration: warmupMs, manualHz });
        const before = await counters();
        const { changes, seconds } = await page.evaluate(sample, { duration: sampleMs, manualHz });
        const after = await counters();
        if (blank) {
            assert.equal(after.renderers, blank.renderers);
            assert.equal(after.gpu, before.gpu);
        }
        assert.deepEqual(Object.keys(before.cpu), Object.keys(after.cpu));
        for (const id of Object.keys(after.cpu)) assert(after.cpu[id] >= before.cpu[id]);
        assert(Math.min(...changes) > 0, "One or more clocks failed to advance");
        const cpu = Object.keys(after.cpu).reduce((sum, id) => sum + after.cpu[id] - before.cpu[id], 0);
        const factor = 1e6 / (after.stamp - before.stamp);
        const minChangedPixels = await verifyMotion(page);
        await page.evaluate(() => players.forEach(p => p.destroy()));
        assert.deepEqual(errors, []);
        return {
            engine, round, renderers, seconds, minChangedPixels, mountMs, firstCallbackMs,
            medianHz: median(changes) / seconds, slowestHz: Math.min(...changes) / seconds,
            cpuMsPerSec: cpu * factor,
            gpuProcessCpuMsPerSec: blank ? (after.cpu[after.gpu] - before.cpu[before.gpu]) * factor : null,
            rssDelta: blank ? after.rssMiB - blank.rssMiB : null,
        };
    } finally { await close(); }
}

try {
    assert(process.env.HIVE_PIP_BASELINE, "Set HIVE_PIP_BASELINE to the previous Pip.js export");
    const previous = describe(process.env.HIVE_PIP_BASELINE), current = describe("Examples/Pip/Pip.js");
    assert.equal(previous.asset, current.asset, "Use the same Pip artwork in both builds");
    const runs = [];
    for (let r = 0; r < settings.rounds; r++) {
        for (let i = 0; i < variants.length; i++) {
            const row = await run(variants[(i + r) % variants.length], r + 1);
            runs.push(row);
            console.log(row);
            record(name, { settings, previous, current, runs });
        }
    }
} finally { server.close(); }

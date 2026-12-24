// Run from the project root with the isolated packages in Docs/Benchmarks.md.
// node Scripts/check-playback.mjs [--baseline DIR | --svg] [--canvas] [--current DIR] [--out DIR]
// Both flat <name>.js and Examples-style <name>/<name>.js directories work.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";

const require = createRequire(resolve(".build/web-bench/package.json"));
const { chromium } = require("playwright-core");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const { values } = parseArgs({ options: {
    current: { type: "string", default: "Examples" },
    baseline: { type: "string" }, svg: { type: "boolean" }, canvas: { type: "boolean" },
    out: { type: "string", default: ".build/speed/visual" }
} });
if (values.svg && values.baseline) throw Error("Choose either a saved baseline or --svg.");
const prior = values.baseline ?? ".build/speed/baseline";
const forceSvg = values.svg || (!values.baseline && !existsSync(prior));
const output = values.out;
mkdirSync(output, { recursive: true });

function source(folder, name) {
    const flat = join(folder, name + ".js");
    const file = existsSync(flat) ? flat : join(folder, name, name + ".js");
    const bytes = readFileSync(file);
    return { url: "data:text/javascript;base64," + bytes.toString("base64"),
        id: { file, bytes: bytes.length, sha256: createHash("sha256").update(bytes).digest("hex") } };
}

// Times are seconds since entry into the current clip. The first burst runs
// through play() at 120 Hz, even for authored content with a lower key rate.
// The second player leads by half a tick to catch cache keys rounded to frames.
function burst(offset, state) {
    return [
        { at: offset, state, action: "start", lead: 1 / 240 },
        ...Array.from({ length: 6 }, (_, i) => ({
            at: offset + (i + 1) / 120, state, action: "tick", lead: 1 / 240
        })),
        { at: offset + 0.059, state, action: "pause" },
    ];
}
const poses = (state, ...times) => times.map(at => ({ state, at }));
const input = (action, state) => ({ action, state, at: 0 });
const scenes = [
    { name: "Pip", width: 384, height: 384, steps: [
        ...burst(0.325, "Hello"),
        input("hover", "Listen"), ...poses("Listen", 0.063, 0.125, 0.249, 0.251, 0.713),
        input("jump", "Hop"), ...poses("Hop", 0.045, 0.091),
        ...burst(0.174, "Hop"), ...poses("Hop", 0.51, 0.893, 1.0999),
        input("exit", "Listen"), ...poses("Listen", 0.1, 0.201),
        input("leave", "Hello"), ...poses("Hello", 0.11, 0.221),
        input("jump", "Hop"), ...poses("Hop", 0.045, 0.8),
        input("exit", "Hello"), ...poses("Hello", 0.075, 0.155),
        // Interrupt a fade, then discard both active views with a reset.
        input("hover", "Listen"), ...poses("Listen", 0.03),
        input("jump", "Hop"), ...poses("Hop", 0.039),
        input("reset", "Hello"), ...poses("Hello", 3.995, 4, 4.005)
    ] },
    { name: "Chase", width: 640, height: 360, steps: [
        ...poses("The chase", 0, 0.125, 0.782, 2.157), ...burst(3.617, "The chase"),
        ...poses("The chase", 3.82, 4.021, 4.2, 4.515, 5.09, 5.912, 6.394, 6.4, 6.407)
    ] },
    { name: "Kite", width: 364, height: 364, steps: [
        ...poses("Sea breeze", 0, 0.0332, 0.0335, 0.271), ...burst(0.677, "Sea breeze"),
        ...poses("Sea breeze", 1.011, 1.4998, 1.5002, 1.842, 2.197, 2.995, 3, 3.005)
    ] }
];

function prepare({ urls, forceSvg, preferCanvas, width, height }) {
    // Only the host's animation callbacks are controlled. Browser SVG, canvas,
    // transforms, fades and rasterization all run through the production code.
    let now = 1000, serial = 0;
    const queue = new Map();
    window.requestAnimationFrame = fn => { queue.set(++serial, fn); return serial; };
    window.cancelAnimationFrame = id => queue.delete(id);
    function frame(delta) {
        now += delta * 1000;
        for (const id of [...queue.keys()]) {
            const fn = queue.get(id);
            queue.delete(id);
            fn?.(now);
        }
    }
    const pairs = [];
    document.body.style.cssText = "margin:0;background:#465467";
    return Promise.all(urls.map(url => import(url))).then(modules => {
        // Rows show the first instance and a second copy, columns show the
        // reference and the candidate. Distinct module URLs isolate caches.
        for (let row = 0; row < 2; row++) {
            pairs.push(modules.map(({ default: mount }, col) => {
                const host = document.body.appendChild(document.createElement("div"));
                host.style.cssText = "position:absolute;width:" + width + "px;height:" + height +
                    "px;left:" + col * width + "px;top:" + row * height + "px";
                const renderer = col ? (preferCanvas ? "canvas" : "auto") : (forceSvg ? "svg" : "auto");
                return mount(host, { autoplay: false, renderer });
            }));
        }
        window.playbackStep = ({ action, at, lead = 0 }) => {
            const players = pairs.flat();
            if (action === "tick") frame(1 / 120);
            else for (const [i, player] of players.entries()) {
                if (action === "hover" || action === "leave") {
                    if (!player.set("Hover", action === "hover")) throw Error("Missing Hover input");
                    player.advance(0);
                } else if (action === "jump") {
                    if (!player.fire("Jump")) throw Error("Missing Jump input");
                    player.advance(0);
                } else if (action === "exit") player.advance(1.1 - player.time);
                else if (action === "reset") player.reset();
                else {
                    if (action === "pause") player.pause();
                    player.advance(at + (i >= 2 ? lead : 0) - player.time);
                    if (action === "start") player.play();
                }
            }
            if (action === "start") frame(0);
            return players.map(p => ({ time: p.time, state: p.state, paused: p.paused }));
        };
        window.releasePlayers = () => {
            pairs.flat().forEach(p => p.destroy());
            return queue.size;
        };
    });
}

function delta(a, b) {
    let error = 0, over32 = 0, changed = 0;
    for (let i = 0; i < a.length; i += 4) {
        const r = Math.abs(a[i] - b[i]);
        const g = Math.abs(a[i + 1] - b[i + 1]);
        const blue = Math.abs(a[i + 2] - b[i + 2]);
        error += r + g + blue;
        over32 += Math.max(r, g, blue) > 32;
        changed += r + g + blue > 0;
    }
    return { mean: error * 4 / (3 * a.length), over32: over32 * 4 / a.length, changed };
}

// Allow slight antialiasing changes between Canvas and SVG. Reject large
// channel errors on over 0.5% of a frame, even on a mostly static background.
const limits = { mean: 0.6, over32: 0.005, temporalMin: 0.7, temporalMax: 1.3 };
const browser = await chromium.launch({ channel: "chrome", headless: true });
const report = { chrome: browser.version(), reference: forceSvg ? "forced SVG" : "saved modules",
    renderer: values.canvas ? "canvas" : "auto",
    limits, samples: [], errors: [], modules: {} };

async function check({ name, width, height, steps }) {
    const page = await browser.newPage({ viewport: { width: width * 2, height: height * 2 } });
    page.on("pageerror", error => report.errors.push(error.message.slice(0, 300)));
    const current = source(values.current, name);
    const previous = forceSvg ? current : source(prior, name);
    report.modules[name] = { reference: previous.id, current: current.id, width, height };
    await page.evaluate(prepare, {
        urls: [previous.url + "#reference", current.url + "#current"], forceSvg,
        preferCanvas: values.canvas, width, height
    });
    const ctx = createCanvas(width * 2, height * 2).getContext("2d");
    let last, worst = -1, motionChecks = 0;
    const failures = report.errors.length;
    for (const [index, step] of steps.entries()) {
        const players = await page.evaluate(step => window.playbackStep(step), step);
        const label = name + "-" + String(index).padStart(2, "0") + "-" + step.state.replaceAll(" ", "-");
        const errors = [];
        const active = step.action === "tick" || step.action === "start";
        for (const [i, player] of players.entries()) {
            const expected = step.at + (i >= 2 ? step.lead ?? 0 : 0);
            if (player.state !== step.state || !Number.isFinite(player.time) ||
                Math.abs(player.time - expected) > 1e-8 || player.paused !== !active)
                errors.push("player " + i + " clock or state " + JSON.stringify(player));
        }
        const screenshot = await page.screenshot();
        ctx.drawImage(await loadImage(screenshot), 0, 0);
        const images = players.map((_, i) =>
            ctx.getImageData((i % 2) * width, Math.floor(i / 2) * height, width, height).data);
        for (const row of [0, 1]) {
            const i = row * 2;
            const diff = delta(images[i], images[i + 1]);
            const sample = { name, index, ...step, instance: row + 1, observedTime: players[i + 1].time, ...diff };
            if (diff.mean > limits.mean || diff.over32 > limits.over32)
                errors.push("row " + row + " RGB difference " + JSON.stringify(diff));
            if (step.lead && row === 1) {
                sample.referenceLeadMotion = delta(images[0], images[2]).mean;
                sample.actualLeadMotion = delta(images[1], images[3]).mean;
                if (sample.referenceLeadMotion > 0.01 &&
                    sample.actualLeadMotion < limits.temporalMin * sample.referenceLeadMotion)
                    errors.push("independent poses collapsed within a single 120 Hz tick");
            }
            if (step.action === "tick" || step.action === "pause") {
                const reference = delta(images[i], last[i]);
                const actual = delta(images[i + 1], last[i + 1]);
                sample.referenceMotion = reference.mean;
                sample.actualMotion = actual.mean;
                if (reference.mean > 0.01) {
                    motionChecks++;
                    const ratio = actual.mean / reference.mean;
                    if (ratio < limits.temporalMin || ratio > limits.temporalMax)
                        errors.push("row " + row + " unexpected motion ratio " + ratio);
                }
            }
            if (diff.mean > worst) {
                worst = diff.mean;
                writeFileSync(join(output, name + "-worst.png"), screenshot);
            }
            report.samples.push(sample);
        }
        if (errors.length) {
            writeFileSync(join(output, label + ".png"), screenshot);
            report.errors.push(...errors.map(error => label + " " + error));
        }
        last = images;
    }
    const remaining = await page.evaluate(() => window.releasePlayers());
    if (remaining) report.errors.push(name + " left " + remaining + " callbacks after destroy");
    if (motionChecks < 6) report.errors.push(name + " reference did not move enough for a timing comparison");
    console.log(name, steps.length * 2, "pose pairs,", motionChecks, "motion checks, worst mean RGB error",
        worst.toFixed(4), "and", report.errors.length - failures, "errors");
    await page.close();
}

try {
    for (const scene of scenes) await check(scene);
    assert.deepEqual(report.errors, []);
} catch (error) {
    if (!report.errors.length) report.errors.push(error.message.slice(0, 500));
    throw error;
} finally {
    writeFileSync(join(output, "playback.json"), JSON.stringify(report, null, 2) + "\n");
    await browser.close();
}

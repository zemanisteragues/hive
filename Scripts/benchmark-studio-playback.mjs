// From the repository root with the dependencies in Docs/Benchmarks.md:
//   mkdir -p .build/comparison/previous
//   git archive <earlier revision> Studio | tar -x -C .build/comparison/previous
//   HIVE_STUDIO_BASELINE=.build/comparison/previous/Studio node Scripts/benchmark-studio-playback.mjs
// Paired headless Chrome runs of two copies of the browser editor. Each plays
// the scene from Windows/PerformanceProbe.js and reads the main thread's own
// counters. A CPU throttle stands in for a slower computer. These runs cannot
// establish displayed frames, WebView2 behavior or Windows performance.
// --smoke runs one short round.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { chromium, environment, median, server, smoke } from "./benchmark-common.mjs";
import { record } from "./pip-lab.mjs";

server.close();
assert(process.env.HIVE_STUDIO_BASELINE, "Set HIVE_STUDIO_BASELINE to the earlier Studio directory");
const editors = { baseline: resolve(process.env.HIVE_STUDIO_BASELINE), studio: resolve("Studio") };
const settings = {
    layers: [240, 500], throttles: [1, 4], settleMs: 1000, sampleMs: smoke ? 800 : 4000,
    rounds: smoke ? 1 : 3, viewport: { width: 1440, height: 900 },
};
const home = "https://studio.hive.invalid/";
const probe = readFileSync("Windows/PerformanceProbe.js", "utf8");
const types = { html: "text/html", css: "text/css", js: "text/javascript", svg: "image/svg+xml", woff2: "font/woff2" };

async function run(editor, round) {
    const browser = await chromium.launch({ channel: "chrome", headless: true });
    try {
        environment.chrome = browser.version();
        const page = await browser.newPage({ viewport: settings.viewport });
        const errors = [];
        page.on("pageerror", e => errors.push(e.message));
        // Exact names only. A request can never select another path.
        await page.route("**/*", route => {
            const url = route.request().url();
            const path = url.slice(home.length) || "index.html";
            if (!url.startsWith(home) || !/^(assets\/)?[\w-]+\.(html|css|js|woff2|svg)$/.test(path)) return route.abort();
            return route.fulfill({ contentType: types[path.split(".").at(-1)], path: resolve(editors[editor], path) });
        });
        await page.goto(home);
        await page.waitForFunction(() => document.body.dataset.ready === "true");
        assert.equal(await page.evaluate(probe), true);
        await page.waitForFunction(() => window.hivePerformance.status === "ready");
        const tab = await page.context().newCDPSession(page);
        await tab.send("Performance.enable");
        const counters = async () => Object.fromEntries(
            (await tab.send("Performance.getMetrics")).metrics.map(m => [m.name, m.value]));
        const rows = [];
        for (const throttle of settings.throttles) {
            await tab.send("Emulation.setCPUThrottlingRate", { rate: throttle });
            for (const layers of settings.layers) {
                await page.evaluate(n => window.hivePerformance.prepare(n), layers);
                await page.waitForFunction(() => window.hivePerformance.status !== "loading");
                assert.equal(await page.evaluate(() => window.hivePerformance.status), "playing");
                await page.waitForTimeout(settings.settleMs);
                assert.equal(await page.evaluate(() => window.hivePerformance.start()), true);
                const before = await counters();
                await page.waitForTimeout(settings.sampleMs);
                const after = await counters();
                const result = await page.evaluate(() => window.hivePerformance.finish());
                assert(result && result.layers === layers && result.svg.count > 1, "Playback was interrupted");
                const perUpdate = key => (after[key] - before[key]) * 1000 / result.svg.count;
                rows.push({
                    editor, round, layers, throttle, updates: result.svg.count,
                    updateHz: result.svg.hz, p95Ms: result.svg.p95Ms,
                    scriptMs: perUpdate("ScriptDuration"), styleMs: perUpdate("RecalcStyleDuration"),
                    layoutMs: perUpdate("LayoutDuration"), mainThreadMs: perUpdate("TaskDuration"),
                });
            }
        }
        assert.deepEqual(errors, []);
        return rows;
    } finally { await browser.close(); }
}

const runs = [];
for (let r = 0; r < settings.rounds; r++) {
    for (const editor of r % 2 ? ["studio", "baseline"] : ["baseline", "studio"]) {
        for (const row of await run(editor, r + 1)) {
            runs.push(row);
            console.log(row);
        }
    }
}
const summary = [];
for (const throttle of settings.throttles) for (const layers of settings.layers) for (const editor of Object.keys(editors)) {
    const group = runs.filter(r => r.editor === editor && r.layers === layers && r.throttle === throttle);
    const middle = key => median(group.map(r => r[key]));
    summary.push({
        editor, layers, throttle, updateHz: middle("updateHz"), p95Ms: middle("p95Ms"),
        styleMs: middle("styleMs"), mainThreadMs: middle("mainThreadMs"),
    });
}
record("studio-playback", { settings, runs, summary });

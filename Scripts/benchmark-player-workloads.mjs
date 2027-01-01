// From the repository root with the dependencies in Docs/Benchmarks.md:
// HIVE_PIP_BASELINE=/path/to/previous/Pip.js node Scripts/benchmark-player-workloads.mjs
// Paired Chrome runs of the previous and current Pip export on pages that the
// 1,000-tile crowd test leaves out: independent clocks, one visible player and
// players that are mounted but outside the viewport. --smoke runs one short
// round. CPU time and playback clocks measure neither displayed frames nor
// energy use.
import assert from "node:assert/strict";
import { chromium, environment, median, origin, processes, server, smoke } from "./benchmark-common.mjs";
import { record } from "./pip-lab.mjs";

assert(process.env.HIVE_PIP_BASELINE, "Set HIVE_PIP_BASELINE to the previous Pip.js export");
const settings = { warmupMs: 1200, sampleMs: smoke ? 800 : 4000, rounds: smoke ? 1 : 3 };

// Each page leaves its players in window.players. A grid has no update
// counter, so its clock stands in at the 60 Hz headless callback rate.
async function mountPage({ engine, workload }) {
    const { default: mount } = await import(engine === "baseline" ? "/previous.js" : "/Pip.js");
    const add = (style, parent = document.body) => {
        const host = parent.appendChild(document.createElement("div"));
        host.style.cssText = style;
        return host;
    };
    const tiles = () => {
        document.body.style.cssText = "margin:0;display:grid;grid-template-columns:repeat(10,96px)";
        return Array.from({ length: 100 }, () => add("height:96px"));
    };
    if (workload === "independent") {
        window.players = tiles().map((host, i) => {
            const player = mount(host, { autoplay: false });
            player.advance(i * 0.04);
            return player;
        });
        for (const player of players) player.play();
    } else if (workload === "synchronized") {
        window.players = tiles().map(host => mount(host));
    } else if (workload === "single") {
        window.players = [mount(add("width:640px;height:640px"))];
    } else if (workload === "hidden") {
        add("height:3000px");
        window.players = Array.from({ length: 5 }, () => mount(add("width:320px;height:320px"), { renderer: "svg" }));
    } else {
        add("height:3000px");
        const grid = mount.grid(add("width:700px"), { count: 1000, columns: 40 });
        window.players = [{ get updates() { return Math.round(grid.time * 60); }, destroy: grid.destroy }];
    }
    return players.length;
}
const workloads = {
    independent: { side: 960, label: "100 visible players spaced 40 ms apart" },
    synchronized: { side: 960, label: "100 visible players started together" },
    single: { side: 720, label: "One visible 640 px player on SVG" },
    hidden: { side: 720, label: "Five SVG players 3,000 px below the viewport" },
    hiddenGrid: { side: 720, label: "A 1,000-tile shared grid 3,000 px below the viewport" },
};

async function run(workload, engine, round) {
    const browser = await chromium.launch({ channel: "chrome", headless: true });
    try {
        environment.chrome = browser.version();
        const { side } = workloads[workload];
        const page = await browser.newPage({ viewport: { width: side, height: side }, deviceScaleFactor: 1 });
        const errors = [];
        page.on("pageerror", e => errors.push(e.message));
        await page.goto(origin);
        const count = await page.evaluate(mountPage, { engine, workload });
        const session = await browser.newBrowserCDPSession();
        const tab = await page.context().newCDPSession(page);
        await tab.send("Performance.enable");
        const mainThread = async () => (await tab.send("Performance.getMetrics")).metrics
            .find(m => m.name === "TaskDuration").value;
        const updates = () => page.evaluate(() => players.reduce((n, p) => n + p.updates, 0));
        await page.waitForTimeout(settings.warmupMs);
        const before = await processes(session), task = await mainThread(), first = await updates();
        await page.waitForTimeout(settings.sampleMs);
        const after = await processes(session), taskEnd = await mainThread(), last = await updates();
        assert.deepEqual(Object.keys(before.cpu), Object.keys(after.cpu));
        const seconds = (after.stamp - before.stamp) / 1000;
        const cpu = Object.keys(after.cpu).reduce((sum, id) => sum + after.cpu[id] - before.cpu[id], 0);
        assert(last > first, "Playback clocks failed to advance");
        await page.evaluate(() => players.forEach(p => p.destroy()));
        assert.deepEqual(errors, []);
        return {
            workload, engine, round, players: count, seconds,
            cpuMsPerSec: cpu * 1000 / seconds,
            mainThreadMsPerSec: (taskEnd - task) * 1000 / seconds,
            updatesPerPlayerHz: (last - first) / seconds / count,
        };
    } finally { await browser.close(); }
}

try {
    const runs = [];
    const names = Object.keys(workloads);
    for (let r = 0; r < settings.rounds; r++) {
        for (const [i, workload] of names.entries()) {
            for (const engine of (r + i) % 2 ? ["hive", "baseline"] : ["baseline", "hive"]) {
                const row = await run(workload, engine, r + 1);
                runs.push(row);
                console.log(row);
            }
        }
    }
    const summary = {};
    for (const workload of names) {
        summary[workload] = { label: workloads[workload].label };
        for (const engine of ["baseline", "hive"]) {
            const group = runs.filter(r => r.workload === workload && r.engine === engine);
            summary[workload][engine] = {
                cpuMsPerSec: median(group.map(r => r.cpuMsPerSec)),
                mainThreadMsPerSec: median(group.map(r => r.mainThreadMsPerSec)),
            };
        }
    }
    record("player-workloads", { settings, runs, summary });
} finally { server.close(); }

// npm ci --prefix Examples/Piplo
// node --test Scripts/check-site.mjs
// Optional: HIVE_SITE_URL=https://hive.vimanyusharma.com node --test Scripts/check-site.mjs
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { after, before, test } from "node:test";
import { fileURLToPath } from "node:url";

const require = createRequire(new URL("../Examples/Piplo/package.json", import.meta.url));
const { chromium, firefox, webkit } = require("playwright-core");
const engine = process.env.HIVE_BROWSER ?? "chrome";
const driver = new Map([["chrome", chromium], ["firefox", firefox], ["webkit", webkit]]).get(engine);
assert.ok(driver, "Use chrome, firefox or webkit for HIVE_BROWSER");
const deployed = process.env.HIVE_SITE_URL;
const { origin } = new URL(deployed || "https://hive.test");
let browser;
before(async () => {
    browser = await driver.launch(engine === "chrome" ? { channel: "chrome" } : {});
    console.log(engine, browser.version());
});
after(async () => { await browser?.close(); });

async function visit(t, path, phone = false) {
    const page = await browser.newPage({
        viewport: phone ? { width: 375, height: 744 } : { width: 1440, height: 920 },
        hasTouch: phone, isMobile: phone && engine !== "firefox", reducedMotion: "reduce", serviceWorkers: "block"
    });
    const errors = [];
    page.setDefaultTimeout(deployed ? 20000 : 7000);
    page.on("pageerror", error => errors.push(error.message));
    page.on("response", response => {
        if (response.status() >= 400) errors.push(response.status() + " " + response.url());
    });
    t.after(async () => {
        await page.close();
        assert.deepEqual(errors, []);
    });
    // A local run serves the files in web/ without a server, including full
    // MP4 responses to exercise the article's non-range video fallback.
    await page.route("**/*", route => {
        const request = route.request();
        const url = new URL(request.url());
        if (url.origin !== origin || !["GET", "HEAD"].includes(request.method())) return route.abort();
        if (url.protocol === "blob:") return route.continue();
        if (deployed) return route.continue();
        const file = request.isNavigationRequest() && !url.pathname.includes(".")
            ? (url.pathname === "/" ? "/index" : url.pathname) + ".html" : url.pathname;
        return route.fulfill({ path: fileURLToPath(new URL("../web" + file, import.meta.url)) });
    });
    const response = await page.goto(origin + path);
    assert.equal(response.status(), 200);
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
        "The page overflows its viewport");
    return page;
}

// Exercise keyboard navigation from the document itself. Locator.press()
// focuses its target automatically and by itself cannot prove Tab reachability.
// On macOS WebKit, Option+Tab includes links and buttons with the default
// keyboard-navigation preference. Keep the system preference untouched.
const tab = engine === "webkit" && process.platform === "darwin" ? "Alt+Tab" : "Tab";
async function tabTo(page, selector, limit = 32) {
    for (let i = 0; i < limit; i++) {
        await page.keyboard.press(tab);
        if (await page.evaluate(sel => document.activeElement.matches(sel), selector)) return;
    }
    assert.fail("Tab did not reach " + selector + ". Focus ended on " +
        await page.evaluate(() => document.activeElement.outerHTML.slice(0, 120)));
}

test("keyboard-only playback, focus containment, seeking and escape", async t => {
    const page = await visit(t, "/");
    await tabTo(page, "#expandButton");
    await page.keyboard.press("Enter");
    const expanded = page.locator("#film.enlarged");
    await expanded.waitFor();
    await tabTo(page, "#playButton", 4);
    await page.keyboard.press("Space");
    assert.equal(await page.locator("#playButton").getAttribute("aria-label"), "Pause");
    await page.keyboard.press("Space");
    await tabTo(page, "#seek", 3);
    await page.keyboard.press("End");
    assert.equal(await page.locator("#clock").textContent(), "06:11");
    await page.keyboard.press(tab);
    assert.ok(await page.locator("#expandButton:focus").count(), "Tab should stay in the expanded player");
    await page.keyboard.press("Shift+" + tab);
    assert.ok(await page.locator("#seek:focus").count(), "Reverse tab should stay in the player");
    await page.keyboard.press("Escape");
    assert.equal(await expanded.count(), 0);
    assert.equal(await page.locator("#expandButton:focus").count(), 1);
    await tabTo(page, '[data-scene="Pip"]');
    await page.keyboard.press("Enter");
    assert.equal(await page.locator('[data-scene="Pip"]').getAttribute("aria-pressed"), "true");
});

for (const path of ["/", "/docs", "/docs/keyframes", "/blog", "/blog/pip", "/blog/timing", "/blog/packing",
    "/benchmarks", "/benchmarks/expanded"]) {
    test("automated accessibility checks for " + path, async t => {
        const page = await visit(t, path);
        if (path === "/") await page.locator("#gallery article button").first().waitFor();
        if (path === "/blog/pip") await page.locator("#jump").waitFor();
        if (path === "/benchmarks") await page.locator("#crowd-toggle").waitFor();
        if (path === "/benchmarks/expanded") await page.locator("#tabs button").first().waitFor();
        await page.addScriptTag({ path: require.resolve("axe-core/axe.min.js") });
        const failures = await page.evaluate(async () => {
            await document.fonts.ready;
            const { violations } = await window.axe.run(document, {
                runOnly: { type: "tag", values: [
                    "wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"
                ] }
            });
            return violations.map(v => [v.id, v.nodes.map(n => [n.target, n.failureSummary])]);
        });
        assert.deepEqual(failures, []);
    });
}

test("the mobile benchmark demo uses one paused surface and supports keyboard playback", async t => {
    const page = await visit(t, "/benchmarks", true);
    const toggle = page.locator("#crowd-toggle");
    await toggle.waitFor();
    assert.equal(await toggle.innerText(), "Play");
    await page.locator("#crowd-size").selectOption("1000");
    assert.equal(await page.locator("#crowd canvas").count(), 1);
    await toggle.press("Enter");
    assert.equal(await toggle.innerText(), "Pause");
    await toggle.press("Space");
    assert.equal(await toggle.innerText(), "Play");
    assert.equal(await page.locator("#players .bench-charts table").count(), 3);
});

test("published crowd tables agree with the downloadable three-run medians", async t => {
    const page = await visit(t, "/benchmarks");
    const data = await page.evaluate(async () => {
        const read = async name => (await fetch("/benchmarks/data/" + name + ".json")).json();
        const archive = await read("results");
        const rows = query => [...document.querySelectorAll(query)].filter(r => r.cells.length === 3)
            .map(row => [...row.cells].slice(1).map(c => Number(c.textContent.replaceAll(",", ""))));
        return {
            release: await Promise.all(["crowd-updates", "crowd-updates-firefox", "crowd-updates-webkit"].map(read)),
            earlier: archive.browsers.runs.filter(r => r.n === 1000),
            tables: rows("#players .bench-charts tbody tr"),
            comparison: rows("#comparison .bench-comparison tbody tr")
        };
    });
    // A failed trial stays in the data. Fewer than three valid trials show as incomplete.
    function medians(runs, engines) {
        return engines.map(engine => {
            const group = runs.filter(r => r.engine === engine);
            assert.equal(group.length, 3);
            const median = (key, digits) => {
                const valid = group.filter(r => !r.failure).map(r => r[key]).filter(Number.isFinite);
                return valid.length === 3 ? Number(valid.sort((a, b) => a - b)[1].toFixed(digits)) : NaN;
            };
            return [median("cpuMsPerSec", 1), median("medianHz", 2)];
        });
    }
    assert.deepEqual(data.tables, data.release.flatMap(d => {
        assert.equal(d.current.asset, d.previous.asset);
        assert.equal(d.settings.count, 1000);
        assert.ok(d.runs.every(r => r.minChangedPixels > 10));
        return medians(d.runs, ["baseline", "hive", "batch"]);
    }));
    assert.deepEqual(data.comparison, ["chrome", "firefox", "webkit"].flatMap(browser =>
        medians(data.earlier.filter(r => r.browser === browser), ["hive", "canvas-lite", "webgl2"])));
});

test("unreleased update tables agree with the downloadable paired medians", async t => {
    const page = await visit(t, "/benchmarks");
    const data = await page.evaluate(async () => {
        const read = async name => (await fetch("/benchmarks/data/update-" + name + ".json")).json();
        const cells = query => [...document.querySelectorAll(query)].filter(row => row.cells.length === 3)
            .map(row => [...row.cells].slice(1).map(c => Number(c.textContent.replaceAll(",", ""))));
        return {
            rows: cells("#update .bench-charts tbody tr"), rive: cells("#update .bench-comparison tbody tr"),
            crowd: await read("crowd"), pages: await read("player-workloads"), studio: await read("studio-playback"),
            patrol: await read("rive-patrol"), grid: await read("rive-grid"), stagger: await read("rive-stagger")
        };
    });
    // The crowd file pools three repetitions. Every other table has three runs.
    function pick(runs, match, key, digits, count = 3) {
        const group = runs.filter(r => Object.entries(match).every(([name, value]) => r[name] === value));
        assert.equal(group.length, count);
        const sorted = group.map(r => r[key]).sort((a, b) => a - b);
        return Number(((sorted[Math.floor(count / 2)] + sorted[Math.floor((count - 1) / 2)]) / 2).toFixed(digits));
    }
    assert.equal(data.crowd.current.asset, data.crowd.previous.asset);
    assert.equal(data.crowd.settings.count, 1000);
    assert.ok(data.crowd.runs.every(r => r.minChangedPixels > 10));
    assert.deepEqual(data.rows, [
        ...["baseline", "hive", "batch"].map(engine =>
            [pick(data.crowd.runs, { engine }, "cpuMsPerSec", 1, 9), pick(data.crowd.runs, { engine }, "medianHz", 2, 9)]),
        ...["independent", "synchronized", "single", "hidden", "hiddenGrid"].map(workload =>
            ["baseline", "hive"].map(engine => pick(data.pages.runs, { workload, engine }, "cpuMsPerSec", 1))),
        ...["baseline", "studio"].map(editor => [
            pick(data.studio.runs, { editor, layers: 240, throttle: 1 }, "mainThreadMs", 1),
            pick(data.studio.runs, { editor, layers: 240, throttle: 4 }, "updateHz", 1)
        ])
    ]);
    // Four players, six runs each: Pip Patrol, three synchronized grids and a staggered grid.
    assert.ok(data.patrol.runs.every(r => r.score === 2400));
    const engines = ["baseline", "hive", "canvas-lite", "webgl2"];
    const series = [
        [data.patrol.runs, {}, "slowestClock"],
        ...[10, 50, 100].map(n => [data.grid.runs, { n }, "medianHz"]),
        [data.stagger.runs, { n: 100 }, "medianHz"]
    ];
    assert.deepEqual(data.rive, series.flatMap(([runs, match, clock]) => engines.map(engine =>
        [pick(runs, { ...match, engine }, "cpuMsPerSec", 1, 6), pick(runs, { ...match, engine }, clock, 2, 6)])));
});

test("repeat-run table agrees with the paired changes in every repetition", async t => {
    const page = await visit(t, "/benchmarks");
    const data = await page.evaluate(async () => {
        const read = async name => (await fetch("/benchmarks/data/update-" + name + ".json")).json();
        return {
            rows: [...document.querySelectorAll("#update .bench-repeat tbody tr")].map(row => [...row.cells].map(c => c.textContent)),
            repeat: await read("repeat"), crowd: await read("crowd"), matched: await read("crowd-matched"),
            pages: await read("player-workloads"), studio: await read("studio-playback"), patrol: await read("patrol")
        };
    });
    const later = name => data.repeat.sessions.map(session => session.results[name].runs);
    const pages = [data.pages.runs, ...later("player-workloads")], studio = [data.studio.runs, ...later("studio-playback")];
    const load = workload => [pages, r => r.workload === workload, "engine", "hive", "cpuMsPerSec"];
    const editor = layers => [studio, r => r.layers === layers && r.throttle === 1, "editor", "studio", "mainThreadMs"];
    const all = () => true;
    const tests = [
        ["100 independent clocks", ...load("independent")], ["Five players off screen", ...load("hidden")],
        ["1,000-tile grid off screen", ...load("hiddenGrid")], ["Browser editor · 240 layers", ...editor(240)],
        ["Browser editor · 500 layers", ...editor(500)], ["One visible player", ...load("single")],
        ["Pip Patrol", [data.patrol.runs, ...later("patrol")], all, "engine", "hive", "cpuMsPerSec"],
        ["100 in sync", ...load("synchronized")],
        ["1,000 copies · fixed steps", [data.matched.runs, ...later("crowd-updates-matched")], all, "engine", "hive", "cpuMsPerSec"],
        ["1,000 copies · free running", [...[1, 2, 3].map(n => data.crowd.runs.filter(r => r.repetition === n)), ...later("crowd-updates")],
            all, "engine", "hive", "cpuMsPerSec"]
    ];
    const median = list => {
        const sorted = [...list].sort((a, b) => a - b), middle = sorted.length >> 1;
        return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
    };
    const signed = n => (n > 0 ? "+" : n < 0 ? "−" : "") + Math.abs(n).toFixed(1);
    assert.equal(data.repeat.sessions.length, 2);
    // Two repetitions with the run order reversed back the note about the free-running crowd.
    const swapped = data.repeat.reversed.flatMap(({ runs }) => [1, 2, 3].map(round => {
        const pick = engine => runs.find(r => r.round === round && r.engine === engine).cpuMsPerSec;
        return 100 * (pick("hive") / pick("baseline") - 1);
    }));
    const note = await page.locator("#update .bench-repeat .bench-context").innerText();
    assert.ok(note.includes("gave " + signed(median(swapped)) + "%, with the update higher in three rounds of six"));
    assert.equal(swapped.filter(n => n > 0).length, 3);
    assert.deepEqual(data.rows, tests.map(([label, groups, match, field, update, metric]) => {
        const changes = groups.map(runs => {
            const rows = runs.filter(match);
            return [...new Set(rows.map(r => r.round))].map(round => {
                const pick = build => rows.find(r => r.round === round && r[field] === build)[metric];
                return 100 * (pick(update) / pick("baseline") - 1);
            });
        });
        const flat = changes.flat(), medians = changes.map(median);
        assert.ok(changes.every(rounds => rounds.length === 3), label);
        return [label, signed(median(flat)) + "%", flat.filter(n => n < 0).length + " of " + flat.length,
            signed(Math.min(...medians)) + " to " + signed(Math.max(...medians))];
    }));
});

test("interactive comparison exposes all seven workloads and their downloadable data", async t => {
    const page = await visit(t, "/benchmarks/expanded", true);
    const tabs = page.locator("#tabs button");
    await tabs.first().waitFor();
    assert.equal(await tabs.count(), 7);
    await page.locator("#count").selectOption("100");
    await page.locator("#metric").selectOption("cpuMsPerSec");
    await page.locator("#numbers summary").click();
    for (const tab of await tabs.all()) {
        await tab.click();
        assert.equal(await tab.getAttribute("aria-pressed"), "true");
        assert.ok(await page.locator("#results tbody tr").count() > 0);
        assert.doesNotMatch(await page.locator("#results").innerText(), /undefined|NaN|Infinity/);
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    }
    assert.equal(await page.locator(".archive-links a[download]").count(), 4);
});

test("the desktop timeline respects reduced motion, supports keyboard seeks and compares formats", async t => {
    const page = await visit(t, "/");
    assert.equal(await page.locator("#playButton").getAttribute("aria-label"), "Play");
    await page.locator("#seek").press("End");
    assert.equal(await page.locator("#seek").inputValue(), "191");
    assert.equal(await page.locator("#clock").textContent(), "06:11");
    await page.locator("#rewind").click();
    assert.equal(await page.locator("#clock").textContent(), "00:00");
    await page.locator("#bars a").first().waitFor();
    await page.locator('[data-scene="Pip"]').click();
    assert.equal(await page.locator("#bars a").count(), 5);
    assert.match(await page.locator("#bars a").first().getAttribute("href"), /Pip\.hivepack$/);
});

test("a phone visitor can tap each gallery player and see both download options", async t => {
    const page = await visit(t, "/", true);
    const cards = page.locator("#gallery article");
    await cards.first().waitFor();
    assert.equal(await cards.count(), 6);
    for (const card of await cards.all()) {
        await card.locator("button").tap();
        await card.locator('[role="img"]').waitFor();
        assert.equal(await card.locator("a[download]").count(), 2);
    }
});

test("reduced motion finishes the treasure animation and allows another tap", async t => {
    const page = await visit(t, "/", true);
    const chest = page.getByRole("button", { name: "Open the treasure chest" });
    await chest.scrollIntoViewIfNeeded();
    const surface = chest.locator("canvas").last();
    const detached = canvas => page.waitForFunction(node => !node.isConnected, canvas);
    for (let play = 0; play < 2; play++) {
        const idle = await surface.elementHandle();
        await chest.tap();
        await detached(idle);
        const active = await surface.elementHandle();
        await detached(active);
        // After returning to idle, leave the same surface on a static pose.
        await page.waitForTimeout(250);
        const stopped = await surface.evaluate(async node => {
            const pixels = node.toDataURL();
            await new Promise(resolve => setTimeout(resolve, 230));
            return node.isConnected && pixels === node.toDataURL();
        });
        assert.ok(stopped, "The gallery should stop after one interaction with reduced motion");
    }
});

test("a reader can find a guide, open the result and clear the search", async t => {
    const page = await visit(t, "/docs", true);
    const search = page.getByRole("searchbox");
    await search.fill("three poses");
    assert.equal(await page.locator(".matches").textContent(), "1 match");
    await search.press("Enter");
    await page.locator("article#keyframes").waitFor();
    assert.equal(new URL(page.url()).pathname, "/docs/keyframes");
    await search.fill("three poses");
    assert.equal(await page.locator(".matches").textContent(), "1 match");
    await search.press("Escape");
    assert.equal(await page.locator("[data-entry]:visible").count(), 7);
});

test("the timing article seeks forward and back to the requested video frames", async t => {
    const page = await visit(t, "/blog/timing");
    for (const frame of [108, 125, 47]) {
        await page.locator('[data-frame="' + frame + '"]').click();
        await page.waitForFunction(frame => {
            const video = document.querySelector("#timing video");
            return video.paused && !video.seeking && video.readyState >= 2 &&
                Math.floor(video.currentTime * 30) === frame;
        }, frame);
        assert.match(await page.locator("#moment").textContent(), new RegExp("^Frame " + frame + " · "));
    }
});

test("a reader can trigger Pip, land in Listen and leave the article", async t => {
    const page = await visit(t, "/blog/pip");
    const state = name => page.getByText("State · " + name, { exact: true }).waitFor();
    await page.locator("#hover").click();
    await state("Listen");
    await page.locator("#jump").click();
    await state("Hop");
    await state("Listen");
    await page.locator("#pip .back").click();
    await page.locator("#journal").waitFor();
    assert.equal(await page.locator("#pip-stage").locator('[role="img"]').count(), 0);
});

test("old guide and blog bookmarks reach their permanent pages and preserve query strings", async t => {
    const page = await visit(t, "/docs");
    for (const section of ["docs", "blog"]) {
        await page.goto(origin + "/" + section);
        const slugs = await page.locator("[data-entry]").evaluateAll(links => links.map(a => a.pathname.split("/").pop()));
        assert.equal(slugs.length, section === "docs" ? 7 : 3);
        for (const slug of slugs) {
            const url = origin + "/" + section;
            await page.goto(url + "?ref=bookmark#" + slug, { waitUntil: "commit" });
            await page.waitForURL(url + "/" + slug + "?ref=bookmark");
            await page.locator("article#" + slug + " h1").waitFor();
            assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
        }
    }
    await page.goto(origin + "/docs#main");
    assert.equal(page.url(), origin + "/docs#main");
});

test("blog search uses full article text and exact numbers", async t => {
    const page = await visit(t, "/blog", true);
    const search = page.getByRole("searchbox");
    await search.fill("17");
    assert.equal(await page.locator(".matches").textContent(), "1 match");
    await search.fill("zlib");
    await search.press("Enter");
    await page.locator("article#packing").waitFor();
    assert.equal(new URL(page.url()).pathname, "/blog/packing");
});

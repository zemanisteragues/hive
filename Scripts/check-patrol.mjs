import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
try {
    const page = await browser.newPage({ viewport: { width: 1200, height: 850 }, hasTouch: true });
    page.on("pageerror", e => errors.push(e.message));
    page.on("request", request => {
        if (request.url().startsWith("http")) errors.push(request.url());
    });
    await page.clock.install({ time: new Date("2026-01-01T00:00:00Z") });
    await page.addInitScript(()=>{
        const request=window.requestAnimationFrame.bind(window);
        const cancel=window.cancelAnimationFrame.bind(window);
        const pending=new Set();
        window.requestAnimationFrame=cb=>{
            const id=request(t=>{ pending.delete(id); cb(t); });
            pending.add(id);
            return id;
        };
        window.cancelAnimationFrame=id=>{ pending.delete(id); cancel(id); };
        window.pendingFrames=()=>pending.size;

        // A shared callback can run without repainting a particular idle tile.
        // Count actual canvas clears for copies as well as vector draws.
        const paints = new WeakMap();
        const clear = CanvasRenderingContext2D.prototype.clearRect;
        CanvasRenderingContext2D.prototype.clearRect = function (...args) {
            paints.set(this.canvas, (paints.get(this.canvas) ?? 0) + 1);
            return clear.apply(this, args);
        };
        window.paintCount = canvas => paints.get(canvas) ?? 0;
    });
    await page.clock.pauseAt(new Date("2026-01-01T00:00:01Z"));
    const advance = ms => page.clock.fastForward(ms);
    await page.goto(pathToFileURL(resolve("Examples/PipPatrol/PipPatrol.html")).href);
    const state = async expected => assert.equal(await page.getAttribute("body", "data-mode"), expected);
    const pick = async () => page.evaluate(() => {
        const target = document.getElementById("name").textContent;
        return [...document.querySelectorAll(".tile")].flatMap((b, i) =>
            b.getAttribute("aria-label") === (i + 1) + ". " + target ? [i] : []);
    });
    const tiles = page.locator(".tile");
    const checkPaintRate = async (canvases, count, hz) => {
        const before = await canvases.evaluateAll(nodes => nodes.map(window.paintCount));
        assert.equal(before.length, count);
        const ms = 400;
        await page.clock.runFor(ms);
        const after = await canvases.evaluateAll(nodes => nodes.map(window.paintCount));
        assert.equal(after.length, count);
        const expected = hz * ms / 1000;
        // Allow one update at the clock boundaries.
        for (const [index, value] of after.entries()) {
            const paints = value - before[index];
            assert(Math.abs(paints - expected) <= 1,
                `Canvas ${index} drew ${paints} times in ${ms} ms at a target of ${hz} Hz`);
        }
    };
    const click = async locator => {
        const rect = await locator.boundingBox();
        await page.mouse.click(rect.x + rect.width / 2, rect.y + rect.height / 2);
    };
    await state("ready");
    assert.equal(await page.evaluate(()=>pendingFrames()),1,"One shared character loop at rest");
    assert.equal(await tiles.count(), 9);
    await checkPaintRate(page.locator(".panda canvas"), 9, 30);
    await page.screenshot({ path: ".build/patrol-desktop.png" });
    await click(page.locator("#start"));
    await state("playing");
    await page.keyboard.press("p");
    await advance(6400);
    await state("paused");
    assert.equal(await page.evaluate(()=>pendingFrames()),0,"No game loop while paused");
    await click(page.locator("#start"));
    for (let round = 0; round < 12; round++) {
        await state("playing");
        assert.equal(await page.innerText("#wave").then(s => s.toLowerCase()), "wave " + (1 + Math.floor(round / 4)) + " / 3");
        const matches = await pick();
        assert.equal(matches.length, 1);
        const i = matches[0];
        if (round % 2 === 0) await click(tiles.nth(i));
        else await page.keyboard.press(String(i + 1));
        await state("feedback");
        assert.equal(await tiles.nth(i).locator(".panda > div > div").count(), 2, "Live hop transition round " + round);
        if (round === 0) {
            await checkPaintRate(tiles.nth(i).locator(".panda > div > div:last-child canvas"), 1, 60);
            await state("feedback");
        }
        await page.keyboard.press(String(i + 1));
        await advance(600);
    }
    await state("won");
    assert.equal(await page.evaluate(()=>pendingFrames()),0,"No game loop after victory");
    assert.equal(await page.textContent("#score"), "2400");
    await page.setViewportSize({ width: 390, height: 844 });
    await page.keyboard.press("Enter");
    await state("playing");
    assert.equal(await page.textContent("#score"), "0000");
    await page.screenshot({ path: ".build/patrol-phone.png" });
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth &&
        document.getElementById("board").getBoundingClientRect().bottom <= innerHeight));
    await advance(5100);
    await state("feedback");
    await page.keyboard.press("Escape");
    await advance(9000);
    await state("paused");
    await page.keyboard.press("Escape");
    await advance(610);
    for (let i = 0; i < 2; i++) {
        await state("playing");
        const [target] = await pick();
        await click(tiles.nth((target + 1) % 9));
        assert.equal(await page.locator(".bad").count(), 1);
        await advance(600);
    }
    await state("lost");
    assert.equal(await page.evaluate(()=>pendingFrames()),0,"No game loop after defeat");
    await click(page.locator("#start"));
    await state("playing");
    assert.equal(await page.getAttribute("#lives","aria-label"), "3 lives");
    assert.equal(await page.textContent("#progress"), "0 / 12");
    assert.equal(await page.locator(".panda [role=img]").count(), 9);
    await page.setViewportSize({ width: 844, height: 390 });
    const bounds = await page.locator("#board").boundingBox();
    assert(bounds.y >= 0 && bounds.y + bounds.height <= 390, "Landscape board fits the viewport");
    const [target] = await pick();
    const tile = await tiles.nth(target).boundingBox();
    await page.touchscreen.tap(tile.x + tile.width / 2, tile.y + tile.height / 2);
    await state("feedback");
    assert.equal(await page.textContent("#score"), "0100");
    assert.deepEqual(errors, []);
    console.log("Pip Patrol passed offline. Nine live players, 12 finds, three waves, 2400 points, win, pause, timeout, misses, loss and replay.");
} finally {
    await browser.close();
}

// With Docs/Benchmarks.md's isolated dependencies, run from the package root.
// Two independently clocked canvas views are checked against native SVG.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { chromium, output, origin, server } from "./benchmark-common.mjs";

const { createCanvas, loadImage } = createRequire(output + "/package.json")("@napi-rs/canvas");
const browser = await chromium.launch({ channel: "chrome", headless: true });

function distance(a, b) {
    let total = 0;
    for (let i = 0; i < a.length; i += 4) {
        for (let j = i; j < i + 3; j++) total += Math.abs(a[j] - b[j]);
    }
    return total / (3 * a.length / 4);
}

async function compare(page, ratio, phase) {
    const bitmap = await loadImage(await page.screenshot());
    const ctx = createCanvas(bitmap.width, bitmap.height).getContext("2d");
    ctx.drawImage(bitmap, 0, 0);
    const samples = Array.from({ length: 3 }, (_, i) =>
        ctx.getImageData(320 * ratio * i, 0, 320 * ratio, 320 * ratio).data);
    const mae = distance(samples[0], samples[1]);
    console.log(phase, ratio + "x RGB mean absolute error", mae.toFixed(3));
    assert(mae < 1.5, "Shared rendering diverged from SVG");
    if (phase === "independent") assert(distance(samples[1], samples[2]) > 2);
    else assert(distance(samples[1], samples[2]) < 0.05);
}

async function check(ratio) {
    const page = await browser.newPage({ viewport: { width: 960, height: 520 }, deviceScaleFactor: ratio });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    await page.goto(origin);
    await page.evaluate(async () => {
        const { default: mount } = await import("/Pip.js");
        document.body.style.cssText = "margin:0;display:flex";
        window.boxes = Array.from({ length: 3 }, () => {
            const box = document.body.appendChild(document.createElement("div"));
            box.style.cssText = "width:320px;height:320px";
            return box;
        });
        window.surface = index => boxes[index].firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
        window.p = [
            mount(boxes[0], { autoplay: false, renderer: "svg" }),
            null,
            mount(boxes[2], { autoplay: false })
        ];
        p[2].advance(0.35);
        p[0].advance(p[2].time);
    });
    assert.equal(await page.evaluate(() => p[2].renderer), "svg", "Explicit SVG stays outside the crowd");
    assert.deepEqual(await page.evaluate(async () => {
        const { default: mount } = await import("/Pip.js");
        p[1] = mount(boxes[1], { autoplay: false });
        const promoted = p[2];
        const result = [promoted.renderer, promoted.state, promoted.time, promoted.paused, promoted.updates,
            surface(2)?.getRootNode().querySelector("svg") === null, p[1].time];
        p[1].advance(promoted.time);
        return result;
    }), ["canvas", "Hello", 0.35, true, 1, true, 0]);
    assert.deepEqual(await page.evaluate(() => boxes.map((_, i) => !!surface(i))), [false, true, true]);
    // No manual repaint of the first auto player before checking the promoted pose.
    await compare(page, ratio, "promoted");
    for (const elapsed of [0.85, 2.7, 0.51]) {
        await page.evaluate(delta => p.forEach(view => view.advance(delta)), elapsed);
        await compare(page, ratio, "synchronized");
    }
    await page.evaluate(() => p[2].advance(0.67));
    await compare(page, ratio, "independent");
    // Repaint a paused canvas inside a letterboxed container, remove a
    // frame source and drive real hit targets on a surviving copy.
    await page.evaluate(() => {
        boxes[2].style.height = "500px";
        p[1].destroy();
        p[1].destroy();
        p[2].advance(0.33);
    });
    assert.equal(await page.evaluate(() => p[2].renderer), "canvas", "A survivor keeps its surface");
    await page.waitForFunction(h => surface(2).height === h, 500 * ratio);
    await page.mouse.move(795, 43);
    assert.equal(await page.evaluate(() => { p[2].advance(0); return p[2].state; }), "Hello");
    await page.mouse.move(795, 235);
    assert.equal(await page.evaluate(() => { p[2].advance(0); return p[2].state; }), "Listen");
    assert.equal(await page.evaluate(() => !!surface(2)), false, "Listen needs composited fill and stroke opacity");
    await page.mouse.click(795, 235);
    assert.deepEqual(await page.evaluate(() => {
        p[2].advance(0);
        return [p[0].state, p[2].state];
    }), ["Hello", "Hop"]);
    // A clip change ends the promotion. A forced canvas can promote the
    // surviving auto player again, even before its next manual advance.
    await page.evaluate(() => p[2].reset());
    assert.equal(await page.evaluate(() => p[2].renderer), "svg");
    assert.deepEqual(await page.evaluate(async () => {
        const { default: mount } = await import("/Pip.js");
        p[1] = mount(boxes[1], { autoplay: false, renderer: "canvas" });
        return p.map(view => view.renderer);
    }), ["svg", "canvas", "canvas"]);
    // Test a click before a hover transition has had a chance to run.
    await page.mouse.click(795, 235);
    assert.equal(await page.evaluate(() => { p[2].advance(0); return p[2].state; }), "Hop");
    await page.evaluate(() => { p[2].reset(); p[2].play(); });
    await page.waitForFunction(() => p[2].time > 0.1);
    const fixed = await page.evaluate(() => { p[2].pause(); return p[2].time; });
    await page.waitForTimeout(100);
    assert.equal(await page.evaluate(() => p[2].time), fixed);
    assert(await page.evaluate(async () => {
        const { default: mount } = await import("/Pip.js");
        p[1].destroy();
        const another = mount(boxes[1], { renderer: "svg" });
        const svg = !surface(1);
        another.destroy();
        for (const player of p) player.destroy();
        const first = mount(boxes[0], { autoplay: false });
        const reset = !surface(0);
        first.destroy();
        return svg && reset && boxes.every(box => box.childNodes.length === 0);
    }));
    assert.deepEqual(errors, []);
    await page.close();
}

// Reproduce the grid at distinct times. Move the SVG reference through the
// crowd's poses without advancing any other instance or synchronizing clocks.
async function staggeredGrid() {
    const page = await browser.newPage({ viewport: { width: 960, height: 960 } });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    await page.goto(origin);
    await page.evaluate(async () => {
        const { default: mount } = await import("/Pip.js");
        document.body.style.cssText = "margin:0;display:grid;grid-template-columns:repeat(10,96px)";
        window.p = Array.from({ length: 100 }, (_, i) => {
            const host = document.body.appendChild(document.createElement("div"));
            host.style.height = "96px";
            const view = mount(host, { autoplay: false, renderer: i === 0 ? "svg" : "canvas" });
            view.advance(i * 0.04);
            return view;
        });
    });
    assert.equal(await page.evaluate(() => new Set(p.map(view => view.time)).size), 100);
    assert(await page.evaluate(() => p[0].renderer === "svg" && p.slice(1).every(view => view.renderer === "canvas")));
    const ctx = createCanvas(960, 960).getContext("2d");
    let maxError = 0;
    for (const index of [1, 17, 35, 53, 78, 99]) {
        await page.evaluate(i => p[0].advance(p[i].time - p[0].time), index);
        ctx.drawImage(await loadImage(await page.screenshot()), 0, 0);
        const reference = ctx.getImageData(0, 0, 96, 96).data;
        const tile = ctx.getImageData(index % 10 * 96, Math.floor(index / 10) * 96, 96, 96).data;
        maxError = Math.max(maxError, distance(reference, tile));
    }
    console.log("Staggered grid maximum RGB mean absolute error", maxError.toFixed(3));
    assert(maxError < 1.5);
    await page.evaluate(() => p.forEach(view => view.destroy()));
    assert.deepEqual(errors, []);
    await page.close();
}
// Count actual vector drawing operations in a deterministic manual pass.
// Equal-time peers should copy a matching surface even when other players
// with different clocks draw between them. Distinct times still need a draw.
async function mixedClocks() {
    const page = await browser.newPage({viewport:{width:960,height:960}});
    await page.goto(origin);
    const observations = await page.evaluate(async () => {
        const {default:mount} = await import("/Pip.js");
        const copies = Array.from({length:100}, () => {
            const host = document.body.appendChild(document.createElement("div"));
            host.style.cssText = "width:96px;height:96px";
            return mount(host,{autoplay:false});
        });
        const proto = CanvasRenderingContext2D.prototype;
        const fill = proto.fill, copy = proto.drawImage;
        let fills = 0, blits = 0;
        proto.fill = function(...args) { fills++; return fill.apply(this,args); };
        proto.drawImage = function(...args) { blits++; return copy.apply(this,args); };
        try {
            copies[0].advance(.125);
            const single = fills;
            copies.slice(1).forEach((player,i)=>player.advance(((i+1)%10+1)*.125));
            const mixed = {fills,blits};
            fills = blits = 0;
            copies.forEach(player=>player.advance(0));
            const unchanged = {fills,blits};
            fills = blits = 0;
            copies.forEach((player,i)=>player.advance(2+i/512));
            return {single,mixed,unchanged,unique:{fills,blits}};
        } finally {
            proto.fill = fill;
            proto.drawImage = copy;
            copies.forEach(p=>p.destroy());
        }
    });
    const {single,mixed,unchanged,unique} = observations;
    assert(single>0);
    assert.deepEqual(mixed,{fills:10*single,blits:90});
    assert.deepEqual(unchanged,{fills:0,blits:0});
    assert.deepEqual(unique,{fills:100*single,blits:0});
    console.log("Interleaved, unchanged and unique clocks", observations);
    await page.close();
}
try {
    await check(1);
    await check(2);
    await staggeredGrid();
    await mixedClocks();
    console.log("Independent playback, resize, hit tests, remount and cleanup passed.");
} finally {
    await browser.close();
    server.close();
}

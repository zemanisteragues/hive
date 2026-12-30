// From the repository root after npm ci --prefix Examples/Piplo:
// node --test Scripts/check-web-runtime.mjs
import assert from "node:assert/strict";
import { readFileSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { after, before, describe, test } from "node:test";
import { fileURLToPath } from "node:url";

const { chromium } = createRequire(new URL("../Examples/Piplo/package.json", import.meta.url))("playwright-core");
let browser;
before(async () => { browser = await chromium.launch({ channel: "chrome", headless: true }); });
after(async () => { await browser?.close(); });

async function openPage(t) {
    const page = await browser.newPage({ viewport: { width: 400, height: 400 }, hasTouch: true });
    page.setDefaultTimeout(5000);
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    t.after(async () => {
        await page.close();
        assert.deepEqual(errors, []);
    });
    return page;
}

// Keep the fixtures small so each case can use an isolated page and real mouse
// input. A state change replaces the entire pressed subtree before pointerup.
async function button(t, renderer, overlay = "", click = false) {
    const page = await openPage(t);
    await page.setContent('<body style="margin:0"><main style="position:relative;width:200px;height:200px"></main>');
    for (const file of ["player", "crowd"]) {
        await page.addScriptTag({ path: fileURLToPath(new URL("../Sources/Hive/Web/" + file + ".js", import.meta.url)) });
    }
    const backend = await page.evaluate(({ renderer, overlay, click }) => {
        const rect = '<rect x="50" y="50" width="100" height="100" fill="#008800"';
        const animation = '<animate attributeName="opacity" dur="1s" repeatCount="indefinite" calcMode="spline" ' +
            'keyTimes="0;0.5;1" values="0;1;0" keySplines="0 0 1 1;0 0 1 1"/>';
        const covers = {
            static: rect + ' data-hive-index="1" opacity="0"/>',
            animated: rect + ' data-hive-index="1" opacity="0">' + animation + '</rect>',
            group: '<g opacity="0" data-hive-index="1"><g>' + rect + '/></g></g>',
            groupAnimation: '<g opacity="0" data-hive-index="1">' + animation + rect + '/></g>',
            bound: rect + ' data-hive-index="1"/>'
        };
        const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200">' +
            rect + ' data-hive-index="0"/>' + (covers[overlay] ?? "") + '</svg>';
        const layers = ["button", "cover"];
        const states = ["Idle", "Pressed", "Clicked"].map(id => ({ id, name: id, clipId: id }));
        const input = (id, type) => ({ id, name: id, type, initial: 0 });
        const transition = (from, to, inputId, value) => ({
            from, to, duration: 0, exit: 0, conditions: [{ inputId, comparison: "=", value }]
        });
        const listeners = [
            { event: "Pointer down", inputId: "down", layerId: "button", value: 1 },
            { event: "Pointer up", inputId: "down", layerId: "button", value: 0 }
        ];
        if (click) listeners.push({ event: "Click", inputId: "click", value: 1 });
        const machine = {
            states, entry: "Idle", listeners,
            inputs: [input("down", "Boolean"), input("click", "Trigger"), input("opacity", "Number")],
            transitions: [
                transition("Idle", "Clicked", "click", 1),
                transition("Idle", "Pressed", "down", 1),
                transition("Pressed", "Idle", "down", 0)
            ],
            bindings: overlay === "bound"
                ? [{ inputId: "opacity", layerId: "cover", prop: "opacity", multiplier: 1, offset: 0 }]
                : []
        };
        window.player = createHivePlayer(document.querySelector("main"), {
            layers, machine, timelines: states.map(({ id }) => ({ id, name: id, svg, seconds: 1 }))
        }, false, renderer === "canvas" ? createHiveCrowd() : undefined, renderer === "canvas");
        return player.renderer;
    }, { renderer, overlay, click });
    assert.equal(backend, renderer);
    return page;
}

async function state(page) {
    return page.evaluate(() => { player.advance(0); return player.state; });
}

for (const renderer of ["svg", "canvas"]) {
    describe(renderer + " control", () => {
        test("a touchscreen tap activates the button", async t => {
            const page = await button(t, renderer, "", true);
            await page.touchscreen.tap(100, 100);
            assert.equal(await state(page), "Clicked");
        });

        test("reset and teardown stop tracking a held pointer", async t => {
            const page = await button(t, renderer);
            await page.evaluate(() => {
                window.subscriptions = [];
                const add = window.addEventListener;
                window.addEventListener = function (name, handler, options) {
                    if (name === "pointerup") subscriptions.push(options?.signal);
                    return add.call(this, name, handler, options);
                };
            });
            await page.mouse.move(100, 100);
            for (const operation of ["reset", "destroy"]) {
                await page.mouse.down();
                assert.equal(await state(page), "Pressed");
                const released = await page.evaluate(operation => {
                    player[operation]();
                    return subscriptions.pop()?.aborted;
                }, operation);
                assert.equal(released, true);
                await page.mouse.up();
            }
            assert.equal(await page.locator("main").count(), 0);
        });

        for (const [release, position] of [["over the button", 100], ["elsewhere on stage", 180], ["outside", 300]]) {
            test("given a transition during a press, releasing " + release + " clears the original button", async t => {
                const page = await button(t, renderer);
                await page.mouse.move(100, 100);
                await page.mouse.down();
                assert.equal(await state(page), "Pressed");
                await page.mouse.move(position, position);
                await page.mouse.up();
                assert.equal(await state(page), "Idle");
            });
        }

        for (const event of ["pointercancel", "blur"]) {
            test("given an active press, " + event + " releases it and the next press still works", async t => {
                const page = await button(t, renderer);
                await page.evaluate(() => window.addEventListener("pointerdown", e => window.id = e.pointerId));
                await page.mouse.move(100, 100);
                await page.mouse.down();
                assert.equal(await state(page), "Pressed");
                await page.evaluate(event => {
                    if (event === "blur") window.dispatchEvent(new Event(event));
                    else document.querySelector("main").dispatchEvent(new PointerEvent(event, {
                        pointerId: window.id, bubbles: true
                    }));
                }, event);
                assert.equal(await state(page), "Idle");
                await page.mouse.up();
                await page.mouse.down();
                assert.equal(await state(page), "Pressed");
                await page.mouse.up();
                assert.equal(await state(page), "Idle");
            });
        }

        test("a drag inside one control does not fire Click, but a tap does", async t => {
            const page = await button(t, renderer, "", true);
            await page.mouse.move(75, 75);
            await page.mouse.down();
            await page.mouse.move(125, 125);
            await page.mouse.up();
            assert.equal(await state(page), "Idle");
            await page.mouse.click(100, 100);
            assert.equal(await state(page), "Clicked");
        });

        const variants = renderer === "svg" ? ["static", "group", "groupAnimation", "animated", "bound"] : ["animated"];
        for (const variant of variants) {
            test("a transparent " + variant + " overlay lets the press reach the lower layer", async t => {
                const page = await button(t, renderer, variant);
                await page.mouse.move(100, 100);
                await page.mouse.down();
                assert.equal(await state(page), "Pressed");
                await page.mouse.up();
                assert.equal(await state(page), "Idle");
                if (variant === "static" || variant === "group") return;
                await page.evaluate(() => { player.set("opacity", 1); player.advance(0.5); });
                await page.mouse.down();
                assert.equal(await state(page), "Idle", "Visible overlay should block presses");
                await page.mouse.up();
            });
        }
    });
}

test("Canvas inversion stays accurate near a flat Bézier time tangent", async t => {
    const page = await openPage(t);
    await page.setContent('<body style="margin:0"><main style="width:200px;height:200px"></main>');
    await page.addScriptTag({ path: fileURLToPath(new URL("../Sources/Hive/Web/crowd.js", import.meta.url)) });
    const hits = await page.evaluate(() => {
        const host = document.querySelector("main");
        const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><g>' +
            '<animateTransform attributeName="transform" type="translate" dur="1s" calcMode="spline" ' +
            'keyTimes="0;1" keySplines="0 1 0 1" values="0 0;100000 0"/>' +
            '<rect width="10" height="10" fill="#000" data-hive-index="7"/></g></svg>';
        const view = createHiveCrowd()({ svg }, host, host, true);
        // x(t) = t³, y(t) = 1 - (1 - t)³. At this time the rectangle
        // starts at 149.925 px even though the clock has barely moved.
        view.paint(0.0005 ** 3);
        const result = [5, 155].map(clientX => view.hit({ clientX, clientY: 5 }));
        view.close();
        return result;
    });
    assert.deepEqual(hits, [[], [7]]);
});

describe("Pip offline export", () => {
    async function playback(t) {
        const page = await openPage(t);
        await page.addInitScript(() => {
            let next = 1;
            const queue = new Map();
            window.requestAnimationFrame = fn => { queue.set(next, fn); return next++; };
            window.cancelAnimationFrame = id => queue.delete(id);
            window.frame = time => {
                for (const [key, fn] of [...queue]) {
                    queue.delete(key);
                    fn(time);
                }
            };
        });
        await page.goto(new URL("../Examples/Pip/Pip.html", import.meta.url).href);
        return page;
    }

    for (const hz of [0, 0.5, 1, 2, 3, 4, 30, 120]) {
        test("given a " + hz + " Hz cap, two seconds of callbacks advance two seconds", async t => {
            const page = await playback(t);
            const result = await page.evaluate(rate => {
                const accepted = hive.setFrameRates(rate);
                for (let i = 0; i <= 120; ++i) frame(i * 1000 / 60);
                return { accepted, time: hive.time, updates: hive.updates };
            }, hz);
            assert.ok(result.accepted);
            assert.ok(Math.abs(result.time - 2) < 1e-9, JSON.stringify(result));
            assert.equal(result.updates, Math.min(hz || 60, 60) * 2);
        });
    }

    test("browser suspension remains capped, pause and resume reset the clock", async t => {
        const page = await playback(t);
        const times = await page.evaluate(() => {
            frame(0);
            frame(1000);
            const afterStall = hive.time;
            hive.pause();
            frame(5000);
            hive.play();
            frame(6000);
            const afterResume = hive.time;
            frame(6050);
            return [afterStall, afterResume, hive.time];
        });
        assert.deepEqual(times, [0.25, 0.25, 0.3]);
    });
});

describe("delivered assets", () => {
    const asset = path => new URL("../" + path, import.meta.url);
    const size = path => statSync(asset(path)).size;
    const json = path => JSON.parse(readFileSync(asset(path), "utf8"));

    test("the gallery and Piplo manifests refer to the published module and master sizes", () => {
        const gallery = json("web/samples/measurements.json");
        const piplo = json("Examples/Piplo/src/hive/assets.json");
        assert.equal(gallery.runtimeBytes, size("web/players/runtime.js"));
        assert.equal(piplo.runtime, size("Examples/Piplo/src/hive/runtime.js"));
        for (const { id, jsBytes, hiveBytes, packBytes } of gallery.samples) {
            assert.equal(jsBytes, size("web/players/" + id + ".js"));
            assert.equal(packBytes, size("web/samples/" + id + ".hivepack"));
            assert.equal(hiveBytes, size("web/samples/" + id + ".hive"));
        }
        for (const [id, entry] of Object.entries(piplo)) {
            if (id === "runtime") continue;
            assert.equal(entry.pack, size("Examples/Piplo/art/" + id + ".hivepack"));
            assert.equal(entry.js, size("Examples/Piplo/src/hive/" + id + ".js"));
        }
    });
});

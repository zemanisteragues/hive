// From the repository root after npm ci --prefix Examples/Piplo:
// node --test Scripts/check-web-runtime.mjs
import assert from "node:assert/strict";
import { readFileSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { after, before, describe, test } from "node:test";
import { fileURLToPath } from "node:url";

const { chromium, firefox, webkit } = createRequire(new URL("../Examples/Piplo/package.json", import.meta.url))("playwright-core");
const engine = process.env.HIVE_BROWSER ?? "chrome";
const driver = new Map([["chrome", chromium], ["firefox", firefox], ["webkit", webkit]]).get(engine);
assert.ok(driver, "Use chrome, firefox or webkit for HIVE_BROWSER");
let browser;
before(async () => {
    browser = await driver.launch(engine === "chrome" ? { channel: "chrome" } : {});
    console.log(engine, browser.version());
});
after(async () => { await browser?.close(); });

async function openPage(t, options = {}) {
    const page = await browser.newPage({ viewport: { width: 400, height: 400 }, hasTouch: true, ...options });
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
        const data = {
            layers, machine, timelines: states.map(({ id }) => ({ id, name: id, svg, seconds: 1 }))
        };
        const stage = document.querySelector("main");
        const crowd = renderer === "svg" ? undefined : createHiveCrowd();
        window.player = createHivePlayer(stage, data, false, crowd, renderer === "canvas");
        window.mountPeer = () => createHivePlayer(document.body.appendChild(stage.cloneNode(false)), data, false, crowd);
        return player.renderer;
    }, { renderer, overlay, click });
    assert.equal(backend, renderer === "auto" ? "svg" : renderer);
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

function installFrameClock() {
    let next = 1;
    const queue = new Map();
    window.requestAnimationFrame = fn => { queue.set(next, fn); return next++; };
    window.cancelAnimationFrame = id => queue.delete(id);
    window.pendingFrames = () => queue.size;
    window.frame = time => {
        for (const [key, fn] of [...queue]) {
            queue.delete(key);
            fn(time);
        }
    };
}

describe("automatic renderer selection", () => {
    test("promotion preserves a playing clock, frame cap and independent paused peer", async t => {
        const page = await button(t, "auto");
        await page.evaluate(installFrameClock);
        const samples = await page.evaluate(() => {
            player.setFrameRates(8);
            player.play();
            frame(0);
            frame(125);
            const peer = mountPeer();
            const sample = () => [player.renderer, player.frameRate, player.time, player.updates,
                peer.renderer, peer.paused, peer.time, peer.updates];
            const promoted = sample();
            frame(200);
            const capped = sample();
            frame(250);
            const advanced = sample();
            peer.destroy();
            player.destroy();
            return [promoted, capped, advanced];
        });
        assert.deepEqual(samples, [
            ["canvas", 8, 0.125, 1, "canvas", true, 0, 0],
            ["canvas", 8, 0.125, 1, "canvas", true, 0, 0],
            ["canvas", 8, 0.250, 2, "canvas", true, 0, 0]
        ]);
    });

    test("players on different clips only share after the held button is released", async t => {
        const page = await button(t, "auto");
        await page.mouse.move(100, 100);
        await page.mouse.down();
        assert.equal(await state(page), "Pressed");
        assert.deepEqual(await page.evaluate(() => {
            window.peer = mountPeer();
            return [player.renderer, peer.renderer];
        }), ["svg", "svg"]);
        await page.mouse.up();
        assert.equal(await state(page), "Idle");
        assert.deepEqual(await page.evaluate(() => [player.renderer, peer.renderer]), ["canvas", "canvas"]);
    });

    for (const failure of ["unsupported group opacity", "unavailable 2D context"]) {
        test(failure + " keeps both auto players interactive in SVG", async t => {
            const noContext = failure === "unavailable 2D context";
            const page = await button(t, "auto", noContext ? "" : "group");
            const renderers = await page.evaluate(noContext => {
                const proto = HTMLCanvasElement.prototype;
                const original = proto.getContext;
                if (noContext) proto.getContext = () => null;
                try {
                    window.peer = mountPeer();
                    return [player.renderer, peer.renderer];
                } finally {
                    proto.getContext = original;
                }
            }, noContext);
            assert.deepEqual(renderers, ["svg", "svg"]);
            for (const [y, expected] of [[100, ["Pressed", "Idle"]], [300, ["Idle", "Pressed"]]]) {
                await page.mouse.move(100, y);
                await page.mouse.down();
                assert.deepEqual(await page.evaluate(() => [player, peer].map(view => {
                    view.advance(0);
                    return view.state;
                })), expected);
                await page.mouse.up();
            }
        });
    }
});

// Exercise the public ESM exports, including the relative runtime import,
// without starting a server or using any network assets.
async function gridPage(t, directory, options) {
    const page = await openPage(t, options);
    await page.route("https://hive.test/**", route => {
        const file = new URL(route.request().url()).pathname.slice(1);
        if (!file) return route.fulfill({
            contentType: "text/html",
            body: '<link rel="icon" href="data:,"><main style="width:288px"></main><aside style="width:96px;height:96px"></aside>'
        });
        if (!["Pip.js", "runtime.js"].includes(file)) return route.abort();
        return route.fulfill({
            contentType: "text/javascript",
            path: fileURLToPath(new URL("../" + directory + "/" + file, import.meta.url))
        });
    });
    await page.goto("https://hive.test/");
    await page.evaluate(async () => {
        window.mount = (await import("./Pip.js")).default;
        window.host = document.querySelector("main");
    });
    return page;
}

test("Pip parade supports reduced motion and keyboard controls on a narrow screen", async t => {
    const page = await openPage(t, { viewport: { width: 320, height: 640 }, reducedMotion: "reduce" });
    await page.route("https://hive.test/**", route => {
        const file = new URL(route.request().url()).pathname.slice(1);
        if (!["Grid.html", "Pip.js"].includes(file)) return route.abort();
        return route.fulfill({ path: fileURLToPath(new URL("../Examples/Pip/" + file, import.meta.url)) });
    });
    await page.goto("https://hive.test/Grid.html");
    const button = page.getByRole("button");
    const copies = page.getByRole("combobox");
    await page.getByRole("img", { name: /1000 copies/ }).waitFor();
    assert.equal(await button.innerText(), "Play");
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await copies.selectOption("500");
    assert.match(await page.locator("#status").innerText(), /^Paused/);
    await button.press("Enter");
    await copies.selectOption("100");
    assert.equal(await page.locator("#grid canvas").count(), 1);
    assert.match(await page.locator("#status").innerText(), /^Playing/);
    await button.press("Space");
    assert.equal(await button.innerText(), "Play");
    assert.equal(await page.locator("#error").isVisible(), false);
});

test("grid sizes use integral cells at fractional pixel ratios and bound large backing stores", async t => {
    const page = await gridPage(t, "Examples/Pip", { deviceScaleFactor: 1.5 });
    const sizes = await page.evaluate(() => {
        return [241, 10000].map(width => {
            host.style.width = width + "px";
            const grid = mount.grid(host, { count: 3, columns: 3, autoplay: false });
            const canvas = host.firstElementChild;
            const dimensions = [canvas.width, canvas.height];
            grid.destroy();
            return dimensions;
        });
    });
    assert.deepEqual(sizes, [[363, 120], [4095, 1365]]);
});

test("grids and interactive players share one callback until the final teardown", async t => {
    const page = await gridPage(t, "web/players");
    await page.evaluate(installFrameClock);
    const result = await page.evaluate(() => {
        const player = mount(document.querySelector("aside"));
        const grid = mount.grid(host, { count: 1000 });
        const second = mount.grid(host, { count: 5 });
        frame(0);
        frame(100);
        const together = [pendingFrames(), player.renderer, player.time, grid.time, second.time];
        grid.pause();
        second.destroy();
        frame(225);
        const surviving = [pendingFrames(), player.time, grid.time, second.time];
        player.destroy();
        const idle = pendingFrames();
        grid.play();
        const resumed = pendingFrames();
        grid.destroy();
        return [together, surviving, idle, resumed, pendingFrames(), host.childElementCount];
    });
    assert.deepEqual(result, [[1, "svg", 0.1, 0.1, 0.1], [1, 0.225, 0.1, 0.1], 0, 1, 0, 0]);
});

for (const [kind, directory] of [["standalone", "Examples/Pip"], ["shared", "web/players"]]) {
    describe(kind + " grid", () => {
        test("all five cells match an independent canvas after a hidden resize and the sixth stays clear", async t => {
            const page = await gridPage(t, directory);
            await page.evaluate(() => {
                window.grid = mount.grid(host, { count: 5, columns: 3, autoplay: false, label: "Five Pips" });
                window.canvas = host.querySelector("canvas");
                const target = document.querySelector("aside");
                window.reference = mount(target, { renderer: "canvas", autoplay: false });
                window.original = target.firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
                window.compareCells = engine => {
                    const { width, height } = original;
                    if (canvas.width !== width * 3 || canvas.height !== height * 2 || grid.time !== reference.time)
                        throw new Error(`Grid ${canvas.width}×${canvas.height} at ${grid.time}, reference ${width}×${height} at ${reference.time}`);
                    const expected = original.getContext("2d").getImageData(0, 0, width, height).data;
                    if (!expected.some(Boolean)) throw new Error("Empty reference image");
                    const ctx = canvas.getContext("2d");
                    for (let i = 0; i < 6; i++) {
                        const pixels = ctx.getImageData(i % 3 * width, Math.floor(i / 3) * height, width, height).data;
                        if (i === 5) {
                            if (pixels.some(Boolean)) throw new Error("Unused cell has visible content");
                            continue;
                        }
                        // Compare the exact 8-bit premultiplied colors. Linux WebKit
                        // can read the same stored red (7 at alpha 34) as 52 or 53
                        // after copying a tile. Alpha and opaque RGB stay exact.
                        const premultiply = (value, alpha) => Math.round(value * alpha / 255);
                        let changed = 0, peak = 0, offset = 0;
                        for (let j = 0; j < pixels.length; j += 4) {
                            const a = pixels[j + 3], b = expected[j + 3];
                            let delta = Math.abs(a - b);
                            for (let k = 0; k < 3; k++) {
                                delta = Math.max(delta, Math.abs(premultiply(pixels[j + k], a) - premultiply(expected[j + k], b)));
                            }
                            if (delta > 0) changed++;
                            if (delta > peak) { peak = delta; offset = j; }
                        }
                        if (peak > 0) {
                            const rgba = data => data.slice(offset, offset + 4).join(",");
                            throw new Error(`${engine} cell ${i} at ${grid.time}s: ${changed}/${width * height} pixels changed, ` +
                                `peak ${peak} at pixel ${offset / 4}, [${rgba(pixels)}] vs [${rgba(expected)}]`);
                        }
                    }
                };
                grid.advance(0.375);
                reference.advance(0.375);
            });
            assert.equal(await page.getByRole("img", { name: "Five Pips" }).count(), 1);
            await page.evaluate(engine => compareCells(engine), engine);
            await page.evaluate(() => { host.hidden = true; });
            await page.waitForFunction(() => canvas.width === 0 && canvas.height === 0);
            await page.evaluate(() => {
                grid.advance(0.125);
                reference.advance(0.125);
                host.style.width = "240px";
                host.hidden = false;
                document.querySelector("aside").style.cssText = "width:80px;height:80px";
            });
            await page.waitForFunction(() => canvas.width === 240 && canvas.height === 160 && original.width === 80);
            await page.evaluate(engine => compareCells(engine), engine);
            await page.evaluate(() => { grid.destroy(); reference.destroy(); });
        });

        test("pause, resume and destruction leave no elapsed time from suspended callbacks", async t => {
            const page = await gridPage(t, directory);
            await page.evaluate(installFrameClock);
            const samples = await page.evaluate(() => {
                const grid = mount.grid(host, { count: 4, clip: "Hop" });
                const canvas = host.firstElementChild;
                const sample = () => [grid.time, grid.paused, host.childElementCount];
                const setup = [canvas.width, canvas.height, canvas.getAttribute("aria-label")];
                frame(0);
                frame(125);
                const running = sample();
                grid.pause();
                frame(4000);
                const stopped = sample();
                grid.play();
                frame(8000);
                frame(8125);
                const resumed = sample();
                grid.destroy();
                grid.destroy();
                grid.play();
                grid.advance(1);
                frame(8250);
                return [setup, running, stopped, resumed, sample()];
            });
            assert.deepEqual(samples, [
                [288, 288, "Hop"], [0.125, false, 1], [0.125, true, 1], [0.25, false, 1], [0.25, true, 0]
            ]);
        });

        test("invalid dimensions and unavailable clips fail before touching the host", async t => {
            const page = await gridPage(t, directory);
            const failures = await page.evaluate(() => {
                const configs = [{}, { count: 0 }, { count: 1.5 }, { count: 2, columns: 0 },
                    { count: 4097, columns: 1 }, { count: 4097, columns: 4097 },
                    { count: 2, columns: 3 }, { count: 2, clip: "Unknown" }, { count: 2, clip: "Listen" }];
                return configs.map(config => {
                    try { mount.grid(host, config); }
                    catch (error) { return [error.name, host.childElementCount]; }
                });
            });
            assert.deepEqual(failures, [...Array(8).fill(["RangeError", 0]), ["Error", 0]]);
        });
    });
}

test("a click in the mounting task uses the final tile dimensions", async t => {
    const page = await gridPage(t, "Examples/Pip");
    const result = await page.evaluate(() => {
        // Exercise the deferred path before the first microtask, including
        // on browsers where CSS canvas itself is unavailable.
        CSS.supports = () => true;
        Object.defineProperty(document, "getCSSCanvasContext", { value: () => null });
        const players = Array.from({ length: 17 }, () => {
            const tile = host.appendChild(document.createElement("div"));
            tile.style.cssText = "width:64px;height:64px";
            return mount(tile);
        });
        const tile = host.lastElementChild;
        const { left, top } = tile.getBoundingClientRect();
        tile.firstElementChild.dispatchEvent(new MouseEvent("click", {
            bubbles: true, clientX: left + 32, clientY: top + 35
        }));
        const canvas = tile.firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
        const visible = canvas.getContext("2d").getImageData(0, 0, 64, 64).data.some(Boolean);
        players.at(-1).advance(0);
        const states = [players[0].state, players.at(-1).state];
        players.forEach(p => p.destroy());
        return [visible, ...states];
    });
    assert.deepEqual(result, [true, "Hello", "Hop"]);
});

test("remounting before the shared display flush discards stale draws and releases the bitmap", async t => {
    const page = await gridPage(t, "web/players");
    await page.evaluate(installFrameClock);
    const result = await page.evaluate(async () => {
        CSS.supports = () => true;
        const allocations = [];
        Object.defineProperty(document, "getCSSCanvasContext", {
            value(type, name, width, height) {
                const canvas = Object.assign(document.createElement("canvas"), { width, height });
                allocations.push(canvas);
                return canvas.getContext(type);
            }
        });
        function batch() {
            const players = Array.from({ length: 24 }, () => {
                const tile = host.appendChild(document.createElement("div"));
                tile.style.cssText = "width:64px;height:64px";
                return mount(tile);
            });
            frame(0);
            frame(125);
            return () => {
                players.forEach(player => player.destroy());
                host.replaceChildren();
            };
        }
        const removeFirst = batch();
        removeFirst();
        const removeSecond = batch();
        await Promise.resolve();
        const ready = [allocations.length, allocations[0]?.width, pendingFrames()];
        removeSecond();
        await Promise.resolve();
        return [ready, allocations.map(canvas => canvas.width), pendingFrames()];
    });
    assert.deepEqual(result, [[1, 64, 1], [0], 0]);
});

if (engine === "webkit") for (const dpr of [1, 2]) {
    test("independent WebKit players share only the same rendered pose at " + dpr + "×", async t => {
        const page = await gridPage(t, "Examples/Pip", {
            viewport: { width: 480, height: 480 }, deviceScaleFactor: dpr,
        });
        await page.mouse.move(479, 479);
        await page.evaluate(installFrameClock);
        await page.evaluate(() => {
            document.body.style.margin = 0;
            host.style.cssText = "display:grid;grid-template-columns:repeat(5,96px);width:480px";
            window.players = Array.from({ length: 25 }, () => {
                const tile = host.appendChild(document.createElement("div"));
                tile.style.height = "96px";
                return mount(tile);
            });
            window.surface = i => host.children[i].firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
            frame(0);
            frame(125);
        });
        // CSS backgrounds are composited separately from the transparent
        // destination bitmap. Compare the actual page screenshot to the leader.
        async function tile(index) {
            const png = await page.screenshot({
                clip: { x: index % 5 * 96, y: Math.floor(index / 5) * 96, width: 96, height: 96 }
            });
            return page.evaluate(async bytes => {
                const image = new Image();
                image.src = "data:image/png;base64," + bytes;
                await image.decode();
                const canvas = document.createElement("canvas");
                canvas.width = image.width;
                canvas.height = image.height;
                canvas.getContext("2d").drawImage(image, 0, 0);
                return canvas.toDataURL();
            }, png.toString("base64"));
        }
        const supportsSharing = await page.evaluate(() => typeof document.getCSSCanvasContext === "function" &&
            CSS.supports("background-image", "-webkit-canvas(hive)"));
        if (supportsSharing) assert.match(await page.evaluate(() => surface(3).style.backgroundImage), /-webkit-canvas/);
        const pose = await tile(0);
        assert.ok(pose.length > 1000);
        assert.ok(await tile(3) === pose, "the shared tile differs from its leader");
        assert.equal(await page.evaluate(() => {
            players[7].advance(0);
            return !surface(7).style.backgroundImage && surface(7).toDataURL() === surface(0).toDataURL();
        }), true, "manual step must immediately restore the destination bitmap");
        await page.evaluate(() => {
            players[3].pause();
            players[4].setFrameRates(2);
            frame(250);
        });
        assert.ok(await tile(0) !== pose, "the leader stopped");
        assert.ok(await tile(3) === pose, "the paused tile changed");
        assert.ok(await tile(4) === pose, "a capped tile advanced early");
        await page.evaluate(() => {
            players[3].play();
            frame(375);
            frame(500);
        });
        assert.deepEqual(await page.evaluate(() => [0, 3, 4].map(i => players[i].time)), [0.5, 0.25, 0.5]);
        assert.ok(await tile(4) === await tile(0), "capped tile could not rejoin");
        assert.ok(await tile(3) !== await tile(0), "a resumed clock lost its offset");
        await page.mouse.click(144, 52);
        await page.evaluate(() => frame(625));
        assert.deepEqual(await page.evaluate(() => players.slice(0, 3).map(p => p.state)), ["Hello", "Hop", "Hello"]);
        await page.evaluate(() => {
            frame(750);
            players[0].destroy(); // remove the source before the pending microtask
        });
        assert.ok(await tile(2) === await tile(8), "stale pixels after deleting the leader");
        await page.evaluate(() => { host.children[8].style.height = "72px"; });
        await page.waitForFunction(dpr => surface(8).height === 72 * dpr, dpr, { polling: 25 });
        assert.equal(await page.evaluate(() => surface(8).style.backgroundImage), "");
        await page.evaluate(() => frame(875));
        assert.equal(await page.evaluate(() => surface(8).height), 72 * dpr);
        assert.ok(await tile(2) === await tile(9), "other players changed when a peer resized");
        await page.evaluate(() => players.forEach(player => player.destroy()));
        assert.equal(await page.evaluate(() => pendingFrames()), 0);
    });
}

for (const fault of ["missing", "getter", "throws", "null"]) {
    test("dense automatic playback handles an unavailable CSS canvas (" + fault + ")", async t => {
        const page = await gridPage(t, "web/players");
        await page.evaluate(installFrameClock);
        const results = await page.evaluate(async fault => {
            CSS.supports = () => true;
            let calls = 0;
            Object.defineProperty(document, "getCSSCanvasContext", {
                get() {
                    if (fault === "getter") throw new Error("Blocked CSS canvas API");
                    return fault === "missing" ? undefined : () => {
                        calls++;
                        if (fault === "throws") throw new Error("Blocked CSS canvas");
                        return null;
                    };
                }
            });
            const players = Array.from({ length: 24 }, () => {
                const tile = host.appendChild(document.createElement("div"));
                tile.style.cssText = "width:64px;height:64px";
                return mount(tile);
            });
            const tile = i => host.children[i].firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
            frame(0);
            frame(125);
            await Promise.resolve();
            const first = tile(8).toDataURL();
            frame(250);
            await Promise.resolve();
            const second = tile(8).toDataURL();
            const same = second === tile(0).toDataURL();
            players.forEach(p => p.destroy());
            return [calls, first !== second, same, pendingFrames()];
        }, fault);
        assert.deepEqual(results, [["missing", "getter"].includes(fault) ? 0 : 1, true, true, 0]);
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
        await page.addInitScript(installFrameClock);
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

// Run from the package root with the isolated dependencies in Docs/Benchmarks.md.
// Pass a generated Pip.js path to test a saved build instead of the current export.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";

const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const source = readFileSync(process.argv[2] ?? "Examples/Pip/Pip.js", "utf8");
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
    const page = await browser.newPage({ viewport: { width: 960, height: 960 } });
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    const result = await page.evaluate(async source => {
        // Install before import so module-level scheduling is included. As in
        // the browser, requests made by a callback run on a later frame.
        const queue = new Map();
        let next = 1, now = 0, frames = 0;
        window.requestAnimationFrame = callback => {
            queue.set(next, callback);
            return next++;
        };
        window.cancelAnimationFrame = id => queue.delete(id);
        function check(condition, message) {
            if (!condition) throw Error(message);
        }
        function pending(expected, phase) {
            check(queue.size === expected, phase + " expected " + expected + " queued callbacks, got " + queue.size);
        }
        function step(ms) {
            pending(1, "Before frame " + frames);
            now += ms;
            for (const id of [...queue.keys()]) {
                const callback = queue.get(id);
                if (queue.delete(id)) callback(now);
            }
            pending(1, "After frame " + frames++);
        }
        function pose(player, state, time) {
            check(player.state === state && Math.abs(player.time - time) < 1e-9,
                "Expected " + state + " at " + time + ", got " + player.state + " at " + player.time);
        }

        const url = URL.createObjectURL(new Blob([source], { type: "text/javascript" }));
        const { default: mount } = await import(url);
        URL.revokeObjectURL(url);
        document.body.style.cssText = "margin:0;display:grid;grid-template-columns:repeat(10,96px)";
        const hosts = Array.from({ length: 100 }, () => {
            const host = document.body.appendChild(document.createElement("div"));
            host.style.height = "96px";
            return host;
        });
        const players = hosts.map(host => mount(host));
        const [a, b, c] = players;
        pending(1, "100 autoplay players");
        step(100);
        for (const player of players) pose(player, "Hello", 0);
        step(16);
        for (const player of players) pose(player, "Hello", .016);
        b.pause();
        b.pause();
        c.destroy();
        c.destroy();
        c.play();
        step(1000);
        pose(a, "Hello", .266); // A long browser stall is capped at 250 ms.
        pose(b, "Hello", .016);
        pose(c, "Hello", .016);
        check(c.paused && !hosts[2].childNodes.length, "Destroyed player was revived");
        b.advance(.1);
        b.play();
        b.play();
        step(10);
        pose(a, "Hello", .276);
        pose(b, "Hello", .116);
        step(20);
        pose(b, "Hello", .136);
        for (const player of players.slice(3)) pose(player, "Hello", .296);

        // A transition, clip override and reset must affect just one player.
        check(b.fire("Jump"), "Missing Jump trigger");
        step(16);
        pose(b, "Hop", 0);
        pose(a, "Hello", .312);
        step(100);
        pose(b, "Hop", .1);
        check(b.clip("Listen"), "Missing Listen clip");
        step(16);
        pose(b, "Listen", .016);
        b.reset();
        step(20);
        pose(b, "Hello", .02);
        pose(a, "Hello", .448);
        for (const player of players) player.pause();
        pending(0, "All paused");
        a.set("Hover", true);
        a.advance(0);
        pose(a, "Listen", 0);
        a.reset();
        pending(0, "Manual scheduling");
        now += 2000;
        a.play();
        step(16);
        pose(a, "Hello", 0);
        step(16);
        pose(a, "Hello", .016);
        pose(b, "Hello", .02);
        a.destroy();
        pending(0, "Last active player destroyed");
        for (const player of players) player.play();
        step(16);
        step(16);
        pose(b, "Hello", .036);
        for (const player of players) player.destroy();
        pending(0, "All destroyed");
        check(hosts.every(host => !host.childNodes.length), "Detached player left DOM children");

        // A forced SVG player may use a separate scheduler. Exercise it alone.
        for (const renderer of ["svg", "auto"]) {
            const p = mount(hosts[0], { autoplay: false, renderer });
            pending(0, renderer + " paused mount");
            p.play();
            step(100);
            step(20);
            pose(p, "Hello", .02);
            p.destroy();
            pending(0, renderer + " cleanup");
        }
        return { players: players.length, frames, pending: queue.size };
    }, source);
    assert.deepEqual(errors, []);
    console.log("Shared frame scheduling passed", result);
} finally {
    await browser.close();
}

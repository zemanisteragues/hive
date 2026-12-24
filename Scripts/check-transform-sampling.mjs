// Run from the repository root after installing the local web benchmark dependencies.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { resolve } from "node:path";
const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
    const page = await browser.newPage({ deviceScaleFactor: 1 });
    await page.addScriptTag({ path: process.argv[2] ?? "Sources/Hive/Web/crowd.js" });
    const results = await page.evaluate(() => {
        const crowd = createHiveCrowd();
        const results = [];
        // Different endpoints expose rounding at loop seams. The exporter mirrors
        // keys for ping-pong motion and uses fill=freeze for single-pass clips.
        for (const [duration, loop] of [[1.2, false], [6.4, true], [0.1, true]]) {
            for (const [type, values] of [
                ["translate", "0 0;60 0;-12 0"], ["rotate", "0;80;20"],
                ["skewX", "0;15;-12"], ["scale", "1 1;1 2;1 0.85"]
            ]) {
                const clip = { svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
                    <g transform="${type}(${values.split(";")[0]})">
                      <animateTransform attributeName="transform" type="${type}" dur="${duration}s"
                          fill="freeze" ${loop ? 'repeatCount="indefinite"' : ''} calcMode="spline"
                          keyTimes="0;0.65;1" keySplines="0.42 0 0.58 1;0 0 1 1" values="${values}"/>
                      <rect width="20" height="20" fill="#000"/>
                    </g>
                </svg>` };
                const svg = document.body.appendChild(document.importNode(
                    new DOMParser().parseFromString(clip.svg, "image/svg+xml").documentElement, true));
                svg.pauseAnimations();
                const players = Array.from({length:2}, () => {
                    const host = document.body.appendChild(document.createElement("div"));
                    host.style.cssText = "width:100px;height:100px";
                    const root = host.attachShadow({mode:"open"});
                    return {host, root, view:crowd(clip,root,host)};
                });
                // The first player can cache time zero. Remove that source so
                // every sample records a real vector paint on the surviving view.
                players[0].view.close();
                players[0].host.remove();
                const {view,root,host} = players[1];
                const ctx = root.querySelector("canvas").getContext("2d");
                const fill = ctx.fill;
                let sampled;
                ctx.fill = function(...args) {
                    sampled = ctx.getTransform();
                    return fill.apply(ctx,args);
                };
                let max = 0, count = 0;
                const times = [0.34, 0, 0.012, 0.129, 0.991, duration*0.65,
                    duration-0.00001, duration, duration+0.00001, Number((3*duration).toFixed(1))];
                for (const t of times) {
                    sampled = null;
                    view.paint(t);
                    svg.setCurrentTime(t);
                    const expected = svg.firstElementChild.transform.animVal.getItem(0).matrix;
                    for (const k of ["a","b","c","d","e","f"]) {
                        max = Math.max(max, Math.abs(expected[k] - sampled[k]));
                    }
                    count++;
                }
                results.push({type,loop,duration,max,count});
                view.close();
                host.remove();
                svg.remove();
            }
        }
        return results;
    });
    for (const r of results) assert(r.max < 0.01, JSON.stringify(r));
    console.log("Transform samples",results.reduce((n,r)=>n+r.count,0),"maximum delta",Math.max(...results.map(r=>r.max)));
} finally {
    await browser.close();
}

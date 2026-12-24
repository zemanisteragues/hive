// Exercise the exporter source directly. Use the dependencies in Docs/Benchmarks.md.
import { createRequire } from "node:module";
import { resolve } from "node:path";

const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
    const page = await browser.newPage();
    await page.addScriptTag({ path: "Sources/Hive/Web/player.js" });
    await page.evaluate(() => {
        const svg = `<svg xmlns="http://www.w3.org/2000/svg">
            <g data-binding="0.rotation"><rect data-hive-index="0"/></g>
            <g data-binding="1.pivotX"><g data-binding="1.pivotX" data-inverse="true">
                <rect data-hive-index="1"/>
            </g></g>
        </svg>`;
        const input = (name, type = "Number") => ({ id: name, name, type, initial: 0 });
        const binding = (inputId, layerId, prop) => ({ inputId, layerId, prop, multiplier: 1, offset: 0 });
        const stage = document.body.appendChild(document.createElement("div"));
        const player = createHivePlayer(stage, {
            layers: ["dial", "lamp"],
            timelines: ["a", "b"].map(id => ({ id, name: id, seconds: 1, svg })),
            machine: {
                entry: "a", states: ["a", "b"].map(id => ({ id, name: id, clipId: id })),
                inputs: [input("rpm"), input("ready", "Boolean"), input("next", "Trigger")],
                listeners: [{ event: "Click", inputId: "ready", toggle: true }],
                transitions: [{ from: "a", to: "b", exit: 0, duration: 100,
                    conditions: [{ inputId: "next", comparison: "=", value: 1 }] }],
                bindings: [binding("rpm", "dial", "rotation"), binding("rpm", "lamp", "pivotX"),
                    binding("rpm", "lamp", "opacity"), binding("ready", "lamp", "opacity")]
            }
        }, false);
        const root = () => stage.lastChild.shadowRoot;
        const lamp = () => root().querySelector('[data-hive-index="1"]');
        const rotation = view => view.querySelector("[data-binding]").getAttribute("transform");
        const check = (condition, message) => { if (!condition) throw Error(message); };
        const observer = new MutationObserver(() => {});
        observer.observe(root(), { attributes: true, subtree: true });
        function writes(expected) {
            const actual = observer.takeRecords().map(record => record.attributeName).join(",");
            check(actual === expected, "Expected [" + expected + "], got [" + actual + "]");
        }
        check(player.set("rpm", 42), "Valid input rejected");
        writes("transform,transform,transform");
        check(rotation(root()) === "rotate(42)", "Needle missed input");
        check(lamp().parentNode.getAttribute("transform") === "translate(-42 0)", "Inverse pivot");
        check(lamp().getAttribute("opacity") === "0", "Earlier writer overrode ready");
        check(player.set("rpm", 42) && !player.set("rpm", Infinity) && !player.set("unknown", 1), "Input validity");
        writes("");
        stage.click();
        writes("opacity");
        check(player.set("ready", 9) && lamp().getAttribute("opacity") === "1", "Boolean normalization");
        writes("");
        player.play();
        player.set("rpm", 77);
        player.pause();
        writes("");
        player.set("ready", true);
        check(rotation(root()) === "rotate(77)", "Deferred input lost on pause");
        observer.disconnect();
        player.fire("next");
        player.advance(0);
        check(stage.children.length === 2 && player.state === "b", "Missing crossfade");
        player.set("rpm", 12);
        for (const host of stage.children) check(rotation(host.shadowRoot) === "rotate(12)", "Stale crossfade layer");
        player.advance(0.1);
        check(stage.children.length === 1 && rotation(root()) === "rotate(12)", "Crossfade completion");
        player.reset();
        check(rotation(root()) === "rotate(0)" && lamp().getAttribute("opacity") === "0", "Reset failed");
        player.destroy();
        check(!player.set("rpm", 1), "Destroyed player accepted input");
    });
    console.log("Selective SVG bindings passed");
} finally {
    await browser.close();
}

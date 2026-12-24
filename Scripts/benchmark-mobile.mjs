// From the repo root, install the dependencies in Docs/Benchmarks.md.
// Build an offline test with --build, or also execute a throttled viewport trial.
import assert from "node:assert/strict";
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { cpus } from "node:os";

const require = createRequire(resolve(".build/web-bench/package.json"));
const read = file => readFileSync(file).toString("base64");
const engines = ["hive", "canvas-lite", "webgl2"];
const js = readFileSync("Examples/Chase/Chase.js","utf8");
assert.ok(js.includes("export default function mount("));
const encoded = Buffer.from(js.replace("export default function mount(", "function mount(")).toString("base64");
const payload = { hive: {js: encoded}, riv: read("Examples/Chase/Chase.riv") };
const versions = {};
for(const engine of engines.slice(1)){
    const pkg = "@rive-app/" + engine;
    versions[engine] = require(pkg + "/package.json").version;
    payload[engine] = {js: read(require.resolve(pkg)), wasm: read(require.resolve(pkg + "/rive.wasm"))};
}
const offline = "dist/Mobile-Lab.html";
const out = ".build/comparison/";
mkdirSync(out, {recursive:true});
mkdirSync("dist", {recursive:true});
const pageSource = readFileSync("Scripts/mobile-bench.html","utf8")
    .replace("{{payload}}", JSON.stringify(payload))
    .replace("{{poster}}", read("Examples/Chase/Chase.png"));
writeFileSync(offline, pageSource);
if(process.argv.includes("--build")) process.exit(0);
const { chromium } = require("playwright-core");
const smoke = process.argv.includes("--smoke");
const throttle = 4;
const viewport = {width:390,height:844};
const browser = await chromium.launch({channel:"chrome",headless:true});
const environment = {platform:"Desktop Chrome phone viewport emulation", browser:browser.version(),
    hostCPU:cpus()[0].model, viewport, deviceScaleFactor:3, throttle, versions,
    physicalDevice:false, batteryMeasured:false};
const results=[];
try {
    for (const order of [[0,1,2],[1,2,0],[2,0,1]].slice(0,smoke ? 1 : 3)) {
        for (const idx of order) {
            const engine = engines[idx];
            const page = await browser.newPage({viewport,deviceScaleFactor:3,isMobile:true,hasTouch:true,offline:true});
            const session = await page.context().newCDPSession(page);
            await session.send("Emulation.setCPUThrottlingRate", {rate:throttle});
            page.on("pageerror", error=>console.error(error.message));
            await page.goto(pathToFileURL(resolve(offline)).href);
            await page.selectOption("#engine",engine);
            if(smoke) await page.evaluate(()=>document.querySelector("#duration option").value = "1000");
            await page.click("#go");
            if (smoke) {
                await page.waitForFunction(()=>document.querySelector("#status").textContent==="Running" || window.mobileResults.length>0);
                await page.screenshot({path:out+"mobile-"+engine+".png"});
            }
            await page.waitForFunction(()=>window.mobileResults.length>0);
            const row=await page.evaluate(()=>window.mobileResults[0]);
            assert(!row.error,engine + ": " + row.error);
            assert.equal(row.width,viewport.width);
            assert.equal(row.scale,3);
            // BatteryManager on the emulated browser is unrelated to a phone.
            delete row.initialPercent;
            delete row.finalPercent;
            results.push(row);
            console.log(JSON.stringify(row));
            await page.close();
        }
    }
} finally {
    await browser.close();
}
const medians={};
for (const engine of engines) {
    const rows=results.filter(r=>r.engine===engine);
    medians[engine]=Object.fromEntries(["hz","p95GapMs","gapsOver25Ms"].map(k=>[k,
        rows.map(r=>r[k]).sort((a,b)=>a-b)[Math.floor(rows.length/2)]]));
}
writeFileSync(out+(smoke?"mobile-smoke.json":"mobile.json"), JSON.stringify({environment,medians,results},null,2)+"\n");
console.table(medians);

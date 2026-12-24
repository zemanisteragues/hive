// Compare the delivered runner with a previous export in the same Chrome build.
import assert from "node:assert/strict";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { gzipSync } from "node:zlib";

const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const previous = process.argv[2] || ".build/speed/baseline/Dash.js";
const directory = process.env.HIVE_LAB_DIR || ".build/speed/new";
mkdirSync(directory, {recursive:true});
const browser = await chromium.launch({channel:"chrome",headless:true});
const errors = [];
const starts = [
    "play", 53, 182, 95, 287, 280, 118, 17, 25, 60,
    "play", 243, 270, 301, 137, 16, 60, 65,
    "play", 210, 195, 215, 240, 83, 21, 16, 37, 44, 80
];

async function check(file, reference) {
    const page = await browser.newPage({ viewport: {width:960,height:540}, deviceScaleFactor:1 });
    page.on("pageerror",e=>errors.push(String(e)));
    await page.setContent("<style>body{margin:0}</style><main></main>");
    const bytes = readFileSync(file);
    const writes = await page.evaluate(async source=>{
        const url = URL.createObjectURL(new Blob([source],{type:"text/javascript"}));
        const { default: mount } = await import(url);
        URL.revokeObjectURL(url);
        const host = document.querySelector("main");
        const game = mount(host,{manual:true});
        let changes = 0;
        const setter = SVGElement.prototype.setAttribute;
        SVGElement.prototype.setAttribute = function(...args) {
            changes++;
            return setter.apply(this,args);
        };
        try {
            game.action("play");
            for(let i=0;i<330;i++) game.advance(1/60);
        } finally {
            SVGElement.prototype.setAttribute = setter;
            game.destroy();
        }
        window.run = mount(host,{manual:true});
        return changes;
    },bytes.toString("utf8"));
    const beats = [0,...starts,"restart",600,"restart","pause"];
    const frames = [];
    for (const [i,step] of beats.entries()) {
        const state = await page.evaluate(({step,guide})=>{
            if (typeof step==="string") run.action(step);
            else for (let j=0;j<step;j++) {
                const s = run.state;
                if (guide && s.phase==="running" && s.ahead/s.speed<=.39 && s.ahead/s.speed>.37)
                    run.action(s.next);
                run.advance(1/60);
            }
            const {phase,score,lives,level,stars} = run.state;
            return {phase,score,lives,level,stars};
        },{step,guide:i<=starts.length});
        const screenshot = await page.screenshot();
        if (reference) {
            assert.deepEqual(state,reference.frames[i].state,"State changed at step "+i);
            if (!screenshot.equals(reference.frames[i].screenshot)) {
                writeFileSync(directory+"/before-"+i+".png",reference.frames[i].screenshot);
                writeFileSync(directory+"/after-"+i+".png",screenshot);
                assert.fail("Runner rendering changed at step "+i);
            }
        }
        frames.push({state,screenshot});
    }
    const states = frames.map(f=>f.state.phase);
    for (const phase of ["title","running","clear","won","lost","paused"]) assert(states.includes(phase),phase);
    assert.equal(frames.find(f=>f.state.phase==="won").state.score,9150);
    await page.close();
    return {frames,metrics:{bytes:bytes.length,gzip:gzipSync(bytes,{level:9}).length,writes}};
}

try {
    const baseline = await check(previous);
    const current = await check("Examples/Dash/Dash.js",baseline);
    assert.deepEqual(errors,[]);
    const result = {browser:browser.version(),matchedFrames:baseline.frames.length,steps:330,
        before:baseline.metrics,after:current.metrics};
    writeFileSync(directory+"/dash-render.json",JSON.stringify(result,null,2)+"\n");
    console.log(result);
} finally {await browser.close();}

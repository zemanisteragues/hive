// Uses only the public player for browser testing. The pure simulation is also
// exercised directly to cover unusual frame pacing and maximum authored speeds.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { runInNewContext } from "node:vm";
import { gzipSync } from "node:zlib";

const dir = ".build/dash";
mkdirSync(dir, { recursive:true });
const makeSimulation = runInNewContext(readFileSync("Sources/Hive/Web/runner.js", "utf8") + "\nrunnerSimulation");
const patterns = [
    ["jump","slide","star","jump","jump","slide","slide","rest"],
    ["jump","jump","jump","jump","jump"],
    ["slide","slide","slide","slide","slide"],
    ["star"], ["rest"],
];
let trials = 0;
for (const speed of [200, 270, 332, 400, 440]) {
    for (const beats of patterns) {
        let expected;
        for (const rate of [24, 30, 60, 90, 120, 144]) {
            const game = makeSimulation({lives:1, levels:[{speed,beats}]}, () => {});
            game.action("play");
            let acted = 0;
            for (let frame=0; frame<rate*30; frame++) {
                const {phase,next,ahead} = game.snapshot();
                if (phase !== "running") break;
                if ((next === "jump" || next === "slide") && ahead / speed <= .39 && acted !== game.state.stars+1) {
                    acted = game.state.stars+1;
                    game.action(next);
                }
                game.advance(1/rate);
            }
            assert.equal(game.state.phase,"won", JSON.stringify({speed,beats,rate}));
            assert.equal(game.state.stars,beats.filter(b=>b !== "rest").length);
            expected ??= game.state.score;
            assert.equal(game.state.score,expected);
            trials++;
        }
    }
}
// Early/late, opposite action, one hit per obstacle, and the pause boundary.
for (const kind of ["jump","slide"]) {
    for (const delay of [0,1.46,1.8,2.95]) {
        const game = makeSimulation({lives:2,levels:[{speed:200,beats:[kind]}]}, () => {});
        game.action("play");
        game.advance(delay);
        game.action(delay === 1.8 ? (kind === "slide" ? "jump" : "slide") : kind);
        game.advance(10);
        assert.equal(game.state.lives,1);
        assert.equal(game.state.score,250);
        assert.equal(game.state.stars,0);
    }
}
console.log(trials,"course / refresh rate trials and eight mistimed or wrong inputs passed");
// Exercise authoring limits, all encounter pairs, repeated collisions and
// recovery. This also checks that dropping a frame cannot skip a collision.
const actions = ["star","jump","slide","rest"];
const pairs = actions.flatMap(a=>actions.flatMap(b=>[a,b]));
const maximum = makeSimulation({lives:5, levels:Array.from({length:8},(_,i)=>({
    speed:i%2 ? 200 : 440, beats:[...pairs,...Array(8).fill("jump")],
}))},()=>{});
for (let i=0; i<8; i++) {
    maximum.action("play");
    for (let step=0;step<9000 && maximum.state.phase === "running";step++) {
        const s = maximum.snapshot();
        if (["jump","slide"].includes(s.next) && s.ahead/s.speed <= .39 && s.ahead/s.speed > .30)
            maximum.action(s.next);
        maximum.advance(.025);
    }
    assert.equal(maximum.state.phase, i===7 ? "won":"clear");
    assert.equal(maximum.state.lives,5);
    assert.equal(maximum.state.stars,(i+1)*32);
}
const level = {speed:440,beats:["jump","slide","jump","slide","jump"]};
const failed = makeSimulation({lives:5,levels:[level]},()=>{});
failed.action("play");
failed.advance(10);
assert.equal(failed.state.phase,"lost");
assert.equal(failed.state.lives,0);
assert.equal(failed.state.score,0);
const heal = makeSimulation({lives:3,levels:[{speed:270,beats:["jump"]},level]},()=>{});
heal.action("play");
heal.advance(10);
assert.equal(heal.state.lives,2);
heal.action("play");
assert.equal(heal.state.lives,3);
assert.equal(heal.state.score,500);
assert.equal(heal.state.level,1);
console.log("Eight 40-encounter stages, 256 stars, five consecutive hits and stage healing passed");
if (process.argv.includes("--physics")) process.exit(0);

const { chromium } = createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const base = "Examples/Dash/Dash";
const pageURL = pathToFileURL(resolve(base + ".html")).href;
const browser = await chromium.launch({channel:"chrome", headless:true});
const errors = [];
const bytes = {};
for (const ext of ["hivepack","html","js"]) {
    const buffer = readFileSync(base + "." + ext);
    bytes[ext] = {raw:buffer.length, gzip:gzipSync(buffer,{level:9}).length};
}
try {
    const page = await browser.newPage({viewport:{width:960,height:540}, hasTouch:true});
    page.on("pageerror", e=>errors.push(e.message));
    page.on("request", r=>{ if (/^https?:/.test(r.url())) errors.push(r.url()); });
    await page.goto(pageURL);
    assert.deepEqual(errors, []);
    await page.waitForFunction(()=>window.hive?.state.phase === "title", null, {timeout:2500});
    const shot = name=>page.screenshot({path:dir+"/"+name+".png"});
    await shot("Title");
    await page.getByRole("button",{name:"Play",exact:true}).tap();
    await page.waitForFunction(()=>hive.state.distance > 6);
    await page.keyboard.press("Space");
    await page.waitForFunction(()=>hive.state.height > 50);
    await page.keyboard.press("p");
    const paused = await page.evaluate(()=>hive.state);
    await page.waitForTimeout(180);
    assert.equal(paused.phase,"paused");
    assert.deepEqual(await page.evaluate(()=>hive.state),paused);
    await page.keyboard.press("Escape");
    await page.getByRole("button",{name:/Slide/}).tap();
    await page.waitForFunction(()=>hive.state.height === 0 && hive.state.slide > 0);
    await page.keyboard.press("r");
    await page.getByRole("button",{name:/Jump/}).tap();
    await page.waitForFunction(()=>hive.state.height > 5);
    await page.evaluate(()=>window.dispatchEvent(new Event("blur")));
    assert.equal(await page.evaluate(()=>hive.state.phase),"paused");
    await page.getByRole("button",{name:"Resume"}).click();
    await page.evaluate(()=>{ hive.advance(10); hive.advance(10); });
    assert.equal(await page.evaluate(()=>hive.state.phase),"lost");
    await shot("Lost");
    const lost = await page.locator("h1 strong").evaluate(el=>[el.clientHeight,parseFloat(getComputedStyle(el).lineHeight)]);
    assert(lost[0] <= lost[1] + 1, "Loss headline wrapped");
    await page.getByRole("button",{name:"Try again"}).click();
    assert.equal(await page.evaluate(()=>hive.state.lives),3);
    await page.evaluate(()=>hive.destroy());
    await page.setViewportSize({width:844,height:390});
    await page.reload();
    await page.getByRole("button",{name:"Play",exact:true}).tap();
    await page.getByRole("button",{name:/Slide/}).tap();
    assert(await page.evaluate(()=>hive.state.slide > 0));
    await page.getByRole("button",{name:"Pause game"}).tap();
    assert.equal(await page.evaluate(()=>hive.state.phase),"paused");
    await page.evaluate(()=>hive.destroy());
    await page.setViewportSize({width:960,height:540});
    const source = readFileSync(base+".js","utf8");
    // A blank, offline host with two embeds.
    await page.goto("about:blank");
    await page.evaluate(async source=>{
        const url = URL.createObjectURL(new Blob([source],{type:"text/javascript"}));
        const {default: mount} = await import(url);
        URL.revokeObjectURL(url);
        document.body.style.margin = 0;
        window.events = [];
        const first = document.body.appendChild(document.createElement("main"));
        window.game = mount(first,{manual:true,onEvent:e=>events.push(e.type)});
        window.control = mount(document.body.appendChild(document.createElement("aside")),{manual:true});
        game.action("play");
    }, source);
    // Play the entire exported game, observing only public snapshots.
    const levels = [];
    for (let i=0; i<3; i++) {
        if (i>0) await page.getByRole("button",{name:"Next stage"}).click();
        for (const target of i === 0 ? [2.48,3.56,7.94] : []) {
            await page.evaluate(target=>{
                while (game.state.clock < target && game.state.phase === "running") {
                    const s = game.state;
                    if (s.ahead/s.speed <= .39 && s.ahead > .335*s.speed) game.action(s.next);
                    game.advance(1/20);
                }
            },target);
            await shot("Frame-"+target);
        }
        const stage = await page.evaluate(()=>{
            for (let step=0; step<2000 && game.state.phase==="running"; step++) {
                const s = game.state;
                if (s.ahead/s.speed <= .39 && s.ahead > .35*s.speed) game.action(s.next);
                game.advance(1/30);
            }
            const {lives,score,phase,level,stars,clock} = game.state;
            return {lives,score,phase,level,stars,clock};
        });
        levels.push(stage);
        assert.equal(stage.phase,i===2 ? "won":"clear",JSON.stringify(stage));
        assert.equal(stage.stars,[10,22,36][i]);
        assert.equal(stage.lives,3);
    }
    assert.deepEqual(levels.map(s=>s.score),[2500,5550,9150]);
    await page.evaluate(()=>{for(let i=0;i<45;i++) game.advance(1/30);});
    await shot("Win");
    const heading = await page.locator("main h1 strong").evaluate(el=>[el.clientHeight,parseFloat(getComputedStyle(el).lineHeight)]);
    assert(heading[0] <= heading[1] + 1, "Win headline wrapped");
    await page.getByRole("button",{name:"Play again"}).click();
    assert.deepEqual(await page.evaluate(()=>[game.state.phase,game.state.score,game.state.stars]),["running",0,0]);
    await page.keyboard.press("ArrowDown");
    assert(await page.evaluate(()=>game.state.slide>0 && !control.state.slide));
    await page.keyboard.press("p");
    assert.equal(await page.evaluate(()=>game.state.phase),"paused");
    const runEvents = await page.evaluate(()=>window.events.splice(0));
    assert.equal(runEvents.filter(t=>t==="star").length,36);
    assert(!runEvents.includes("hit"));
    await page.evaluate(()=>{
        const board = document.querySelector("main > div").shadowRoot;
        const size = () => board.querySelectorAll("*").length;
        const initial = size();
        for (let i=0; i<30; i++) {
            game.action("restart");
            game.advance(10);
            if (game.state.phase!=="lost") throw Error("No loss on cycle "+i);
        }
        game.action("restart");
        // The view can lazily allocate one more copy per pooled encounter.
        if (size() > initial + 100) throw Error("Restart left stale elements");
        if (control.state.phase !== "title") throw Error("Restart affected another player");
    });
    const events = await page.evaluate(()=>{
        if (control.state.phase !== "title") throw Error("Player input leaked");
        game.destroy();
        control.destroy();
        if (document.querySelector("main,aside").childElementCount || document.querySelector("aside").childElementCount)
            throw Error("Player still mounted");
        return window.events;
    });
    assert.equal(events.filter(t=>t==="hit").length,90);
    assert.equal(events.filter(t=>t==="lost").length,30);
    assert.deepEqual(errors,[]);
    const results={browser:browser.version(),trials,bytes,levels};
    writeFileSync(dir+"/results.json",JSON.stringify(results,null,2)+"\n");
    console.log(results);
} finally { await browser.close(); }

// Matched real-time sections of each stage. Both sides advance at a fixed
// simulation step per display callback, so they render the same 300 poses.
import assert from "node:assert/strict";
import { readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { chromium, server, processes, environment } from "./benchmark-common.mjs";

server.close();
const dir=process.env.HIVE_LAB_DIR ?? ".build/speed/new";
mkdirSync(dir,{recursive:true});
const before=readFileSync(process.argv[2] ?? ".build/speed/baseline/Dash.js","utf8");
const after=readFileSync("Examples/Dash/Dash.js","utf8");
const browser=await chromium.launch({channel:"chrome",headless:true});
const session=await browser.newBrowserCDPSession();
environment.chrome=browser.version();
const rows=[];
async function trial(variant,level,round){
    const page=await browser.newPage({viewport:{width:960,height:540},deviceScaleFactor:1});
    const errors=[];
    page.on("pageerror",err=>errors.push(String(err)));
    await page.setContent("<style>body {margin:0}</style><main></main>");
    await page.evaluate(async ({script,level})=>{
        const url=URL.createObjectURL(new Blob([script],{type:"text/javascript"}));
        const {default:mount}=await import(url);
        URL.revokeObjectURL(url);
        const game=window.game=mount(document.querySelector("main"),{manual:true});
        window.step=()=>{
            const s=game.state;
            if (s.ahead/s.speed<=.39 && s.ahead/s.speed>.37) game.action(s.next);
            game.advance(1/60);
        };
        game.action("play");
        for(let i=0;i<level;i++){
            for(let n=0;n<1300 && game.state.phase==="running";n++) step();
            if(game.state.phase!=="clear") throw Error("Could not reach next stage");
            game.action("play");
        }
        for(let n=0;n<45;n++) step();
    },{script:variant==="before"?before:after,level});
    await page.waitForTimeout(300);
    const target=await page.context().newCDPSession(page);
    await target.send("Performance.enable");
    const metrics=async()=>Object.fromEntries((await target.send("Performance.getMetrics")).metrics.map(x=>[x.name,x.value]));
    const prev=await metrics();
    const start=await processes(session);
    const result=await page.evaluate(async()=>{
        const first=await new Promise(requestAnimationFrame);
        let now=first;
        for (let n=0;n<300;n++) {
            now=await new Promise(requestAnimationFrame);
            step();
        }
        const {level,distance,lives,stars,score,phase}=game.state;
        return {seconds:(now-first)/1000,state:{level,distance,lives,stars,score,phase}};
    });
    const stop=await processes(session);
    const next=await metrics();
    assert.deepEqual(errors,[]);
    assert.equal(start.renderers,stop.renderers);
    assert.equal(start.gpu,stop.gpu);
    assert.equal(result.state.level,level);
    assert.equal(result.state.lives,3);
    assert.equal(result.state.phase,"running");
    const scale=1e6/(stop.stamp-start.stamp);
    const cpu=Object.keys(stop.cpu).reduce((s,k)=>s+stop.cpu[k]-(start.cpu[k]??0),0);
    const row={variant,level,round,...result,cpuMsPerSec:cpu*scale};
    for (const k of ["ScriptDuration","LayoutDuration","TaskDuration"])
        row[k]=(next[k]-prev[k])*scale;
    await page.close();
    console.log(JSON.stringify(row));
    return row;
}
try {
    for(let round=1;round<=2;round++) for(let level=0;level<3;level++){
        const order=(round+level)%2?["before","after"]:["after","before"];
        const a=await trial(order[0],level,round);
        const b=await trial(order[1],level,round);
        assert.deepEqual(a.state,b.state);
        rows.push(a,b);
        writeFileSync(dir+"/dash-pairs.json",JSON.stringify({environment,rows},null,2)+"\n");
    }
} finally {await browser.close();}

// Measure the main thread cost of 100 public advance() calls at fixed timesteps.
// These durations exclude later browser work. Whole-browser CPU comes from
// benchmark-grid.mjs, which also checks final pixels and real autoplay pacing.
import assert from "node:assert/strict";
import { readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { chromium, environment, median, server } from "./benchmark-common.mjs";

server.close();
const dir=process.env.HIVE_LAB_DIR ?? ".build/web-speed/reports";
mkdirSync(dir,{recursive:true});
const modules={
    baseline:readFileSync(process.env.HIVE_PIP_BASELINE ?? ".build/web-speed/baseline/Pip.js","utf8"),
    hive:readFileSync("Examples/Pip/Pip.js","utf8")
};
const browser=await chromium.launch({channel:"chrome",headless:true});
environment.chrome=browser.version();
const runs=[];
const cases=["large","interleaved","unique"];
const summary={};
const warmup=24, frames=90;

async function run(test, engine, round) {
    const page=await browser.newPage({viewport:{width:960,height:960},deviceScaleFactor:1});
    const errors=[];
    page.on("pageerror",e=>errors.push(e.message));
    try {
        const result=await page.evaluate(async ({source,test,warmup,frames})=>{
            const url=URL.createObjectURL(new Blob([source],{type:"text/javascript"}));
            const {default:mount}=await import(url);
            URL.revokeObjectURL(url);
            document.body.style.cssText="margin:0;display:grid;grid-template-columns:repeat(10,96px)";
            const offset=i=>test==="large"?0:test==="unique"?i*.04:(i%10)*.125;
            const players=Array.from({length:100},(_,i)=>{
                const host=document.body.appendChild(document.createElement("div"));
                host.style.height="96px";
                const player=mount(host,{autoplay:false});
                player.advance(offset(i));
                return player;
            });
            const durations=[];
            for(let i=0;i<warmup+frames;i++){
                await new Promise(requestAnimationFrame);
                const start=performance.now();
                for(const p of players) p.advance(1/60);
                const elapsed=performance.now()-start;
                if(i>=warmup) durations.push(elapsed);
            }
            const correct=players.every((p,i)=>p.state==="Hello" && p.paused &&
                Math.abs(p.time-offset(i)-(warmup+frames)/60)<1e-8);
            players.forEach(p=>p.destroy());
            return {durations,correct};
        },{source:modules[engine],test,warmup,frames});
        assert.deepEqual(errors,[]);
        assert(result.correct);
        assert.equal(result.durations.length,frames);
        const sorted=result.durations.toSorted((a,b)=>a-b);
        return {engine,test,round,medianMs:median(sorted),p95Ms:sorted[Math.ceil(frames*.95)-1],
            meanMs:sorted.reduce((a,b)=>a+b,0)/frames,durations:result.durations};
    } finally {await page.close();}
}
try {
    for(let r=0;r<3;r++) for(let i=0;i<cases.length;i++){
        const test=cases[(i+r)%cases.length];
        const first=(r+cases.indexOf(test))%2;
        for(const engine of first?["hive","baseline"]:["baseline","hive"]){
            const row=await run(test,engine,r+1);
            console.log(test,engine,r+1,row.medianMs.toFixed(2),row.p95Ms.toFixed(2));
            runs.push(row);
        }
    }
    for(const test of cases) {
        const table=summary[test]={};
        for(const engine of Object.keys(modules)){
            const selected=runs.filter(r=>r.test===test && r.engine===engine);
            table[engine]={medianMs:median(selected.map(r=>r.medianMs)),p95Ms:median(selected.map(r=>r.p95Ms))};
        }
    }
    writeFileSync(dir+"/advance.json",JSON.stringify({environment,warmup,frames,runs,summary},null,2)+"\n");
} finally {await browser.close();}


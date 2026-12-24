// Run separately from the CPU benchmarks. Force GC only after the previous
// batch is gone, then check for retained DOM, callbacks and event listeners.
import assert from "node:assert/strict";
import {mkdirSync, writeFileSync} from "node:fs";
import {chromium, origin, server, environment} from "./benchmark-common.mjs";

const dir=process.env.HIVE_LAB_DIR ?? ".build/web-speed/reports";
mkdirSync(dir,{recursive:true});
const browser=await chromium.launch({channel:"chrome",headless:true});
environment.chrome=browser.version();
const rows=[];
try {
    const page=await browser.newPage({viewport:{width:960,height:960}});
    const client=await page.context().newCDPSession(page);
    const errors=[];
    page.on("pageerror",e=>errors.push(e.message));
    await page.goto(origin);
    await page.evaluate(async ()=>{
        const {default:mount}=await import("/Pip.js");
        document.body.style.cssText="margin:0;display:grid;grid-template-columns:repeat(10,96px)";
        const request=window.requestAnimationFrame.bind(window);
        const cancel=window.cancelAnimationFrame.bind(window);
        const pending=new Set();
        window.requestAnimationFrame=fn=>{
            const token=request(t=>{pending.delete(token); fn(t);});
            pending.add(token);
            return token;
        };
        window.cancelAnimationFrame=token=>{pending.delete(token); cancel(token);};
        window.cycle=async renderer=>{
            const players=Array.from({length:100},(_,i)=>{
                const host=document.body.appendChild(document.createElement("div"));
                host.style.height="96px";
                const p=mount(host,{renderer});
                p.advance(i*.04);
                return p;
            });
            for(let n=0;n<4;n++)await new Promise(request);
            if(pending.size!==1)throw Error("Expected a single shared frame callback");
            players[0].fire("Jump");
            players[1].set("Hover",true);
            await new Promise(request);
            if(players[0].state!=="Hop" || players[1].state!=="Listen")throw Error("Missing transition");
            for(const p of players)p.destroy();
            if(document.body.querySelector("[role=img]"))throw Error("Player survived destroy()");
            document.body.replaceChildren();
            if(pending.size)throw Error("Animation callback survived destroy()");
        };
    });
    for(let i=1;i<=12;i++){
        const renderer=i%2?"auto":"canvas";
        await page.evaluate(mode=>window.cycle(mode),renderer);
        // Let the page detach surfaces before measuring.
        await page.waitForTimeout(50);
        await client.send("HeapProfiler.collectGarbage");
        const counts=await client.send("Memory.getDOMCounters");
        const heap=await client.send("Runtime.getHeapUsage");
        rows.push({cycle:i,renderer,...counts,jsHeapBytes:heap.usedSize});
    }
    assert.deepEqual(errors,[]);
    for(const renderer of ["auto","canvas"]){
        const samples=rows.filter(r=>r.renderer===renderer);
        const first=samples[0],last=samples.at(-1);
        // Allow a small amount of DOM bookkeeping, well below one live batch.
        assert(last.nodes<=first.nodes+10 && last.jsEventListeners<=first.jsEventListeners+5,
            "Retained browser objects "+JSON.stringify({first,last}));
        console.log(renderer,"DOM nodes",first.nodes,last.nodes,"listeners",first.jsEventListeners,last.jsEventListeners);
    }
    writeFileSync(dir+"/lifetime.json",JSON.stringify({environment,batch:100,rows},null,2)+"\n");
} finally {
    await browser.close();
    server.close();
}

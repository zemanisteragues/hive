// Test the delivered ZIP, including relative links, at desktop and phone widths.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const {chromium}=createRequire(resolve(".build/web-bench/package.json"))("playwright-core");
const browser=await chromium.launch({channel:"chrome",headless:true});
const scratch=mkdtempSync(join(tmpdir(),"hive-game-check-"));
const errors=[];
try {
    execFileSync("unzip",["-q","dist/Hive-Games.zip","-d",scratch]);
    const page=await browser.newPage({viewport:{width:1140,height:920}});
    page.on("pageerror",e=>errors.push(e.message));
    page.on("requestfailed",r=>errors.push(r.url()));
    page.on("request",r=>{if(/^https?:/.test(r.url())) errors.push(r.url())});
    const start=pathToFileURL(join(scratch,"Start here.html")).href;
    await page.goto(start);
    const links=await page.locator("a.game").evaluateAll(list=>list.map(a=>a.href));
    assert.equal(links.length,2);
    const speed=await page.locator('a[href="Docs/WebSpeed.html"]').evaluate(a=>a.href);
    assert(await page.evaluate(()=>[...document.images].every(i=>i.naturalWidth>0)));
    await page.screenshot({path:".build/dash/Report.png"});
    for(const mode of ["patrol","pilot","10","50","100","stagger"]){
        await page.selectOption("#scenario",mode);
        const rows=await page.locator("#results tbody tr").allTextContents();
        assert.equal(rows.length,3);
        assert(rows.every(line=>line.includes("Hz") && !/undefined|NaN/.test(line)));
        assert.equal(await page.locator("#ranges tr").count(),3);
    }
    await page.setViewportSize({width:390,height:844});
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    await page.goto(links[0]);
    assert.equal(await page.evaluate(()=>hive.state.phase),"title");
    await page.goto(links[1]);
    await page.waitForFunction(()=>document.body.dataset.mode==="ready");
    assert.equal(await page.locator(".tile").count(),9);
    await page.goto(pathToFileURL(join(scratch,"Docs/GameLab.html")).href);
    assert(await page.evaluate(()=>[...document.images].every(i=>i.naturalWidth>0)));
    await page.locator('a[href="Performance.html"]').click();
    await page.waitForSelector("#native tr",{timeout:3500});
    assert.equal(await page.locator("#native tr").count(),4);
    assert.equal(await page.locator("#pairs tr").count(),6);
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    await page.setViewportSize({width:1100,height:950});
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    await page.screenshot({path:".build/dash/Performance.png"});
    for (const mode of ["patrol","large","interleaved"]) {
        await page.selectOption("#scenario",mode);
        const count=mode==="patrol"?4:2;
        assert.equal(await page.locator("#rows tr").count(),count);
        assert.equal(await page.locator("#trials tr").count(),3*count);
        assert(!/NaN|undefined/.test(await page.locator("main").textContent()));
    }
    await page.goto(speed);
    assert.equal(await page.locator("#cards button").count(),4);
    assert.equal(await page.locator("#advance tr").count(),3);
    await page.screenshot({path:".build/dash/WebSpeed.png"});
    for (const mode of ["large","interleaved","unique","patrol"]) {
        await page.locator('button[value="'+mode+'"]').click();
        const count=mode==="patrol"?4:3;
        assert.equal(await page.locator("#rows tr").count(),count);
        assert.equal(await page.locator("#trials tr").count(),3*count);
        assert(!/NaN|undefined/.test(await page.locator("main").textContent()));
    }
    await page.setViewportSize({width:390,height:844});
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    await page.screenshot({path:".build/dash/WebSpeed-phone.png"});
    assert.equal(await page.locator("#flock button").count(),0);
    await page.locator("#demo summary").click();
    await page.waitForFunction(()=>players.length===100 && players[0].time>0,null,{timeout:5000});
    assert.equal(await page.locator("#flock canvas").count(),100);
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    await page.locator("#demo").screenshot({path:".build/dash/WebSpeed-demo.png"});
    await page.locator("#flock button").nth(5).click();
    await page.waitForFunction(()=>players[5].state==="Hop",null,{timeout:1800});
    assert.equal(await page.evaluate(()=>players[4].state),"Hello");
    await page.locator("#pause").click();
    const held=await page.evaluate(()=>players.map(p=>p.time));
    await page.waitForTimeout(90);
    assert.deepEqual(await page.evaluate(()=>players.map(p=>p.time)),held);
    await page.locator("#poses").selectOption("interleaved");
    assert.equal(await page.evaluate(()=>new Set(players.map(p=>p.time)).size),10);
    await page.locator("#mode").selectOption("auto");
    assert.equal(await page.locator("#flock canvas").count(),99);
    await page.locator("#poses").selectOption("large");
    assert(await page.evaluate(()=>players.every(p=>p.paused && p.time===0)));
    await page.locator("#pause").click();
    await page.waitForFunction(()=>players[0].time>0);
    await page.locator("#demo summary").click();
    await page.waitForFunction(()=>players.length===0);
    assert.equal(await page.locator("#flock button").count(),0);
    await page.goto(pathToFileURL(join(scratch,"Examples/Wind/Wind.html")).href);
    assert(await page.locator('input[type="range"]').count());
    assert.deepEqual(errors,[]);
    console.log("Offline ZIP passed. Both games, Wind controls, game lab and all performance views.");
} finally {
    await browser.close();
    rmSync(scratch,{force:true,recursive:true});
}

// Play the published page from disk, with its own clock and keyboard handler.
// No manual time steps, direct state edits, downloads or screenshot readbacks.
import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { chromium, environment, processes, server } from "./benchmark-common.mjs";

server.close();
const browser = await chromium.launch({channel:"chrome",headless:true});
try {
  const session = await browser.newBrowserCDPSession();
  const page = await browser.newPage({viewport:{width:960,height:540},deviceScaleFactor:1});
  const errors = [];
  page.on("pageerror", err => errors.push(String(err)));
  await page.goto(pathToFileURL(process.env.HIVE_DASH_PAGE ?? "Examples/Dash/Dash.html").href);
  await page.waitForFunction(()=>window.hive?.state.phase === "title");
  const before = await processes(session);
  const result = await page.evaluate(() => new Promise((resolve,reject)=>{
    const key = code => window.dispatchEvent(new KeyboardEvent("keydown",{code,bubbles:true,cancelable:true}));
    const levels = [], gaps = [];
    let last, first, clock = -1, inputs=0, acted=-1, ticks=0;
    function step(now) {
      if (first === undefined) first = now;
      if (now-first > 75000) return reject(Error("Game did not finish"));
      const s = hive.state;
      if (s.phase === "running" && s.clock !== clock) {
        if (last !== undefined) gaps.push(now-last);
        last = now;
        ticks++;
        clock = s.clock;
        if (s.ahead/s.speed <= .39 && acted !== s.stars && ["jump","slide"].includes(s.next)) {
          key(s.next === "jump" ? "ArrowUp" : "ArrowDown");
          acted = s.stars;
          inputs++;
        }
      } else if (s.phase === "won" || s.phase === "clear") {
        levels.push({seconds:(now-first)/1000,level:s.level+1,score:s.score,stars:s.stars,lives:s.lives});
        if (s.phase === "won") {
          gaps.sort((a,b)=>a-b);
          const seconds = (now-first)/1000;
          return resolve({seconds,levels,inputs,ticks,clockHz:ticks/seconds,
            p95:gaps[Math.ceil(gaps.length*.95)-1],worst:gaps.at(-1),
            over25ms:gaps.filter(g=>g>25).length});
        }
        clock = -1;
        last = undefined;
        key("Space");
      } else if (s.phase === "lost") return reject(Error("Lost on level "+s.level));
      requestAnimationFrame(step);
    }
    key("Space");
    requestAnimationFrame(step);
  }));
  const after = await processes(session);
  assert.equal(after.renderers,before.renderers);
  assert.equal(after.gpu,before.gpu);
  assert.deepEqual(errors,[]);
  assert.deepEqual(result.levels.map(l=>[l.stars,l.lives,l.score]),[[10,3,2500],[22,3,5550],[36,3,9150]]);
  const cpu = Object.keys(after.cpu).reduce((s,id)=>s+after.cpu[id]-(before.cpu[id]??0),0);
  const metrics = {environment:{...environment,chrome:browser.version()},...result,
    cpuMsPerSec:cpu*1e6/(after.stamp-before.stamp),rendererRSSMiB:after.rssMiB};
  const folder = process.env.HIVE_DASH_RESULTS ?? ".build/dash";
  mkdirSync(folder,{recursive:true});
  writeFileSync(folder+"/live.json",JSON.stringify(metrics,null,2)+"\n");
  console.log(metrics);
} finally {
  await browser.close();
}

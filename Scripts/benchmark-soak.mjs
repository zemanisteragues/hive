// One live character per engine, plus repeated short-lived mounts. This is a memory
// test, not a throughput test: the three isolated browser processes run concurrently.
import assert from "node:assert/strict";
import { engines, processes, server, smoke } from "./benchmark-common.mjs";
import { startTest, record } from "./pip-lab.mjs";

const cycles = smoke ? 2 : 100, seconds = 3;
const runs = [];
async function test(engine) {
  const { browser, session, blank, page, errors } = await startTest(engine, 2, 160, 2);
  try {
    const target = await page.context().newCDPSession(page);
    await target.send("Runtime.enable");
    await page.evaluate(() => lab.remove());
    const samples = [];
    const row = { engine, samples };
    runs.push(row);
    const t0 = performance.now();
    async function sample(i) {
      const state = await page.evaluate(() => ({
        remaining: lab.cards.length, state: lab.cards[0].state(), elements: document.body.childElementCount,
      }));
      assert.equal(state.state, "Hello");
      assert.equal(state.remaining, 1);
      assert.equal(state.elements, 1);
      await target.send("HeapProfiler.collectGarbage");
      const heap = await target.send("Runtime.getHeapUsage");
      const dom = await target.send("Memory.getDOMCounters");
      const ps = await processes(session);
      assert.equal(ps.renderers, blank.renderers);
      const result = { cycles: i, elapsedSec: (performance.now() - t0) / 1000,
        rendererMiB: ps.rssMiB, rendererDeltaMiB: ps.rssMiB - blank.rssMiB,
        liveJsMiB: heap.usedSize / 2**20, bufferMiB: heap.backingStorageSize / 2**20,
        nodes: dom.nodes, listeners: dom.jsEventListeners };
      samples.push(result);
      console.log(engine, JSON.stringify(result));
      record("soak", { cycles, seconds, runs });
    }
    await sample(0);
    for (let i = 1; i <= cycles; ++i) {
      const result = await page.evaluate(async () => {
        const sleep = ms => new Promise(done => setTimeout(done, ms));
        const live = lab.cards[0];
        const states = [];
        live.set(true);
        await lab.add();
        await sleep(450);
        states.push(live.state(), lab.cards[1].state());
        live.jump();
        await sleep(450);
        states.push(live.state());
        lab.remove();
        await sleep(1000);
        states.push(live.state());
        live.set(false);
        await sleep(600);
        states.push(live.state());
        return states;
      });
      assert.deepEqual(result, ["Listen","Hello","Hop","Listen","Hello"]);
      assert.deepEqual(errors, []);
      await page.waitForTimeout(Math.max(0, i * seconds * 1000 - (performance.now() - t0)));
      if (i % 10 === 0 || i === cycles) await sample(i);
    }
    row.completed = true;
    record("soak", { cycles, seconds, runs });
  } finally { await browser.close(); }
}

try {
  const outcome = await Promise.allSettled(engines.map(test));
  for (const t of outcome) if (t.status === "rejected") throw t.reason;
} finally { server.close(); }

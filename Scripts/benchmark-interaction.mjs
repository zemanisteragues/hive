// Exercise pointer listeners and programmatic inputs with a second live control.
import assert from "node:assert/strict";
import { engines, server, smoke } from "./benchmark-common.mjs";
import { record, startTest } from "./pip-lab.mjs";

async function check(engine) {
  const { page, browser, errors } = await startTest(engine, 2, 320, 2);
  try {
    await page.evaluate(() => {
      window.changes = [];
      function observe() {
        const pair = lab.cards.map(c => c.state());
        if (changes.at(-1)?.join() !== pair.join()) changes.push(pair);
        requestAnimationFrame(observe);
      }
      observe();
    });
    const steps = [];
    async function expectState(expected, input) {
      const ok = await page.evaluate(async expected => {
        const start = performance.now();
        while (lab.cards[0].state() !== expected && performance.now() - start < 1900) {
          await new Promise(requestAnimationFrame);
        }
        return lab.cards.map(c => c.state());
      }, expected);
      steps.push({ input, expected, actual: ok[0], control: ok[1], pass: ok[0] === expected && ok[1] === "Hello" });
    }
    for (let trial = 0; trial < (smoke ? 1 : 3); trial++) {
      await page.mouse.move(150,150);
      await expectState("Listen", "enter");
      await page.waitForTimeout(350);
      await page.mouse.click(150,150);
      await expectState("Hop", "click");
      await expectState("Listen", "hop finished inside");
      await page.waitForTimeout(260);
      await page.mouse.move(850,750);
      await expectState("Hello", "leave");
      await page.waitForTimeout(280);
      await page.evaluate(() => lab.cards[0].jump());
      await expectState("Hop", "Jump trigger");
      await expectState("Hello", "hop finished outside");
      await page.waitForTimeout(250);
    }
    const changes = await page.evaluate(() => window.changes);
    assert.deepEqual(errors, []);
    return { engine, steps, changes, passed: steps.filter(s => s.pass).length,
      controlUnchanged: changes.every(p => p[1] === "Hello") };
  } finally { await browser.close(); }
}
try {
  const results = await Promise.all(engines.map(check));
  record("interaction", { results });
  for (const r of results) console.log(r.engine,r.passed,r.steps.length,r.controlUnchanged,JSON.stringify(r.changes));
} finally { server.close(); }

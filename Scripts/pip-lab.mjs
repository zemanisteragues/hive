// Shared setup for the scaling, interaction and lifetime tests.
import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { chromium, environment, origin, processes, smoke } from "./benchmark-common.mjs";

export const dir = resolve(process.env.HIVE_LAB_DIR ?? ".build/comparison");
mkdirSync(dir, { recursive: true });
export function record(name, data) {
  writeFileSync(dir + "/" + name + (smoke ? "-smoke" : "") + ".json",
    JSON.stringify({ environment, ...data }, null, 2) + "\n");
}

// Evaluated in a fresh Chrome tab, with one shared source per page.
async function populate({ engine, count, side, columns }) {
  const start = performance.now();
  const isHive = engine === "hive" || engine === "baseline" || engine === "hive-canvas";
  document.body.style.cssText = "margin:0;display:grid;grid-template-columns:repeat(" + columns + "," + side + "px)";
  let mount, file;
  if (isHive) {
    mount = (await import(engine === "baseline" ? "/previous.js" : "/Pip.js")).default;
  } else {
    const script = new Promise((ok, fail) => {
      const s = document.createElement("script");
      s.onload = () => ok();
      s.onerror = fail;
      s.src = "/" + engine + ".js";
      document.head.append(s);
    });
    const bytes = url => fetch(url).then(r => r.arrayBuffer());
    const [buffer, wasm] = await Promise.all([bytes("/Pip.riv"), bytes("/" + engine + ".wasm"), script]);
    rive.RuntimeLoader.setWasmBinary(wasm);
    file = new rive.RiveFile({ buffer });
    await file.init();
  }
  const cards = [];
  const add = async () => {
    const host = document.createElement(isHive ? "div" : "canvas");
    host.style.cssText = "display:block;width:" + side + "px;height:" + side + "px";
    document.body.append(host);
    const card = { host, ticks: 0, current: "" };
    cards.push(card);
    if (isHive) {
      card.player = engine === "hive-canvas" ? mount(host,{renderer:"canvas"}) : mount(host);
      card.clock = () => card.player.time;
      card.state = () => card.player.state;
      card.set = v => card.player.set("Hover", v);
      card.jump = () => card.player.fire("Jump");
      card.close = () => card.player.destroy();
    } else {
      host.width = side;
      host.height = side;
      await new Promise((ok, fail) => {
        card.player = new rive.Rive({
          canvas: host, riveFile: file, stateMachine: "State Machine",
          autoplay: true, useOffscreenRenderer: engine === "webgl2",
          onLoad: () => ok(), onLoadError: e => fail(Error(String(e.data))),
          onStateChange: e => { card.current = e.data.at(-1); },
          onAdvance: e => { if (e.data > 0) card.ticks++; },
        });
      });
      const inputs = card.player.stateMachineInputs("State Machine");
      const hover = inputs.find(input => input.name === "Hover");
      const jump = inputs.find(input => input.name === "Jump");
      if (!hover || !jump) throw Error("Missing machine inputs");
      card.clock = () => card.ticks;
      card.state = () => card.current;
      card.set = v => { hover.value = v; };
      card.jump = () => jump.fire();
      card.close = () => card.player.cleanup();
    }
  };
  const remove = () => {
    const card = cards.pop();
    card.close();
    card.host.remove();
  };
  await Promise.all(Array.from({ length: count }, add));
  while (cards.some(c => !c.clock())) {
    if (performance.now() - start > 12000) throw Error("Inactive animation in " + engine);
    await new Promise(requestAnimationFrame);
  }
  window.lab = { cards, add, remove };
  return performance.now() - start;
}

export async function startTest(engine, count, side = 96, columns = 10) {
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  try {
    const session = await browser.newBrowserCDPSession();
    const { gpu } = await session.send("SystemInfo.getInfo");
    Object.assign(environment, { chrome: browser.version(), gpu: gpu.devices[0].deviceString,
      webgl: gpu.featureStatus.webgl });
    const page = await browser.newPage({ viewport: { width: 960, height: 960 }, deviceScaleFactor: 1 });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    page.on("console", e => {
      if (e.type() === "error" || /context lost|too many active/i.test(e.text())) errors.push(e.text().slice(0,200));
    });
    await page.goto(origin);
    await page.mouse.move(959, 959);
    await page.waitForTimeout(200);
    const blank = await processes(session);
    const firstMs = await page.evaluate(populate, { engine, count, side, columns });
    await page.waitForTimeout(500);
    const states = await page.evaluate(() => lab.cards.map(c => c.state()));
    assert(states.every(v => v === "Hello"), "Unexpected initial states " + JSON.stringify(states.slice(0,5)));
    assert.deepEqual(errors, []);
    return { page, browser, session, firstMs, errors, blank };
  } catch (err) {
    await browser.close();
    throw err;
  }
}


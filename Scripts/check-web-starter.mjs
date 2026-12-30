// From the repository root after npm ci --prefix Examples/Piplo:
// node --test Scripts/check-web-starter.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const tools = createRequire(join(root, "Examples/Piplo/package.json"));
const { chromium } = tools("playwright-core");
const files = new Map();
let browser, server, origin, work, extracted, guide;

// Exercise the first runnable example of each kind straight from the guide.
function snippet(markdown, language) {
    const body = markdown.split("\n```" + language + "\n")[1];
    assert.ok(body?.includes("\n```"), "Missing " + language + " example");
    return body.split("\n```")[0];
}

before(async () => {
    work = await mkdtemp(join(tmpdir(), "hive-web-"));
    const out = join(work, "release artifacts");
    extracted = join(work, "extracted");
    execFileSync("python3", [join(root, "Scripts/build-web-demo.py"), "--output-dir", out], { cwd: work });
    execFileSync("python3", ["-m", "zipfile", "-e", join(out, "Hive-Web.zip"), extracted]);
    for (const path of ["Playground.html", "Web/README.md", "Web/index.html", "Web/main.js",
        "Chase/Chase.js", "Pip/Pip.js", "Pip/Grid.html", "Kite/Kite.js"]) {
        const bytes = await readFile(join(extracted, path));
        const source = path === "Playground.html" ? out : join(root, "Examples");
        assert.deepEqual(bytes, await readFile(join(source, path)), "Stale ZIP file " + path);
        files.set("/" + path, bytes);
    }
    guide = await readFile(join(root, "Docs/Web.md"), "utf8");
    files.set("/pet.html", snippet(guide, "html"));
    files.set("/crowd.html", snippet(guide.split("### Draw a synchronized grid")[1], "html"));
    files.set("/Pip.js", files.get("/Pip/Pip.js"));
    files.set("/scene.html", snippet(files.get("/Web/README.md").toString(), "html"));
    files.set("/Chase.js", files.get("/Chase/Chase.js"));

    // Serve only the extracted sources and the small documentation examples.
    server = createServer((request, response) => {
        const path = request.url === "/Web/" ? "/Web/index.html" : request.url;
        const data = files.get(path);
        if (!data) return response.writeHead(404).end();
        const type = path.endsWith(".js") ? "text/javascript" : "text/html";
        response.writeHead(200, { "Content-Type": type + "; charset=utf-8" }).end(data);
    });
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    origin = "http://127.0.0.1:" + server.address().port;
    browser = await chromium.launch({ channel: "chrome" });
});

after(async () => {
    await browser?.close();
    if (server?.listening) await new Promise(resolve => server.close(resolve));
    if (work) await rm(work, { recursive: true, force: true });
});

async function open(t, options = {}) {
    const page = await browser.newPage({ reducedMotion: "reduce", ...options });
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    page.setDefaultTimeout(7000);
    t.after(async () => {
        await page.close();
        assert.deepEqual(errors, []);
    });
    return page;
}

test("the extracted starter supports keyboard seeking and independent playback", async t => {
    const page = await open(t, { viewport: { width: 375, height: 740 } });
    await page.goto(origin + "/Web/");
    await page.getByRole("button", { name: "Play all" }).waitFor();
    assert.equal(await page.locator(".art > [role=img]").count(), 3);
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    assert.equal(await page.locator("#setup").isVisible(), false);
    const range = page.getByRole("slider", { name: "Midnight Sprint frame" });
    await range.press("End");
    assert.equal(await range.inputValue(), "191");
    assert.equal(await range.getAttribute("aria-valuetext"), "Frame 191, 6.37 seconds");
    await range.press("Home");
    assert.equal(await range.inputValue(), "0");
    await page.getByRole("button", { name: "Jump" }).press("Enter");
    assert.equal(await page.locator("#pip-toggle").textContent(), "Pause");
    assert.equal(await page.locator("#kite-toggle").textContent(), "Play");
    assert.equal(await page.locator("#chase-toggle").textContent(), "Play");
    await page.locator("#chase-restart").click();
    await page.waitForFunction(() => document.querySelector("#timeline").valueAsNumber > 0);
    await page.getByRole("button", { name: "Pause all" }).click();
    assert.equal(await page.getByRole("button", { name: "Play", exact: true }).count(), 3);
});

test("the standalone page works offline, respects motion changes and cleans up on navigation", async t => {
    const page = await open(t, { offline: true, reducedMotion: "no-preference" });
    const path = pathToFileURL(join(extracted, "Playground.html")).href;
    const requests = [];
    page.on("request", r => { if (!r.url().startsWith("data:")) requests.push(r.url()); });
    await page.goto(path);
    await page.getByRole("button", { name: "Pause all" }).waitFor();
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.getByRole("button", { name: "Play all" }).waitFor();
    await page.locator("#restart").click();
    assert.equal(await page.locator("#kite-toggle").textContent(), "Pause");
    for (const persisted of [true, false]) {
        await page.evaluate(keep => dispatchEvent(new PageTransitionEvent("pagehide", { persisted: keep })), persisted);
        assert.equal(await page.locator(".art > [role=img]").count(), persisted ? 3 : 0);
    }
    assert.deepEqual(requests, [path]);
});

test("a missing module leaves setup help instead of unusable controls", async t => {
    const page = await open(t);
    await page.route("**/Kite/Kite.js", route => route.fulfill({ status: 404 }));
    await page.goto(origin + "/Web/");
    assert.ok(await page.locator("#setup").isVisible());
    assert.match(await page.locator("#setup").innerText(), /Kite\/Kite\.js/);
    assert.equal(await page.getByRole("button").count(), 0);
});

async function jump(page) {
    const stage = page.getByRole("img", { name: "Pip the red panda" });
    const idle = await stage.locator(":scope > div").first().elementHandle();
    await page.getByRole("button", { name: "Jump" }).click();
    await page.waitForFunction(node => !node.isConnected, idle);
    await page.getByRole("button", { name: "Pause" }).click();
}

test("the two-file HTML examples trigger Pip and seek to a repeatable Chase pose", async t => {
    const page = await open(t);
    const [log] = await Promise.all([
        page.waitForEvent("console", message => message.type() === "log"),
        page.goto(origin + "/pet.html"),
    ]);
    assert.deepEqual(await Promise.all(log.args().map(item => item.jsonValue())),
        ["Hello", ["Hello", "Hop", "Listen"], ["Jump", "Hover"]]);
    await jump(page);
    await page.goto(origin + "/scene.html");
    const svg = page.locator("#scene svg").first();
    for (let i = 0; i < 2; i++) {
        await page.getByRole("button", { name: "Show frame 75" }).click();
        assert.equal(await svg.evaluate(node => node.getCurrentTime()), 2.5);
    }
    const frozen = await svg.elementHandle();
    await page.getByRole("button", { name: "Replay" }).click();
    await page.waitForFunction(node => !node.isConnected, frozen);
});

test("the documented synchronized grid runs beside the exported module", async t => {
    const page = await open(t);
    await page.goto(origin + "/crowd.html");
    await page.getByRole("img", { name: "Waving red pandas" }).waitFor();
    await page.getByRole("button", { name: "Play" }).click();
    await page.getByRole("button", { name: "Pause" }).click();
    assert.equal(await page.locator("canvas").count(), 1);
});

test("the documented standalone console sequence enters Listen then Hop", async t => {
    const page = await open(t, { offline: true });
    const states = [];
    page.on("console", message => { if (message.type() === "log") states.push(message.text()); });
    await page.goto(pathToFileURL(join(root, "Examples/Pip/Pip.html")).href);
    await page.addScriptTag({ content: snippet(guide, "js") });
    assert.deepEqual(states, ["Listen", "Hop"]);
});

test("the React example destroys its player when unmounted and mounts cleanly again", async t => {
    const { build } = tools("vite");
    const modules = join(root, "Examples/Piplo/node_modules");
    const jsx = snippet(files.get("/Web/README.md").toString(), "jsx");
    await writeFile(join(work, "Mascot.jsx"), jsx);
    await writeFile(join(work, "Pip.js"), files.get("/Pip.js"));
    await writeFile(join(work, "host.jsx"), `
        import { createRoot } from "react-dom/client"
        import Mascot from "./Mascot.jsx"
        const root = createRoot(document.querySelector("main"))
        document.querySelector("#show").onclick = () => root.render(<Mascot />)
        document.querySelector("#hide").onclick = () => root.render(null)
    `);
    const [result] = await build({
        root: work, configFile: false, logLevel: "error",
        define: { "process.env.NODE_ENV": '"production"' },
        resolve: { alias: { react: join(modules, "react"), "react-dom": join(modules, "react-dom") } },
        build: { write: false, lib: { entry: join(work, "host.jsx"), formats: ["es"] } },
    });
    files.set("/react.js", result.output[0].code);
    files.set("/react.html", '<button id="show">Show</button><button id="hide">Hide</button>' +
        '<main></main><script type="module" src="./react.js"></script>');
    const page = await open(t);
    await page.goto(origin + "/react.html");
    for (let i = 0; i < 2; i++) {
        await page.locator("#show").click();
        await jump(page);
        const host = await page.getByRole("img", { name: "Pip the red panda" }).evaluateHandle(node => node.parentElement);
        await page.locator("#hide").click();
        // Detached hosts remain reachable through this handle. React removing
        // the component from the page alone would still leave its player alive.
        await page.waitForFunction(node => !node.isConnected && node.childElementCount === 0, host);
    }
});

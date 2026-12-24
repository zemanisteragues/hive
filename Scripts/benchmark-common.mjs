import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { cpus, totalmem } from "node:os";
import { resolve } from "node:path";
import { gzipSync } from "node:zlib";

const output = resolve(".build/web-bench");
const require = createRequire(resolve(output, "package.json"));
const { chromium } = require("playwright-core");
const smoke = process.argv.includes("--smoke");
const engines = ["hive", "canvas-lite", "webgl2"];
// An optional saved module lets the original and current code run under
// identical browser settings without overwriting any distributed examples.
const baseline = process.env.HIVE_PIP_BASELINE;
const paired = process.argv.includes("--paired");
if (paired && !baseline) throw Error("Set HIVE_PIP_BASELINE to the earlier Pip.js export");
const pipEngines = paired ? ["baseline", "hive"] : baseline ? ["baseline", ...engines] : engines;
export { pipEngines };
const paths = new Map(), files = {};
function asset(key, file, type) {
  const raw = readFileSync(file);
  const body = gzipSync(raw, { level: 9 });
  files[key] = { bytes: raw.length, gzip: body.length };
  paths.set("/" + key, { type, body });
}
for (const name of ["Pip", "Chase"]) {
  for (const ext of ["hivepack", "js", "riv"]) {
    const key = name + "." + ext;
    asset(key, "Examples/" + name + "/" + key, ext === "js" ? "text/javascript" : "application/octet-stream");
  }
}
const versions = { node: process.version, playwright: require("playwright-core/package.json").version };
if (baseline) asset("previous.js",baseline,"text/javascript");
for (const engine of engines.slice(1)) {
  const pkg = "@rive-app/" + engine;
  versions[engine] = require(pkg + "/package.json").version;
  asset(engine + ".js", require.resolve(pkg), "text/javascript");
  asset(engine + ".wasm", require.resolve(pkg + "/rive.wasm"), "application/wasm");
}
const server = createServer((req, res) => {
  if (req.url === "/") {
    res.writeHead(200, { "Content-Type": "text/html", "Content-Security-Policy": "connect-src 'self'" });
    return res.end('<!doctype html><link rel="icon" href="data:,"><body style="margin:0">');
  }
  const file = paths.get(req.url);
  if (!file) return res.writeHead(404).end();
  res.writeHead(200, {
    "Content-Type": file.type, "Content-Encoding": "gzip", "Content-Length": file.body.length,
    "Cache-Control": "no-store",
  });
  res.end(file.body);
});
await new Promise(done => server.listen(0, "127.0.0.1", done));
const origin = "http://127.0.0.1:" + server.address().port;

async function processes(session) {
  const { processInfo } = await session.send("SystemInfo.getProcessInfo");
  const stamp = performance.now();
  const renderers = processInfo.filter(p => p.type === "renderer");
  const rss = execFileSync("ps", ["-o", "rss=", "-p", renderers.map(p => p.id).join(",")], { encoding: "utf8" });
  return {
    stamp, renderers: renderers.map(p => p.id).sort().join(","),
    rssMiB: rss.trim().split(/\s+/).reduce((n, v) => n + Number(v), 0) / 1024,
    cpu: Object.fromEntries(processInfo.map(p => [p.id, p.cpuTime])),
    gpu: processInfo.find(p => p.type === "GPU")?.id,
  };
}

const environment = { chip: cpus()[0].model, ramGiB: totalmem() / 2 ** 30,
  macOS: execFileSync("sw_vers", ["-productVersion"], { encoding: "utf8" }).trim(), versions };
function median(values) {
  const a = values.slice().sort((a, b) => a - b);
  return (a[Math.floor(a.length / 2)] + a[Math.floor((a.length - 1) / 2)]) / 2;
}
export { chromium, output, smoke, engines, files, server, origin, processes, environment, median };

// Embed the exported ES module so this example can also run from a local file.
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const source = ".build/live-rig";
const out = "Examples/Wind";
const template = readFileSync("Scripts/WindControls.html", "utf8");
const module = readFileSync(join(source, "Wind.js"), "utf8");
if (/<\/script/i.test(module)) throw Error("Module cannot be embedded in HTML");
mkdirSync(out, { recursive: true });
for (const name of ["Wind.js", "Wind.hivepack"]) copyFileSync(join(source, name), join(out, name));
writeFileSync(join(out, "Wind.html"), template.replace("/* HIVE_MODULE */", () => module));

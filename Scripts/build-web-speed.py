"""Validate a complete set of matched browser runs, then publish the offline report."""
import json
from base64 import b64encode
from gzip import compress
from hashlib import sha256
from pathlib import Path
from statistics import median
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
lab = root / ".build/web-speed"
data = lab / "reports"
docs = root / "Docs"
dist = root / "dist"
dist.mkdir(exist_ok=True)


def load(name):
    return json.loads((data / (name + ".json")).read_text())


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sizes(file):
    raw = file.read_bytes()
    return dict(bytes=len(raw), gzip=len(compress(raw, compresslevel=9, mtime=0)), sha256=sha256(raw).hexdigest())


tests = {}
checks = {"auto": load("visual/playback"), "canvas": load("canvas/playback")}
files = {}
for name in ("Pip", "Chase", "Kite"):
    files[name] = {"baseline": sizes(lab / "baseline" / (name + ".js")),
                   "hive": sizes(root / "Examples" / name / (name + ".js"))}
    for kind, check in checks.items():
        require(check["renderer"] == kind and not check["errors"] and check["samples"],
                f"Playback failed in {kind} mode")
        ref_key = "baseline" if kind == "auto" else "hive"
        pair = check["modules"][name]
        require(pair["current"]["sha256"] == files[name]["hive"]["sha256"] and
                pair["reference"]["sha256"] == files[name][ref_key]["sha256"], f"Retest {name}")

for label in ("large", "interleaved", "unique", "patrol"):
    test = tests[label] = load(label)
    game = label == "patrol"
    env = test["environment"]
    require(all(check["chrome"] == env["chrome"] for check in checks.values()), "Mixed browser versions")
    engines = ["baseline", "hive"] + (["canvas-lite", "webgl2"] if game else ["hive-canvas"])
    runs = test["runs"]
    require(len(runs) == 3 * len(engines), f"Incomplete {label} trial count")
    test["summary"] = {}
    for engine in engines:
        rows = [r for r in runs if r["engine"] == engine]
        require(sorted(r["round"] for r in rows) == [1, 2, 3], f"Missing {engine} for {label}")
        for r in rows:
            if game:
                require(r["minChanged"] > 40 and r["score"] == 2400 and len(r["confirmations"]) == 12
                        and r["answers"] == runs[0]["answers"], "Patrol validation failed")
            else:
                require(r["n"] == 100 and r["minChangedPixels"] > 30, "Static grid tile")
                require(label == "large" or r["distinct"] >= 70, "Insufficient distinct poses")
        fields = {"cpu": "cpuMsPerSec", "gpuProcess": "gpuProcessCpuMsPerSec", "memory": "rssDelta",
                  "clock": "slowestClock" if game else "medianHz", "gap": "p95"}
        test["summary"][engine] = {key: median(r[field] for r in rows) for key, field in fields.items()}
    print(label, {k: round(v["cpu"], 1) for k, v in test["summary"].items()})

advance = load("advance")
require(len(advance["runs"]) == 18 and advance["environment"]["chrome"] == env["chrome"],
        "Incomplete advance measurements")
for case in ("large", "interleaved", "unique"):
    for name in ("baseline", "hive"):
        rows = [r for r in advance["runs"] if r["test"] == case and r["engine"] == name]
        require(sorted(r["round"] for r in rows) == [1, 2, 3] and
                all(len(r["durations"]) == advance["frames"] for r in rows), "Missing frame timings")
result = {"tests": tests, "files": files, "checks": checks, "advance": advance}
if (data / "lifetime.json").is_file():
    result["lifetime"] = load("lifetime")
    require(len(result["lifetime"]["rows"]) == 12, "Incomplete teardown samples")
(docs / "WebSpeed.json").write_text(json.dumps(result, indent=2, allow_nan=False) + "\n")
# The page works from disk. Keep the long per-frame pixel traces in the JSON file.
stats = {k: {"samples": len(v["samples"]), "worst": max(s["mean"] for s in v["samples"])}
         for k, v in checks.items()}
page = (root / "Scripts/web-speed.html").read_text()
payload = json.dumps({**result, "checks": stats, "advance": advance["summary"]},
                     separators=(",", ":")).replace("<", r"\u003c")
module = b64encode((root / "Examples/Pip/Pip.js").read_bytes()).decode("ascii")
(docs / "WebSpeed.html").write_text(page.replace("__WEB_DATA__", payload).replace("__PIP_MODULE__", module))
with ZipFile(dist / "Hive-WebSpeed.zip", "w", compression=ZIP_DEFLATED) as archive:
    for file in ("WebSpeed.html", "WebSpeed.json"):
        archive.write(docs / file, file)
    for name in files:
        archive.write(lab / "baseline" / (name + ".js"), f"baseline/{name}.js")
        archive.write(root / "Examples" / name / (name + ".js"), f"current/{name}.js")
    archive.writestr("README.txt", "Open WebSpeed.html in a browser. WebSpeed.json contains the recorded trials.\n"
                     "With the Hive source, put baseline/ in .build/web-speed/ and run "
                     "Scripts/benchmark-web-speed.sh compare. See Docs/WebSpeed.md for dependencies.\n")


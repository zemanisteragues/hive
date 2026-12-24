"""Publish validated before/after data and an offline, interactive report."""
from pathlib import Path
import json
from hashlib import sha256
from gzip import compress
from statistics import median
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
data = root / ".build/speed"
docs, dist = root / "Docs", root / "dist"
dist.mkdir(exist_ok=True)


def load(file):
    return json.loads(file.read_text())


def require(valid, message):
    if not valid:
        raise ValueError(message)


def measure(file):
    raw = file.read_bytes()
    return {"bytes": len(raw), "gzip": len(compress(raw, compresslevel=9, mtime=0)), "sha256": sha256(raw).hexdigest()}


report = {"tests": {}, "files": {}}
players = ["baseline", "hive"]
for test in ("patrol", "interleaved", "large"):
    game = test == "patrol"
    engines = players + (["canvas-lite", "webgl2"] if game else [])
    raw = load(data / "new" / (test + ".json"))
    runs = raw["runs"]
    summary = {}
    require(len(runs) == 3 * len(engines), f"Incomplete {test} result")
    for name in engines:
        selected = [row for row in runs if row["engine"] == name]
        require(sorted(row["round"] for row in selected) == [1,2,3], f"Missing trial for {name}")
        if game:
            for r in selected:
                require(r["score"] == 2400 and len(r["confirmations"]) == 12 and r["minChanged"] > 40
                        and r["answers"] == runs[0]["answers"], "Patrol playback failed")
        else:
            for r in selected:
                require(r["n"] == 100 and r["minChangedPixels"] > 30, "Grid playback failed")
                if test == "interleaved":
                    require(r["distinct"] >= 70, "Too few independent poses")
        summary[name] = {
            key: median(row[field] for row in selected)
            for key,field in (("hz","slowestClock" if game else "medianHz"),("cpu","cpuMsPerSec"),
                              ("rss","rssDelta"),("p95","p95"))
        }
    report["tests"][test] = {**raw,"medians":summary}

visual = load(data / "visual/playback.json")
require(not visual["errors"] and visual["reference"] == "saved modules", "Run the saved module check")
report["playback"] = visual
for name in ["Pip","Chase","Kite","Dash"]:
    filename = name + ".js"
    before = measure(data / "baseline" / filename)
    after = measure(root / "Examples" / name / filename)
    if name != "Dash":
        hashes = visual["modules"][name]
        require(before["sha256"] == hashes["reference"]["sha256"] and
                after["sha256"] == hashes["current"]["sha256"], f"Retest changed module {filename}")
    report["files"][filename] = {"before": before, "after": after}

report["runner"] = {
    "before":load(data / "old/dash.json"),
    "after":load(data / "new/dash.json"),
    "render":load(data / "new/dash-render.json"),
    "pairs":load(data / "new/dash-pairs.json")
}
pairs = report["runner"]["pairs"]
require(len(pairs["rows"]) == 12, "Incomplete Dash comparison")
pairs["medians"] = {}
for level in range(3):
    for trial in (1, 2):
        comparison = [r for r in pairs["rows"] if r["level"] == level and r["round"] == trial]
        require(sorted(r["variant"] for r in comparison) == ["after","before"]
                and comparison[0]["state"] == comparison[1]["state"], "Dash state mismatch")
for build in ("before","after"):
    pairs["medians"][build] = median(r["cpuMsPerSec"] for r in pairs["rows"] if r["variant"] == build)
    result = report["runner"][build]
    require([(l["score"],l["stars"],l["lives"]) for l in result["levels"]]
            == [(2500,10,3),(5550,22,3),(9150,36,3)], "Incomplete Dash game")
    for field in ("bytes", "gzip"):
        require(report["files"]["Dash.js"][build][field] == report["runner"]["render"][build][field],
                "Retest the Dash module")
native = data / "native/summary.json"
report["native"] = load(native if native.is_file() else docs / "NativePerformance.json")
report["nativeSource"] = "local" if native.is_file() else "archived"
if native.is_file():
    report["nativeTrials"] = {
        build:[load(data / "native" / build / f"run{n}/rig.json") for n in range(1,5)]
        for build in ("before","after")
    }
    for index, row in enumerate(report["native"]):
        for trials in report["nativeTrials"].values():
            require(all(run["rows"][index]["renderSHA256"] == row["renderSHA256"] for run in trials),
                    "Frame digest mismatch")
text = json.dumps(report,indent=2)
(docs / "Performance.json").write_text(text + "\n")
template = (root / "Scripts/performance.html").read_text()
page = template.replace("__DATA__", json.dumps(report,separators=(",", ":")).replace("<",r"\u003c"))
(docs / "Performance.html").write_text(page)
with ZipFile(dist / "Hive-Performance.zip","w",compression=ZIP_DEFLATED) as archive:
    for file in ["Performance.html","Performance.json"]:
        archive.write(docs / file, file)
    archive.writestr("NativePerformance.json",json.dumps(report["native"],indent=2) + "\n")
    archive.writestr("README.md", "Open Performance.html to inspect the results.\n\n" +
                     "To reproduce them with the Hive repository, extract this folder into " +
                     "'.build/reference' and follow Docs/Performance.md in the repository.\n")
    for file in ["Pip.js","Kite.js","Chase.js","Dash.js","Dash.html"]:
        archive.write(data / "baseline" / file, "baseline/"+file)
    for file in (data / "native/before/source").glob("*.swift"):
        archive.write(file,"original-native/"+file.name)
print("Built Docs/Performance.html, Docs/Performance.json and dist/Hive-Performance.zip")

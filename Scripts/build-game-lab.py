"""Publish the offline game lab from complete local runs, preserving the previous lab."""
import argparse
import json
from pathlib import Path
from shutil import copyfile
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
docs, build, dist = root / "Docs", root / ".build", root / "dist"
dist.mkdir(exist_ok=True)


def read(folder, name):
    return json.loads((build / folder / (name + ".json")).read_text())


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--reuse-results", action="store_true",
                    help="Package current games with the saved GameLab.json measurement set")
args = parser.parse_args()
if args.reuse_results:
    results = json.loads((docs / "GameLab.json").read_text())
else:
    results = {name: read("after", name) for name in ("grid", "stagger", "interaction", "patrol")}
    results["dash"] = read("dash", "results")
    results["live"] = read("dash", "live")
    results["pilot"] = json.loads((docs / "PatrolPilot.json").read_text())
for name, sizes in (("grid", [10, 50, 100]), ("stagger", [100]), ("patrol", [9])):
    runs = results[name]["runs"]
    expected = {(engine, size, trial) for engine in ("hive", "canvas-lite", "webgl2")
                for size in sizes for trial in (1, 2, 3)}
    observed = {(r["engine"], r.get("n", 9), r["round"]) for r in runs}
    if len(runs) != len(expected) or observed != expected:
        raise ValueError(f"Incomplete {name} run")
for row in results["patrol"]["runs"]:
    if (row["score"] != 2400 or len(row["confirmations"]) != 12
            or row["answers"] != results["patrol"]["runs"][0]["answers"]):
        raise ValueError("Patrol sequence failed")
for row in results["interaction"]["results"]:
    if row["passed"] != 18 or not row["controlUnchanged"]:
        raise ValueError("Check the interaction results")
for stage in (results["dash"], results["live"]):
    if [r["score"] for r in stage["levels"]] != [2500, 5550, 9150]:
        raise ValueError("Check the runner scores")

if not args.reuse_results:
    (docs / "GameLab.json").write_text(json.dumps(results, indent=2) + "\n")
page = (root / "Scripts/game-lab.html").read_text()
payload = json.dumps(results, separators=(",", ":")).replace("<", r"\u003c")
(docs / "GameLab.html").write_text(page.replace("__RESULTS__", payload))
if not args.reuse_results:
    copyfile(build / "patrol-desktop.png", docs / "Patrol.png")
    copyfile(build / "dash/Title.png", root / "Examples/Dash/Dash.png")

with ZipFile(dist / "Hive-Games.zip", "w", compression=ZIP_DEFLATED) as archive:
    for path in ("Docs/GameLab.html", "Docs/GameLab.json", "Docs/Patrol.png",
                 "Docs/Performance.html", "Docs/Performance.json", "Docs/NativePerformance.json",
                 "Docs/WebSpeed.html", "Docs/WebSpeed.json",
                 "Docs/LiveRig.json", "Docs/InteropChanges.json", "Docs/PatrolPilot.json", "Examples/Pip/Pip.js",
                 "Examples/Pip/Pip.hivepack", "Examples/Wind/Wind.html"):
        archive.write(root / path, path)
    for name in ("Dash", "PipPatrol"):
        for file in sorted((root / "Examples" / name).iterdir()):
            if file.name == "README.md":
                # Keep controls and embedding help. Repository-only build
                # commands reference files outside this portable demo.
                guide = file.read_text().split("## Rebuild and test")[0].split("The editable page [index.html]")[0]
                archive.writestr(str(file.relative_to(root)), guide.rstrip() + "\n")
            elif file.suffix in {".hivepack", ".html", ".js", ".css", ".png"}:
                archive.write(file, file.relative_to(root))
    archive.writestr("Start here.html", page.replace("../Examples/", "Examples/")
                     .replace('href="GameLab.json"', 'href="Docs/GameLab.json"')
                     .replace('href="Performance.html"', 'href="Docs/Performance.html"')
                     .replace('href="WebSpeed.html"', 'href="Docs/WebSpeed.html"')
                     .replace('href="InteropChanges.json"', 'href="Docs/InteropChanges.json"')
                     .replace('src="Patrol.png"', 'src="Docs/Patrol.png"')
                     .replace("__RESULTS__", payload))
print("Wrote Docs/GameLab.html, Docs/GameLab.json and dist/Hive-Games.zip")

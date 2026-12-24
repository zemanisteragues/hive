"""Build the offline comparison and preserve all per-run data."""
from base64 import b64encode
import json
from pathlib import Path
from statistics import median
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
docs, out, dist = root / "Docs", root / ".build/comparison", root / "dist"
data = {name: json.loads((out / (name + ".json")).read_text())
        for name in ("grid", "soak", "mobile", "interaction", "external", "rig", "telemetry")}
data["chase"] = json.loads((docs / "Benchmarks.json").read_text())
data["grid"]["medians"] = {}
for name in ("hive", "canvas-lite", "webgl2"):
    stats = {}
    for count in (10, 50, 100):
        rows = [r for r in data["grid"]["runs"] if r["engine"] == name and r["n"] == count]
        assert sorted(r["round"] for r in rows) == [1, 2, 3]
        stats[str(count)] = {k: median(r[k] for r in rows)
                             for k in rows[0] if k not in ("engine", "round", "n")}
    data["grid"]["medians"][name] = stats
    soak = next(r for r in data["soak"]["runs"] if r["engine"] == name)
    assert soak["completed"] and soak["samples"][-1]["cycles"] == 100
    assert sum(r["engine"] == name for r in data["mobile"]["results"]) == 3
    check = next(r for r in data["interaction"]["results"] if r["engine"] == name)
    assert len(check["steps"]) == 18
assert data["rig"]["delivery"]["riveFramesComparedWithFirst"] == 59
assert data["external"]["summary"]["selected"] == 15
assert "rive" in data["telemetry"]
(docs / "Lab.json").write_text(json.dumps(data, indent=2) + "\n")
html = (root / "Scripts/lab.html").read_text()
html = html.replace("{{data}}", json.dumps(data).replace("<", r"\u003c"))
for tag, path in [("pip", root / "Examples/Pip/Pip.png"), ("demo", dist / "Lock.html")]:
    html = html.replace("{{" + tag + "}}", b64encode(path.read_bytes()).decode())
(docs / "Lab.html").write_text(html)
with ZipFile(dist / "Runtime-Lab.zip", "w", compression=ZIP_DEFLATED) as package:
    for path in (docs / "Lab.html", docs / "Lab.json", docs / "Benchmarks.html", dist / "Lock.html",
                 dist / "Mobile-Lab.html", out / "Lock.hivepack", out / "Wind.hivepack"):
        package.write(path, path.name)

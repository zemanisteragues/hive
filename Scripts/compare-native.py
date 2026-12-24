#!/usr/bin/env python3
"""Alternate two optimized RigBenchmark builds and compare their rendered frames."""
import json
from pathlib import Path
from statistics import median
import subprocess
import sys

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".build/speed/native").resolve()
pairs = ("before", "after")
observations = {build: [] for build in pairs}
digests = {}
for run in range(4):
    for build in (pairs if run % 2 == 0 else pairs[::-1]):
        folder = root / build / f"run{run + 1}"
        folder.mkdir(exist_ok=True)
        subprocess.run([root / build / "rig-benchmark", folder, "--native-only"],
                       check=True, stdout=subprocess.DEVNULL)
        report = json.loads((folder / "rig.json").read_text())
        observations[build].append(report["rows"])
        for row in report["rows"]:
            n, digest = row["meshes"], row["renderSHA256"]
            if digests.setdefault(n, digest) != digest:
                raise RuntimeError(f"Rendered pixels changed at {n} flags")
        print(build, run + 1, report["rows"][-1]["medianMs"], flush=True)

summary = []
for i, n in enumerate(digests):
    row = {"meshes": n, "renderSHA256": digests[n]}
    for build in pairs:
        results = [run[i] for run in observations[build]]
        row[build] = {key: median(r[key] for r in results) for key in ("medianMs", "p95Ms")}
        row[build]["maxVertexError"] = max(r["maxVertexError"] for r in results)
        row[build]["over60HzBudget"] = sum(r["over60HzBudget"] for r in results)
    row["speedup"] = row["before"]["medianMs"] / row["after"]["medianMs"]
    summary.append(row)
text = json.dumps(summary, indent=2)
(root / "summary.json").write_text(text + "\n")
print(text)

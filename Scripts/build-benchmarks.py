"""Package the latest local measurements in a portable HTML snapshot and JSON."""
from base64 import b64encode
from collections import Counter
from json import dumps, loads
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
docs = root / "Docs"
report = loads((root / ".build/web-bench/results.json").read_text())
report["fidelity"] = loads((root / ".build/chase-fidelity/metrics.json").read_text())["summary"]
inventory = (docs / "Coverage.md").read_text()
report["coverage"] = Counter(re.findall(r"^\| .*? \| (Working|Partial|Planned) \|", inventory, re.M))
(docs / "Benchmarks.json").write_text(dumps(report, indent=2) + "\n")
template = (root / "Scripts/benchmark-report.html").read_text()
poster = b64encode((root / "Examples/Chase/Chase.png").read_bytes()).decode()
snapshot = template.replace("{{poster}}", poster).replace("{{results}}", dumps(report).replace("<", r"\u003c"))
(docs / "Benchmarks.html").write_text(snapshot)

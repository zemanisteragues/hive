"""Bundle the generated ES modules into a portable demo and a source ZIP."""
from base64 import b64encode
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
out = root / "dist"
out.mkdir(exist_ok=True)
examples = root / "Examples"
page = (examples / "Web/index.html").read_text(encoding="utf-8")
script = (examples / "Web/main.js").read_text(encoding="utf-8")
modules = ("Chase", "Pip", "Kite")
paths = ["Web/index.html", "Web/main.js", "Web/README.md"]
for name in modules:
    path = f"{name}/{name}.js"
    specifier = f'"../{path}"'
    if script.count(specifier) != 1:
        raise ValueError(f"Expected one module import for {path}")
    source = b64encode((examples / path).read_bytes()).decode("ascii")
    script = script.replace(specifier, f'"data:text/javascript;base64,{source}"')
    paths.append(path)

entry = '<script type="module" src="./main.js"></script>'
if page.count(entry) != 1:
    raise ValueError("The playground must have one main.js entry point")
page = page.replace("<head>", '<head><meta name="offline">')
page = page.replace(entry, f'<script type="module">{script}</script>')
with ZipFile(out / "Hive-Web.zip", "w", compression=ZIP_DEFLATED) as archive:
    for path in paths:
        archive.write(examples / path, path)
    archive.writestr("Playground.html", page)
(out / "Playground.html").write_text(page, encoding="utf-8")

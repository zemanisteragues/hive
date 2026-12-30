"""Build the offline Hive playground and a ZIP with editable browser examples."""
import argparse
from base64 import b64encode
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "Examples"


def build(out: Path) -> None:
    page = (EXAMPLES / "Web/index.html").read_text(encoding="utf-8")
    script = (EXAMPLES / "Web/main.js").read_text(encoding="utf-8")
    paths = ["Web/index.html", "Web/main.js", "Web/README.md", "Pip/Grid.html"]
    for name in ("Chase", "Pip", "Kite"):
        path = f"{name}/{name}.js"
        specifier = f'"../{path}"'
        if script.count(specifier) != 1:
            raise ValueError(f"Expected one import of {specifier} in Web/main.js")
        source = b64encode((EXAMPLES / path).read_bytes()).decode("ascii")
        script = script.replace(specifier, f'"data:text/javascript;base64,{source}"')
        paths.append(path)

    entry = '<script type="module" src="./main.js"></script>'
    if page.count(entry) != 1:
        raise ValueError("Expected one main.js entry point in Web/index.html")
    page = page.replace(entry, f'<script type="module">{script}</script>')

    # Finish both files before replacing either copy from the last good build.
    out.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=out) as work:
        html = Path(work) / "Playground.html"
        bundle = Path(work) / "Hive-Web.zip"
        html.write_text(page, encoding="utf-8")
        with ZipFile(bundle, "w", compression=ZIP_DEFLATED) as archive:
            for path in paths:
                archive.write(EXAMPLES / path, path)
            archive.write(html, html.name)
        for file in (html, bundle):
            file.replace(out / file.name)

    print(f"Open {out / html.name} in a browser for offline playback.")
    print(f"Extract {out / bundle.name} and read Web/README.md to edit the source.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "dist",
                        help="Destination for Playground.html and Hive-Web.zip (default: dist)")
    try:
        build(parser.parse_args().output_dir)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Could not build the Hive web starter. {error}\n")

"""Build a single-file Pip Patrol from the real exported character module."""
from argparse import ArgumentParser
from base64 import b64encode
from pathlib import Path

parser = ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="Compare the existing file without writing")
args = parser.parse_args()
examples = Path(__file__).resolve().parents[1] / "Examples"
folder = examples / "PipPatrol"
page = (folder / "index.html").read_text(encoding="utf-8")
game = (folder / "game.js").read_text(encoding="utf-8")
style = (folder / "style.css").read_text(encoding="utf-8")
module = b64encode((examples / "Pip/Pip.js").read_bytes()).decode("ascii")
game = game.replace('"../Pip/Pip.js"', f'"data:text/javascript;base64,{module}"')
page = page.replace('<link rel="stylesheet" href="./style.css">', f"<style>{style}</style>")
page = page.replace('<script type="module" src="./game.js"></script>', f'<script type="module">{game}</script>')
if 'src="./' in page or 'href="./' in page or "../Pip/" in page or module not in page:
    raise ValueError("The offline game still depends on sibling files")
output = folder / "PipPatrol.html"
if args.check:
    if not output.exists() or output.read_bytes() != page.encode("utf-8"):
        raise SystemExit("PipPatrol.html needs a refresh. Run python3 Scripts/build-patrol.py")
else:
    output.write_text(page, encoding="utf-8")
print(output, output.stat().st_size, "bytes")

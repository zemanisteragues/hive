"""Build a single-file Pip Patrol from the real exported character module."""
from base64 import b64encode
from pathlib import Path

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
output.write_text(page, encoding="utf-8")
print(output, output.stat().st_size, "bytes")

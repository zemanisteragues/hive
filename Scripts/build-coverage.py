"""Build the offline feature inventory from the project's Markdown tables."""
from html import escape
from pathlib import Path
import re

docs = Path(__file__).resolve().parents[1] / "Docs"
source = (docs / "Coverage.md").read_text(encoding="utf-8")
sections = source.split("\n## ")


def inline(text):
    text = escape(text)
    text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", text)


def paragraphs(text):
    return "".join(f"<p>{inline(p)}</p>" for p in text.strip().split("\n\n") if p.strip())


def render_section(section, priorities=False):
    name, body = section.strip().split("\n", 1)
    lines = [line for line in body.splitlines() if line.startswith("| ")]
    headings, _, *rows = [[c.strip() for c in line.strip("|").split("|")] for line in lines]
    title = f"<h2>{escape(name)}</h2>"
    head = "".join(f'<th scope="col">{escape(h)}</th>' for h in headings)
    items = []
    for row in rows:
        if len(row) != len(headings):
            raise ValueError(row)
        status = "" if priorities else row[1]
        if status and status not in {"Working", "Planned", "Partial"}:
            raise ValueError(status)
        cells = []
        for index, cell in enumerate(row):
            content = inline(cell)
            if status and index == 1:
                content = f'<span class="{status}">{content}</span>'
            cells.append(f'<td data-label="{escape(headings[index])}">{content}</td>')
        items.append(f'<tr data-status="{status}">{"".join(cells)}</tr>')
    mode = "priorities" if priorities else "features"
    return (f'<section class="{mode}">{title}<table><thead><tr>{head}</tr></thead>'
            f'<tbody>{"".join(items)}</tbody></table></section>')


title, about = sections[0].split("\n", 1)
intro, examples = about.strip().rsplit("\n\n", 1)
priorities, legend = sections[1].strip().rsplit("\n\n", 1)
verification, steps = sections[-1].strip().split("\n", 1)
evidence, checklist, closing = steps.strip().split("\n\n")
checks = "".join(f"<li>{inline(line[3:])}</li>" for line in checklist.splitlines())
html = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Hive 0.3 · Rive feature inventory</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f8f8fb;color:#272636;font:15px/1.55 -apple-system,BlinkMacSystemFont,system-ui,sans-serif}
main{max-width:1200px;margin:auto;padding:32px 5vw 80px}
a{color:#5631a0;text-decoration:underline;text-underline-offset:3px;text-decoration-color:#cfc4ec}
a:hover,a:focus{text-decoration-color:currentColor}
header{display:flex;gap:38px;align-items:center;padding:34px 38px;color:#f5f5ff;background:#20202b;border-radius:22px}
header a{color:#d4c3ff}header p{margin:9px 0 0;color:#dddded;max-width:78ch}
header img{width:198px;display:block;border-radius:14px}
h1{margin:0 0 12px;font-size:clamp(28px,3.4vw,44px);letter-spacing:-.045em;line-height:1.1}h2{font-size:23px;line-height:1.2;letter-spacing:-.025em;margin:31px 0 14px}
section{margin:0 0 26px}table{width:100%;border-spacing:0;table-layout:fixed;background:white;border:1px solid #e3e2eb;border-radius:12px;overflow:hidden}
th,td{text-align:left;vertical-align:top;padding:13px 16px;overflow-wrap:anywhere}td{border-top:1px solid #eeedf4}
th{background:#eeecf7;color:#58516c;font-size:12px;letter-spacing:.04em;text-transform:uppercase}
td:first-child{font-weight:550}th:first-child{width:22%}.features th:nth-child(2){width:116px}
tr:hover td{background:#faf9fe}td span{display:inline-block;font-size:12px;font-weight:650;border-radius:5px;padding:3px 9px}
.Partial{color:#7f4703;background:#fff0d4}.Working{color:#145c48;background:#dcf4eb}.Planned{color:#525065;background:#efedf5}
nav{display:flex;align-items:center;gap:12px;position:sticky;top:0;padding:15px 0;background:#f8f8fb;border-bottom:1px solid #dddbe6;z-index:1}
nav input,select{font:inherit;color:inherit;border:1px solid #d7d4e2;background:white;border-radius:8px;padding:10px 14px}input{flex:1;min-width:0}output{color:#58546a;white-space:nowrap;font-variant-numeric:tabular-nums}
code{font-size:.9em;background:#eeedf2;padding:2px 4px;border-radius:4px;overflow-wrap:anywhere}li{margin-bottom:9px}
@media(max-width:770px){main{padding:15px}header{padding:25px}header img{display:none}
nav{flex-wrap:wrap;gap:6px}output{display:block;width:100%}table,tbody,td,tr{display:block}thead{display:none}
tr[hidden]{display:none}tr{padding:12px;border-bottom:1px solid #dcdbe7}td{border:0;padding:4px}
td[data-label="Remaining work"]:before,td[data-label="Next parity check"]:before{content:attr(data-label);font-weight:650;display:block;color:#6e6487;font-size:12px}}
@media print{main{max-width:none;padding:0}body{font-size:10pt;background:white}header,header p,header a{background:white;color:black;padding:0}header img{width:100px}h2{break-after:avoid}tr{break-inside:avoid}nav{display:none}section[hidden]{display:block}tr[hidden]{display:table-row}}
</style></head><body><main>
"""
html += f'<header><div><h1>{escape(title[2:])}</h1>{paragraphs(intro)}</div>'
html += '<a href="../Examples/Kite/Kite.gif"><img src="../Examples/Kite/Kite.png" alt="Watch Breezy the Kite"></a></header>'
html += paragraphs(examples) + render_section(priorities, priorities=True) + paragraphs(legend)
html += """<nav aria-label="Feature filters">
<input id="query" type="search" placeholder="Search workflows, capabilities or gaps" aria-label="Search workflows">
<select id="status" aria-label="Status"><option value="">All statuses</option><option>Working</option>
<option>Partial</option><option>Planned</option></select><output id="count" aria-live="polite"></output></nav>"""
html += "".join(render_section(section) for section in sections[2:-1])
html += f"<h2>{escape(verification)}</h2>{paragraphs(evidence)}<ol>{checks}</ol>{paragraphs(closing)}"
html += r"""</main><script>
const groups = [...document.querySelectorAll('.features')];
const query = document.querySelector('#query'), statusBox = document.querySelector('#status');
function filter() {
    const terms = query.value.trim().toLowerCase().split(/\s+/);
    let total = 0, shown = 0;
    for (const section of groups) {
        const heading = section.querySelector('h2').textContent;
        let matches = 0;
        for (const row of section.querySelectorAll('tbody tr')) {
            const words = (heading + ' ' + [...row.cells].map(c => c.textContent).join(' ')).toLowerCase();
            row.hidden = (statusBox.value && row.dataset.status !== statusBox.value) || !terms.every(t => words.includes(t));
            if (!row.hidden) matches++;
            total++;
        }
        section.hidden = matches === 0;
        shown += matches;
    }
    document.querySelector('#count').textContent = shown + ' of ' + total + ' workflows';
}
query.addEventListener('input', filter);
statusBox.addEventListener('change', filter);
filter();
</script></body></html>
"""
(docs / "Parity.html").write_text(html, encoding="utf-8")

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
"""Builds self-contained help pages from Markdown: docs/help.html from README.md, and
docs/howto.html from docs/HOWTO.md, the step-by-step Windows deployment guide.

Usage: python3 scripts/generate-help.py [SOURCE OUTPUT]   (without arguments, builds both pages)

Only Python's standard library is used, and the page loads nothing from the network: its style
is inline and it uses the system's fonts. The Markdown converter covers what README.md uses:
headings, paragraphs, bullet and numbered lists (nested by indentation), tables, fenced code
blocks, inline code, bold, links and bare URLs. Change the Markdown, then run this script
again; never edit the HTML by hand.
"""
import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES = [(ROOT / "README.md", ROOT / "docs" / "help.html"),
         (ROOT / "docs" / "HOWTO.md", ROOT / "docs" / "howto.html")]

# Headings of these levels go into the table of contents.
TOC_LEVELS = (2, 3)


# --- Inline text -------------------------------------------------------------------------------

def inline(text):
    """Converts one line or paragraph of Markdown inline syntax to HTML."""
    # Code spans first, kept aside so that nothing inside them is converted.
    spans = []

    def keep_code(match):
        spans.append(f"<code>{html.escape(match.group(1))}</code>")
        return f"\x00{len(spans) - 1}\x00"

    text = re.sub(r"`([^`]+)`", keep_code, text)
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    links = []

    def keep_link(match):
        label, url = match.group(1), match.group(2)
        links.append(f'<a href="{html.escape(url)}">{label}</a>')
        return f"\x01{len(links) - 1}\x01"

    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", keep_link, text)
    # Bare URLs, without a trailing full stop, comma or closing bracket.
    text = re.sub(r"(https?://[^\s<]+[^\s<.,;:)])", r'<a href="\1">\1</a>', text)
    text = re.sub(r"\x01(\d+)\x01", lambda m: links[int(m.group(1))], text)
    return re.sub(r"\x00(\d+)\x00", lambda m: spans[int(m.group(1))], text)


def slug(text, used):
    """Returns a unique id for a heading, from its text."""
    base = re.sub(r"[^a-z0-9]+", "-", re.sub(r"`|\*\*", "", text).lower()).strip("-") or "section"
    candidate, n = base, 2
    while candidate in used:
        candidate, n = f"{base}-{n}", n + 1
    used.add(candidate)
    return candidate


def split_row(line):
    """Splits a table row into cells, ignoring | inside code spans."""
    cells, cell, in_code = [], "", False
    for ch in line.strip().strip("|"):
        if ch == "`":
            in_code = not in_code
        if ch == "|" and not in_code:
            cells.append(cell.strip())
            cell = ""
        else:
            cell += ch
    cells.append(cell.strip())
    return cells


# --- Blocks --------------------------------------------------------------------------------------

LIST_ITEM = re.compile(r"^( *)(-|\d+\.) +(.*)$")


def render_list(lines):
    """Renders list lines as nested <ul> or <ol> elements: an item indented deeper than the one
    before it starts a list inside that item; other indented lines continue the item's text."""
    root = {"indent": -1, "items": []}
    stack = [root]  # lists being filled, innermost last
    last_item = None
    for line in lines:
        m = LIST_ITEM.match(line)
        if not m:
            last_item["text"] += " " + line.strip()
            continue
        indent, marker, text = len(m.group(1)), m.group(2), m.group(3)
        while len(stack) > 1 and indent < stack[-1]["indent"]:
            stack.pop()
        if indent > stack[-1]["indent"]:
            new_list = {"indent": indent, "tag": "ul" if marker == "-" else "ol", "items": []}
            if stack[-1] is root:
                root["items"].append(new_list)
            else:
                last_item["children"].append(new_list)
            stack.append(new_list)
        last_item = {"text": text, "children": []}
        stack[-1]["items"].append(last_item)

    def render(node):
        items = "".join(f"<li>{inline(item['text'])}{''.join(render(child) for child in item['children'])}</li>"
                        for item in node["items"])
        return f"<{node['tag']}>{items}</{node['tag']}>"

    return "\n".join(render(lst) for lst in root["items"])


def convert(markdown):
    """Returns (title, body HTML, table of contents entries) for a Markdown document."""
    lines = markdown.splitlines()
    body, toc, used_ids = [], [], set()
    title = "Help"
    i = 0
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        fence = re.match(r"^```(\w*)", line)
        if fence:
            code = []
            i += 1
            while i < len(lines) and not lines[i].startswith("```"):
                code.append(lines[i])
                i += 1
            i += 1
            lang = fence.group(1)
            label = f' data-lang="{lang}"' if lang and lang != "text" else ""
            body.append(f"<pre{label}><code>{html.escape(chr(10).join(code))}</code></pre>")
            continue
        heading = re.match(r"^(#{1,6}) +(.*)$", line)
        if heading:
            level, text = len(heading.group(1)), heading.group(2).strip()
            if level == 1:
                title = text
                i += 1
                continue
            anchor = slug(text, used_ids)
            body.append(f'<h{level} id="{anchor}"><a class="anchor" href="#{anchor}">{inline(text)}</a></h{level}>')
            if level in TOC_LEVELS:
                toc.append((level, anchor, inline(text)))
            i += 1
            continue
        if line.lstrip().startswith("|"):
            rows = []
            while i < len(lines) and lines[i].lstrip().startswith("|"):
                rows.append(lines[i])
                i += 1
            header, data = split_row(rows[0]), [split_row(r) for r in rows[2:]]
            parts = ["<div class=\"table\"><table>", "<thead><tr>"]
            parts += [f"<th>{inline(c)}</th>" for c in header]
            parts.append("</tr></thead><tbody>")
            for row in data:
                parts.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in row) + "</tr>")
            parts.append("</tbody></table></div>")
            body.append("".join(parts))
            continue
        if LIST_ITEM.match(line):
            items = []
            while i < len(lines) and lines[i].strip() and (LIST_ITEM.match(lines[i]) or lines[i].startswith(" ")):
                items.append(lines[i])
                i += 1
            body.append(render_list(items))
            continue
        paragraph = []
        while (i < len(lines) and lines[i].strip() and not lines[i].startswith(("```", "#", "|"))
               and not LIST_ITEM.match(lines[i])):
            paragraph.append(lines[i].strip())
            i += 1
        body.append(f"<p>{inline(' '.join(paragraph))}</p>")
    return title, "\n".join(body), toc


# --- Page ------------------------------------------------------------------------------------------

STYLE = """
:root {
  --bg: #ffffff; --fg: #1f2328; --muted: #59636e; --line: #d1d9e0; --soft: #f6f8fa;
  --accent: #0b5cad; --code-bg: #f3f4f6; --nav-bg: #f8fafc;
  color-scheme: light dark;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #0f1419; --fg: #e6e8eb; --muted: #9aa4af; --line: #2d353e; --soft: #161c23;
    --accent: #6cb6ff; --code-bg: #1b222b; --nav-bg: #121820;
  }
}
* { box-sizing: border-box; }
html { scroll-padding-top: 1rem; }
body {
  margin: 0; background: var(--bg); color: var(--fg);
  font: 16px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
}
.layout { display: grid; grid-template-columns: 17rem minmax(0, 1fr); min-height: 100vh; }
nav {
  position: sticky; top: 0; height: 100vh; overflow-y: auto; padding: 1.5rem 1rem;
  background: var(--nav-bg); border-right: 1px solid var(--line); font-size: 0.9rem;
}
nav .project { font-weight: 650; font-size: 1rem; margin: 0 0 1rem; }
nav ol { list-style: none; margin: 0; padding: 0; }
nav li { margin: 0.1rem 0; }
nav li.level-3 { padding-left: 1rem; font-size: 0.85rem; }
nav a { color: var(--muted); text-decoration: none; display: block; padding: 0.15rem 0.4rem; border-radius: 4px; }
nav a:hover { color: var(--fg); background: var(--soft); }
main { padding: 2.5rem 3rem 4rem; max-width: 62rem; }
header h1 { margin: 0 0 0.25rem; font-size: 2rem; line-height: 1.2; }
header p { margin: 0 0 2rem; color: var(--muted); }
h2 { margin: 2.75rem 0 1rem; padding-bottom: 0.35rem; border-bottom: 1px solid var(--line); font-size: 1.5rem; }
h3 { margin: 2rem 0 0.75rem; font-size: 1.2rem; }
h4 { margin: 1.5rem 0 0.5rem; font-size: 1rem; }
h2 a.anchor, h3 a.anchor, h4 a.anchor { color: inherit; text-decoration: none; }
a { color: var(--accent); }
p, ul, ol { margin: 0 0 1rem; }
ul, ol { padding-left: 1.5rem; }
li { margin: 0.25rem 0; }
li > ul, li > ol { margin: 0.25rem 0 0; }
code {
  font: 0.875em/1.5 ui-monospace, "Cascadia Mono", Consolas, "SF Mono", Menlo, monospace;
  background: var(--code-bg); padding: 0.1em 0.35em; border-radius: 4px; overflow-wrap: anywhere;
}
pre {
  position: relative; margin: 0 0 1.25rem; padding: 0.9rem 1rem; overflow-x: auto;
  background: var(--code-bg); border: 1px solid var(--line); border-radius: 6px;
}
pre code { padding: 0; background: none; white-space: pre; overflow-wrap: normal; }
pre[data-lang] { padding-top: 1.5rem; }
pre[data-lang]::before {
  content: attr(data-lang); position: absolute; top: 0.3rem; right: 0.6rem;
  font-size: 0.7rem; color: var(--muted); text-transform: uppercase; letter-spacing: 0.05em;
}
.table { overflow-x: auto; margin: 0 0 1.25rem; }
table { border-collapse: collapse; width: 100%; font-size: 0.925rem; }
th, td { text-align: left; vertical-align: top; padding: 0.45rem 0.75rem; border: 1px solid var(--line); }
th { background: var(--soft); font-weight: 600; }
tbody tr:nth-child(even) td { background: color-mix(in srgb, var(--soft) 50%, transparent); }
td code { white-space: nowrap; }
footer { margin-top: 3rem; padding-top: 1rem; border-top: 1px solid var(--line); color: var(--muted); font-size: 0.85rem; }
@media (max-width: 52rem) {
  .layout { display: block; }
  nav { position: static; height: auto; border-right: 0; border-bottom: 1px solid var(--line); }
  main { padding: 1.5rem 1.25rem 3rem; }
}
@media print {
  .layout { display: block; }
  nav { display: none; }
  main { max-width: none; padding: 0; }
  pre, table { break-inside: avoid; }
  a { color: inherit; }
}
"""


def page(title, body, toc, source_name):
    entries = "\n".join(f'<li class="level-{level}"><a href="#{anchor}">{text}</a></li>'
                        for level, anchor, text in toc)
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="generator" content="scripts/generate-help.py">
<title>{html.escape(title)} - help</title>
<style>{STYLE}</style>
</head>
<body>
<div class="layout">
<nav aria-label="Contents">
<p class="project">{html.escape(title)}</p>
<ol>
{entries}
</ol>
</nav>
<main>
<header>
<h1>{html.escape(title)}</h1>
<p>Help, generated from {html.escape(source_name)}</p>
</header>
{body}
<footer>Generated from {html.escape(source_name)} by scripts/generate-help.py: edit {html.escape(source_name)}, not this page.</footer>
</main>
</div>
</body>
</html>
"""


def build(source, output):
    title, body, toc = convert(source.read_text(encoding="utf-8"))
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(page(title, body, toc, source.name), encoding="utf-8")
    print(f"{output} written: {len(toc)} sections")


def main():
    pages = [(Path(sys.argv[1]), Path(sys.argv[2]))] if len(sys.argv) > 2 else PAGES
    for source, output in pages:
        build(source, output)


if __name__ == "__main__":
    main()

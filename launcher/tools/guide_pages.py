"""Zenith's documentation pages (docs/systems/*.html) in the form the launcher's Guide shows.

  python launcher/tools/guide_pages.py            write app/data/guide/ again
  python launcher/tools/guide_pages.py --check    only say whether it is what the pages give; exit code 1 when not

A page is written once, as HTML, and read here into blocks: headings, text, lists, tables, keys, figures. What the launcher
can't show stops with the page and the line, so nothing is lost without a word. These marks are for the launcher, and a
browser shows a page the same with and without them:

  data-web                    on an element: only for a browser (a slider, a drawing made by a script). The launcher leaves it out.
  <template data-launcher>    what the launcher shows at that place; a browser shows nothing of it. Most demos have a still
                              picture and a sentence in one. <figure data-demo="name"> in it is one of ui/guide_demos.gd.
  data-until="0.3.4"          on a <span>, <p>, <li> or <tr>: true only before that version. The launcher leaves it out from then on.
  data-go="packs"             on a <span>: a link to that page of the launcher (main.gd PAGES).
  data-anchor="trouble"       on a link: the heading on that page the launcher goes to.

Put a <template> between its neighbours, not last in a list: the last one there has a distance of its own.
One page more is made here, "problems": what the pages say under "If something looks wrong", all of it in one place.

A setting's name in a table under "Setting" leads to it on the launcher's Settings page, when that has it.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import posixpath
import re
import sys
from html.parser import HTMLParser

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
PAGES = LAUNCHER.parent / "docs" / "systems"
DATA = LAUNCHER / "app" / "data"
OUT = DATA / "guide"
SCHEMA = 1

VOID = {"meta", "br", "hr", "img", "input", "link", "rect", "path", "circle", "line", "polygon", "polyline", "ellipse"}
STYLES = {"strong": "b", "b": "b", "em": "i", "i": "i", "code": "c", "kbd": "k"}
SHAPES = {"g", "rect", "path", "circle", "line", "polygon", "polyline", "ellipse"}
PAINT = ("fill", "stroke", "stroke-width", "stroke-dasharray", "stroke-linecap", "stroke-linejoin", "opacity", "fill-opacity", "stroke-opacity")
LETTERS = ("fill", "font-size", "font-weight", "text-anchor")
KEPT = ("x", "y", "width", "height", "rx", "ry", "d", "cx", "cy", "r", "x1", "y1", "x2", "y2", "points", "transform")


class Bad(Exception):
    pass


class Node:
    def __init__(self, tag: str, attrs: dict[str, str], line: int, up: "Node | None"):
        self.tag, self.attrs, self.line, self.up = tag, attrs, line, up
        self.inside: list[Node | str] = []

    @property
    def classes(self) -> list[str]:
        return self.attrs.get("class", "").split()

    def nodes(self) -> list["Node"]:
        return [n for n in self.inside if isinstance(n, Node)]

    def find(self, tag: str) -> "Node | None":
        for n in self.nodes():
            if n.tag == tag:
                return n
            deeper = n.find(tag)
            if deeper:
                return deeper
        return None

    def text(self) -> str:
        return "".join(n if isinstance(n, str) else n.text() for n in self.inside)


class Tree(HTMLParser):
    def __init__(self, html: str):
        super().__init__(convert_charrefs=True)
        self.top = Node("", {}, 0, None)
        self.at = self.top
        self.feed(html)
        self.close()
        if self.at is not self.top:
            raise Bad(f"line {self.at.line}: <{self.at.tag}> is never closed")

    def handle_starttag(self, tag, attrs):
        n = Node(tag, {k: v or "" for k, v in attrs}, self.getpos()[0], self.at)
        self.at.inside.append(n)
        if tag not in VOID:
            self.at = n

    def handle_startendtag(self, tag, attrs):
        self.at.inside.append(Node(tag, {k: v or "" for k, v in attrs}, self.getpos()[0], self.at))

    def handle_endtag(self, tag):
        if tag in VOID:
            return
        if self.at.tag != tag:
            raise Bad(f"line {self.getpos()[0]}: </{tag}> closes <{self.at.tag}> of line {self.at.line}")
        self.at = self.at.up

    def handle_data(self, data):
        self.at.inside.append(data)


# --- the look of a figure ------------------------------------------------------------------------------------------

def css_rules(css: str) -> list[tuple[tuple, int, list[tuple], dict[str, str]]]:
    """(weight, order, [(tag, id, classes), ...] from the outside in, properties). What only a pointer or a small window
    changes isn't in it."""
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    css = re.sub(r"@media[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}", "", css)
    out = []
    for i, (names, body) in enumerate(re.findall(r"([^{}]+)\{([^{}]*)\}", css)):
        props = {k.strip(): v.strip() for k, _, v in (p.partition(":") for p in body.split(";")) if v}
        for name in names.split(","):
            if re.search(r"[:\[>+~*]", name):
                continue
            path = [(re.match(r"[a-z0-9]*", part).group(0), "".join(re.findall(r"#([\w-]+)", part)), set(re.findall(r"\.([\w-]+)", part)))
                    for part in name.split()]
            weight = (sum(bool(p[1]) for p in path), sum(len(p[2]) for p in path), sum(bool(p[0]) for p in path))
            out.append((weight, i, path, props))
    return sorted(out, key=lambda r: r[:2])


def matches(n: Node, one: tuple) -> bool:
    return (not one[0] or one[0] == n.tag) and (not one[1] or one[1] == n.attrs.get("id")) and one[2] <= set(n.classes)


def styled(n: Node, rules: list) -> dict[str, str]:
    """An element's own paint: its attributes, and what the page's style says over them."""
    own = {k: n.attrs[k] for k in {*PAINT, *LETTERS} if k in n.attrs}
    for _weight, _order, path, props in rules:
        if not matches(n, path[-1]):
            continue
        up, left = n.up, list(path[:-1])
        while up is not None and left:
            if matches(up, left[-1]):
                left.pop()
            up = up.up
        if not left:
            own.update({k: v for k, v in props.items() if k in PAINT or k in LETTERS})
    return own


def number(text: str) -> float | int:
    v = float(text.removesuffix("px"))
    return int(v) if v == int(v) else round(v, 2)


def paint(value: str, line: int) -> str:
    """A colour as the name of one of the launcher's (ui/guide_figure.gd): "$accent"."""
    m = re.fullmatch(r"var\(--([a-z0-9]+)\)", value)
    if m:
        return "$" + m.group(1)
    if value == "none" or re.fullmatch(r"#[0-9a-f]{6}", value):
        return value
    m = re.fullmatch(r"rgb\((\d+),(\d+),(\d+)\)", value)
    if m:
        return "#%02x%02x%02x" % tuple(map(int, m.groups()))
    raise Bad(f"line {line}: a figure's colours are the page's own, var(--accent) and so on, or #rrggbb for one that means something, not {value}")


def figure(svg: Node, rules: list) -> dict:
    box = [number(v) for v in svg.attrs["viewbox"].split()]
    words: list[list] = []

    def inherited(n: Node | None, key: str, other: str) -> str:
        while n is not None and n is not svg.up:
            own = styled(n, rules)
            if key in own:
                return own[key]
            n = n.up
        return other

    def draw(n: Node) -> str:
        if n.tag == "text":
            size = number(inherited(n, "font-size", "14"))
            words.append([number(n.attrs["x"]), number(n.attrs["y"]), {"start": 0, "middle": 1, "end": 2}[inherited(n, "text-anchor", "start")],
                          size, int(inherited(n, "font-weight", "400") in ("600", "700", "bold")), paint(inherited(n, "fill", "var(--fg)"), n.line),
                          re.sub(r"\s+", " ", n.text()).strip()])
            return ""
        if n.tag not in SHAPES:
            raise Bad(f"line {n.line}: <{n.tag}> in a figure isn't drawn by the launcher")
        own = styled(n, rules)
        attrs = {k: n.attrs[k] for k in KEPT if k in n.attrs}
        for k in PAINT:
            if k in own:
                attrs[k] = paint(own[k], n.line) if k in ("fill", "stroke") else own[k]
        inner = "".join(draw(c) for c in n.nodes())
        if n.tag == "g" and not inner:
            return ""
        said = "".join(f' {k}="{v}"' for k, v in attrs.items())
        return f"<{n.tag}{said}>{inner}</{n.tag}>" if inner else f"<{n.tag}{said}/>"

    shapes = "".join(draw(c) for c in svg.nodes())
    if box[:2] != [0, 0]:
        raise Bad(f"line {svg.line}: a figure's viewBox begins at 0 0")
    return {"w": box[2], "h": box[3], "svg": shapes, "words": words, "alt": svg.attrs.get("aria-label", "")}


# --- the page ------------------------------------------------------------------------------------------------------

class Page:
    def __init__(self, path: pathlib.Path, settings: dict[str, str]):
        self.name, self.settings = path.stem, settings
        html = path.read_text(encoding="utf-8-sig").replace("\r\n", "\n")
        try:
            tree = Tree(re.sub(r"<!doctype[^>]*>|<!--.*?-->", lambda m: "\n" * m.group(0).count("\n"), html, flags=re.S | re.I))
            self.rules = css_rules(tree.top.find("style").text())
            main = tree.top.find("main")
            meta = next(n for n in tree.top.find("head").nodes() if n.attrs.get("name") == "zenith-doc")
            self.about = re.search(r"summary=(.*)", meta.attrs["content"]).group(1)
            self.title = " ".join(main.find("h1").text().split())
            self.lead: list = []
            self.version = ""
            self.anchors: set[str] = set()
            self.links: list[tuple[int, str]] = []
            self.blocks = self.read(main)
        except (Bad, KeyError, AttributeError, StopIteration, ValueError) as why:
            raise Bad(f"{path.name}: {why if isinstance(why, Bad) else repr(why)}") from why
        if not self.version:
            raise Bad(f'{path.name}: no <p class="ver">Describes Zenith x.y.z')

    def data(self) -> dict:
        return {"schema": SCHEMA, "id": self.name, "title": self.title, "about": self.about, "for": self.version, "lead": self.lead, "blocks": self.blocks}

    def runs(self, n: Node, style="", link="", when="") -> list:
        """The text of an element as [words, style, link, when]; style as in ui/markdown_text.gd, "k" a key, "n" a version."""
        out: list = []
        for c in n.inside:
            if isinstance(c, str):
                out.append([re.sub(r"\s+", " ", c), style, link, when])
            elif "data-web" in c.attrs:
                continue
            elif c.tag == "br":
                out.append(["\n", style, link, when])
            elif c.tag == "template" and "data-launcher" in c.attrs:
                out += self.runs(c, style, link, when)
            elif c.tag in STYLES:
                s = STYLES[c.tag]
                out += [[" ".join(c.text().split()), "k", "", when]] if s == "k" else self.runs(c, style if s in style else style + s, link, when)
            elif c.tag == "a":
                out += self.runs(c, style, self.to(c), when)
            elif c.tag == "span" and "soon" in c.classes:
                m = re.fullmatch(r"Coming in (\d+\.\d+\.\d+)", c.text().strip())
                if not m:
                    raise Bad(f'line {c.line}: "{c.text()}" isn\'t "Coming in x.y.z"')
                out.append([m.group(1), "n", "", when])
            elif c.tag == "span" and "data-until" in c.attrs:
                out += self.runs(c, style, link, c.attrs["data-until"])
            elif c.tag == "span" and "data-go" in c.attrs:
                out += self.runs(c, style, "app:" + c.attrs["data-go"], when)
            elif c.tag == "span" and (not c.classes or c.classes == ["tag"]):
                out += self.runs(c, style, link, when)
            else:
                raise Bad(f"line {c.line}: <{c.tag}{' class=' + c.attrs['class'] if c.classes else ''}> in a text isn't known to the launcher")
        return out

    def line(self, n: Node) -> list:
        """runs() with the space at both ends gone, each as short as it can be: "words" alone when they are plain."""
        fixed = ("k", "n")
        joined: list = []
        for r in self.runs(n):
            if joined and joined[-1][1:] == r[1:] and r[1] not in fixed:
                joined[-1][0] += r[0]
            else:
                joined.append(r)
        for r in joined:
            r[0] = re.sub(r" *\n *", "\n", r[0])
        out: list = []
        for r in joined:
            if r[1] not in fixed and (not out or (out[-1][1] not in fixed and out[-1][0].endswith((" ", "\n")))):
                r[0] = r[0].lstrip(" ")
            if r[0]:
                out.append(r)
        if out and out[-1][1] not in fixed:
            out[-1][0] = out[-1][0].rstrip()
            if not out[-1][0]:
                out.pop()
        for r in out:
            while r[-1] == "":
                r.pop()
        return [r[0] if len(r) == 1 else r for r in out]

    def to(self, a: Node) -> str:
        link = a.attrs.get("href", "")
        if "data-anchor" in a.attrs:
            link += "#" + a.attrs["data-anchor"]
        if not link.startswith("https://"):
            self.links.append((a.line, link))
        return link

    def anchor(self, n: Node, text: str) -> str:
        name = n.attrs.get("id") or re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
        while name in self.anchors:
            name += "-"
        self.anchors.add(name)
        return name

    def read(self, of: Node) -> list[dict]:
        out: list[dict] = []
        for n in of.inside:
            if isinstance(n, str):
                if n.strip():
                    raise Bad(f'line {of.line}: words outside a paragraph: "{n.strip()[:60]}"')
            elif "data-web" not in n.attrs:
                made = self.block(n)
                if "data-until" in n.attrs:
                    for b in made:
                        b["until"] = n.attrs["data-until"]
                out += made
        return out

    def block(self, n: Node) -> list[dict]:
        kind = n.tag + "".join("." + c for c in n.classes if c != "wide")
        if kind in ("template", "section"):
            return self.read(n)
        if kind == "h1":
            return []
        if kind == "p.lead":
            self.lead = self.line(n)
            return []
        if kind == "p.ver":
            self.version = re.match(r"Describes Zenith (\d+\.\d+\.\d+)", n.text().strip()).group(1)
            return []
        if kind in ("h2", "h3"):
            return [{"t": "h", "level": int(n.tag[1]), "text": self.line(n), "anchor": self.anchor(n, n.text())}]
        if kind == "p":
            text = self.line(n)
            return [{"t": "p", "text": text}] if text else []
        if kind in ("ul", "ol"):
            return self.items(n)
        if kind == "ul.cards":
            lis = [c for li in n.nodes() if "data-web" not in li.attrs for c in (li.nodes() if li.tag == "template" else [li])]
            links = [li.find("a") for li in lis]
            return [{"t": "cards", "cards": [{"title": a.find("b").text(), "about": a.find("span").text(), "to": self.to(a)} for a in links]}]
        if kind == "p.next":
            return [{"t": "next", "to": [[" ".join(a.text().split()), self.to(a)] for a in n.nodes() if a.tag == "a"]}]
        if kind == "div.short":
            inside = self.read(n)
            return [{"t": "box", "title": inside.pop(0)["text"], "blocks": inside}]
        if kind == "div.callout":
            return [{"t": "note", "text": self.line(n)}]
        if kind == "div.tablewrap":
            return self.read(n)
        if kind == "table":
            return self.table(n)
        if kind in ("figure.fig", "div.fig"):
            return self.fig(n)
        if kind == "details.tech":
            summary = n.nodes()[0]
            about = summary.find("span")
            title = " ".join("".join(c for c in summary.inside if isinstance(c, str)).split())
            anchor = self.anchor(n, title)
            rest = Node(n.tag, n.attrs, n.line, n.up)
            rest.inside = n.inside[n.inside.index(summary) + 1:]
            return [{"t": "fold", "title": title, "about": " ".join(about.text().split()) if about else "", "anchor": anchor, "blocks": self.read(rest)}]
        if kind == "dl":
            return [{"t": "table", "rows": [[[[" ".join(d.find("dt").text().split()), "b"]], self.line(d.find("dd"))] for d in n.nodes()]}]
        raise Bad(f"line {n.line}: <{n.tag}> \"{n.attrs.get('class', '')}\" isn't known to the launcher. If only a browser can show it, give it data-web")

    def items(self, n: Node) -> list[dict]:
        out = []
        for li in n.nodes():
            if "data-web" in li.attrs:
                continue
            if li.tag == "template":
                out += self.items(li)
            elif li.tag != "li":
                raise Bad(f"line {li.line}: <{li.tag}> in a list")
            else:
                out.append({"t": "li", "text": self.line(li), "bullet": "•", **({"until": li.attrs["data-until"]} if "data-until" in li.attrs else {})})
        if n.tag == "ol":
            for i, item in enumerate(out):
                item["bullet"] = f"{i + 1}."
        return out

    def table(self, t: Node) -> list[dict]:
        trs = [r for part in t.nodes() for r in (part.nodes() if part.tag in ("thead", "tbody") else [part])]
        head = bool(trs) and all(c.tag == "th" for c in trs[0].nodes())
        rows = [[self.line(c) for c in tr.nodes()] for tr in trs]
        if len({len(r) for r in rows}) != 1:
            raise Bad(f"line {t.line}: the rows of this table have {sorted({len(r) for r in rows})} cells")
        if head and rows[0][0] == ["Setting"]:
            for r in rows[1:]:
                for i, run in enumerate(r[0]):
                    if isinstance(run, list) and run[1:] == ["b"] and run[0].lower() in self.settings:
                        r[0][i] = [run[0], "b", "app:settings/" + self.settings[run[0].lower()]]
        until = {str(i): tr.attrs["data-until"] for i, tr in enumerate(trs) if "data-until" in tr.attrs}
        return [{"t": "table", "rows": rows, **({"head": 1} if head else {}), **({"until_rows": until} if until else {})}]

    def fig(self, n: Node) -> list[dict]:
        svg, caption = n.find("svg"), n.find("figcaption")
        rest = [c for c in n.nodes() if c.tag not in ("svg", "figcaption") and "data-web" not in c.attrs]
        if svg is None and caption is None:
            return self.read(n)
        if svg is None or rest:
            what = rest[0] if rest else n
            raise Bad(f"line {what.line}: a figure is one <svg> and a <figcaption>. Give <{what.tag}> data-web, and write a <template data-launcher> for the launcher")
        out = {"t": "fig", **figure(svg, self.rules)}
        if caption is not None:
            out["caption"] = self.line(caption)
        if "data-demo" in n.attrs:
            out["demo"] = n.attrs["data-demo"]
        return [out]


# --- all of them ---------------------------------------------------------------------------------------------------

PROBLEMS = "problems"
WRONG = re.compile(r"If something (looks|goes) wrong")


def problems(guide: list[dict], made: dict[str, Page]) -> dict:
    """Every page's own list of what can be wrong, in the Guide's order; not the developers'. What several pages answer in
    the same way is there once."""
    bold = lambda cell: tuple(r[0] for r in cell if not isinstance(r, str) and "b" in r[1])
    told: set = set()
    blocks: list[dict] = [{"t": "p", "text": ["Something about the launcher itself is on the page ", ["The launcher", "", "../../launcher/docs/USER-GUIDE.md#when-something-doesnt-work"], "."]}]
    for d in guide:
        page = made.get(d.get("page", ""))
        at = next((i for i, b in enumerate(page.blocks) if b["t"] == "h" and WRONG.fullmatch(plain(b["text"]))), None) if page else None
        if at is None:
            continue
        blocks.append({"t": "h", "level": 2, "text": [page.title], "anchor": page.name})
        for b in page.blocks[at + 1:]:
            if b["t"] in ("h", "fold", "next"):
                break
            if b["t"] == "table":
                rows, until = [], {}
                for i, row in enumerate(b["rows"][1:], 1):
                    if (key := (plain(row[0]), bold(row[1]))) in told:
                        continue
                    told.add(key)
                    if str(i) in b.get("until_rows", {}):
                        until[str(len(rows))] = b["until_rows"][str(i)]
                    rows.append(row)
                blocks.append({"t": "table", "rows": rows, **({"until_rows": until} if until else {})})
        blocks.append({"t": "p", "text": [["More about this", "", page.name + ".html"]]})
    return {"schema": SCHEMA, "id": PROBLEMS, "title": "What you see, and what to do", "about": "Every problem these pages know, in one list",
            "for": max((p.version for p in made.values()), key=lambda v: [int(n) for n in v.split(".")]),
            "lead": ["Find what you see on the left. If nothing here helps, use the launcher's ", ["Report a bug", "", "app:report"], " page."], "blocks": blocks}


def plain(text: list) -> str:
    return "".join(r if isinstance(r, str) else r[0] for r in text)


def known_settings() -> dict[str, str]:
    """A setting's name in Zenith, in small letters -> "group/section/key" on the launcher's Settings page."""
    data = json.loads((DATA / "settings.json").read_text(encoding="utf-8"))
    here = {(s["section"], s["key"]): f"{g['title']}/{s['section']}/{s['key']}" for g in data["groups"] for s in g["settings"]}
    window = (LAUNCHER.parent / "client/scripts/menu/settings_window.gd").read_text(encoding="utf-8")
    names = {(section, key): name.lower() for name, section, key in re.findall(r'"([^"\n]+)", "(\w+)", "(\w+)"', window)}
    return {**{names[k]: v for k, v in here.items() if k in names}, **{s["label"].lower(): here[s["section"], s["key"]] for g in data["groups"] for s in g["settings"]}}


def build() -> tuple[dict[str, bytes], list[str]]:
    """The files of app/data/guide, and what is wrong."""
    wrong: list[str] = []
    made: dict[str, Page] = {}
    files = sorted(PAGES.glob("*.html"))
    settings, names = known_settings(), {f.stem for f in files}
    for f in files:
        try:
            made[f.stem] = Page(f, settings)
        except Bad as why:
            wrong.append(str(why))
    guide = [d for g in json.loads((DATA / "guide.json").read_text(encoding="utf-8")) for d in g["docs"]]
    listed, documents = [d["page"] for d in guide if "page" in d], {p for d in guide for p in [d.get("path"), *d.get("also", [])] if p}
    names.add(PROBLEMS)
    wrong += [f"{name}.html isn't in app/data/guide.json, the Guide's list" for name in sorted(names - set(listed))]
    wrong += [f"app/data/guide.json has {name}, which isn't a page or is there twice" for name in sorted((set(listed) - names) | {n for n in listed if listed.count(n) > 1})]
    of_launcher = set(re.findall(r'^\t\["(\w+)", "[^"]+", "res://', (LAUNCHER / "app/scripts/main.gd").read_text(encoding="utf-8"), re.M))
    for page in made.values():
        for line, link in page.links:
            to, _, at = link.partition("#")
            if to == PROBLEMS + ".html":
                continue
            if to.endswith(".md"):
                if posixpath.normpath(posixpath.join("docs/systems", to)) not in documents:
                    wrong.append(f"{page.name}.html: line {line}: the Guide has no {link}")
                continue
            other = made.get(to.removesuffix(".html")) if to else page
            if other is None and to.removesuffix(".html") in names:
                continue  # what is wrong with that page is told already
            if other is None or (at and at not in other.anchors):
                wrong.append(f"{page.name}.html: line {line}: the link {link} goes nowhere")
        for go in sorted(set(re.findall(r'"app:(\w+)', json.dumps(page.blocks))) - of_launcher):
            wrong.append(f'{page.name}.html: data-go="{go}": the launcher has no such page')
    datas = [p.data() for p in made.values()] + [problems([d for d in guide if not d.get("developers")], made)]
    number = lambda v: [int(n) for n in v.split(".")]
    newest = max([d["for"] for d in datas] + re.findall(r'\["(\d+\.\d+\.\d+)", ?"n"', json.dumps(datas)), key=number)
    for d in datas:
        d["covers"] = newest  # what is new up to there is marked, so the page is right for that version too
    out = {d["id"] + ".json": dump(d) for d in datas}
    out["pages.json"] = dump({"schema": SCHEMA, "about": "Written by launcher/tools/guide_pages.py from docs/systems. Change a page there.",
                              "pages": {d["id"]: {k: d[k] for k in ("title", "about", "for")} for d in datas}})
    return out, wrong


def dump(data: dict) -> bytes:
    """A block a line, so that a change shows as one."""
    if "blocks" not in data:
        return (json.dumps(data, ensure_ascii=False, indent=1) + "\n").encode()
    head = {k: v for k, v in data.items() if k != "blocks"}
    lines = ",\n".join(json.dumps(b, ensure_ascii=False, separators=(",", ":")) for b in data["blocks"])
    return (json.dumps(head, ensure_ascii=False)[:-1] + ', "blocks": [\n' + lines + "\n]}\n").encode()


def check() -> tuple[int, str]:
    """For check.py: 0 when app/data/guide is what the pages give."""
    files, wrong = build()
    there = {f.name for f in OUT.glob("*")} if OUT.is_dir() else set()
    old = sorted(n for n, b in files.items() if n not in there or (OUT / n).read_bytes().replace(b"\r\n", b"\n") != b) + sorted(there - set(files))
    if old and not wrong:
        wrong.append(f"app/data/guide isn't what docs/systems gives ({', '.join(old)}): run launcher/tools/guide_pages.py")
    return (1 if wrong else 0), "\n".join("FAIL  " + w for w in wrong)


def main() -> int:
    ap = argparse.ArgumentParser(description="docs/systems for the launcher's Guide.")
    ap.add_argument("--check", action="store_true", help="only compare")
    args = ap.parse_args()
    if args.check:
        code, said = check()
        print(said or "the Guide's pages are what docs/systems gives")
        return code
    return write()


def write() -> int:
    files, wrong = build()
    for w in wrong:
        print("FAIL  " + w)
    OUT.mkdir(exist_ok=True)
    for f in OUT.glob("*.json"):
        if f.name not in files:
            f.unlink()
    for name, body in files.items():
        (OUT / name).write_bytes(body)
    print(f"wrote {len(files)} files, {sum(map(len, files.values())) // 1024} KB, in app/data/guide" + (", but not all pages" if wrong else ""))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())

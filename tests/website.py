#!/usr/bin/env python3
import json
import re
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

SITE = Path(__file__).resolve().parents[1] / "website"


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.path = path
        self.ids = set()
        self.links = []
        self.feed(path.read_text())

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if value := attrs.get("id"):
            assert value not in self.ids, (self.path, "duplicate id", value)
            self.ids.add(value)
        for name in ("href", "src", "poster"):
            if value := attrs.get(name):
                self.links.append(value)


pages = {path: Page(path) for path in SITE.rglob("*.html")}
for page in pages.values():
    for href in page.links:
        url = urlsplit(href)
        if url.scheme or url.netloc:
            continue
        target = (page.path.parent / unquote(url.path)).resolve() if url.path else page.path
        if target.is_dir():
            target /= "index.html"
        assert target.is_file(), (page.path, "missing link", href)
        if url.fragment and target in pages:
            assert unquote(url.fragment) in pages[target].ids, (page.path, "missing anchor", href)

for path in SITE.glob("*.css"):
    for href in re.findall(r"url\(([^)]+)\)", path.read_text()):
        target = path.parent / href.strip("'\"")
        assert target.is_file(), (path, "missing asset", href)

source = (SITE / "js/exhibits.js").read_text()
exhibits = json.loads(source.removeprefix("export const exhibits = ").strip().removesuffix(";"))
assert len({item["src"] for item in exhibits}) == len(exhibits)
for item in exhibits:
    assert item["w"] > 0 and item["h"] > 0
    assert (SITE / "assets/showroom" / (item["src"] + ".webp")).is_file()

for name in ("scene.vert", "room.frag", "hall.frag", "bake.frag"):
    shader = SITE / "js" / (name + ".glsl")
    assert shader.read_text().startswith("#version 300 es")
    assert chr(36) + "{" not in shader.read_text()

assert {"top", "what", "status", "install", "showcase", "faq", "faq-flakes"} <= pages[SITE / "index.html"].ids
assert "nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install" in (SITE / "index.html").read_text()
assert "nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- --dry-run" in (SITE / "install.html").read_text()
assert "v2-0-0" in pages[SITE / "patch-notes.html"].ids
foundry = (SITE / "js/foundry.js").read_text()
assert "name: 'aethctl', role: 'Creator & lead developer'" in foundry
assert "name: 'feelyourwarmth', role: 'Lead maintainer'" in foundry
assert "name: 'The testers'" in foundry
assert "name: 'NixOS'" in foundry
assert "name: 'Upstream Ryoku'" in foundry
boxes = re.findall(r"box: \[([^\]]+)\], near: ([\d.]+)", foundry)
assert len(boxes) == len(re.findall(r"quote: '", foundry)) == 9
for box, near in boxes:
    x1, y1, x2, y2 = map(float, box.split(","))
    assert 0 <= x1 < x2 <= 1 and 0 <= y1 < y2 <= 1 and 0 <= float(near) <= 1
for href in re.findall(r"url: '([^']+)'", foundry):
    url = urlsplit(href)
    if not url.scheme:
        page = SITE / url.path
        assert page in pages, href
        if url.fragment:
            assert url.fragment in pages[page].ids, href
for name in ("foundry-of-winter.webp", "foundry-depth.webp", "room-still.webp"):
    assert (SITE / "assets/hyperion" / name).is_file()

print(f"Checked {len(pages)} pages, {len(exhibits)} exhibits, {len(boxes)} story hotspots, local links, shaders and installer commands.")

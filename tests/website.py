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
assert {"v2-0-0", "v2-0-4", "repository-history"} <= pages[SITE / "patch-notes.html"].ids
homepage = pages[SITE / "index.html"]
assert "discover" in homepage.ids
assert "discovery-grid" not in homepage.ids
for name in ("aethctl", "feelyourwarmth"):
    assert f"https://github.com/{name}" in homepage.links
    assert f"assets/credits/{name}.webp" in homepage.links
assert "Creator &amp; lead developer" in homepage.path.read_text()
assert "Lead maintainer" in homepage.path.read_text()

copernicus = (SITE / "js/copernicus.js").read_text()
assert "name: 'aethctl', role: 'Creator & lead developer'" in copernicus
assert "name: 'feelyourwarmth', role: 'Lead maintainer'" in copernicus
assert "name: 'The testers'" in copernicus
assert "name: 'NixOS'" in copernicus
assert "name: 'Upstream Ryoku'" in copernicus
boxes = re.findall(r"box: \[([^\]]+)\], near: ([\d.]+)", copernicus)
assert len(boxes) == len(re.findall(r"quote: '", copernicus)) == 9
for box, near in boxes:
    x1, y1, x2, y2 = map(float, box.split(","))
    assert 0 <= x1 < x2 <= 1 and 0 <= y1 < y2 <= 1 and 0 <= float(near) <= 1
for href in re.findall(r"url: '([^']+)'", copernicus):
    url = urlsplit(href)
    if not url.scheme:
        page = SITE / url.path
        assert page in pages, href
        if url.fragment:
            assert url.fragment in pages[page].ids, href
for name in ("copernicus.webp", "copernicus-depth.webp", "gate.webp", "copernicus-still.webp"):
    assert (SITE / "assets/hyperion" / name).is_file()

assert "logo: true" in copernicus
assert "scene-emblem" not in pages[SITE / "index.html"].ids
assert "lens-nix-logo" in (SITE / "index.html").read_text()
for name in ("nixos-logomark.svg", "nixos-logomark-white.svg", "CC-BY-4.0.txt", "ATTRIBUTION.txt"):
    assert (SITE / "assets/branding" / name).is_file()

handbook = SITE / "docs"
manifest = json.loads((handbook / "source.json").read_text())
assert manifest["repository"] == "https://github.com/Ryoku-dev/NixOS-Documentation"
assert re.fullmatch(r"[0-9a-f]{40}", manifest["revision"])
topics = set(manifest["topics"])
assert {"start-here", "before-you-install", "install", "install-from-iso", "first-boot",
        "personalise", "applications", "updates", "commands", "glossary", "faq",
        "troubleshooting", "recovery", "contributing"} <= topics
entries = json.loads((handbook / "search.json").read_text())
indexed = set()
for entry in entries:
    url = urlsplit(entry["url"])
    assert not url.scheme and not url.netloc
    target = handbook / url.path
    assert target in pages
    if url.fragment:
        assert url.fragment in pages[target].ids, entry
    indexed.add(target.stem)
    assert entry["title"]
assert indexed == topics
for topic in topics:
    assert handbook / (topic + ".html") in pages
    source = "sources/CONTRIBUTING.md.txt" if topic == "contributing" else f"sources/guides/{topic}.md.txt"
    assert (handbook / source).is_file()
assert (handbook / "LICENSE.txt").is_file()
assert "ryoku track stable" not in (handbook / "updates.html").read_text()
assert "handbook-warning" in (handbook / "install-from-iso.html").read_text()
assert "nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install" in (handbook / "install.html").read_text()
for name in ("index.html", "install.html", "showroom.html", "patch-notes.html"):
    assert {"docs/index.html", "docs/faq.html"} <= set(pages[SITE / name].links)

print(f"Checked {len(topics)} handbook topics and {len(entries)} search sections.")
print(f"Checked {len(pages)} pages, {len(exhibits)} exhibits, {len(boxes)} story hotspots, local links, shaders and installer commands.")

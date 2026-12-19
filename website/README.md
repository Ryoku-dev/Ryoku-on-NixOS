# Ryoku on NixOS website

The site is static and has no Node dependencies or framework. The Pages workflow rebuilds the handbook from its source repository before validating and publishing the site.

From the repository root:

    python3 -m http.server 8765 --bind 127.0.0.1 --directory website

Open http://127.0.0.1:8765. The shaders and textures need to be served over HTTP, rather than opened from the filesystem.

The gateway texture and projection, gallery hall shader, stone textures and frieze are from the Ryoku Hyperion website (ryoku.dev, December 2026). The original deployed shader modules were CNUoPe34.js and C5K-A0tO.js. The NixOS homepage uses Jan Matejko's public-domain oil painting Astronomer Copernicus, or Conversations with God (1873), held by the Jagiellonian University Museum. The photographic reproduction is from Wikimedia Commons: https://commons.wikimedia.org/wiki/File:Jan_Matejko-Astronomer_Copernicus-Conversation_with_God.jpg. The artwork is resized and cropped for the widescreen composition, with a hand-mapped depth texture and adapted engraving shader. The story lines in js/copernicus.js are original narrative interpretations, not historical quotations or statements attributed to the contributors. The static NixOS integration, rendering controllers and exhibit catalogue are maintained here. The shaders are preserved as GLSL source instead of distributing upstream's bundled Nuxt application. See the repository LICENSE and NOTICE for Ryoku's licensing and attribution.

The showroom pictures and silent, compressed tour are derived from the NixOS repository's docs/readme/assets captures. The two scene stills were rendered from the NixOS website itself. Font licences are included in assets/fonts.

Hotspots for the painting live in js/copernicus.js, with boxes in normalized image coordinates and a nearby depth value matching copernicus-depth.webp. The official NixOS logomark appears only in the contextual NixOS reveal, not in the original artwork. The unchanged official SVG variants and their attribution and licence are in assets/branding. The depth map is a technical texture, not a separate illustration. The painting retains its framing when scrolling between the homepage panels. The credits use the contributors' public GitHub profile images.

Add or reorder exhibits in js/exhibits.js and assets/showroom. The hall's length and navigation are computed from the exhibit count. Narrow, touch, reduced-motion and unsupported WebGL devices use the static artwork and ordinary gallery, without a scroll-driven corridor.

Run the static checks from the repository root:

    python3 tests/website.py
    for file in website/js/*.js; do node --check "$file"; done

## NixOS handbook

The documentation source of truth is https://github.com/Ryoku-dev/NixOS-Documentation.
The committed HTML and full-text search index in docs are a generated snapshot for local previews. Do not edit those pages by hand.

To refresh them from a checkout of the source repository:

    python3 -m venv /tmp/ryoku-handbook-venv
    /tmp/ryoku-handbook-venv/bin/pip install markdown-it-py==4.0.0 mdurl==0.1.2
    /tmp/ryoku-handbook-venv/bin/python bin/ryoku-build-handbook /path/to/NixOS-Documentation

The generator renders the Markdown without active HTML, resolves internal links, provides heading anchors and produces the search index. It maps the renamed install page, delegates the duplicate USB-install section to the dedicated ISO guide, and replaces the historical two-channel update section only when that outdated wording is present. The unchanged Markdown source and upstream GPL-3.0 licence are included in the generated output.

The Pages workflow checks out the current handbook main branch, builds it and validates the exact artifact it deploys. In addition to website changes and manual runs, the workflow rebuilds nightly so docs-only changes are published without a second content edit. The source commit is recorded in docs/source.json and linked from each article.

## Changelog

The website renders the complete root CHANGELOG.md with the same Markdown
renderer dependency as the handbook. Update the Markdown, then run
`python bin/ryoku-build-changelog` in the handbook environment to refresh the
committed preview. Pages regenerates it automatically when CHANGELOG.md or
VERSION changes. The older website-specific archive is preserved.

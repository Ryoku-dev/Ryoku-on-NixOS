# Ryoku on NixOS website

The Pages workflow publishes this directory unchanged. No Node dependencies, framework or build step are needed.

From the repository root:

    python3 -m http.server 8765 --bind 127.0.0.1 --directory website

Open http://127.0.0.1:8765. The shaders and textures need to be served over HTTP, rather than opened from the filesystem.

The gallery hall shader, stone textures and frieze are from the Ryoku Hyperion website (ryoku.dev, December 2026). The original deployed shader modules were CNUoPe34.js and C5K-A0tO.js. The NixOS homepage uses Joseph Wright of Derby’s public-domain oil painting A Philosopher Lecturing on the Orrery (c. 1766), held by the Derby Museum and Art Gallery. The photographic reproduction is from Wikimedia Commons: https://commons.wikimedia.org/wiki/File:Wright_of_Derby,_The_Orrery.jpg. The original image is resized and padded with black to fit the widescreen composition, with a hand-mapped depth texture and an adapted engraving shader. The story lines in js/orrery.js are original narrative interpretations, not historical quotations or statements attributed to the contributors. The static NixOS integration, rendering controllers and exhibit catalogue are maintained here. The shaders are preserved as GLSL source instead of distributing upstream's bundled Nuxt application. See the repository LICENSE and NOTICE for Ryoku's licensing and attribution.

The showroom pictures and silent, compressed tour are derived from the NixOS repository's docs/readme/assets captures. The two scene stills were rendered from the NixOS website itself. Font licences are included in assets/fonts.

Hotspots for the painting live in js/orrery.js, with boxes in normalized image coordinates and a nearby depth value matching orrery-depth.webp. The official NixOS logomark is a separate interactive layer above the painting, not part of the original artwork. The unchanged blue and white SVG variants and their attribution and licence are in assets/branding. The depth map is a technical texture, not a separate illustration.

Add or reorder exhibits in js/exhibits.js and assets/showroom. The hall's length and navigation are computed from the exhibit count. Narrow, touch, reduced-motion and unsupported WebGL devices use the static artwork and ordinary gallery, without a scroll-driven corridor.

Run the static checks from the repository root:

    python3 tests/website.py
    for file in website/js/*.js; do node --check "$file"; done

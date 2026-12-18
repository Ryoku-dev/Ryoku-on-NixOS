# Ryoku on NixOS website

The Pages workflow publishes this directory unchanged. No Node dependencies, framework or build step are needed.

From the repository root:

    python3 -m http.server 8765 --bind 127.0.0.1 --directory website

Open http://127.0.0.1:8765. The shaders and textures need to be served over HTTP, rather than opened from the filesystem.

The gateway texture and projection, gallery hall shader, stone textures and frieze are from the Ryoku Hyperion website (ryoku.dev, December 2026). The original deployed shader modules were CNUoPe34.js and C5K-A0tO.js. The NixOS homepage uses Jan Matejko's public-domain oil painting Astronomer Copernicus, or Conversations with God (1873), held by the Jagiellonian University Museum. The photographic reproduction is from Wikimedia Commons: https://commons.wikimedia.org/wiki/File:Jan_Matejko-Astronomer_Copernicus-Conversation_with_God.jpg. The artwork is resized and cropped for the widescreen composition, with a hand-mapped depth texture and adapted engraving shader. The story lines in js/copernicus.js are original narrative interpretations, not historical quotations or statements attributed to the contributors. The static NixOS integration, rendering controllers and exhibit catalogue are maintained here. The shaders are preserved as GLSL source instead of distributing upstream's bundled Nuxt application. See the repository LICENSE and NOTICE for Ryoku's licensing and attribution.

The showroom pictures and silent, compressed tour are derived from the NixOS repository's docs/readme/assets captures. The two scene stills were rendered from the NixOS website itself. Font licences are included in assets/fonts.

Hotspots for the painting live in js/copernicus.js, with boxes in normalized image coordinates and a nearby depth value matching copernicus-depth.webp. The official NixOS logomark appears only in the contextual NixOS reveal and corresponding story card, not in the original artwork. The unchanged official SVG variants and their attribution and licence are in assets/branding. The depth map is a technical texture, not a separate illustration.

Add or reorder exhibits in js/exhibits.js and assets/showroom. The hall's length and navigation are computed from the exhibit count. Narrow, touch, reduced-motion and unsupported WebGL devices use the static artwork and ordinary gallery, without a scroll-driven corridor.

Run the static checks from the repository root:

    python3 tests/website.py
    for file in website/js/*.js; do node --check "$file"; done

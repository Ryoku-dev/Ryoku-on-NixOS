# Ryoku on NixOS website

The Pages workflow publishes this directory unchanged. No Node dependencies, framework or build step are needed.

From the repository root:

    python3 -m http.server 8765 --bind 127.0.0.1 --directory website

Open http://127.0.0.1:8765. The shaders and textures need to be served over HTTP, rather than opened from the filesystem.

The WebGL2 engraving and hall shaders and their art textures are from the Ryoku Hyperion website (ryoku.dev, December 2026). Their original deployed shader modules were CNUoPe34.js and C5K-A0tO.js. The static NixOS integration, rendering controllers and exhibit catalogue are maintained here. The shaders are preserved as GLSL source instead of distributing upstream's bundled Nuxt application. See the repository LICENSE and NOTICE for Ryoku's licensing and attribution.

The showroom pictures and silent, compressed tour are derived from the NixOS repository's docs/readme/assets captures. The two scene stills were rendered from the NixOS website itself. Font licences are included in assets/fonts.

Add or reorder exhibits in js/exhibits.js and assets/showroom. The hall's length and navigation are computed from the exhibit count. Narrow, touch, reduced-motion and unsupported WebGL devices use the static artwork and ordinary gallery, without a scroll-driven corridor.

Run the static checks from the repository root:

    python3 tests/website.py
    for file in website/js/*.js; do node --check "$file"; done

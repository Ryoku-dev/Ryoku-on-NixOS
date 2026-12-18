# Ryoku on NixOS website

The Pages workflow publishes this directory unchanged. No Node dependencies, framework or build step are needed.

From the repository root:

    python3 -m http.server 8765 --bind 127.0.0.1 --directory website

Open http://127.0.0.1:8765. The shaders and textures need to be served over HTTP, rather than opened from the filesystem.

The gallery hall shader, stone textures and frieze are from the Ryoku Hyperion website (ryoku.dev, December 2026). The original deployed shader modules were CNUoPe34.js and C5K-A0tO.js. The NixOS homepage uses an original AI-generated oil painting, The Foundry of Winter, a hand-mapped depth field and an adapted engraving shader. The figures are fictional allegorical representations, not portraits. The story lines in js/foundry.js are original narrative quotes, not statements attributed to the people they represent. The static NixOS integration, rendering controllers and exhibit catalogue are maintained here. The shaders are preserved as GLSL source instead of distributing upstream's bundled Nuxt application. See the repository LICENSE and NOTICE for Ryoku's licensing and attribution.

The showroom pictures and silent, compressed tour are derived from the NixOS repository's docs/readme/assets captures. The two scene stills were rendered from the NixOS website itself. Font licences are included in assets/fonts.

Hotspots for the painting live in js/foundry.js, with boxes in normalized image coordinates and a nearby depth value matching foundry-depth.webp. The artwork was generated with OpenAI ImageGen as a wide Romantic oil painting of an architect and keeper in a ruined Gothic mountain observatory, with apprentices, a crystalline astrolabe, dawn, blueprints, an open book and lanterns. The depth map is a technical texture, not a separate illustration.

Add or reorder exhibits in js/exhibits.js and assets/showroom. The hall's length and navigation are computed from the exhibit count. Narrow, touch, reduced-motion and unsupported WebGL devices use the static artwork and ordinary gallery, without a scroll-driven corridor.

Run the static checks from the repository root:

    python3 tests/website.py
    for file in website/js/*.js; do node --check "$file"; done

## Artwork prompt

The original painting was generated with OpenAI ImageGen using this prompt:

> Create an ORIGINAL landscape oil painting for the Ryoku on NixOS website's interactive copperplate engraving shader. Use case: historical-scene / stylized-concept. A grand allegorical Romantic-era painting, "The Foundry of Winter": in a vast ruined Gothic mountain observatory, a young adult architect in a heavy dark navy embroidered coat, seated at a central stone drafting table, studies a large brass compass and an unfolded architectural plan. His face and full seated body are clearly distinguishable as the centerpiece at approximately 60% of image width. To his right, a dignified standing lead keeper in a deep rust-red cloak holds a lantern at 82% of width. Two smaller apprentices/testers stand in the far-right background inspecting a mechanical instrument. Behind and above them, a prominent crystalline sixfold snowflake-like astronomical astrolabe hangs in the open arch, symbolizing NixOS; a distant sun rises beyond the mountains through the arch at center-left, symbolizing upstream. An open book, quill and architectural drawings are on the foreground table, a brass compass with a clearly recognizable circular silhouette, and a small lit lantern near the right Keeper. The leftmost 35% is quiet, dark, atmospheric negative space with a ruined stone arch and clouded horizon, suitable for website headline overlay. Use a widescreen 16:9 horizontal composition. The subject must be significantly different from Napoleon-at-the-coast art. Museum-quality 19th-century oil painting, dramatic chiaroscuro and luminous finely detailed faces, realistic figures, classical cloth and precise objects, pigment texture, rich restrained slate blues, copper, burgundy, amber and dark green. Fine-brush realistic oil, not flat digital art, not a drawing, not monochrome, no lettering, no signatures, no logos or typography, not a UI screenshot. Deep black shadows but ensure readable contrast on characters and objects, as this art will become white line engraving on black with local full-colour hover reveals. The seated architect is a symbolic fictional character, not a likeness of any real individual.

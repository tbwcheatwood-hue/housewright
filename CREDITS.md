# Credits and licences

Housewright is an original design-exploration app. No third-party 3D models, textures, floor plans,
photographs or icon sets ship with it.

## Housewright licence

Housewright is released under the **MIT License**. The full text is in [LICENSE](LICENSE).
Copyright (c) 2026 MothMan (tbwcheatwood-hue).

The MIT License covers the Housewright application code, the Woodland Cabin project, the
procedural materials and models, the icon, the documentation and the screenshots. The engine and
the typefaces listed below keep their own licences.

## Application and content

| Item | Source | Notes |
| --- | --- | --- |
| Application code, interface, shaders | Original work made for Housewright | `src/` |
| Woodland Cabin project | Original design made for Housewright | `src/core/cabin.gd`, `projects/woodland-cabin.housewright.json` |
| Procedural PBR materials and textures | Original, generated at runtime | `src/scene/materials.gd` |
| Cabin, deck, furniture and site geometry | Original, generated from the project data at runtime | `src/scene/cabin_builder.gd`, `src/art/` |
| App icon | Original, made for Housewright | `assets/icons/housewright.svg` |
| Screenshots | Captured from the running app | `docs/screenshots/` |

Framing, foundation and service routes are simplified illustrative geometry made for teaching and
design exploration. They are not engineered sizes or construction documents.

## Engine

- **Godot Engine 4.8 stable** — MIT licence — https://godotengine.org/license
  Used with the Forward+ renderer (Vulkan). The engine binary is not included in this repository.

## Typefaces

| Font | Designer / source | Licence | Licence file |
| --- | --- | --- | --- |
| DM Serif Display (Regular, Italic) | Colophon Foundry for Google Fonts | SIL Open Font License 1.1 | `assets/fonts/dmserif/OFL.txt` |
| Lato (Regular, Medium, Bold, Black, Italic) | Łukasz Dziedzic | SIL Open Font License 1.1 | `assets/fonts/lato/LICENSE.txt` |

The font files are redistributed unmodified under the SIL Open Font License 1.1. The licence texts
are kept next to the font files.

## Tools used to build and check the app

- Godot 4.8 headless mode for the test suite.
- Python 3 for the short summary line in `scripts/profile.sh`.
- Standard Linux tools (`bash`, `rsync`, `ssh-keygen`) for the launcher and install script.

## Your files

Project files are plain JSON (`*.housewright.json`). Photo Mode writes PNG files to the Housewright
exports folder. Housewright sends nothing to the network and has no telemetry.

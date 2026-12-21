# Housewright template authoring contract

Internal contract for the bundled house templates in `projects/*.housewright.json` and the
metadata in `projects/catalog.json`. Read this together with `src/core/schema.gd`,
`src/core/cabin.gd` (working example, kept in schema v1 on disk) and `tests/` before authoring.

## Metadata and file format

- Bundled file: `projects/<id>.housewright.json`, stored as **`schemaVersion: 2`** (not v1).
- Top-level keys: `schemaVersion`, `id`, `name`, `subtitle` (short "3 bedrooms · 2 baths · 1 story"
  line), `description`, `displayUnits: "imperial"`, `builtIn: true`, `style`, `footprintLabel`,
  `materialTheme`, `environmentPreset`, `levels`, `walls`, `openings`, `rooms`, `furniture`,
  `decks`, `roofs`, `stairs`, `mepNodes`, `mepRuns`, `underlays`, `cameras`, `defaultCameraId`,
  `planCameraId`, `site`.
- `materialTheme` one of: `woodland_timber`, `craftsman_warm`, `modern_farmhouse`, `mid_century`,
  `desert_hacienda`, `barndominium_industrial`, `urban_brick`.
- `environmentPreset` one of: `woodland`, `suburban_lawn`, `alpine_ridge`, `desert_mesa`,
  `coastal_meadow`, `urban_lot`.
- `displayUnits` is `"imperial"`; geometry is **metres**, plan points `[x, z]` (x east, z south),
  3D `[x, y, z]`. Level heights are **millimetres**.
- `levels[]`: `[{id, name, elevation_mm, ceiling_height_mm, floor_thickness_mm, foundation_type}]`.
  Single-storey: one level `main`, `elevation_mm: 300`, `ceiling_height_mm: 2700`,
  `floor_thickness_mm: 300`, `foundation_type: "slab-on-grade"` (or `pier-and-beam` etc.).
- Every levelled entity needs `levelId` (walls, rooms, furniture, decks, roofs, stairs, MEP nodes
  and runs, underlays). Openings ride with their wall (`wallId`, no `levelId` needed).
  `entityType` is filled by `HWSchema.normalise_v2`; write the IFC names yourself in generated
  files: `Wall`, `Door`/`Window`/`Opening` (openings by kind), `Space` (rooms), `Furniture`,
  `Slab` (decks), `Roof`, `Stair`, `MEPNode`, `MEPRun`, `Underlay`.

## Walls (orthogonal, watertight)

- Wall record: `{id, name, a: [x, z], b: [x, z], thickness, height, kind: "exterior"|"interior",
  exteriorMaterial, interiorMaterial, levelId, entityType: "Wall"}`. Optional `accent`.
  Use `thickness: 0.22` exterior, `0.12` interior. `height` usually `3.0` (or the level ceiling
  height, 2.7-3.0). Coordinates on a 0.05 m grid.
- Walls must be axis-aligned (horizontal or vertical) and at least 0.4 m long.
- **Exterior walls must be one or more closed loops** per level: every exterior wall endpoint must
  meet exactly one other exterior wall endpoint (degree 2). Multiple closed loops are allowed (for
  example a linked wing connected by a wall, or an attached shop); do not build two adjacent
  exterior rectangles that share a junction with 3 or 4 exterior walls meeting.
- Interior walls must meet another wall at both endpoints: either at a wall endpoint or as a
  T-junction on another wall's span. Interior wall endpoints may not float.
- Exterior wall `exteriorMaterial` / `interiorMaterial` and accent ids come from
  `HWAssets.MATERIALS` (see below). Themes re-colour these ids at render time; keep base ids.

## Rooms

- Room record: `{id, name, seed: [x, z], floorMaterial, levelId, entityType: "Space"}`.
- One room entry for every enclosed space. `seed` must be a point well inside that enclosed space
  (not in a wall, not in a doorway gap). Rooms must not merge through missing walls or open
  doorways: every room is a separately walled space (open-plan living/kitchen/dining can be one
  room, e.g. "Great Room" or "Kitchen & Living"; hallways are rooms too if walled).
- `floorMaterial` from `HWAssets.MATERIALS` (`oak-floor`, `bath-tile`, `concrete`, `deck-wood`,
  `terracotta`, `rug-jute`...).
- Interior areas from these rooms are what the catalog `area_sqft` reports.

## Openings

- Opening record: `{id, wallId, kind: "door"|"window"|"slider"|"opening", offset, width, height,
  sill, label?, swing?, hinge?, gable?, entityType}`. `offset` = metres from wall point `a` to the
  opening centre. For a wall from `a` to `b`, `0 < offset < length(a,b)`, and
  `offset - width/2 >= 0.1`, `offset + width/2 <= length - 0.1`.
- No two openings on the same wall may overlap: gaps of at least 0.2 m between spans.
- Keep `sill + height <= wall height` (small tolerance only). Doors: `sill: 0.0` or `0.02`,
  `height: 2.1`, `width: 0.8-0.9` (bath 0.8, bedroom 0.9, entry 0.95-1.0, garage 2.4-3.0 wide,
  height 2.1-2.3). Windows: `sill: 0.8-1.1`, `height: 1.1-1.5` (large sliders: `sill: 0.03`,
  `height: 2.35`, width 1.8-3.8). Optional `swing: "north"|"south"|"east"|"west"` and
  `hinge: "start"|"end"` on doors. `gable: true` only for windows on a gable end wall.
- Doors should be reachable: do not place a wall or furniture directly in front of a door.

## Furniture and fixtures

Record: `{id, name, type, position: [x, z], rotation (radians), width, depth, height, material,
elevation?, variant?, collision?, levelId, entityType: "Furniture"}`.
`width` = local X, `depth` = local Z. Origin = footprint centre; base at y = 0; front faces local
+Z. "Back against wall" models use local -Z as the back:
rotation `0` → back faces north (-Z); `π` (180°) → back faces south (+Z); `+π/2` (90°) → back faces
west (-X); `-π/2` (-90°) → back faces east (+X). Put the back at the inner wall face (wall centre
± thickness/2), never inside the wall.

Rules checked by `scripts/validate_projects.gd`:

- `type` must be in `HWFurniture.KNOWN_TYPES` (48 ids; see below).
- `material` must exist in `HWAssets.MATERIALS`.
- The item centre must lie inside a room floor cell, or inside a deck polygon (porches, patios,
  courtyard loggia, decks).
- Footprints must not overlap walls (keep 0.02 m clearance; `garage-door` is exempt because it
  sits in a wall opening).
- Two colliding items (`collision` not `false`, `elevation < 0.5`, not `rug`/`pendant`) must not
  overlap by more than 0.08 m. Set `collision: false` for rugs, pendants, planters and overhead
  items such as `pergola`.
- Unknown types degrade to a placeholder, but templates must only use known ids.

Existing types: `sofa`, `armchair`, `coffee-table`, `side-table`, `dining-table`, `deck-table`,
`dining-chair`, `stool`, `kitchen-run` (`variant: "sink"`, `"base"`), `range` (`variant:
"range"`), `fridge`, `kitchen-island`, `bed`, `nightstand`, `dresser`, `wardrobe`, `bathtub`,
`toilet`, `vanity`, `rug`, `plant`, `decor`, `floor-lamp`, `pendant`, `deck-chair`, `custom`.

New fixture ids (suggested W × D × H, metres; material):

| type | W × D × H | material | notes |
| --- | --- | --- | --- |
| `garage-door` | 2.4-4.9 × 0.08 × 2.1-2.4 | `plaster`/`charcoal-metal` | in a garage wall opening |
| `workbench` | 1.8 × 0.65 × 0.9 | `oak-furniture` | back/pegboard at -Z |
| `tool-cabinet` | 0.9 × 0.5 × 1.0 | `charcoal-metal` | casters, drawers face +Z |
| `utility-sink` | 0.6 × 0.6 × 1.15 | `ceramic` | back at -Z |
| `washer` | 0.68 × 0.7 × 0.95 | `ceramic` | round door faces +Z |
| `dryer` | 0.68 × 0.7 × 0.95 | `ceramic` | round door faces +Z |
| `sectional-sofa` | 2.6-3.2 × 2.0-2.3 × 0.86 | `linen` | L: back run along -Z, chaise on +X toward +Z |
| `media-console` | 1.8 × 0.45 × 1.45-1.6 | `oak-furniture` | back/TV at -Z |
| `fireplace` | 1.5-1.9 × 0.45-0.55 × 1.5-1.7 | `rock`/`concrete` | back at -Z, hearth projects +Z |
| `barstool` | 0.44 × 0.44 × 1.0 | `oak-furniture` | low back at -Z |
| `dining-bench` | 1.4-1.8 × 0.36 × 0.46 | `oak-furniture` | backless |
| `king-bed` | 1.93 × 2.05 × 0.55 | `walnut` | headboard at -Z |
| `twin-bed` | 1.0 × 2.0 × 0.55 | `walnut` | headboard at -Z |
| `bunk-bed` | 1.0 × 2.1 × 1.75 | `oak-furniture` | head end -Z, ladder +Z right |
| `closet-shelving` | 1.8-2.4 × 0.55 × 2.1 | `oak-furniture` | back at -Z |
| `double-vanity` | 1.8-2.0 × 0.55 × 0.9 | `oak-furniture` | back/mirror at -Z |
| `freestanding-tub` | 1.7 × 0.8 × 0.6 | — | brass filler at -X/-Z |
| `shower` | 1.2 × 0.9 × 2.1 | `bath-tile`/`plaster` | tiled back -Z, side -X |
| `porch-column` | 0.3 × 0.3 × 2.7 | `cedar`/`plaster` | plinth slightly wider |
| `patio-dining` | 2.0 × 1.6 × 0.76 | `oak-furniture` | table + 2 benches along ±Z |
| `firepit` | 1.1 × 1.1 × 0.38 | `rock`/`concrete` | stone ring |
| `pergola` | 3.2 × 2.6 × 2.5 | `cedar`/`oak-furniture` | overhead; set `collision: false` |

Stools tuck outside the island footprint (+Z side when island rotation is 0; check the rotated
edges). Keep walkways clear (>= 0.8 m) and do not block doors with colliding furniture.

## Decks, porches, patios

- Deck record: `{id, name, polygon: [[x,z],...], elevation: 0.26, thickness: 0.14, material:
  "deck-wood"|"concrete"|"paving", railings: [{a:[x,z], b:[x,z]}], steps: {x, z, width, count,
  depth}, levelId, entityType: "Slab"}`.
- Model porches, patios, loggias, stoops and courtyard paving as deck polygons so they render,
  collide and hold outdoor furniture. Keep deck rectangles adjacent to (not inside) exterior
  walls. Add railings on open sides except at steps. Steps: `{x, z, width, count, depth}` centred
  on the deck's outer edge (demo: 3 steps, 0.32 deep, 1.9 wide).
- Wood decks `detail: "deck-wood"`; concrete/patio: `"concrete"` or `"paving"`.

## Roofs

- Roof record: `{id, type: "gable", ridgeAxis: "x"|"z", baseHeight, ridgeHeight, overhang: 0.62,
  gableOverhang: 0.46, thickness: 0.16, material: "standing-seam", fasciaMaterial:
  "charcoal-metal", soffitMaterial: "cedar", levelId, entityType: "Roof"}`. `baseHeight` =
  level floor elevation + wall height (3.30 for 0.30 + 3.0); `ridgeHeight` = baseHeight + pitch ×
  half span (demo pitch ≈ 0.59 → 5.15). Optional `footprint`: `[x0, z0, x1, z1]` rectangle or
  polygon `[[x,z],...]`; default footprint = exterior bounds of all walls. Roof solver types:
  `gable` (`ridgeAxis` x/z), `shed` (`slopeDir`), `hip`; several records on one level (or
  `wings: [{footprint, ...}]`) combine through a max-envelope (valleys form automatically);
  `dormers: [{type, position, width, depth, rotation, ridgeHeight?, height?, pitch?,
  overhang?}]`. Keep roofs simple and verify `missing_parts` is empty.

## Cameras

Every template includes the standard camera ids the UI uses for bookmarks, build view and reveal:
`cam-plan` (orbit, tags `["plan"]`, `lighting: "daylight"`), `cam-approach`, `cam-kitchen`,
`cam-living`, `cam-deck` (walkthrough views; name them for the actual rooms), `cam-cutaway` and
`cam-build` (tags include `"build"`, cutaway also `"reveal"`, `lighting: "golden"`). Camera record:
`{id, name, purpose, position: [x,y,z], target: [x,y,z], fov, mode: "orbit"|"walk", lighting:
"daylight"|"golden"|"night", tags: [...]}`.
- `planCameraId: "cam-plan"`, `defaultCameraId`: the hero walkthrough camera (usually
  `cam-approach`; it may be orbit or walk).
- At least 2 cameras with tag `"walkthrough"`; at least 1 camera with `mode: "walk"` whose
  position is a valid first-person spawn: `position.y = level floor elevation + 1.62`
  (`HWSchema.FLOOR_Y` for level `main`), 0.24 m radius unblocked by walls/furniture, and
  `Collision.floor_height_at` at that point returns the level floor height.
- Orbit cameras: pick positions outside or inside with clear sight lines; frame the front hero
  view, kitchen/great room, living/dining, deck/patio/outdoor, plus the high 3/4 build view.
- `cam-cutaway` mirrors the best outdoor/deck view so the section reveal looks right.

## Site

`site`: `{radius: 46.0, clearingRadius: <13-16>, treeCount, seed, path: {start: [x,z], end: [x,z],
width}}`. Keep the whole footprint plus decks inside `clearingRadius` (flat pad). Per preset:
- `woodland`: treeCount ~120, clearingRadius ~12-16, gravel path from deck/steps south to z ≈ 24.
- `suburban_lawn`: treeCount ~30-40, clearingRadius ~14-18, path = driveway apron (3.0 m wide)
  from the front/garage side south to z ≈ 27.
- `alpine_ridge`: treeCount ~50-70, clearingRadius ~15-18, path trail from deck to z ≈ 26.
- `desert_mesa`: treeCount ~12-20, clearingRadius ~15-18, dry trail from patio to z ≈ 24.
- `coastal_meadow`: treeCount ~20-28, clearingRadius ~15-18, gravel walk from deck to z ≈ 24.
- `urban_lot`: treeCount 2 (street trees), clearingRadius ~14-16, path from stoop to sidewalk;
  keep the entire building + decks north of z ≈ 14.3 (street/sidewalk start at z ≈ 15.8).

## Material ids (base ids; themes re-colour the important ones)

`cedar`, `cedar-dark`, `oak-floor`, `oak-furniture`, `walnut`, `deck-wood`, `standing-seam`,
`charcoal-metal`, `smoked-metal`, `brass`, `concrete`, `plaster`, `olive-plaster`, `bath-tile`,
`linen`, `linen-green`, `rug-jute`, `glass`, `ceramic`, `terracotta`, `roof-sheathing`,
`sheathing`, `timber-frame`, `subfloor`, `copper`, `blue-service`, `yellow-service`, `gravel`,
`soil`, `ground-forest`, `bark`, `pine`, `fern`, `rock`, `emissive-warm`, `counter-stone`,
`linen-white`, `leaf`, `ground-grass`, `ground-sand`, `ground-dry`, `ground-alpine`, `paving`,
`asphalt`, `scrub`, `evergreen`, `boulder-warm`, `missing` (never use).

## Generator workflow

1. Write a deterministic Python generator under `scripts/generators/<name>.py` (standard library
   only; metres; converts rotations to radians) and generate
   `projects/<template>.housewright.json`. Test the numbers in the generator (room sizes,
   non-overlap, wall loop closure, openings inside walls).
2. Validate (headless):
   `/snap/bin/godot-4 --headless --path . -s res://scripts/validate_projects.gd -- --file=res://projects/<template>.housewright.json`
   Iterate until `PASS` with no FAIL lines. Check the METRICS line for computed `area_sqft`.
3. Do not edit tests or shared `src/` files. Do not add material or furniture ids. Do not touch
   other templates or other owners' files.
4. Template ids and files:
   `woodland-cabin` (existing), `craftsman-bungalow`, `modern-farmhouse`, `backyard-adu-casita`,
   `desert-courtyard-ranch`, `split-level-garage`, `barndominium-shop-house`,
   `traditional-family-colonial`, `narrow-urban-townhouse`, `mid-century-pavilion`,
   `alpine-aframe-retreat`, `coastal-l-glass-house`, `blank-custom-lot`.

## Catalog (`projects/catalog.json`)

`{catalogVersion: 1, templates: [entry...]}`; entry keys: `id`, `name`, `style`, `tagline`,
`file` (`res://projects/<id>.housewright.json`), `thumbnail` (`res://assets/thumbnails/<id>.png`),
`area_sqft` (computed interior room area from the validator METRICS line, rounded to whole sq ft),
`bedrooms`, `bathrooms` (use 2.5 etc. for a half bath), `stories`, `footprint_label` (e.g.
"52 × 34 ft"), `environment_preset`, `material_theme`, `featured_cameras` (ids that exist in the
project), `tags` (array; include the gallery filter tokens that apply: `Single-Story`,
`Multi-Level`, `Modern`, `Traditional`, `Compact / ADU`, `Shop & Garage`, `Custom / Blank`).
`projects/catalog.json` is owned by Subagent 2C.

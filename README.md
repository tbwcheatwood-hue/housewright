# Housewright

**Draw it. Walk it. See how it goes together.**

Housewright is a Linux-first desktop design studio for one small house: the **Woodland Cabin**.
It is a single [Godot 4.8](https://godotengine.org) (Forward+ / Vulkan) application. One editable
project is shown in three workspaces that stay in sync:

- **Plan** — a drawing board where you edit walls, openings, rooms and furniture.
- **Walkthrough** — orbit or walk inside the cabin with your own eyes, change the light, and take
  clean photos.
- **Build View** — play the construction sequence, switch layers on and off, slice the house with a
  moving section plane, and watch a golden-hour cutaway reveal.

Every change is ordinary project data. Nothing is baked into the scene. Move a wall in Plan and the
3D model, the room areas, the Walkthrough and the Build View all follow.

![Housewright Walkthrough: the Woodland Cabin approach at golden hour](docs/screenshots/03-walkthrough-approach.png)

Housewright is an **education and design-exploration study**. It is not a permit drawing, a
structural design, or a set of building instructions. See [Scope and limits](#scope-and-limits).

---

## Contents

- [Highlights](#highlights)
- [Screenshots](#screenshots)
- [Requirements](#requirements)
- [Run from the repository](#run-from-the-repository)
- [Install for your user (Linux)](#install-for-your-user-linux)
- [First-run tour](#first-run-tour)
- [The three workspaces](#the-three-workspaces)
- [Controls and shortcuts](#controls-and-shortcuts)
- [Photo Mode](#photo-mode)
- [Graphics, lighting and quality presets](#graphics-lighting-and-quality-presets)
- [Projects and files on disk](#projects-and-files-on-disk)
- [Performance](#performance)
- [Tests](#tests)
- [Scripts and tools](#scripts-and-tools)
- [Project layout](#project-layout)
- [Scope and limits](#scope-and-limits)
- [What was verified](#what-was-verified)
- [Credits and licences](#credits-and-licences)
- [Licence](#licence)

---

## Highlights

- **One source of truth.** `AppState.project` is a versioned JSON dictionary (`schemaVersion: 1`).
  Plan, Walkthrough, Build View, room areas, collision and layer visibility are all derived from it.
- **Editable Plan.** Select, drag, snap, type exact numbers in the inspector, measure distances,
  toggle imperial or metric display, and compare the current state with the last saved version.
  Invalid moves are previewed in amber with a plain-language reason and are not committed.
- **Full undo and redo** for every committed edit.
- **Furniture library.** Place furniture, plants and light fittings from the palette; rotate with
  `R`; move or remove them at any time.
- **Free camera and first-person walkthrough** with collision: doors pass, glass blocks, the deck
  railings block except at the steps.
- **Bookmarks and light.** Approach, Kitchen, Living Room and Deck camera bookmarks; Daylight,
  Golden Hour and Night lighting. Light changes rendering only.
- **Photo Mode** hides the whole interface and gives you exposure, field of view, focus distance,
  aperture, depth of field and output size. A capture is saved only after the app checks the image
  is clean and at the requested size.
- **Illustrative construction sequence.** Build View steps through Site, Foundation, Framing,
  Rough-ins, Finishes and Complete with play, pause, step, scrub and click-to-jump controls.
- **Layer control and cutaway.** Seven layers (Site, Foundation, Framing, Services, Envelope,
  Finishes, Furnishings) can be shown, ghosted, hidden or isolated. Turn the roof off, or enable
  the section plane with a highlighted cut edge and a five-second "Watch the reveal" sweep.
  Electrical, Plumbing and HVAC have their own sub-layer switches.
- **Multi-storey and more.** Schema v2 adds levels with their own walls, rooms, openings, stairs and
  roofs. Stairs are parametric (straight, L-shaped, U-shaped, winder) and cut an opening in the
  floor framing. The roof solver handles gable, shed and hip roofs, valleys and dormers. Four
  foundation types: slab-on-grade, pier-and-beam, full-basement and daylight-walkout. Opening a
  schema v1 project migrates it and keeps a backup.
- **MEP, checks and takeoff.** Place electrical, plumbing and HVAC nodes and runs. Clash detection
  marks drain stacks through beams, recessed fixtures under joists, ducts through headers and
  boxes in pocket doors. An advisory IRC validator lists code findings and marks them on the plan.
  The live material takeoff shows quantities, editable unit prices and a cost delta, with CSV and
  JSON export. An electrical summary shows circuits, load and wire length.
- **Plan tools, underlays and export.** Plan tools for walls, openings, stairs, measuring and MEP;
  image underlays with two-point calibration; DXF export, an A3 SVG/HTML permit-style sheet, glTF
  export and glTF furniture import. An optional AI trace turns a floor-plan image into a wall and
  opening preview through a local OpenAI-compatible vision endpoint; nothing is applied until you
  accept the preview.
- **Lighting study.** SDFGI and VoxelGI illumination modes, a solar study with latitude, longitude,
  date, north angle and a time scrubber, a docked split 3D view in Plan, and 360° panorama PNG
  export.
- **Local automation.** An optional MCP server on `127.0.0.1` with 12 tools (project state, levels,
  walls, openings, stairs, MEP, IRC, clashes, takeoff, view capture, undo, redo) that shares the
  app's undo stack.
- **Procedural PBR graphics.** Every material is generated in code (cedar, standing-seam metal,
  oak, plaster, concrete, glass, foliage and more). The sun, clouds in the forest, fog, light
  shafts and night fixtures create the mood. No external texture or model files are needed.
- **Thread-safe, local, plain files.** No account, no cloud, no telemetry. Projects are plain
  `*.housewright.json` files and photos are PNG files on your disk.
- **House library.** 13 bundled house templates, from a craftsman bungalow and a timber A-frame
  retreat to a barndominium shop house, a mid-century pavilion and a blank custom lot. Each has
  its own material theme, site preset, furnished rooms, standard cameras and a rendered thumbnail.
  Open the House Library from the top bar or with `Ctrl+Shift+O`, filter and search, open any
  house as an editable copy, preview it straight in 3D, or save your own project as a template.
- **Tested and measured.** 701 headless checks in 12 test files, a real-app interaction check,
  12 screenshots from the running app and nine measured render benchmark runs. Numbers and limits
  are in [Performance](#performance) and [docs/PERFORMANCE.md](docs/PERFORMANCE.md).

---

## Screenshots

All screenshots come from the running app on a 1920x1080 display. They are regenerated with
`DISPLAY=:0 scripts/capture_shots.sh`.

| | |
| --- | --- |
| ![Plan workspace](docs/screenshots/01-plan.png) **Plan** — oatmeal drawing board on the left, live 3D companion view on the right. | ![Invalid move preview](docs/screenshots/02-plan-edit-validation.png) **Invalid move preview** — the drop is shown in amber and the reason is explained before anything is committed. |
| ![Walkthrough approach](docs/screenshots/03-walkthrough-approach.png) **Walkthrough: Approach** — cedar, dark standing-seam gable roof, broad deck and the path in. | ![Walkthrough kitchen](docs/screenshots/04-walkthrough-kitchen.png) **Walkthrough: Kitchen** — the sight line past the island and dining table to the living room and deck. |
| ![Night deck](docs/screenshots/05-walkthrough-night-deck.png) **Night on the deck** — interior and deck fixtures take over from the sun. | ![Photo Mode](docs/screenshots/06-walkthrough-photo-mode.png) **Photo Mode** — the interface stays visible while you frame; capture hides it. |
| ![Build View complete](docs/screenshots/07-build-complete.png) **Build View: Complete** — the finished cabin with layer controls, timeline and notes. | ![Build View framing section](docs/screenshots/08-build-framing-section.png) **Build View: framing with section plane** — the roof is off and the house is sliced open. |
| ![Cutaway reveal](docs/screenshots/09-build-cutaway-reveal.png) **Cutaway reveal** — fixed deck camera at golden hour while the section plane sweeps west. | ![First-run tour](docs/screenshots/12-first-run-tour.png) **First-run tour** — seven short steps guide you through the app. |
| ![Deck photo](docs/screenshots/10-photo-deck-golden-1920x1080.png) **Photo Mode export: deck at golden hour**, 1920x1080. | ![Kitchen photo](docs/screenshots/11-photo-kitchen-golden-1920x1080.png) **Photo Mode export: kitchen**, 1920x1080 with depth of field. |

---

## Requirements

- **Godot 4.8 stable** (standard or mono build). Developed and tested with
  `4.8.stable.mono.official` from `/snap/bin/godot-4` on Linux.
- A **Vulkan** capable GPU. Forward+ is the only renderer used. Developed and tested on an NVIDIA
  GeForce RTX 5060 Ti with Vulkan 1.4.357.
- Linux for the bash launcher and install scripts (`bash`, `rsync`). The Godot project itself is
  not tied to a Linux-only API and should open in Godot 4.8 on other systems, but only Linux was
  tested.
- A display for the app, screenshots and the benchmark. Tests run headless.

No other libraries, add-ons or download steps are needed. The repository does not include a Godot
binary and does not include an exported binary.

---

## Run from the repository

```bash
# Start the app with the launcher (uses /snap/bin/godot-4, godot4 or godot)
scripts/housewright

# Skip the first-run tour for this session
scripts/housewright -- --skip-tour

# Force the tour again
scripts/housewright -- --tour

# Or call Godot directly
godot --path .
```

The launcher uses `HOUSEWRIGHT_GODOT` if it is set (for example
`HOUSEWRIGHT_GODOT=/opt/godot/godot`), otherwise `/snap/bin/godot-4`, `godot4` or `godot`.

On first start from a clean checkout Godot builds its import cache. If you run tests or scripts
headless before the app has ever run, build the cache first:

```bash
godot --headless --path . --import
```

The repo also contains `packaging/linux/housewright.desktop`, a desktop-entry template that starts
this checkout. The next section describes the fuller per-user install.

---

## Install for your user (Linux)

```bash
packaging/linux/install.sh
```

The script needs no root rights and installs:

| What | Where |
| --- | --- |
| App files (copy of this repository without `.git` and docs/perf logs) | `~/Applications/Housewright` |
| Command | `~/.local/bin/housewright` |
| Applications-menu entry | `~/.local/share/applications/housewright.desktop` |
| Icons | `~/.local/share/icons/hicolor/`: SVG in `scalable/apps/`, PNG at 32/48/64/128/256 px in `<size>x<size>/apps/`, installed as icon theme name `housewright` |
| Desktop icon | `~/Desktop/housewright.desktop` |

After installing, start Housewright from the desktop icon, the applications menu, or the command
`housewright`. To remove the install, delete those five paths. Your projects and photos in the
Housewright user data folder (see [Projects and files on disk](#projects-and-files-on-disk)) are
not touched.

Notes:

- The app folder is `~/Applications/Housewright` and **not** under `~/.local/share`. The Godot
  snap cannot read hidden folders in your home directory, so the app must live outside them. The
  small command wrapper in `~/.local/bin` is a plain shell script and can be hidden.
- Set `HOUSEWRIGHT_APP_DIR` to install the app somewhere else, for example
  `HOUSEWRIGHT_APP_DIR=$HOME/Tools/Housewright packaging/linux/install.sh`.
- Re-running the script updates the installed copy in place.

---

## First-run tour

On a normal launch Housewright opens the **House Library** (template gallery) so you can resume the
current project or pick any bundled house immediately. `-- --skip-tour` suppresses the gallery and
tour (used by the automation scripts) and `-- --tour` starts the tour directly. The seven-step tour
lasts about a minute and a quarter; it auto-advances, and you can step with Back / Next, the left
and right arrow keys, Enter for Next, or Esc to leave the tour.

1. **One cabin, three views** — Plan, Walkthrough and Build View show the same editable project.
2. **Move the partition** — the bedroom partition slides 0.35 m south; its doors travel with it,
   room areas update, and the 3D view previews the move live.
3. **Step into the kitchen** — the kitchen bookmark, orbit and walk controls, and the light
   presets.
4. **Open the construction view** — Build View, a section plane and a ghosted envelope.
5. **Rewind the build** — scrub the timeline back to Framing and forward again.
6. **Save and reopen** — the app saves the changed project to `user://projects/tour-woodland-cabin.housewright.json`,
   reopens it, and shows the partition and areas survived the round trip.
7. **Golden hour cutaway** — the camera fixes on the deck while the section plane sweeps across
   the cabin, then stays pinned so you can keep exploring.

Replay the tour from **Menu → Replay Tour**. `-- --tour` forces it on start and `-- --skip-tour`
skips it for that session.

---

## The three workspaces

### Plan

- A drawing board on an oatmeal-paper background with a live 3D companion view beside it.
- Click to select a wall, opening, room label or piece of furniture. The same object highlights in
  the 3D view and the other way round.
- Drag a wall, opening or furnishing to move it. Walls snap, and openings stay attached to their
  wall. While you drag, the room areas update as a preview.
- An invalid drop (for example a partition that would remove the bath's enclosed floor area) shows
  in amber with the reason and is rejected. The project stays unchanged.
- The inspector accepts exact values for the selected object, so you can type sizes and positions.
- **Measure** shows distances; **Fit** reframes the board; **Compare** overlays the current project
  with the last saved version.
- **Display units** switch between imperial and metric. Values are only converted for display;
  stored geometry stays in metres.
- Room areas are derived from the walls every time the plan changes. They are never stored as
  truth.
- **Furniture library** adds furniture, plants and light fittings. New items can be dragged,
  rotated with `R`, edited or removed.
- **Tools:** Select, Measure, Wall, Opening (door, window, slider, plain opening), Stair (straight,
  L-shaped, U-shaped, winder) and MEP (node or run). The MEP tool cycles node and run kinds with
  `K`. New walls must join existing walls at both ends.
- **Levels:** pick the active level. Walls, rooms and openings are edited on that level; other
  levels show as a faint ghost.
- **Underlays:** import a floor-plan image, move, scale, rotate, lock, calibrate two points to a
  known distance, and trace over it. The optional AI trace asks a local vision endpoint for a wall
  and opening preview; you review it before it is committed.
- **Split 3D:** a docked 3D view beside the plan (switch it in the Plan toolbar).
- **IRC Check:** runs the advisory validator and lists findings; clicking one focuses it on the
  plan. Clashes can also be shown as markers on the plan.
- Pan with the middle mouse button or Space-drag, zoom with the scroll wheel.
- **Undo / Redo** in the top bar (or `Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y`) cover every edit,
  including MCP tool calls.

### Walkthrough

- **Orbit:** drag to orbit, right-drag to pan, scroll to zoom. Click any wall, opening or
  furniture piece to select it.
- **First person:** walk with `W` `A` `S` `D` or the arrow keys, hold `Shift` to hurry, and look
  with the mouse. Collision lets you pass through doors, onto the deck and down the steps; glass
  sliders, windows and deck railings block you.
- **Bookmarks:** Approach, Kitchen, Living Room and Deck.
- **Lighting:** Daylight, Golden Hour or Night. Lighting never changes geometry or measurements.
- **Walk speed** slider and the effects switches are on the right panel.
- **Global illumination:** Ambient (the preset look), SDFGI or VoxelGI. VoxelGI bakes at runtime
  and is skipped in the Plan workspace and the Edit preset.
- **Solar study:** enable it and set latitude, longitude, date and north angle; drag the time
  scrubber or press Play day. The sun altitude and azimuth are shown live. With solar off, the
  lighting preset is untouched.
- **360° panorama:** renders six cube faces into an equirectangular PNG (default 4096×2048).
- **Photo Mode:** `H` or the button.

### Build View

- **Timeline:** Site, Foundation, Framing, Rough-ins, Finishes, Complete. Play and pause with the
  buttons or `Space`, step frame by frame, scrub the bar, or click a stage stop to jump.
  - **Tour** mode blends layers smoothly between stages.
  - **Inspection** mode snaps to the stage stops for a clean look at each stage.
- **Layers:** Site, Foundation, Framing, Services, Envelope, Finishes, Furnishings. Each layer can
  be **Show**, **Ghost** (a cool dithered overlay that still reads against solid layers), **Hide**
  or **Iso** (isolate: every other layer is hidden). Click **Iso** again to leave isolation.
  Services has sub-switches for Electrical, Plumbing and HVAC.
- **MEP CHECK:** the left panel shows a clash list (with an overlay toggle), the electrical
  summary (circuits, load, wire length, overload flag) and the IRC findings.
- **BOM & Cost:** the Takeoff tab lists every material line item with quantities and unit prices,
  editable prices, a live cost delta and CSV/JSON export.
- **Roof off** hides the roof and ceilings in 3D only. The plan and the project do not change.
- **Section plane:** enable it and drag its position, choose the X or Z axis, and pin it. Finished
  rooms and the illustrative frame stay readable on opposite sides of the cut, and the clipped
  edge is highlighted. A **section** only changes what the renderer draws.
- **Watch the reveal** runs a five-second fixed-camera sweep at Golden Hour, then pins the section
  so you can keep exploring.
- **Notes and legend** explain the current stage or the isolated layer and list the layer colours
  with the disclaimer that framing, foundation and service routes are illustrative.

---

## Controls and shortcuts

| Action | Control |
| --- | --- |
| Switch workspace | Plan / Walkthrough / Build View tabs in the top bar |
| Undo | `Ctrl+Z` or the Undo button |
| Redo | `Ctrl+Shift+Z`, `Ctrl+Y` or the Redo button |
| Plan: cycle MEP node/run kind (MEP tool) | `K` |
| Save | `Ctrl+S` or **Menu → Save** |
| Save As / Open | **Menu → Save As…**, **Menu → Open…** |
| Open the demo cabin | **Menu → Open Demo Cabin** |
| Replay the tour | **Menu → Replay Tour** |
| Help and controls | `F1` or **Menu → Help & Controls** |
| Credits | **Menu → Credits** |
| Reduce Motion | **Menu → Reduce Motion** |
| Quit | **Menu → Quit** |
| Graphics quality | **Quality** button in the top bar |
| Plan: pan / zoom | Middle-drag or Space-drag / scroll wheel |
| Plan: rotate new or selected furnishing | `R` |
| Walkthrough: orbit / pan / zoom | Drag / right-drag / scroll wheel |
| Walkthrough: first-person walk | `W` `A` `S` `D` or arrow keys, `Shift` to hurry |
| Walkthrough: Photo Mode | `H` or the Photo Mode button; `Esc` leaves it |
| Build View: play / pause | `Space` or the play button |
| Tour card: Back / Next / leave | Left arrow / Right arrow or Enter / `Esc` |
| Close dialogs and menus | `Esc` |

---

## Photo Mode

Press `H` in Walkthrough (or click **Photo Mode**). The top bar, left panel and 3D overlays are
hidden so only the render remains.

- Frame the shot with drag, right-drag pan and scroll zoom.
- **Exposure** from −2.0 to +2.0 EV.
- **Field of view** slider.
- **Depth of field** switch, **Focus distance** from 0.6 m to 20 m, **Aperture** from f/1.4 to
  f/16.
- **Resolution:** 1920x1080, 2560x1440 or 3840x2160.
- **Capture PNG** renders the frame, saves it and checks the saved image (size, no interface) before
  reporting success. The file is written to the Housewright exports folder as
  `housewright-photo-<date>-<time>-<width>x<height>.png`.

The two clean exports in [Screenshots](#screenshots) were produced by this capture path on the
1920x1080 display and reported as verified 1920x1080 PNGs.

---

## Graphics, lighting and quality presets

- **Renderer:** Godot Forward+ on Vulkan. No other renderer is used.
- **Materials:** procedural PBR materials built in code: cedar siding and trim, dark standing-seam
  roof, charcoal window frames and glass, oak floors, plaster, tile, concrete, stone and foliage.
  All materials share one shader with per-instance clip, ghost, fade and selection support. Glass
  uses its own transparent shader.
- **Light:** a directional sun with soft shadows (4096 shadow map), a tuned per-lighting profile for
  Daylight, Golden Hour and Night, interior and deck fixtures at night, and a forest-site
  environment with instanced trees (132 in the demo project), terrain, path, rocks and
  undergrowth. Wind sway and other motion stop when Reduce Motion is on or the preset is Edit.
- **Effects switches:** Shadows, Ambient occlusion, Bloom, Fog, Light shafts and Reflections. Depth
  of field is controlled in Photo Mode.
- **Quality presets** (top bar). They change rendering only and never change geometry or
  measurements:

  | Preset | Label | MSAA |
  | --- | --- | --- |
  | Edit | Responsive editing | off |
  | Showcase | Full atmosphere | 2x |
  | Capture | Slow, highest quality | 4x |

  FXAA and debanding are on in all presets.

---

## Projects and files on disk

- **Save** (`Ctrl+S`) writes the current project. A project that has never been saved goes to the
  Housewright projects folder as `user://projects/woodland-cabin.housewright.json`. **Save As…**
  lets you pick any writable location; saving inside the app's own `res://` folder is refused.
- **Open…** loads any `*.housewright.json` file. Loading runs the schema migration path and keeps a
  backup of the older file when a migration happens.
- Saving is atomic (write, then replace), so a failed write does not destroy the previous file.
- **Missing assets or materials** are reported with a message and drawn as a safe striped
  placeholder in 3D. The project is never silently changed.
- **The demo project** is also stored in the repository as
  `projects/woodland-cabin.housewright.json` (kept as a schema 1 file so loading exercises the
  migration to schema 2; 7 walls, 14 openings, 48 furniture items). Regenerate it with
  `scripts/export_demo.gd`.
- **Bundled house templates** live in `projects/*.housewright.json` and are listed in
  `projects/catalog.json` (13 entries: 12 houses plus a blank custom lot). Opening one from the
  House Library loads a dirty-tracked editable copy in `user://projects/` and never changes the
  bundled file. Your own templates are saved to `user://templates/`.
- **Photo exports** go to `user://exports/`. Imported glTF furniture and underlay images are copied
  to `user://assets/` and `user://underlays/`. Edited unit prices are saved to
  `user://unit_prices.json`; the default price catalog is `assets/data/unit_prices.default.json`.
- **Local MCP server:** off by default. Turn it on in the menu (**Menu → AI & MCP → MCP server**)
  or set the port there. It listens on `127.0.0.1` only (default 8765), uses JSON-RPC 2.0 over HTTP
  with `GET /health` and `POST` for requests, and has no authentication. Turn it off when not in use.

Where is `user://` on this machine?

| Install type | User data folder |
| --- | --- |
| Godot snap (this machine) | `~/snap/godot-4/54/.local/share/godot/app_userdata/Housewright/` |
| Regular Godot install | `~/.local/share/godot/app_userdata/Housewright/` |

The folder holds `projects/`, `exports/`, `settings.cfg` (remembers that the tour is done) and
Godot's own logs. The exact snap revision number (`54` here) can differ after a snap refresh.

Project JSON stores vectors as plain arrays (`[x, z]` or `[x, y, z]`). Coordinates are metres:
+X east, +Y up, +Z south (towards the deck). Level heights (`elevation_mm`, `ceiling_height_mm`,
`floor_thickness_mm`) are stored in millimetres. Schema v2 fields: `levels`, `walls`, `openings`,
`rooms`, `furniture`, `decks`, `roofs`, `stairs`, `mepNodes`, `mepRuns`, `underlays`, `cameras`,
`site`, `displayUnits`, plus `levelId` and `entityType` (IFC-style names) on entities. The full
contract, migration chain and command rules are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

---

## Performance

Measured with the real Forward+ renderer on this machine (NVIDIA GeForce RTX 5060 Ti 16 GB, AMD
Ryzen 7 9800X3D, Vulkan 1.4.357, Godot 4.8-stable, Linux). The benchmark uses the real scene view
with the demo project, six fixed camera poses, VSync off, and a render target forced to the exact
size. 2560x1440 and 3840x2160 render offscreen into a larger viewport than the 1920x1080 desktop.

| Preset | Size | MSAA | Avg FPS | Frame avg | p50 | p95 | p99 | VRAM |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Edit | 1920x1080 | off | 333.87 | 3.00 ms | 2.94 ms | 4.43 ms | 4.58 ms | 694 MB |
| Edit | 2560x1440 | off | 224.39 | 4.46 ms | 4.44 ms | 6.88 ms | 7.00 ms | 759 MB |
| Edit | 3840x2160 | off | 125.40 | 7.98 ms | 8.41 ms | 13.76 ms | 15.31 ms | 941 MB |
| Showcase | 1920x1080 | 2x | 281.45 | 3.55 ms | 3.55 ms | 4.77 ms | 4.93 ms | 830 MB |
| Showcase | 2560x1440 | 2x | 190.63 | 5.25 ms | 5.44 ms | 7.24 ms | 7.32 ms | 984 MB |
| Showcase | 3840x2160 | 2x | 103.91 | 9.62 ms | 10.73 ms | 14.99 ms | 15.08 ms | 1415 MB |
| Capture | 1920x1080 | 4x | 270.67 | 3.70 ms | 3.77 ms | 4.81 ms | 4.88 ms | 893 MB |
| Capture | 2560x1440 | 4x | 180.77 | 5.53 ms | 5.76 ms | 7.57 ms | 7.63 ms | 1101 MB |
| Capture | 3840x2160 | 4x | 99.21 | 10.08 ms | 11.18 ms | 15.71 ms | 15.81 ms | 1686 MB |

These numbers were measured on 2026-12-20 16:20–16:22 local time, after the framing and trim
members were batched into MultiMesh instances. The profiled scene has 982 mesh nodes (953 house
meshes plus the rest) in place of 1209 before; 6 MultiMesh batches hold 318 instances. The
isolated framing pose uses 12 draw calls at Edit and 16 at Showcase and Capture, against 305 and
390 before, and per-pose draw calls at Showcase 1080p are about 20 % lower. VRAM is unchanged.

Read these numbers with care:

- They are frame rates **with VSync off**, so they show renderer headroom, not what you see on a
  60 Hz screen.
- The 1440p and 4K runs render **offscreen larger than the window** on a 1080p desktop. Native 4K
  output also pays for desktop compositing, so on-screen 4K FPS can be lower.
- **One run per preset and size**, GPU clocks not locked, timings include the cuts between the six
  poses. Runs vary. Showcase at 4K here has p50 = 10.73 ms and p95 = 14.99 ms; the earlier run
  before batching had p50 = 10.96 ms but a heavy tail at p95 = 34.22 ms (50.34 FPS average). That
  tail did not reproduce, so do not read the +106 % average as a general speed-up. The cause was
  not identified.
- VRAM is the figure Godot reports for its own resources, not total board memory.
- Only this GPU, driver, desktop and demo project were measured. SDFGI/VoxelGI, solar study and
  multi-storey or MEP-heavy projects are not profiled.

Method, per-pose detail, raw JSON and the full list of limits:
[docs/PERFORMANCE.md](docs/PERFORMANCE.md). Raw results: `docs/perf/*.json` and run logs in
`docs/perf/logs/`.

---

## Tests

```bash
scripts/smoke_test.sh
```

This refreshes the Godot import cache and runs the headless suite. The runner starts after the
first frame so the `AppState` autoload exists, then runs each file's checks:

| File | Covers |
| --- | --- |
| `tests/test_geometry.gd` | Demo cabin validity, wall/opening/furniture edits, room areas, unit formatting and parsing, invalid-move rules |
| `tests/test_layers.gd` | Stage stops, layer visibility and isolation, stage-to-layer blending, section and reveal rules, notes and disclaimer |
| `tests/test_walkthrough.gd` | Collision world, walking through doors, blocking glass and railings, deck steps, floor heights, stair climb, bookmark and light data |
| `tests/test_project_io.gd` | Save and load round trip, atomic write, schema migration and backup, rejecting saves into `res://`, missing-asset detection |
| `tests/test_cabin_builder.gd` | Layer and roof tagging in the demo project, preview mode, missing-asset placeholders that do not change the project |
| `tests/test_multistory.gd` | v1→v2 migration, IFC entity types, level geometry, stair solver, stairwell framing cut-outs, collision climb, foundation types, roof solver, incremental rebuilds |
| `tests/test_mep_clash.gd` | MEP sub-layers, MEP builder tags, electrical summary, the four clash rules, MEP takeoff |
| `tests/test_irc.gd` | IRC validator rules on the demo and crafted layouts, diagnostic shape, summary |
| `tests/test_takeoff.gd` | Takeoff quantities, unit prices, price overrides, CSV/JSON export, cost diff |
| `tests/test_interop.gd` | glTF export/import/furniture, DXF, SVG/HTML sheet, underlay import and calibration, vision parser |
| `tests/test_mcp.gd` | JSON-RPC initialize, tools/list, tools/call, command dispatch and undo/redo, error responses |
| `tests/test_templates.gd` | Catalog structure and metadata, all 13 templates (load, geometry, furniture ids, builder, walkthrough spawns, takeoff, IRC, clashes), bundled template loading via AppState, gallery/topbar contract |

Expected summary line: `== 701 tests, 0 failed, 12 files ==`.

Rendering, interaction, Photo Mode, the MCP server over real HTTP and vision-trace output from a
real model are covered separately or not at all: the real-app capture and profile scripts are
below, and the AI trace is tested with a parser suite and a mock endpoint only.

---

## Scripts and tools

| Script | What it does |
| --- | --- |
| `scripts/housewright` | Launcher: finds Godot 4.8 and opens the project in this checkout. Extra arguments after `--` go to the app (`--skip-tour`, `--tour`). |
| `scripts/smoke_test.sh` | Refresh imports and run the headless test suite. |
| `scripts/export_demo.gd` | Writes the built-in cabin to `projects/woodland-cabin.housewright.json` and checks that it parses back. Run with `godot --headless --path . -s res://scripts/export_demo.gd`. |
| `scripts/make_icons.gd` | Rasterizes the SVG app icon into the PNG set in `assets/icons/png/` (32 to 256 px). Run with `godot --headless --path . -s res://scripts/make_icons.gd`. |
| `scripts/capture_shots.sh` + `capture_shots.gd` | Drives the real app fullscreen and writes the 12 PNGs in `docs/screenshots/` (expected on a 1920x1080 display). Needs a display: `DISPLAY=:0 scripts/capture_shots.sh`. |
| `scripts/profile.sh` + `profile.gd` | Runs the render benchmark for all three presets at 1080p, 1440p and 4K and writes the JSON reports in `docs/perf/`. Needs a display and takes about 2–3 minutes: `DISPLAY=:0 scripts/profile.sh`. |
| `scripts/validate_projects.gd` | Headless validator for bundled templates (schema, walls, openings, furniture, cameras, builder, takeoff, IRC, clashes, catalog). Run with `godot --headless --path . -s res://scripts/validate_projects.gd [-- --only=id]`. |
| `scripts/render_thumbnails.sh` + `render_thumbnails.gd` | Renders the 13 gallery thumbnails into `assets/thumbnails/` with the real renderer: `DISPLAY=:0 scripts/render_thumbnails.sh` (optional `-- --only=id`). |
| `scripts/generators/` | Deterministic Python generators that write the bundled house templates (shared grid helper in `2a_build_houses.py`, 2B in `2b_lib.py`, 2C generators for the last four). |
| `packaging/linux/install.sh` | Installs the app, command, menu entry, icon and desktop icon for the current user. |
| `packaging/linux/housewright.desktop` | Desktop entry template that starts this checkout. |

---

## Project layout

```
housewright/
├── project.godot              Godot 4.8 project: Forward+, main scene, AppState autoload, shader globals
├── src/
│   ├── core/                  schema, assets, demo cabin, geometry, layers, project IO, store (AppState),
│   │                          stair solver, roof solver, takeoff, IRC validator, clash detector,
│   │                          DXF/sheet export, glTF interop, MCP server, vision trace
│   ├── plan/                  plan view coordinator, renderer, snap, underlay, plan_tools/
│   ├── scene/                 scene view, structure builder, builders/, camera rig, section cut,
│   │                          capture pipeline, environment, materials, mesh kit
│   ├── art/                   furniture models
│   ├── walkthrough/           first-person collision (levels and stairs)
│   └── ui/                    main, top bar, plan workspace, walkthrough panel, build panel,
│                              template gallery, UI kit
├── assets/
│   ├── data/                  default unit-price catalog for the takeoff
│   ├── fonts/                 DM Serif Display and Lato with their licence files
│   ├── icons/                 app icon (SVG source + PNG set in png/)
│   └── thumbnails/            13 rendered gallery thumbnails (PNG, 800×500)
├── projects/                  13 bundled templates + catalog.json (woodland-cabin stays schema 1)
├── tests/                     headless test runner and twelve test files
├── scripts/                   launcher, tests, demo export, screenshots, benchmark,
│                              template validator, thumbnail renderer, generators/
├── packaging/linux/           install script and desktop-entry template
└── docs/
    ├── ARCHITECTURE.md        module contracts, schema v2, command dispatch, MCP contract, visual language
    ├── TEMPLATE_AUTHORING.md  JSON contract, fixture list, material ids and workflow for house templates
    ├── PERFORMANCE.md         benchmark method, results, comparison, limits
    ├── perf/                  nine benchmark JSON reports + run logs
    └── screenshots/           12 screenshots from the running app
```

---

## Scope and limits

- **Education and design exploration only.** Housewright is not a permit drawing, a structural
  design, a code-compliance check, an energy or cost model, or a set of building instructions.
- **Illustrative construction.** Framing, foundation and service routes are simplified teaching
  geometry, not engineered sizes or layouts, and not a construction schedule. The app says so in
  the layer notes, the legend and the Help dialog.
- **One cabin, one storey, one gable roof in the demo.** The demo project is an original
  two-bedroom, one-bathroom single-storey cedar cabin with an open kitchen and living room and a
  broad deck. Room areas and floor cells are derived from the walls and room seeds. Multi-storey,
  stairs, other roof types, foundations and MEP exist in the schema and UI, but no multi-storey
  sample project is shipped and those layouts were not profiled.
- **Checks and costs are advisory.** The IRC validator, clash detector and takeoff are planning
  aids: the IRC rules are an advisory subset, the MEP routes in the demo are illustrative, and
  default unit prices are placeholder values, not quotes. The SVG/DXF sheet says "NOT FOR
  CONSTRUCTION".
- **Approximations.** Clash checks use simple rule geometry (no stairwell cut-outs in the clash
  joist grid, pocket doors recognised by text fields). The DXF framing/foundation lines mirror the
  builder layout rules. The SVG/DXF elevations and section use the first gable roof and the
  lowest level. The AI trace parser forces orthogonal walls, and its accuracy with a real vision
  model is untested; it needs a local OpenAI-compatible endpoint and never applies without your
  approval. No cloud service is used.
- **Local MCP server has no authentication or TLS.** It listens on loopback only; keep it off when
  not in use. It is not reachable from other machines unless you change the code.
- **Roof, section and layers are view state.** Roof-off, ghosting, hiding, isolating and the
  section plane change what is drawn. They do not edit the project.
- **Missing assets** are never invented: an asset that cannot be built is reported and drawn as a
  placeholder, and the project stays unchanged.
- **No cloud, no accounts, no telemetry.** Nothing leaves the machine.
- **No exported binary is included.** Housewright runs from the Godot project through the launcher
  or the per-user install. Export templates were not installed on the build machine, so no
  standalone executable was produced or tested.
- **Linux-first.** The launcher, install script and desktop entry are Linux bash/desktop files. The
  project might run on Windows or macOS with Godot 4.8, but that was not tested.

---

## What was verified

On the build machine (Linux, Godot 4.8.stable.mono, Vulkan on RTX 5060 Ti, 1920x1080 display), in
the running app and with the scripts in this repository:

- **Tests:** the headless suite passes with `701 tests, 0 failed, 12 files` (both `run_tests.gd`
  and `scripts/smoke_test.sh`), with no `FAIL`, `SCRIPT ERROR` or `ERROR` lines in the log.
- **Template library:** all 13 bundled templates pass `scripts/validate_projects.gd` (schema,
  watertight walls, openings, furniture, cameras and walkthrough spawns, builder without missing
  parts, takeoff, zero IRC errors, zero clashes, catalog metadata); `tests/test_templates.gd`
  adds 195 checks. The 13 gallery thumbnails were rendered with the real renderer into
  `assets/thumbnails/`. The startup House Library was checked in a 1400×900 screenshot of the
  running app, and 8 of the 13 thumbnails were reviewed by eye (the rest only passed the
  brightness/variance guard). Opening bundled templates as dirty editable copies is covered by
  the headless suite; clicking a gallery card itself was not driven by an automated UI test.
  The split-level template uses two real levels and a stair; the blank lot shows lot and setback
  markers on the plan.
- **Real-app interaction** (driven in-process against the running app, no mocks):
  - Dragging the bedroom partition 0.35 m south committed the move and marked the project dirty;
    dragging it north was rejected with an explanation toast and the wall did not move.
  - `Ctrl+Z` and `Ctrl+Shift+Z` restored and re-applied the move.
  - Save, Compare against the saved version, and Open all worked through the real top bar
    handlers and file dialogs.
  - Measure worked; placing a plant from the furniture library changed the furniture count from
    48 to 49 and undo returned it to 48.
  - Walkthrough bookmarks (Approach, Deck) and Night lighting switched correctly.
  - Build View overview, framing isolation, Foundation stage and the reveal button ended with the
    pinned section at x = −1.2 and the timeline stopped.
  - The full first-run tour ran to the end and finished in Build View.
  - The run finished with no script errors or engine errors in the log.
- **Photo Mode:** the 1920x1080 exports in `docs/screenshots/` (10 and 11) were verified by the
  capture path as clean 1920x1080 PNGs and were reviewed by eye.
- **Screenshots:** all 12 files in `docs/screenshots/` are 1920x1080 captures from the running app
  and were reviewed by eye. They were taken before the Phase 2–5 additions, so the new panels,
  MCP server, 360° panorama and AI trace have no screenshots yet.
- **Demo project:** `projects/woodland-cabin.housewright.json` was exported, validated and parsed
  back (schema 1, 7 walls, 14 openings, 48 furniture items); loading it migrates to schema 2.
- **New modules (Phase 3–5):** stair and roof solvers, stairwell framing, four foundation types,
  collision stair climb, MEP sub-layers and builder, electrical summary, four clash rules, IRC
  rules, takeoff and price override, DXF/SVG/HTML/glTF export, glTF furniture import, underlay
  calibration, incremental builder rebuilds, JSON-RPC tool calls with shared undo, and the vision
  parser were checked by the headless suite. Command dispatch, IRC, clash, takeoff, vision and MCP
  UI wiring exist in the running app; those new panels and overlays were not reviewed by eye.
- **Benchmark:** nine real renderer runs (three presets × three sizes) refreshed on 2026-12-20
  after batching; results and baseline comparison in [docs/PERFORMANCE.md](docs/PERFORMANCE.md).
- **Local install:** `packaging/linux/install.sh` was run on this machine to rebuild
  `~/Applications/Housewright` from `main`, and the installed `housewright` command started the
  app (Vulkan Forward+ on the RTX 5060 Ti) and exited cleanly with `--quit-after`.

Not verified:

- A second machine, another GPU vendor, Wayland, another desktop size (for example a native 4K
  display), another Godot build (non-snap, non-mono) or another OS.
- A fresh `git clone` on a machine other than this one, and a run with Godot's import cache missing
  followed by the full app start (the installed copy does build its own import cache).
- Repeated benchmark runs for statistics; only one run per preset and size is recorded.
- Windows, macOS and an exported standalone binary.
- Full keyboard-only or screen-reader accessibility. F1, Tab focus and Esc behave normally, but no
  formal accessibility audit was done.
- Large user projects beyond the built-in cabin, multi-storey projects with MEP or glTF imports,
  SDFGI/VoxelGI or solar study performance, or the 360° panorama and sheet exports on other
  machines.
- The MCP server over real HTTP from an external MCP client, and the AI underlay trace with a real
  vision model (parser and mock endpoint only).

---

## Credits and licences

- **Design, code, shaders, materials, 3D models, the Woodland Cabin project, icon, text and
  screenshots:** original work made for Housewright.
- **Engine:** Godot Engine 4.8, MIT licence — https://godotengine.org/license
- **Typefaces:** DM Serif Display (Colophon Foundry for Google Fonts, SIL OFL 1.1) and Lato
  (Łukasz Dziedzic, SIL OFL 1.1). Licence texts sit next to the font files in `assets/fonts/`.
- No third-party models, textures, plans or photographs are included.

Full details: [CREDITS.md](CREDITS.md). The **Credits** dialog inside the app lists the same
sources.

---

## Licence

Housewright is released under the **MIT License**. The full text is in [LICENSE](LICENSE).
Copyright (c) 2026 MothMan (tbwcheatwood-hue).

Third-party components keep their own licences, listed in [CREDITS.md](CREDITS.md):
Godot Engine 4.8 (MIT License), DM Serif Display (SIL OFL 1.1) and Lato (SIL OFL 1.1).

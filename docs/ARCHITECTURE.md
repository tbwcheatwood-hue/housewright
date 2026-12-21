# Housewright architecture and module contracts

Godot **4.8 stable** (Forward+ / Vulkan) is the one engine and one editor. UI and 3D run in one
process, in one project. No web runtime, no second viewport technology.

- Engine binary on this machine: `/snap/bin/godot-4` (v4.8.stable.mono.official).
- Launch: `DISPLAY=:0 /snap/bin/godot-4 --path .`
- Headless tests: `/snap/bin/godot-4 --headless --path . -s res://tests/run_tests.gd`
- Register `class_name` scripts after adding a new file: `/snap/bin/godot-4 --headless --path . --import`
- `res://` is the project. Runtime files (saves, exports, screenshots) go under `user://` or an
  absolute path chosen by the user. Under snap, `Image.save_png("res://...")` fails; use `user://`.
- Coordinates are metres: +X east, +Y up, +Z south (toward the deck). Plan coordinates are
  `Vector2(x, z)`. Project JSON stores vectors as arrays: `[x, z]` or `[x, y, z]`.
- Level records (`levels[]`) store heights in **millimetres** (`elevation_mm`, `ceiling_height_mm`,
  `floor_thickness_mm`) because that is how the schema was specified; all other geometry is metres.
  Use `HWSchema.level_elevation_m(level)`, `level_ceiling_m(level)`, `level_floor_thickness_m(level)`.
- Never mutate `AppState.project` directly. Use `AppState.dispatch_command(op, args)` or
  `AppState.commit_project(next, label, affected)`.
- `AppState` is the autoload in `src/core/store.gd`. Read it as a global `AppState`; never create a
  second store. UI never keeps its own copy of project data.

## Source of truth: schema v2

`AppState.project` is a versioned dictionary (`schemaVersion: 2`). `src/core/cabin.gd` builds the
Woodland Cabin in that format. `projects/woodland-cabin.housewright.json` is kept on disk as a
**legacy v1 file** so the migration path is exercised on every load. `HWProjectIO.migrate()` runs a
deterministic chain (v0/v1 → v1 → v2); loading a legacy file marks `migrated: true` and keeps the
existing backup behaviour. Saving always writes `schemaVersion: 2`.

Key project fields:

- `levels[]`: `{id, name, elevation_mm, ceiling_height_mm, floor_thickness_mm, foundation_type}`.
  `foundation_type` is one of `slab-on-grade`, `pier-and-beam`, `full-basement`,
  `daylight-walkout`. The demo has one level: `main`, 300 mm (finished floor 0.30 m), 2700 mm
  ceiling, 300 mm floor, `slab-on-grade`.
- `levelId` on walls, rooms, furniture, decks, roofs, stairs, MEP nodes/runs and underlays.
  Openings ride with their wall (helper `HWSchema.entity_level_id(project, collection, entity)`).
- `entityType` on every stored entity, using IFC4/OpenBIM-style names: `Wall`, `Slab` (decks),
  `Window`, `Door`, `Opening`, `Roof`, `Stair`, `MEPNode`, `MEPRun`, `Underlay`, `Space` (rooms),
  `Furniture`. `HWSchema.entity_type_of(collection, entity)` derives it.
- `walls[]`: `{id, name, a:[x,z], b:[x,z], thickness, height, kind: exterior|interior, exteriorMaterial, interiorMaterial, accent?, levelId, entityType}`.
- `openings[]`: `{id, wallId, kind: door|window|slider|opening, offset, width, height, sill, label?, swing?, hinge?, gable?}`.
  `offset` is metres from wall `a` to the opening centre.
- `rooms[]`: `{id, name, seed:[x,z], floorMaterial, levelId}`. Areas and bounds are derived.
- `furniture[]`: `{id, type, name, position:[x,z], rotation (radians about Y), width, depth, height, material, elevation?, variant?, collision?, asset?, levelId}`.
  `type: "custom"` with `asset: "user://assets/<file>.glb"` is a glTF-imported item.
- `decks[]`, `roofs[]`, `cameras[]` as before, each with `levelId`.
- `roofs[]` may now hold several records per level. Record fields: `type` (`gable` with `ridgeAxis`
  `x|z`, `shed` with `slopeDir`, `hip`), `baseHeight`, `ridgeHeight`, `overhang`, optional
  `footprint`, `pitch`, warning-free `wings`/multiple records for intersecting valley roofs, and
  `dormers: [{type: gable|shed, position, width, depth, rotation, ridgeHeight, pitch, overhang}]`.
  The demo roof is unchanged (`gable`, `ridgeAxis: "x"`, 3.30 m eave, 5.15 m ridge).
- `stairs[]`: `{id, name, levelId, kind: straight|l-shaped|u-shaped|winder, position:[x,z], rotation, width, run, rise, risers, treads, direction: up|down, landing:{enabled,width,depth}, well:{enabled,width}, handrails, stringers, turn}`.
  Heights are metres above the stair's level floor. `HWSchema.default_stair()` meets IRC limits
  (width 1.0 m, run 3.6 m, 15 risers, 14 treads).
- `mepNodes[]`: `{id, name, levelId, system: electrical|plumbing|hvac, kind, position:[x,z], elevation (metres above level floor, 0 = kind default), rotation?, circuit?, load_w?, notes?}`.
  Node kinds: electrical `panel|outlet|switch|fixture`; plumbing `fixture|supply|drain|stack|cleanout`;
  hvac `equipment|supply-register|return-register|thermostat`.
- `mepRuns[]`: `{id, name, levelId, system, kind, points:[[x,z],...], elevation, diameter_mm?, slope?, circuit?, notes?}`.
  Run kinds: electrical `wire-run`; plumbing `supply-cold|supply-hot|drain|vent`; hvac
  `supply-duct|return-duct`. `slope` is a ratio (0.0208 = 2.08 %, about 1/4 in per ft); drains
  descend from the start elevation by slope × plan distance.
- `underlays[]`: `{id, name, levelId, path, position:[x,z], size:[w,h], rotation, opacity, locked, calibrated?, scale?, origin?}`.
  `position` is the image top-left corner in plan metres. Imported images are copied to
  `user://underlays/`.
- `site`, `displayUnits`, `defaultCameraId`, `planCameraId` as before. `site.lot` (optional
  `{width_ft, depth_ft, front_ft, rear_ft, side_ft}`) lets the plan renderer draw dashed lot and
  setback markers plus a north arrow (used by `blank-custom-lot`).
- `materialTheme` (one of `woodland_timber`, `craftsman_warm`, `modern_farmhouse`, `mid_century`,
  `desert_hacienda`, `barndominium_industrial`, `urban_brick`) and `environmentPreset` (one of
  `woodland`, `suburban_lawn`, `alpine_ridge`, `desert_mesa`, `coastal_meadow`, `urban_lot`) are
  optional top-level metadata. Themes are a render-time palette overlay in `HWMats` (project JSON
  keeps base `HWAssets` material IDs); `HWEnvironment` reads the preset and falls back to
  `woodland`. Unknown values fall back safely.
- Scene graph: `_preview_mode`, `displayUnits` etc. are never stored as project truth.

## State (AppState) and commands

Readable fields: `project`, `preview`, `preview_issues`, `preview_valid`, `past`, `future`,
`baseline_project`, `file_path`, `dirty`, `selection` (`{kind,id}`), `workspace`
(`plan|walkthrough|build`), `build`, `view`, `ui`, `last_change`, `camera_request`.

Signals: `state_changed`, `project_changed(reason)`, `build_changed`, `view_changed`,
`selection_changed`, `workspace_changed(ws)`, `camera_requested(request)`,
`toast_requested(kind,text)`, `cutaway_finished`.

**One transactional command layer** (`AppState.dispatch_command(op, args) -> {ok, error, detail}`):
every mutating operation validates its input, builds a changed project duplicate and commits
through `commit_project()`. UI edits, plan tools and the MCP server share this one function and
therefore one undo stack (`undo()`, `redo()`, `can_undo()`, `can_redo()`, `undo_label()`,
`redo_label()`). Ops (`HWSAppState.COMMAND_NAMES` / `store.gd`): `add_level`, `update_level`,
`remove_level`, `set_active_level`, `upsert_wall`, `remove_wall`, `place_opening`, `update_opening`,
`remove_opening`, `place_furniture`, `move_furniture`, `remove_furniture`, `place_stair`,
`remove_stair`, `place_mep`, `remove_mep`, `upsert_underlay`, `remove_underlay`.

UI state additions: `ui.activeLevelId` (active plan level; `set_active_level(id)`),
`ui.planTool` (plan tool id, see below), `ui.clashOverlay`, `ui.splitView` (default true),
`ui.aiTrace` (last AI trace settings). Build state additions: `build.mep = {electrical, plumbing,
hvac: "show"|"hide"}` (`Layers.set_mep_visible`, `AppState.set_mep_visible`).
View state additions: `view.giMode` (`ambient|sdfgi|voxel`, default `ambient`), `view.solar`
(`{enabled, latitude_deg, longitude_deg, date, time_h, north_deg}`, default disabled). View and UI
state are never written into the saved project document.

## Module map

### `src/core/`
- `schema.gd` (`HWSchema`): constants, level/entity helpers, `default_stair`, `default_mep_node`,
  `default_mep_run`, `default_underlay`, `normalise_v2`.
- `cabin.gd` (`HWCabin`): builds the demo Woodland Cabin in schema v2.
- `project_io.gd` (`HWProjectIO`): load/save, migration chain, backup, missing-asset scan.
- `store.gd` (`HWSAppState`, autoload `AppState`): state, undo/redo, command dispatch, view/build/ui
  setters.
- `geometry.gd` (`HWGeometry`): room flood fill, validation, wall/opening/furniture edits,
  `exterior_bounds`, `format_*`, plus level-aware helpers `walls_for_level(project, level_id)`,
  `level_bounds`, `level_elevation`, `level_ids`, `compute_rooms(project, level_id := "")`
  (empty = legacy all-walls behaviour). `validate_project` groups wall checks per level, so walls
  on different levels may overlap in plan.
- `stair_solver.gd` (`HWStairSolver`): `solve(stair)` → `{ok, errors, treads, risers, landings,
  flights, stringer_lines, handrail_segments, walk_path, footprints, stairwell_rects, ...}`,
  `default_record(kind, id, level_id, position, rotation, opts)`. Plan frame: run direction
  `(cos rot, -sin rot)`, right `(sin rot, cos rot)`; heights are local metres above the level floor.
- `roof_solver.gd` (`HWRoofSolver`): plane-envelope roof solver. `solve(project, roof, level)`,
  `solve_all(project, level)`, `height_at(blocks, x, z)`. Returns `facets`, `ridges`, `hips`,
  `valleys`, `eaves`, `gable_walls`, `dormers`, `area_m2`, `ceiling_area_m2`, `missing`.
- `layers.gd` (`HWLayers`): seven base layers (`site, foundation, framing, services, envelope,
  finishes, furnishings`), stages, and MEP sub-layers (`MEP_LAYERS = [electrical, plumbing, hvac]`,
  `default_mep_state`, `mep_state`, `mep_visible`, `mep_patch`, `set_mep_visible`).
- `takeoff.gd` (`HWTakeoff`): live BOM and cost from the builder's `members[]` plus project
  geometry. `compute(project, opts)`, `load_prices(override_path)`, `save_user_prices(prices,
  path)`, `diff(previous, current)`, `to_csv`, `to_json`, `export_csv`, `export_json`. Catalog:
  `assets/data/unit_prices.default.json` (22 editable placeholder prices, not quotes); user override
  `user://unit_prices.json`. Lumber is grouped by nominal size and even-foot stock length (8–24 ft),
  waste defaults 7 % lumber / 10 % sheet goods. Demo baseline: 27 line items, $37,469.83.
- `irc_validator.gd` (`HWIRCValidator`): advisory, toggleable rule engine (15 rules in
  `rule_catalog()`), `validate(project, opts := {})` → typed diagnostics `{id, rule, severity,
  code_ref, title, message, entity_id, entity_kind, level_id, world_rect, suggested_fix}`,
  `summary(diagnostics)`. Covers bedroom egress (R310.1), hallway width (R311.6), exterior/interior/
  bath doors and door swing, stairs (R311.7), kitchen triangle/aisle, bathroom fixture clearances
  (R307.1). It never blocks edits or changes the project.
- `clash_detector.gd` (`HWClashDetector`): MEP vs structural clash checks, `detect(project, opts)`,
  `summary`, `rule_catalog`. Rules: `clash.drain_stack_beam`, `clash.recessed_fixture_ceiling_joist`,
  `clash.duct_header`, `clash.electrical_pocket_door`. Structural obstacles are derived with the
  builders' layout rules (0.6 m floor joist module, pier-and-beam beams, wall plates and headers,
  ceiling members on the roof builder's 0.62 m module). Pocket doors are recognised by door text
  fields (the schema has no pocket flag).
- `dxf_export.gd` (`HWDxfExport`): R12/AC1009 ASCII DXF. `build_dxf(project, opts)`,
  `export_dxf(project, path, opts)`. Layers: `A-WALL, A-DOOR, A-WIND, A-GLAZ, A-FURN, A-STAIR,
  S-FRAME, S-FOUND, A-DIMS, A-ANNO, M-E-LEC, M-E-PLB, M-E-HVAC`. Framing/foundation plan lines are
  derived from the builders' layout rules (not read from `members[]`); keep them in sync if those
  builders change. Elevations/section in the SVG sheet still use the first gable roof.
- `sheet_export.gd` (`HWSheetExport`): A3 landscape permit-style sheet. `build_svg`, `export_svg`,
  `export_html` (print CSS `@page`). Contains scaled plan, room names/areas, door/window tags and
  schedule, room schedule, dimension strings, scale bar, north arrow, south and east elevations,
  section A-A, title block with "NOT FOR CONSTRUCTION".
- `gltf_interop.gd` (`HWGLTFInterop`): runtime glTF 2.0 via `GLTFDocument`/`GLTFState`.
  `export_glb(project, path, opts)` (`opts.layer_modes`, `opts.roof_off`, `opts.preview`),
  `import_glb(path)`, `import_furniture(asset_path, display_name)` (copies to `user://assets/`),
  `place_imported_furniture(asset_path, name, position, rotation, elevation, level_id)` (commits a
  `custom` furniture item through `dispatch_command("place_furniture")`).
- `mcp_server.gd` (`HWMCPPServer`): localhost HTTP + JSON-RPC 2.0 tool server (contract below).
- `vision_trace.gd` (`HWVisionTrace`): optional local OpenAI-compatible vision client.
  `build_payload`, `parse_response(content, project, underlay, opts)` → preview `walls`/`openings`
  (never applied), async `trace(...)` (HTTPRequest, timeout, friendly errors), `apply_preview`.
  Default endpoints: Ollama `http://127.0.0.1:11434/v1/chat/completions`, LM Studio
  `http://127.0.0.1:1234/v1/chat/completions`. The parser forces walls orthogonal (project
  validation rejects angled walls). Tested with a parser suite and a mock endpoint only, not with a
  real vision model.

### `src/plan/`
- `plan_view.gd` (`HWPlanView`): thin coordinator. Keeps the public surface used by
  `plan_workspace.gd`, `main.gd` and `capture_shots.gd` (`world_to_screen`, `screen_to_world`,
  `set_tool`, `set_placement_type`, `current_placement`, `cancel_interaction`, `fit_view`, signals).
  New API: IRC overlay (`set_irc_enabled`, `set_irc_diagnostics`, `focus_irc`, `irc_selected_id`,
  signal `irc_diagnostic_clicked`), clash overlay (`set_clash_overlay`, `set_clash_diagnostics`,
  `focus_clash`, `clash_selected_id`, signal `clash_clicked`), underlay calibration
  (`begin_underlay_calibration`, `cancel_underlay_calibration`, signals
  `underlay_calibration_picked`, `underlay_calibration_cancelled`).
- `plan_renderer.gd`: all 2D drawing (layers, rooms, walls, openings, furniture, stairs, MEP,
  overlays, ghost levels, IRC/clash markers, calibration guide).
- `plan_snap.gd` (`HWPlanSnap`): grid, endpoint, axis/angle, perpendicular, T-junction line snap,
  ghost-level endpoints.
- `plan_underlay.gd` (`HWPlanUnderlay`): underlay draw/drag/lock, `import_image_file`,
  `calibration_args` (2-point scale calibration).
- `plan_tools/`: `tool_base.gd` (`HWPlanTool`), `wall_tool.gd`, `opening_tool.gd`, `stair_tool.gd`,
  `measure_tool.gd`, `mep_tool.gd`. Tool ids (`AppState.ui.planTool` / `plan_view.set_tool`):
  `select`, `measure`, `wall`, `opening`, `opening-door`, `stair`, `stair-l-shaped`,
  `stair-u-shaped`, `stair-winder` (aliases `stair-l`, `stair-u`), `mep`, `mep-plumbing`, `mep-hvac`.
  The MEP tool cycles node/run kinds with **K**; the stair tool places the kind named by the tool id.

### `src/scene/`
- `cabin_builder.gd` (`HWCabinBuilder`): compatibility facade. `build_house(parent, project,
  opts)`, `begin_session(parent, project, opts)`, `subsystem_fingerprint`.
- `structure_builder.gd` (`HWStructureBuilder`): orchestrator. `full_build(parent, project, opts)`,
  `begin(parent, project, opts)` → session with `update(project, opts) -> result`, `last_result()`,
  `dispose()`. Result: `{root, pickables, all_meshes, bounds, missing_parts, members, stats, rebuilt}`.
  Node layout: `HouseRoot/foundation`, `HouseRoot/level_<id>/{walls, openings, floors, framing,
  stairs, roof, deck, services, furnishings}`, `HouseRoot/Missing_<id>` for missing-asset
  placeholders. Incremental rebuilds are driven by per-subsystem fingerprints
  (`walls:<level>`, `openings:<level>`, `floors:<level>`, `framing:<level>`, `stairs:<level>`,
  `roof:<level>`, `deck:<level>`, `services:<level>`, `furnishings:<level>`, `foundation`). Moving
  furniture rebuilds only `furnishings:<level>`; moving an interior wall leaves roof and foundation
  nodes untouched. `rebuilt` lists the keys that were rebuilt in the last `update()`.
- `builders/`: `foundation_builder.gd`, `framing_builder.gd` (joists, studs, plates, headers; cuts
  stairwell openings and adds doubled trimmer and header joists), `roof_builder.gd` (solver-driven
  facets, seams, fascia, gables, rafters, ridges, hips, valleys), `mep_builder.gd` (project MEP
  entities plus the demo's illustrative routes; `electrical_summary(project)` → circuits, load,
  wire length, `over_capacity`), `stair_builder.gd` (`HWStairBuilder.build(container, project,
  level_id, level, opts) -> {members, missing}`), `deck_builder.gd`, `build_batch.gd`
  (`HWBuildBatch`, MultiMesh buffer), `member_log.gd` (`HWMemberLog`).
- **MultiMesh batching:** repeated framing and trim members (studs, plates, headers, sills, joists,
  rim, rafters, roof seams, deck cables/rails/framing) are written into `MultiMesh` buffers
  (`RenderingServer.multimesh_set_buffer`) as `MultiMeshInstance3D` nodes, one batch per (level,
  layer, roof flag, material). The demo has 6 batches / 318 instances. Batch nodes are in
  `all_meshes`, tagged like every other mesh, and are not pickable. Layer, ghost, section and
  animation controls still work per batch because Godot 4.8 applies
  `set_instance_shader_parameter` to the whole `MultiMeshInstance3D`.
- **Member metadata** (`result.members`, Phase 2 takeoff input): one entry per generated member
  with `{id, member, category, material ("lumber"|"concrete"), nominal, thickness_in, width_in,
  width_mm, depth_mm, length_m, board_feet, levelId, system, layer, roof}`; concrete entries add
  `volume_m3`. Demo: 248 members, 3234.18 board feet, 27.439 m³ concrete.
- Mesh metadata on every geometry node: `hw_layer`, `hw_roof`, `hw_kind` (`wall|opening|furniture|
  room|roof|deck|stair|mep|none`), `hw_id`, `hw_pickable`, plus `hw_system`
  (`electrical|plumbing|hvac`) on every services mesh and `hw_mep_kind` on project MEP entities.
- `scene_view.gd` (`HWSceneView`): coordinator. Keeps `set_project`, `set_build`, `set_view`,
  `set_selection`, `set_workspace`, `apply_camera_pose`, `get_camera_pose`,
  `start_cutaway_reveal`, `stop_cutaway_reveal`, `is_reveal_playing`, `capture_photo`,
  `capture_panorama(photo := {})`, `get_render_info`, `reset_perf`, `set_input_enabled`,
  `set_clash_overlay`, `clash_marker_count`, signals `camera_moved`, `object_picked`,
  `cutaway_finished`, `photo_exported`. Holds a full and a preview `HWStructureBuilder` session.
  Applies layer/MEP sub-layer visibility, section clip, ghosting, fade and selection per mesh.
- `camera_rig.gd` (`HWCameraRig`): orbit, first-person walk (passes the walker's foot height as
  `reference_y` into collision), photo, scripted transitions, bookmarks.
- `section_cut.gd` (`HWSectionCut`): section plane globals and reveal sweep.
- `capture_pipeline.gd` (`HWCapturePipeline`): verified photo PNG capture and 360° panorama
  (6 cube faces into a 3x2 atlas at 90° FOV, GPU equirectangular projection, default 4096×2048,
  about 2 s on the test GPU).
- `environment.gd` (`HWEnvironment`): forest/site generation, lighting presets, and the
  lighting study: `apply_view_extras(env, sun, world_root, sky_mat, view, workspace, quality,
  bounds, project)` applies GI mode and solar override. GI modes: `ambient` (default: current
  preset look), `sdfgi`, `voxel` (runtime `VoxelGI.bake()`, cached on `world_root` by project hash;
  skipped in Plan workspace and edit quality). Solar: `solar_position(latitude, longitude,
  day_of_year, hour, north_offset_deg)` → `{altitude_deg, azimuth_deg}` drives sun direction,
  colour and energy; solar is skipped in Plan workspace; with solar off the preset sun is untouched.
- `materials.gd` (`HWMats`): cached PBR materials; per-instance shader uniforms for clip role,
  ghost, fade and selection. `get_material(id)`, `get_missing_material()`.
- `src/art/furniture.gd` (`HWFurniture`): procedural catalog; custom glTF items (`type: "custom"`
  or non-empty `asset`) load through `HWGLTFInterop.import_glb`, fit the item footprint, and fall
  back to a neutral block if a model is broken. Missing files keep the placeholder path.

### `src/walkthrough/collision.gd` (`HWCollision`)
- `build(project)` → `{project, rects (legacy flat), house_rect, deck_poly, steps, levels:
  [{id, elevation, house_rect, rects}], stairs: [{id, level_id, base_y, top_y, kind, direction,
  rise, bounds, walk, flights, half_width, rail_rects}]}`.
- `resolve_move(world, position, delta, radius := 0.24, reference_y := NAN)`,
  `floor_height_at(world, position, reference_y := NAN)`,
  `spot_blocked(world, position, radius := 0.24, reference_y := NAN)`.
- With `NAN` the functions behave as v1. A numeric `reference_y` (the walker's foot height):
  on a stair corridor within `STAIR_STEP_MAX` (0.45 m) of the ramp height, the ramp wins and the
  walker follows it up or down (rails block sideways); otherwise the candidate floor nearest to
  `reference_y` wins among level floors, deck/steps and grade. Walls block on the level nearest
  `reference_y`. Split-level offsets resolve by reference height.

### `src/ui/`
- `main.gd`: layout, workspace switching, toast (fixed wrapped-label sizing), split-view docking
  in Plan (`ui.splitView`; the 3D view sits docked on the right and updates live from plan drags).
- `plan_workspace.gd`: Plan toolbar (Units, Split 3D toggle, IRC Check button and findings panel),
  plan host, underlay panel/calibration dialog wiring.
- `build_panel.gd`: scrollable left panel with Tour/Inspection sequence, seven layer rows, MEP
  sub-rows (Electrical/Plumbing/HVAC), section controls, timeline, legend, "MEP CHECK · CLASHES &
  ELECTRICAL" block, BOM & Cost tab (line items, totals, live delta, waste %, editable unit prices,
  Export CSV / Export JSON).
- `walkthrough_panel.gd`: scrollable right panel with graphics quality, photo settings, Global
  Illumination mode selector, Solar Study (lat/lon, date, north, time scrubber, Play day, live
  altitude/azimuth readout), and the 360° panorama PNG button.
- `topbar.gd`: tabs, undo/redo, quality, menu (File, Reference/Export/Import: Import Underlay,
  Underlays, Export DXF/SVG/HTML, Import glTF Furniture; AI & MCP: MCP server toggle, MCP port,
  AI: Trace underlay), and the `MCP off` / `MCP on :<port>` status pill.
- `uikit.gd`: tokens and helpers; all panels are pure-code and styled with UIKit.

## Template library and House Library gallery

- `projects/catalog.json`: `{catalogVersion: 1, templates: [{id, name, style, tagline, file,
  thumbnail, area_sqft, bedrooms, bathrooms, stories, footprint_label, environment_preset,
  material_theme, featured_cameras, tags}]}`. 13 entries: 12 houses (including the demo
  `woodland-cabin`, kept as schema v1 on disk for migration coverage) plus `blank-custom-lot`.
  `area_sqft` is the computed interior room area. Tags include the gallery filter tokens
  (`Single-Story`, `Multi-Level`, `Modern`, `Traditional`, `Compact / ADU`, `Shop & Garage`,
  `Custom / Blank`).
- `src/core/project_catalog.gd` (`HWProjectCatalog`): `load_catalog()`, `entries()`, `find(id)`,
  `find_by_file(path)`, `default_id()`, `is_bundled_path(path)`, `user_templates_dir()`,
  `list_user_templates()`, `template_meta_from_project(project, path)`, `slug(text)`.
  `src/core/project_io.gd` adds `save_user_template(project, name)` and `user_template_path(name)`;
  `backup_path()` refuses `res://` so loading bundled files never writes into the app folder.
- `AppState.open_template(template_id_or_path, opts)` loads a bundled template as a dirty-tracked
  editable working copy: `file_path` points under `user://projects/`, `dirty = true`, undo/redo,
  selection, preview and camera state are reset. `opts`: `workspace` (`plan|walkthrough|build`),
  `preview_walkthrough`, `defer_camera`. `save_as_custom_template(name)` writes the current
  project to `user://templates/<slug>.housewright.json` without touching `file_path`/`dirty`.
- `src/ui/template_gallery.gd` (`HWTemplateGallery`): full-rect overlay above the top bar with a
  paper panel, responsive card grid (thumbnails from `res://assets/thumbnails/<id>.png`, fallback
  initials tile), filter pills, live search, "My Saved Templates" from `user://templates/`, and
  "Save Current as Template…". Signals `closed`, `template_opened(id)`. API: `open_gallery()`,
  `close_gallery()`, `refresh()`, `is_open()`. Opening a card calls `AppState.open_template(id)`
  or the walkthrough-preview option. `HWTopBar` emits `library_requested` from the "Library / New
  House" button and the menu; `main.gd` opens the gallery on normal startup, toggles it with
  `Ctrl+Shift+O`, closes it with Esc, and keeps `--skip-tour` overlay-free for automation.
- Material themes (`src/scene/materials.gd`): `THEMES` overrides base material ids per theme and
  adds procedural patterns (`clapboard`, `shingle`, `board_batten`, `brick`, `terrazzo`,
  `tile_floor`, `tile_roof`, `steel_rib`, `stucco`, `walnut_panel`). `HWMats.set_theme(id)`,
  `current_theme()`, `theme_ids()`, `has_theme(id)`, `material_def_for(id, theme_id)`;
  `scene_view._rebuild_house`/`_rebuild_env` call `set_theme` from `project.materialTheme`.
- Site presets (`src/scene/environment.gd`): `preset_ids()`, `has_preset(id)`, `preset_of(project)`.
  `woodland` is unchanged; `suburban_lawn`, `alpine_ridge`, `desert_mesa`, `coastal_meadow` and
  `urban_lot` build their own terrain, vegetation, driveways/street/massing cues with site-only
  materials. Subtle sky/fog tweaks for alpine/desert/coastal happen in `apply_view_extras` only
  when solar is not applied.
- Procedural furniture (`src/art/furniture.gd`): 48 known types in `HWFurniture.KNOWN_TYPES`,
  `has_type(id)`, `known_types()`. New fixtures include `garage-door`, `workbench`, `tool-cabinet`,
  `utility-sink`, `washer`, `dryer`, `sectional-sofa`, `media-console`, `fireplace`, `barstool`,
  `dining-bench`, `king-bed`, `twin-bed`, `bunk-bed`, `closet-shelving`, `double-vanity`,
  `freestanding-tub`, `shower`, `porch-column`, `patio-dining`, `firepit`, `pergola`. Unknown
  types build a visible neutral placeholder box.
- Template authoring workflow: deterministic Python generators in `scripts/generators/` write
  `projects/<id>.housewright.json`; `scripts/validate_projects.gd` (headless) validates bundled
  templates (`--only=id,id` or `--file=res://...`); `scripts/render_thumbnails.sh` (+ `.gd`) renders
  the 800×500 thumbnails with the real renderer (needs a display). Contract and fixture list:
  `docs/TEMPLATE_AUTHORING.md`.

## Local MCP / JSON-RPC server (`HWMCPPServer`)

- Off by default. `start(port := 8765)` / `stop()` / `is_running()` / `port()` / `last_error()` /
  `poll()` (the top bar calls `poll()` from `_process`; `_exit_tree` stops the server). Binds
  **127.0.0.1 only**, port range 1024–65535.
- Transport: HTTP/1.1 with `Content-Length` bodies (max 1 MiB), 5 s idle timeout, connection closed
  after each response. `GET /` or `/health` returns a service JSON. `POST` (any path) carries
  JSON-RPC 2.0. `OPTIONS` returns 204, `PUT` returns 405. CORS `*` for local browser clients.
  There is no authentication or TLS; keep it on loopback.
- JSON-RPC methods: `initialize` (echoes the requested `protocolVersion`, else `2025-03-26`),
  `notifications/*` (202 empty), `ping`, `tools/list`, `tools/call`. Errors: `-32700` parse,
  `-32600` invalid request, `-32601` unknown method, `-32602` invalid params. Tool failures return
  `{isError: true, content: [{type: "text", text: <JSON>}]}`.
- Tools (12): `get_project_state()`, `add_level({id?, name?, elevation_mm?, ceiling_height_mm?,
  floor_thickness_mm?, foundation_type?, index?})`, `upsert_wall({id?, name?, a, b, thickness?,
  height?, kind?, exteriorMaterial?, interiorMaterial?, levelId?, featured?})`,
  `place_opening({wallId, kind, offset, width, height, sill?, label?, swing?, hinge?, gable?})`,
  `place_stair({position, kind?, rotation?, run?, rise?, risers?, treads?, direction?, width?,
  handrails?, landing?, well?, levelId?})`, `place_mep({system, kind, type: node|run, position?,
  points?, elevation?, rotation?, circuit?, load_w?, diameter_mm?, slope?, levelId?, name?})`,
  `run_irc_validation({level_id?})`, `run_clash_detection({level_id?})`,
  `get_bom_takeoff({include_sections?, waste_pct?, sheet_waste_pct?})`,
  `capture_view({width?, height?, path?})`, `undo()`, `redo()`.
- Mutations call `AppState.dispatch_command()`; `undo`/`redo` use `AppState.undo()/redo()`, so MCP
  edits and UI edits share one undo stack.
- Pure handlers for tests: `handle_http(method, path, body, app)`, `handle_jsonrpc(body, app)` and
  async `handle_jsonrpc_async`/`handle_http_async`. `capture_view` needs rendered frames and is
  served only over the running HTTP server or the async handler; the sync handler returns a clear
  `isError`.

## Tests and verification

Headless suite: **701 checks in 12 files**, run by `tests/run_tests.gd` (auto-discovers
`tests/test_*.gd`, runs deferred after the first frame so the `AppState` autoload exists):

| File | Checks | Covers |
| --- | ---: | --- |
| `test_geometry.gd` | 117 | geometry, rooms, validation, edits |
| `test_walkthrough.gd` | 47 | collision, floor heights, doors, railings |
| `test_interop.gd` | 46 | glTF export/import/furniture, DXF, SVG/HTML sheet, underlay import/calibration, vision parser |
| `test_takeoff.gd` | 41 | BOM quantities, prices, overrides, CSV/JSON, cost diff |
| `test_layers.gd` | 40 | seven layers, stages, visibility, demo validation |
| `test_mcp.gd` | 39 | JSON-RPC initialize/tools/list/tools/call, mutations + undo/redo, errors |
| `test_multistory.gd` | 60 | v1→v2 migration, IFC types, level geometry, stairs, stairwell framing, collision climb, foundations, roof solver, incremental rebuilds |
| `test_irc.gd` | 33 | IRC rules on the demo and crafted layouts |
| `test_project_io.gd` | 33 | load/save, migration, backups, missing assets |
| `test_mep_clash.gd` | 29 | MEP sub-layers, MEP builder tags, electrical summary, clash rules, MEP takeoff |
| `test_cabin_builder.gd` | 21 | builder layers, preview, placeholders, roof flag, bounds |
| `test_templates.gd` | 195 | catalog structure, all 13 templates (load, geometry, furniture, builder, walkthrough spawns, takeoff, IRC, clashes), AppState.open_template/edit-copy behavior, gallery/topbar contract |

```bash
/snap/bin/godot-4 --headless --path . --import
./scripts/smoke_test.sh                       # imports + runs the full suite
DISPLAY=:0 scripts/profile.sh                 # 9-run perf matrix → docs/perf/*.json
DISPLAY=:0 /snap/bin/godot-4 --path . --skip-tour
```

Tests must leave no files behind and must not depend on a display. Visual checks use
`scripts/capture_shots.gd` and `docs/screenshots/`.

## Known limits

- `.gltf` import copies sibling buffers/images; remote URIs and `..` paths are skipped.
- The SVG/DXF elevations and section use the first gable roof and the lowest level only; multi-level
  walls appear in the plan/DXF entities but not in the sheet elevations.
- DXF framing/foundation plan lines mirror builder layout rules; update `dxf_export.gd` if
  `framing_builder.gd`, `foundation_builder.gd` or `roof_builder.gd` layout rules change.
- Takeoff stud spacing is fixed at 0.6 m (the builder's value; reported as `meta.stud_oc_mm`).
- Sheet and finish quantities use the whole-project rooms/walls; framing members are filtered by
  level through `members`.
- Clash geometry is a documented approximation (no stairwell cut-outs in the floor joist grid,
  horizontal ceiling members at the roof ceiling line, pocket doors by text fields).
- `vision_trace` accuracy with a real VLM is untested; `apply_preview` commits walls in one
  commit and openings after, so a rejected opening can leave committed walls (reported in errors).
- The MCP server rejects chunked request bodies and has no authentication.

## Visual language

- Oatmeal paper `#F2ECDF`, card `#F8F4EC`, deep paper `#E9E1D1`, ink `#1F2B24`,
  forest `#18221C`, forest-2 `#24342B`, forest-3 `#32483B`, amber `#D49E4D`,
  moss `#546B54`, terracotta `#B85C42`.
- Display type: DM Serif Display (headlines, room names, large numbers). Text/UI: Lato.
- 3D frame: dark and unobtrusive; overlays are dark glass panels with quiet warm highlights.
- No neon dashboard styling. No emoji icons. Labels always pair with colour.
- Motion: smooth, interruptible, stable horizon/exposure. `view.reducedMotion` disables scripted
  transitions, wind and flashy effects.

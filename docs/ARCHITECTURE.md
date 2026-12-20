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
- Never mutate `AppState.project` directly. Build a changed duplicate and call
  `AppState.commit_project(next, label, affected)`.
- `AppState` is the autoload in `src/core/store.gd`. Read it as a global `AppState`; never create a
  second store. UI never keeps its own copy of project data.
- Agents must only edit files they own. Shared contracts in `src/core/schema.gd`,
  `assets.gd`, `geometry.gd`, `cabin.gd`, `layers.gd`, `store.gd`, `uikit.gd` are lead-owned unless
  the agent assignment says otherwise. If a contract needs to change, report it instead of editing a
  peer's file.

## Source of truth

`AppState.project` is a versioned dictionary (`schemaVersion: 1`). `src/core/cabin.gd` builds the
Woodland Cabin in that same format. Derived data — room areas, meshes, collision, layers, stage
visibility — is recomputed from it and is never stored back as truth.

Key project fields:

- `walls[]`: `{id, name, a:[x,z], b:[x,z], thickness, height, kind: exterior|interior, exteriorMaterial, interiorMaterial, accent?}`.
- `openings[]`: `{id, wallId, kind: door|window|slider|opening, offset, width, height, sill, label?, swing?, hinge?, gable?}`.
  `offset` is metres from wall `a` to the opening centre, so openings ride with a moved wall.
- `rooms[]`: `{id, name, seed:[x,z], floorMaterial}`. Areas, cells and bounds are derived by
  `HWGeometry.compute_rooms(project)`.
- `furniture[]`: `{id, type, name, position:[x,z], rotation (radians about Y), width, depth, height, material, elevation?, variant?, collision?, asset?}`.
  Footprint width is local X, depth is local Z, front faces local +Z when rotation is 0.
  `elevation` is the base height above the finished floor (`HWSchema.FLOOR_Y`).
- `decks[]`: polygon, elevation, thickness, material, railings, steps.
- `roofs[]`: one gable roof, ridge along X, eave height 3.30 m, ridge 5.15 m.
- `cameras[]`: stable bookmark IDs (`cam-plan`, `cam-approach`, `cam-kitchen`, `cam-living`,
  `cam-deck`, `cam-cutaway`).
- `displayUnits`: `imperial` or `metric`. Geometry always stays in metres; only display text converts.

## State (AppState)

Readable fields: `project`, `preview`, `preview_issues`, `preview_valid`, `past`, `future`,
`baseline_project`, `file_path`, `dirty`, `selection` (`{kind,id}`), `workspace`
(`plan|walkthrough|build`), `build`, `view`, `ui`, `last_change`, `camera_request`.

Signals: `state_changed`, `project_changed(reason)` (`load|edit|undo|redo|preview`),
`build_changed`, `view_changed`, `selection_changed`, `workspace_changed(ws)`,
`camera_requested(request)`, `toast_requested(kind,text)`, `cutaway_finished`.

Important methods: `reset_to_demo()`, `load_project(project, path)`, `commit_project(next,label,affected)`,
`set_preview(next, issues, valid)`, `clear_preview()`, `preview_wall_move(wall_id, delta)`,
`undo()`, `redo()`, `can_undo()`, `can_redo()`, `undo_label()`, `redo_label()`, `set_selection(kind,id)`,
`set_workspace(ws)`, `focus_bookmark(id, opts)`, `request_camera(pose, opts)`, `set_build(patch)`,
`set_layer_mode(layer, mode)`, `isolate_layer(layer)`, `set_build_mode(mode)`, `set_view(patch)`,
`set_lighting(preset)`, `set_quality(preset)`, `set_photo_mode(open)`, `set_ui(patch)`,
`show_toast(kind,text)`, `mark_saved(snapshot,path)`, `advance_playback(delta)`, `start_tour()`,
`set_tour_step(step)`, `finish_tour()`, `set_reveal_playing(playing)`, `finish_reveal()`.

`build` shape: `{stageIndex: 0..5, playing, mode: tour|inspection, layers: {site..furnishings: show|ghost|hide}, isolated: "", roofOff: false, section: {enabled, axis: x|z, position, pinned, reveal: 0..1}}`.
`view` shape: `{lighting: daylight|golden|night, quality: edit|showcase|capture, effects: {shadows, ao, bloom, fog, dof, lightShafts, reflections}, photoMode, photo: {exposure, fov, dof, focusDistance, fStop, resolution}, cameraMode: orbit|walk, moveSpeed, reducedMotion}`.
`ui` shape: `{activeBookmarkId, planTool, compare, inspector, layerNote, legend, menu, photoOpen, tourActive, tourStep, tourDone, revealPlaying, dialog, toast, toastKind, savedPath, missingAssets, missingMessage?}`.

## Module ownership and APIs

### Plan & Geometry (agent 1)
- Owns `src/core/geometry.gd`, `src/plan/plan_view.gd`, `src/ui/plan_workspace.gd`, `tests/test_geometry.gd`.
- Must keep these `HWGeometry` functions stable: `compute_rooms`, `validate_project`,
  `validate_opening`, `apply_wall_move`, `apply_opening_edit`, `apply_furniture_move`,
  `remove_object`, `furniture_footprint`, `format_area`, `format_length`, `parse_length`,
  `find_*`. Agent 1 may add functions and improve tests.
- `HWPlanWorkspace` (`src/ui/plan_workspace.gd`) extends `Control`, full rect, root
  `mouse_filter = IGNORE`. It draws the oatmeal paper drawing board on the left (about 52% of the
  window width, starting under the 66 px top bar, with a small margin) and leaves the right side
  transparent so the live 3D scene shows through.

### Construction Layers & Timeline (agent 2)
- Owns `src/core/layers.gd` (baseline exists; keep the public API stable), `src/ui/build_panel.gd`,
  `tests/test_layers.gd`.
- `HWBuildPanel` extends `Control`, full rect, root `mouse_filter = IGNORE`. Left glass panel, bottom
  timeline ribbon, layer controls, section controls, Tour/Inspection switch, notes and legend.
  Signal: `reveal_requested()` for the "Watch the reveal" action.

### Graphics, Materials & Lighting (agent 3)
- Owns `src/scene/scene_view.gd` (`HWSceneView`), `src/scene/materials.gd` (`HWMats`), and any helper
  shaders under `src/scene/`.
- `HWMats.get_material(id: String) -> Material` returns a cached PBR material for a material ID from
  `HWAssets`. Unknown IDs return the fallback material and must not crash. All materials use a
  spatial shader that supports per-instance uniforms for clip role, ghost, fade and selection.
  `HWMats` also provides `get_missing_material()`.
- `HWSceneView` extends `Control`, full rect, contains a `SubViewportContainer` + `SubViewport` with
  the 3D world, and connects to `AppState` signals itself in `_ready()`.
- Public API: `set_project(project, preview_project)`, `set_build(build)`, `set_view(view)`,
  `set_selection(selection)`, `set_workspace(ws)`, `apply_camera_pose(pose, duration, immediate, mode, bookmark_id)`,
  `get_camera_pose() -> Dictionary`, `start_cutaway_reveal(duration := 5.0, from_pos := 9.5, to_pos := -1.2)`,
  `stop_cutaway_reveal()`, `is_reveal_playing() -> bool`, `capture_photo(width, height, photo: Dictionary) -> Dictionary`
  (coroutine), `get_render_info() -> Dictionary`, `reset_perf()`, `set_input_enabled(bool)`.
- Signals: `camera_moved(pose)`, `object_picked(kind, id)`, `cutaway_finished`, `photo_exported(result)`.
- Calls `HWCabinBuilder.build_house(parent, project)` and `HWEnvironment.build_environment(parent, project)`.

### Cabin & Environment Art (agent 4)
- Owns `src/scene/cabin_builder.gd` (`HWCabinBuilder`), `src/scene/environment.gd` (`HWEnvironment`),
  `src/art/furniture.gd` (`HWFurniture`), `src/art/mesh_kit.gd` (`HWMeshKit`), `tests/test_cabin_builder.gd`.
- Builds every 3D object from the project dictionary. Uses `HWMats.get_material(id)` for materials.
- Every mesh node carries metadata: `hw_layer` (one of `site, foundation, framing, services,
  envelope, finishes, furnishings`), `hw_roof` (bool), `hw_kind` (`wall|opening|furniture|room|
  roof|deck|site|none`), `hw_id` (stable object ID, or `""`), `hw_pickable` (bool).
- `build_house(parent, project) -> Dictionary` returns `{root, pickables, bounds, missing_parts}`;
  it clears `parent` first and never touches the forest.
- `build_environment(parent, project) -> Dictionary` returns `{root, ...}`; instanced trees,
  terrain, path, rocks and undergrowth. It is rebuilt only when site data changes.
- Missing asset references produce a visible placeholder plus an entry in `missing_parts`; they
  never crash and never edit the project.
- Must not synthesize structural specifications. If an assembly cannot be generated for a layout
  (for example an unsupported angled wall or missing roof), omit it and list it in `missing_parts`.

### Walkthrough & Capture (agent 5)
- Owns `src/walkthrough/collision.gd` (`HWCollision`), `src/ui/walkthrough_panel.gd`
  (`HWWalkthroughPanel`), `tests/test_walkthrough.gd`.
- `HWCollision.build(project)` returns a world; `resolve_move(world, position: Vector2, delta: Vector2, radius := 0.26) -> Vector2`;
  `floor_height_at(world, position: Vector2) -> float`; `spot_blocked(world, position: Vector2, radius := 0.26) -> bool`.
  Doors pass; glass sliders and closed windows block; deck railings block except the steps.
- `HWWalkthroughPanel` extends `Control`, full rect, root `mouse_filter = IGNORE`, connects to
  `AppState`. Signal: `photo_save_requested()`. Method: `show_photo_result(result: Dictionary)`.
- SceneView uses `HWCollision` for first-person movement.

### Desktop UX & Packaging (agent 6)
- Owns `src/core/project_io.gd` (`HWProjectIO`), `src/ui/topbar.gd` (`HWTopBar`), `scripts/*.sh`,
  `packaging/linux/*`, `CREDITS.md`, and the first draft of `README.md` (lead finalizes numbers).
- `HWProjectIO`: `save_project(project, path) -> Dictionary`, `save_project_as(project)`, `open_project()`,
  `load_path(path) -> Dictionary`, `default_dir() -> String`, `atomic_write_json(path, data) -> bool`,
  `backup_path(path) -> String`, `find_missing_assets(project) -> Array`, `migrate(data) -> Dictionary`.
- `HWTopBar` extends `Control`, top wide, height 66. Builds logo, project title, workspace tabs
  (Plan / Walkthrough / Build View), undo/redo, quality selector/menu with Save, Save As, Open,
  Open Cabin, Replay Tour, Help, Credits, Reduce Motion and Quit. Signal: `replay_tour_requested()`.
- Launchers and desktop shortcut are created in the repo only; do not install them on the machine.

### Lead (integration)
- Owns `project.godot`, schema, assets, cabin, store, uikit, `src/ui/main.gd`, tour overlay, QA,
  screenshots and measurements.

## Visual language

- Oatmeal paper `#F2ECDF`, card `#F8F4EC`, deep paper `#E9E1D1`, ink `#1F2B24`,
  forest `#18221C`, forest-2 `#24342B`, forest-3 `#32483B`, amber `#D49E4D`,
  moss `#546B54`, terracotta `#B85C42`.
- Display type: DM Serif Display (headlines, room names, large numbers). Text/UI: Lato.
- 3D frame: dark and unobtrusive; overlays are dark glass panels with quiet warm highlights.
- No neon dashboard styling. No emoji icons. Labels always pair with colour.
- Motion: smooth, interruptible, stable horizon/exposure. `view.reducedMotion` disables scripted
  transitions, wind and flashy effects.

## Verification commands

```bash
/snap/bin/godot-4 --headless --path . --import
/snap/bin/godot-4 --headless --path . -s res://tests/run_tests.gd
DISPLAY=:0 /snap/bin/godot-4 --path . --resolution 1600x1000
```

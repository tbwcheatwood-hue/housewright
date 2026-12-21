extends Node
## AppState autoload: the single source of truth for the app session.
## Project edits are commands with undo/redo. Build/view/UI state never edits the project.
## Other modules read these fields and call these methods; they do not keep their own copies.

signal state_changed
signal project_changed(reason: String)
signal build_changed
signal view_changed
signal selection_changed
signal workspace_changed(workspace_id: String)
signal camera_requested(request: Dictionary)
signal toast_requested(kind: String, text: String)
signal cutaway_finished

const Schema = preload("res://src/core/schema.gd")
const Assets = preload("res://src/core/assets.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Cabin = preload("res://src/core/cabin.gd")
const IO = preload("res://src/core/project_io.gd")
const Catalog = preload("res://src/core/project_catalog.gd")

const MAX_HISTORY := 80
const PREFS_PATH := "user://settings.cfg"
const OPENING_KINDS := ["door", "window", "slider", "opening"]
const COMMAND_NAMES := [
	"add_level", "update_level", "remove_level", "set_active_level",
	"upsert_wall", "remove_wall",
	"place_opening", "update_opening", "remove_opening",
	"place_furniture", "move_furniture", "remove_furniture",
	"place_stair", "remove_stair",
	"place_mep", "remove_mep",
	"upsert_underlay", "remove_underlay",
]

var project: Dictionary = {}
var preview: Dictionary = {}
var preview_issues: Array = []
var preview_valid: bool = true
var past: Array = []
var future: Array = []
var baseline_project: Dictionary = {}
var file_path: String = ""
var dirty: bool = false
var selection: Dictionary = {"kind": "", "id": ""}
var workspace: String = "plan"
var build: Dictionary = {}
var view: Dictionary = {}
var ui: Dictionary = {}
const GI_MODES := ["ambient", "sdfgi", "voxel"]
var last_change: Dictionary = {}
var camera_request: Dictionary = {}
var _camera_nonce: int = 0

func _ready() -> void:
	build = Schema.default_build()
	view = Schema.default_view()
	ui = Schema.default_ui()
	_load_prefs()
	reset_to_demo(false)
	# Main calls focus_bookmark once the scene exists.
	call_deferred("_initial_camera")

func _initial_camera() -> void:
	if workspace == "plan":
		focus_bookmark(str(project.get("planCameraId", "cam-plan")), {"immediate": true, "duration": 0.0, "lighting": false})

func _load_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) != OK:
		return
	ui["tourDone"] = bool(cfg.get_value("ui", "tourDone", false))
	view["reducedMotion"] = bool(cfg.get_value("ui", "reducedMotion", false))
	view["quality"] = str(cfg.get_value("view", "quality", "showcase"))
	if not Schema.QUALITY_PRESETS.has(view["quality"]):
		view["quality"] = "showcase"

func _save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "tourDone", bool(ui.get("tourDone", false)))
	cfg.set_value("ui", "reducedMotion", bool(view.get("reducedMotion", false)))
	cfg.set_value("view", "quality", str(view.get("quality", "showcase")))
	cfg.save(PREFS_PATH)

# ---------------------------------------------------------------------------
# Project lifecycle
# ---------------------------------------------------------------------------

func reset_to_demo(mark_dirty: bool = false) -> void:
	var demo: Dictionary = Cabin.build()
	load_project(demo, "")
	if mark_dirty:
		dirty = true
		state_changed.emit()

func load_project(p: Dictionary, path: String = "", opts: Dictionary = {}) -> void:
	_load_state(p, path, opts, false)

func _load_state(p: Dictionary, path: String, opts: Dictionary, initial_dirty: bool) -> void:
	## Shared load path for load_project() and open_template(): full teardown of session state,
	## fresh build/view/ui state, a new project dictionary and a camera request reset.
	var prev_workspace := workspace
	project = _normalise(p.duplicate(true))
	preview = {}
	preview_issues = []
	preview_valid = true
	past = []
	future = []
	baseline_project = project.duplicate(true)
	file_path = path
	dirty = initial_dirty
	selection = {"kind": "", "id": ""}
	last_change = {}
	camera_request = {}
	_camera_nonce += 1
	var keep_reduced := bool(view.get("reducedMotion", false))
	var keep_tour_done := bool(ui.get("tourDone", false))
	build = Schema.default_build()
	view = Schema.default_view()
	view["reducedMotion"] = keep_reduced
	ui = Schema.default_ui()
	ui["tourDone"] = keep_tour_done
	var ws := str(opts.get("workspace", "plan"))
	if bool(opts.get("preview_walkthrough", false)):
		ws = "walkthrough"
	if not ["plan", "walkthrough", "build"].has(ws):
		ws = "plan"
	workspace = ws
	if workspace == "walkthrough":
		view["cameraMode"] = "walk"
		ui["activeBookmarkId"] = _walkthrough_camera_id()
	else:
		ui["activeBookmarkId"] = str(project.get("planCameraId", "cam-plan"))
	ui["activeLevelId"] = Schema.first_level_id(project)
	_refresh_missing_assets()
	_save_prefs()
	project_changed.emit("load")
	selection_changed.emit()
	build_changed.emit()
	view_changed.emit()
	if workspace != prev_workspace:
		# Loading can change the workspace without going through set_workspace();
		# listeners (plan overlay, 3D view, main) still need the transition signal.
		workspace_changed.emit(workspace)
	state_changed.emit()
	if not bool(opts.get("defer_camera", false)):
		call_deferred("_camera_after_load")

func _walkthrough_camera_id() -> String:
	## Camera used when jumping straight into the 3D walkthrough: the default camera if it is a
	## walk camera, else the first walk camera, else the default camera.
	var fallback := str(project.get("defaultCameraId", project.get("planCameraId", "cam-plan")))
	var cam: Dictionary = Geometry.find_camera(project, fallback)
	if not cam.is_empty() and str(cam.get("mode", "")) == "walk":
		return fallback
	for c in project.get("cameras", []):
		if c is Dictionary and str((c as Dictionary).get("mode", "")) == "walk":
			var cid := str((c as Dictionary).get("id", ""))
			if cid != "":
				return cid
	return fallback

func _camera_after_load() -> void:
	var walk_ws := workspace == "walkthrough"
	var bookmark := _walkthrough_camera_id() if walk_ws else str(project.get("planCameraId", "cam-plan"))
	focus_bookmark(bookmark, {
		"immediate": true,
		"duration": 0.0,
		"lighting": walk_ws,
		"apply_camera_mode": walk_ws,
	})

# ---------------------------------------------------------------------------
# Template library
# ---------------------------------------------------------------------------

func open_template(template_id: String, opts: Dictionary = {}) -> Dictionary:
	## Opens a bundled template (catalog id), a user template id, or a project file path.
	## Bundled templates are read-only: they open as editable working copies whose file_path is
	## under user://projects and whose dirty flag is set, so Save writes user storage only.
	## opts: workspace ("plan"|"walkthrough"|"build"), preview_walkthrough (bool),
	## defer_camera (bool). Returns {ok, project, path, source, bundled, dirty, message}.
	var key := template_id.strip_edges()
	var source_path := ""
	var entry: Dictionary = Catalog.find(key)
	if not entry.is_empty():
		source_path = str(entry.get("file", ""))
	elif key.begins_with("res://") or key.begins_with("user://") or key.begins_with("/"):
		source_path = key
	elif key != "":
		for u in Catalog.list_user_templates():
			if u is Dictionary and str((u as Dictionary).get("id", "")) == key:
				entry = u
				source_path = str(entry.get("file", ""))
				break
	if source_path == "":
		return {"ok": false, "project": {}, "path": "", "source": "", "bundled": false, "dirty": false, "message": "That template was not found: %s." % key}
	var res: Dictionary = IO.load_path(source_path)
	if not bool(res.get("ok", false)):
		return {"ok": false, "project": {}, "path": "", "source": source_path, "bundled": false, "dirty": false, "message": str(res.get("message", "Could not open that template."))}
	var loaded: Dictionary = res.get("project", {})
	var bundled := Catalog.is_bundled_path(source_path)
	var save_path := source_path
	if bundled:
		# Non-destructive editing: save to the user projects folder, never into res://.
		save_path = IO.default_save_path(loaded)
	_load_state(loaded, save_path, opts, bundled)
	var msg := "Opened %s" % str(entry.get("name", source_path.get_file()))
	var missing: Array = res.get("missing", [])
	if not missing.is_empty():
		msg += " · %d missing asset reference(s) shown as placeholders" % missing.size()
	return {
		"ok": true,
		"project": project,
		"path": save_path,
		"source": source_path,
		"bundled": bundled,
		"dirty": dirty,
		"migrated": bool(res.get("migrated", false)),
		"missing": missing,
		"message": msg,
	}

func save_as_custom_template(template_name: String) -> Dictionary:
	## Saves the current project as a custom template under user://templates. The current
	## project's file_path and dirty state are left unchanged.
	var res: Dictionary = IO.save_user_template(project, template_name)
	if bool(res.get("ok", false)):
		show_toast("success", "Saved custom template · %s" % str(res.get("path", "")).get_file())
	else:
		show_toast("error", str(res.get("message", "Could not save the custom template.")))
	return res

func _normalise(p: Dictionary) -> Dictionary:
	## State-level normalisation: schema v2 structure (levels, levelId, entityType, new
	## collections) plus the project defaults the app relies on. Never changes geometry.
	var out: Dictionary = Schema.normalise_v2(p)
	if not out.has("site") or not (out["site"] is Dictionary):
		out["site"] = {"radius": 46.0, "treeCount": 120, "seed": 23, "clearingRadius": 11.6}
	if str(out.get("displayUnits", "")) != "metric":
		out["displayUnits"] = "imperial"
	if str(out.get("materialTheme", "")).strip_edges() == "":
		out["materialTheme"] = "woodland_timber"
	if str(out.get("environmentPreset", "")).strip_edges() == "":
		out["environmentPreset"] = "woodland"
	if str(out.get("planCameraId", "")) == "" and not out["cameras"].is_empty():
		out["planCameraId"] = str(out["cameras"][0].get("id", "cam-plan"))
	if str(out.get("defaultCameraId", "")) == "" and not out["cameras"].is_empty():
		out["defaultCameraId"] = str(out["cameras"][0].get("id", "cam-approach"))
	if int(out.get("schemaVersion", 0)) < Schema.SCHEMA_VERSION:
		out["schemaVersion"] = Schema.SCHEMA_VERSION
	return out

func mark_saved(saved_snapshot: Dictionary, path: String) -> void:
	baseline_project = saved_snapshot.duplicate(true)
	file_path = path
	dirty = project != baseline_project
	ui["savedPath"] = path
	if dirty:
		show_toast("info", "Saved. Newer edits are still unsaved.")
	else:
		show_toast("success", "Saved · %s" % path.get_file())
	state_changed.emit()

func project_snapshot() -> Dictionary:
	return project.duplicate(true)

func _refresh_missing_assets() -> void:
	var missing: Array = []
	for m in Assets.missing_materials(project):
		missing.append(str(m))
	for f in Assets.missing_asset_files(project):
		missing.append(str(f))
	ui["missingAssets"] = missing
	if not missing.is_empty():
		ui["missingMessage"] = "Missing from the asset library: %s. Using a safe placeholder. The project was not changed." % ", ".join(missing)

func missing_assets() -> Array:
	return ui.get("missingAssets", [])

# ---------------------------------------------------------------------------
# Commands and undo/redo
# ---------------------------------------------------------------------------

func commit_project(next: Dictionary, label: String, affected: Dictionary = {}) -> Dictionary:
	## Validates first. Invalid edits are rejected and the last valid project stays untouched.
	var issues: Array = Geometry.validate_project(next)
	var errs: Array = Geometry.errors_only(issues)
	if not errs.is_empty():
		return {"ok": false, "issues": issues, "errors": errs}
	if next == project:
		return {"ok": true, "issues": issues, "errors": [], "unchanged": true}
	past.append({
		"project": project.duplicate(true),
		"label": label,
		"affected": affected.duplicate(true),
		"selection": selection.duplicate(true),
	})
	if past.size() > MAX_HISTORY:
		past.pop_front()
	future.clear()
	project = _normalise(next.duplicate(true))
	preview = {}
	preview_issues = []
	preview_valid = true
	dirty = project != baseline_project
	last_change = {"label": label, "affected": affected.duplicate(true), "at": Time.get_ticks_msec()}
	_refresh_missing_assets()
	project_changed.emit("edit")
	state_changed.emit()
	return {"ok": true, "issues": issues, "errors": []}

func can_undo() -> bool:
	return not past.is_empty()

func can_redo() -> bool:
	return not future.is_empty()

func undo_label() -> String:
	return str(past[past.size() - 1].get("label", "Edit")) if not past.is_empty() else ""

func redo_label() -> String:
	return str(future[future.size() - 1].get("label", "Edit")) if not future.is_empty() else ""

func undo() -> bool:
	if past.is_empty():
		return false
	var entry: Dictionary = past.pop_back()
	future.append({
		"project": project.duplicate(true),
		"label": str(last_change.get("label", "Edit")),
		"affected": last_change.get("affected", {}).duplicate(true),
		"selection": selection.duplicate(true),
	})
	project = entry["project"].duplicate(true)
	last_change = {"label": str(entry.get("label", "Edit")), "affected": entry.get("affected", {}).duplicate(true), "at": Time.get_ticks_msec()}
	selection = entry.get("selection", {"kind": "", "id": ""}).duplicate(true)
	preview = {}
	preview_issues = []
	preview_valid = true
	dirty = project != baseline_project
	_refresh_missing_assets()
	project_changed.emit("undo")
	selection_changed.emit()
	state_changed.emit()
	return true

func redo() -> bool:
	if future.is_empty():
		return false
	var entry: Dictionary = future.pop_back()
	past.append({
		"project": project.duplicate(true),
		"label": str(last_change.get("label", "Edit")),
		"affected": last_change.get("affected", {}).duplicate(true),
		"selection": selection.duplicate(true),
	})
	project = entry["project"].duplicate(true)
	last_change = {"label": str(entry.get("label", "Edit")), "affected": entry.get("affected", {}).duplicate(true), "at": Time.get_ticks_msec()}
	selection = entry.get("selection", {"kind": "", "id": ""}).duplicate(true)
	preview = {}
	preview_issues = []
	preview_valid = true
	dirty = project != baseline_project
	_refresh_missing_assets()
	project_changed.emit("redo")
	selection_changed.emit()
	state_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Transient preview (for drag previews, valid or invalid)
# ---------------------------------------------------------------------------

func set_preview(next: Dictionary, issues: Array = [], valid: bool = true) -> void:
	preview = next.duplicate(true)
	preview_issues = issues.duplicate(true)
	preview_valid = valid
	project_changed.emit("preview")
	state_changed.emit()

func clear_preview() -> void:
	if preview.is_empty() and preview_issues.is_empty():
		return
	preview = {}
	preview_issues = []
	preview_valid = true
	project_changed.emit("preview")
	state_changed.emit()

func effective_project() -> Dictionary:
	return preview if not preview.is_empty() else project

func preview_wall_move(wall_id: String, delta: Vector2) -> Dictionary:
	var next: Dictionary = Geometry.apply_wall_move(project, wall_id, delta)
	var issues: Array = Geometry.validate_project(next)
	var errs: Array = Geometry.errors_only(issues)
	return {"project": next, "issues": issues, "errors": errs, "valid": errs.is_empty()}

# ---------------------------------------------------------------------------
# Selection and workspace
# ---------------------------------------------------------------------------

func set_selection(kind: String, id: String) -> void:
	if str(selection.get("kind", "")) == kind and str(selection.get("id", "")) == id:
		return
	selection = {"kind": kind, "id": id}
	selection_changed.emit()
	state_changed.emit()

func clear_selection() -> void:
	set_selection("", "")

func set_active_level(id: String) -> bool:
	## Active plan level. View state only: it is not written into the project and not undoable.
	if Schema.level_by_id(project, id).is_empty():
		return false
	if str(ui.get("activeLevelId", "")) == id:
		return true
	ui["activeLevelId"] = id
	state_changed.emit()
	return true

func selected() -> Dictionary:
	return selection

func set_workspace(ws: String) -> void:
	if not ["plan", "walkthrough", "build"].has(ws):
		return
	if workspace == ws:
		return
	workspace = ws
	workspace_changed.emit(ws)
	state_changed.emit()

# ---------------------------------------------------------------------------
# Camera requests
# ---------------------------------------------------------------------------

func bookmark_pose(id: String) -> Dictionary:
	var cam: Dictionary = Geometry.find_camera(project, id)
	if cam.is_empty():
		return {}
	return {
		"position": cam.get("position", [0.0, 2.0, 8.0]).duplicate(),
		"target": cam.get("target", [0.0, 1.5, 0.0]).duplicate(),
		"fov": float(cam.get("fov", 50.0)),
	}

func focus_bookmark(id: String, opts: Dictionary = {}) -> void:
	var cam: Dictionary = Geometry.find_camera(project, id)
	if cam.is_empty():
		return
	_camera_nonce += 1
	var duration: float = float(opts.get("duration", 0.0 if bool(opts.get("immediate", false)) else 1.1))
	if bool(view.get("reducedMotion", false)):
		duration = 0.0
		if opts.has("duration") and float(opts.get("duration", 0.0)) > 0.0:
			# Scripted transitions become instant in reduced-motion mode.
			duration = 0.0
	var apply_light: bool = bool(opts.get("lighting", true))
	var cam_light := str(cam.get("lighting", ""))
	var cam_mode := str(cam.get("mode", "orbit"))
	var next_mode := "orbit" if cam_mode != "walk" else "walk"
	var changes := 0
	if apply_light and Schema.LIGHTING_PRESETS.has(cam_light) and view.get("lighting", "") != cam_light:
		view["lighting"] = cam_light
		changes += 1
	if opts.get("apply_camera_mode", workspace == "walkthrough") and view.get("cameraMode", "") != next_mode:
		view["cameraMode"] = next_mode
		changes += 1
	ui["activeBookmarkId"] = id
	camera_request = {
		"nonce": _camera_nonce,
		"bookmarkId": id,
		"pose": {"position": cam.get("position", [0.0, 2.0, 8.0]).duplicate(), "target": cam.get("target", [0.0, 1.5, 0.0]).duplicate(), "fov": float(cam.get("fov", 50.0))},
		"duration": duration,
		"immediate": bool(opts.get("immediate", false)) or duration <= 0.0,
		"mode": next_mode,
		"workspace": workspace,
	}
	camera_requested.emit(camera_request)
	if changes > 0:
		view_changed.emit()
	state_changed.emit()

func request_camera(pose: Dictionary, opts: Dictionary = {}) -> void:
	_camera_nonce += 1
	var duration: float = float(opts.get("duration", 0.0))
	if bool(view.get("reducedMotion", false)):
		duration = 0.0
	camera_request = {
		"nonce": _camera_nonce,
		"bookmarkId": str(opts.get("bookmarkId", "")),
		"pose": pose.duplicate(true),
		"duration": duration,
		"immediate": bool(opts.get("immediate", duration <= 0.0)) or duration <= 0.0,
		"mode": str(opts.get("mode", view.get("cameraMode", "orbit"))),
		"workspace": workspace,
	}
	camera_requested.emit(camera_request)
	state_changed.emit()

# ---------------------------------------------------------------------------
# Build View state (never written into the project document)
# ---------------------------------------------------------------------------

func set_build(patch: Dictionary) -> void:
	var changed := false
	for k in patch:
		match k:
			"stageIndex":
				var v: float = clampf(float(patch[k]), 0.0, 5.0)
				if build.get("mode", "tour") == "inspection":
					v = clampf(round(v), 0.0, 5.0)
				v = snappedf(v, 0.001)
				if not is_equal_approx(float(build.get("stageIndex", 5.0)), v):
					build["stageIndex"] = v
					changed = true
			"playing":
				build["playing"] = bool(patch[k])
				changed = true
			"mode":
				var m := str(patch[k])
				if m in ["tour", "inspection"]:
					if build.get("mode", "") != m:
						build["mode"] = m
						changed = true
					if m == "inspection":
						var snapped: float = clampf(round(float(build.get("stageIndex", 5.0))), 0.0, 5.0)
						if not is_equal_approx(float(build.get("stageIndex", 5.0)), snapped):
							build["stageIndex"] = snapped
							changed = true
						# Exact visibility: any ghost layer becomes shown, all others keep their state.
						for lid in build.get("layers", {}):
							if str(build["layers"][lid]) == "ghost":
								build["layers"][lid] = "show"
			"roofOff":
				if bool(build.get("roofOff", false)) != bool(patch[k]):
					build["roofOff"] = bool(patch[k])
					changed = true
			"isolated":
				var iso := str(patch[k])
				if iso != "" and not Schema.LAYER_IDS.has(iso):
					iso = ""
				if str(build.get("isolated", "")) != iso:
					build["isolated"] = iso
					changed = true
			"layers":
				if not build.has("layers"):
					build["layers"] = {}
				for lid in patch[k]:
					if Schema.LAYER_IDS.has(str(lid)) and ["show", "ghost", "hide"].has(str(patch[k][lid])):
						if str(build["layers"].get(lid, "show")) != str(patch[k][lid]):
							build["layers"][lid] = str(patch[k][lid])
							changed = true
			"mep":
				# MEP sub-layers (electrical, plumbing, hvac): "show" or "hide" per system.
				if not build.has("mep") or not (build["mep"] is Dictionary):
					build["mep"] = {"electrical": "show", "plumbing": "show", "hvac": "show"}
				if patch[k] is Dictionary:
					for sys in patch[k]:
						if not Schema.MEP_SYSTEMS.has(str(sys)):
							continue
						var raw_mep = patch[k][sys]
						var mv := "show" if ((raw_mep is bool and bool(raw_mep)) or str(raw_mep) == "show") else "hide"
						if str(build["mep"].get(str(sys), "show")) != mv:
							build["mep"][str(sys)] = mv
							changed = true
			"section":
				if not build.has("section"):
					build["section"] = Schema.default_build()["section"]
				var sec: Dictionary = build["section"]
				for sk in patch[k]:
					var sv = patch[k][sk]
					match sk:
						"enabled":
							sv = bool(sv)
						"pinned":
							sv = bool(sv)
						"axis":
							sv = "z" if str(sv) == "z" else "x"
						"position":
							sv = snappedf(clampf(float(sv), -12.0, 12.0), 0.001)
						"reveal":
							sv = clampf(float(sv), 0.0, 1.0)
					if sec.get(sk) != sv:
						sec[sk] = sv
						changed = true
	if not changed:
		return
	if not bool(build.get("playing", false)) and not bool(ui.get("revealPlaying", false)):
		pass
	build_changed.emit()
	state_changed.emit()

func set_layer_mode(layer: String, mode: String) -> void:
	if not Schema.LAYER_IDS.has(layer) or not ["show", "ghost", "hide"].has(mode):
		return
	if str(build.get("mode", "tour")) == "inspection" and mode == "ghost":
		mode = "show"
	var patch: Dictionary = {"layers": {layer: mode}}
	if str(build.get("isolated", "")) != "" and str(build.get("isolated", "")) != layer:
		patch["isolated"] = ""
	set_build(patch)

func set_mep_visible(system: String, visible: bool) -> void:
	## Toggle one MEP sub-layer (electrical, plumbing, hvac) in Build View. View state only.
	if not Schema.MEP_SYSTEMS.has(system):
		return
	set_build({"mep": {system: "show" if visible else "hide"}})

func isolate_layer(layer: String) -> void:
	if layer == "" or not Schema.LAYER_IDS.has(layer):
		set_build({"isolated": ""})
		return
	if str(build.get("isolated", "")) == layer:
		set_build({"isolated": ""})
	else:
		set_build({"isolated": layer})

func set_build_mode(mode: String) -> void:
	set_build({"mode": mode})

func set_section_patch(patch: Dictionary) -> void:
	set_build({"section": patch})

func advance_playback(delta: float) -> void:
	## Called each frame by main while build.playing is true.
	if not bool(build.get("playing", false)):
		return
	if bool(ui.get("revealPlaying", false)):
		return
	var speed: float = 0.85
	if bool(view.get("reducedMotion", false)):
		speed = 1.6
	var next_index: float = float(build.get("stageIndex", 5.0)) + delta * speed
	if next_index >= 5.0:
		build["stageIndex"] = 5.0
		build["playing"] = false
		build_changed.emit()
		state_changed.emit()
		return
	# In tour mode keep continuous reveal; inspection snaps to stage stops while playing.
	if str(build.get("mode", "tour")) == "inspection":
		next_index = floorf(next_index)
		if is_equal_approx(next_index, float(build.get("stageIndex", 0.0))):
			return
	build["stageIndex"] = snappedf(next_index, 0.001)
	build_changed.emit()
	state_changed.emit()

# ---------------------------------------------------------------------------
# View state (renderer settings; never affects geometry or measurements)
# ---------------------------------------------------------------------------

func set_view(patch: Dictionary) -> void:
	var changed := false
	for k in patch:
		match k:
			"lighting":
				var v := str(patch[k])
				if Schema.LIGHTING_PRESETS.has(v) and view.get("lighting", "") != v:
					view["lighting"] = v
					changed = true
			"quality":
				var q := str(patch[k])
				if Schema.QUALITY_PRESETS.has(q) and view.get("quality", "") != q:
					view["quality"] = q
					changed = true
					_save_prefs()
			"cameraMode":
				var cm := str(patch[k])
				if cm in ["orbit", "walk"] and view.get("cameraMode", "") != cm:
					view["cameraMode"] = cm
					changed = true
			"photoMode":
				if bool(view.get("photoMode", false)) != bool(patch[k]):
					view["photoMode"] = bool(patch[k])
					changed = true
			"moveSpeed":
				var ms: float = snappedf(clampf(float(patch[k]), 0.4, 2.5), 0.05)
				if not is_equal_approx(float(view.get("moveSpeed", 1.0)), ms):
					view["moveSpeed"] = ms
					changed = true
			"reducedMotion":
				if bool(view.get("reducedMotion", false)) != bool(patch[k]):
					view["reducedMotion"] = bool(patch[k])
					changed = true
					_save_prefs()
			"giMode":
				var gm := str(patch[k])
				if GI_MODES.has(gm) and str(view.get("giMode", "ambient")) != gm:
					view["giMode"] = gm
					changed = true
			"solar":
				if patch[k] is Dictionary:
					var cur: Dictionary = view.get("solar", _default_solar_view()).duplicate(true)
					for sk_v in (patch[k] as Dictionary):
						var sk := str(sk_v)
						var sv = patch[k][sk_v]
						match sk:
							"enabled":
								cur["enabled"] = bool(sv)
							"latitude_deg":
								if _is_number(sv):
									cur["latitude_deg"] = snappedf(clampf(float(sv), -89.9, 89.9), 0.01)
							"longitude_deg":
								if _is_number(sv):
									cur["longitude_deg"] = snappedf(clampf(float(sv), -180.0, 180.0), 0.01)
							"time_h":
								if _is_number(sv):
									cur["time_h"] = snappedf(wrapf(float(sv), 0.0, 24.0), 0.01)
							"north_deg":
								if _is_number(sv):
									cur["north_deg"] = snappedf(clampf(float(sv), -180.0, 180.0), 0.5)
							"date":
								if _valid_solar_date(str(sv)):
									cur["date"] = str(sv).strip_edges()
					if view.get("solar", {}) != cur:
						view["solar"] = cur
						changed = true
			"effects":
				for ek in patch[k]:
					if view.get("effects", {}).has(ek):
						var bv := bool(patch[k][ek])
						if bool(view["effects"][ek]) != bv:
							view["effects"][ek] = bv
							changed = true
			"photo":
				for pk in patch[k]:
					var pv = patch[k][pk]
					match pk:
						"exposure": pv = clampf(float(pv), -3.0, 3.0)
						"fov": pv = clampf(float(pv), 24.0, 95.0)
						"dof": pv = bool(pv)
						"focusDistance": pv = clampf(float(pv), 0.4, 30.0)
						"fStop": pv = clampf(float(pv), 1.4, 16.0)
						"resolution": pv = str(pv) if Schema.PHOTO_RESOLUTIONS.has(str(pv)) else "1920x1080"
					if view["photo"].get(pk) != pv:
						view["photo"][pk] = pv
						changed = true
	if not changed:
		return
	view_changed.emit()
	state_changed.emit()

func set_lighting(preset: String) -> void:
	set_view({"lighting": preset})

func set_quality(preset: String) -> void:
	set_view({"quality": preset})

func set_gi_mode(mode: String) -> void:
	set_view({"giMode": mode})

func set_solar(patch: Dictionary) -> void:
	set_view({"solar": patch})

static func _default_solar_view() -> Dictionary:
	## Mirrors HWEnvironment.DEFAULT_SOLAR (core must not depend on the scene layer).
	return {"enabled": false, "latitude_deg": 44.0, "longitude_deg": -71.5, "date": "2026-06-21", "time_h": 10.0, "north_deg": 0.0}

static func _valid_solar_date(t: String) -> bool:
	var parts := t.strip_edges().split("-")
	if parts.size() != 3 or parts[0].length() != 4:
		return false
	for part in parts:
		if part.length() == 0:
			return false
		for ch in part:
			if ch < "0" or ch > "9":
				return false
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if year < 1900 or year > 2200 or month < 1 or month > 12 or day < 1:
		return false
	var mdays: Array = [31, 29 if (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return day <= int(mdays[month - 1])

func set_photo_mode(open: bool) -> void:
	ui["photoOpen"] = open
	set_view({"photoMode": open, "cameraMode": "orbit"} if open else {"photoMode": false})
	state_changed.emit()

func set_photo_effect(key: String, value) -> void:
	set_view({"photo": {key: value}})

# ---------------------------------------------------------------------------
# UI state (panels, menus, tour, toasts). Never touches saved project geometry.
# ---------------------------------------------------------------------------

func set_ui(patch: Dictionary) -> void:
	var changed := false
	for k in patch:
		if ui.get(k) != patch[k]:
			ui[k] = patch[k]
			changed = true
	if changed:
		state_changed.emit()

func show_toast(kind: String, text: String) -> void:
	ui["toast"] = text
	ui["toastKind"] = kind
	ui["toastAt"] = Time.get_ticks_msec()
	toast_requested.emit(kind, text)
	state_changed.emit()

func dismiss_toast() -> void:
	if str(ui.get("toast", "")) == "":
		return
	ui["toast"] = ""
	state_changed.emit()

func start_tour() -> void:
	ui["tourActive"] = true
	ui["tourStep"] = 0
	ui["layerNote"] = ""
	state_changed.emit()

func set_tour_step(step: int) -> void:
	ui["tourStep"] = step
	state_changed.emit()

func finish_tour() -> void:
	ui["tourActive"] = false
	ui["tourDone"] = true
	ui["tourStep"] = 0
	_save_prefs()
	state_changed.emit()

func set_reveal_playing(playing: bool) -> void:
	ui["revealPlaying"] = playing
	state_changed.emit()

func finish_reveal() -> void:
	ui["revealPlaying"] = false
	build_changed.emit()
	state_changed.emit()
	cutaway_finished.emit()

func set_display_units(units: String) -> void:
	if units != "metric" and units != "imperial":
		return
	if str(project.get("displayUnits", "")) == units:
		return
	# Display-only preference command: goes through undo history but never touches geometry.
	var next := project.duplicate(true)
	next["displayUnits"] = units
	commit_project(next, "Change display units", {})

# ---------------------------------------------------------------------------
# Transactional command dispatch
# One entry point for project mutations. UI edits and external callers (MCP / JSON-RPC)
# share the same validation and the same undo/redo stack through commit_project().
# ---------------------------------------------------------------------------

func dispatch_command(op: String, args: Dictionary = {}) -> Dictionary:
	## Runs one command and returns {ok: bool, error: String, detail: Dictionary}.
	## Mutating ops (undoable through undo()/redo()):
	##   add_level {id?, name?, elevation_mm?, ceiling_height_mm?, floor_thickness_mm?,
	##              foundation_type?, index?} -> detail.id
	##   update_level {id, name?, elevation_mm?, ceiling_height_mm?, floor_thickness_mm?, foundation_type?}
	##   remove_level {id} (refused for the last level or a level that still has entities)
	##   upsert_wall {id?, name?, a?, b?, thickness?, height?, kind?, exteriorMaterial?,
	##                interiorMaterial?, accent?, featured?, levelId?} -> detail.id
	##   remove_wall {id} (also removes the openings attached to it)
	##   place_opening {id?, wallId, kind, offset, width, height, sill?, label?, swing?, hinge?, gable?}
	##   update_opening {id, offset?, width?, height?, sill?, label?, swing?, hinge?, kind?, gable?, wallId?}
	##   remove_opening {id}
	##   place_furniture {id?, type?, name?, position, rotation?, width?, depth?, height?, material?,
	##                    elevation?, levelId?, variant?, collision?, asset?}
	##   move_furniture {id, position?, rotation?}
	##   remove_furniture {id}
	##   place_stair {id?, name?, kind?, position, rotation?, width?, run?, rise?, risers?, treads?,
	##                direction?, landing?, well?, handrails?, levelId?}
	##   remove_stair {id}
	##   place_mep {type: "node"|"run", system, kind, levelId?, ...}
	##               node: position [x, z], elevation?, rotation?, circuit?, load_w?, notes?
	##               run:  points [[x, z], ...], elevation?, diameter_mm?, slope?, circuit?, notes?
	##   remove_mep {id, type?}
	##   upsert_underlay {id?, name?, path?, position?, size?, rotation?, opacity?, locked?,
	##                    calibrated?, scale?, origin?, levelId?}
	##   remove_underlay {id}
	## Non-mutating: set_active_level {id} (view state only, not undoable).
	match op:
		"add_level": return _cmd_add_level(args)
		"update_level": return _cmd_update_level(args)
		"remove_level": return _cmd_remove_level(args)
		"set_active_level": return _cmd_set_active_level(args)
		"upsert_wall": return _cmd_upsert_wall(args)
		"remove_wall": return _cmd_remove_wall(args)
		"place_opening": return _cmd_place_opening(args)
		"update_opening": return _cmd_update_opening(args)
		"remove_opening": return _cmd_remove_opening(args)
		"place_furniture": return _cmd_place_furniture(args)
		"move_furniture": return _cmd_move_furniture(args)
		"remove_furniture": return _cmd_remove_furniture(args)
		"place_stair": return _cmd_place_stair(args)
		"remove_stair": return _cmd_remove_stair(args)
		"place_mep": return _cmd_place_mep(args)
		"remove_mep": return _cmd_remove_mep(args)
		"upsert_underlay": return _cmd_upsert_underlay(args)
		"remove_underlay": return _cmd_remove_underlay(args)
		_: return _cmd_result(false, "Unknown command: %s" % op)

# --- Command helpers ---------------------------------------------------------

func _cmd_result(ok: bool, error: String = "", detail: Dictionary = {}) -> Dictionary:
	return {"ok": ok, "error": error, "detail": detail}

func _do_commit(next: Dictionary, label: String, affected: Dictionary = {}) -> Dictionary:
	var res: Dictionary = commit_project(next, label, affected)
	if not bool(res.get("ok", false)):
		var errs: Array = res.get("errors", [])
		var msg := "The change was rejected."
		if not errs.is_empty() and errs[0] is Dictionary:
			msg = str((errs[0] as Dictionary).get("message", msg))
		return _cmd_result(false, msg, {"issues": res.get("issues", [])})
	return _cmd_result(true, "", {"unchanged": bool(res.get("unchanged", false)), "label": label})

func _index_of_id(items: Array, id: String) -> int:
	if id == "":
		return -1
	for i in items.size():
		var it = items[i]
		if it is Dictionary and str((it as Dictionary).get("id", "")) == id:
			return i
	return -1

func _has_id(items: Array, id: String) -> bool:
	return _index_of_id(items, id) >= 0

func _unique_id(p: Dictionary, collection: String, prefix: String) -> String:
	var items: Array = p.get(collection, [])
	var n := items.size() + 1
	var candidate := "%s-%d" % [prefix, n]
	while _has_id(items, candidate):
		n += 1
		candidate = "%s-%d" % [prefix, n]
	return candidate

func _vec2_or_empty(v) -> Array:
	if v is Vector2:
		var vv: Vector2 = v
		return [snappedf(vv.x, 0.0001), snappedf(vv.y, 0.0001)]
	if v is Array and (v as Array).size() >= 2:
		var arr: Array = v
		var ax = arr[0]
		var az = arr[1]
		if (ax is int or ax is float) and (az is int or az is float):
			return [snappedf(float(ax), 0.0001), snappedf(float(az), 0.0001)]
	return []

func _vec2_list_or_empty(v) -> Array:
	if not (v is Array) or (v as Array).size() < 2:
		return []
	var out: Array = []
	for p in (v as Array):
		var pt := _vec2_or_empty(p)
		if pt.is_empty():
			return []
		out.append(pt)
	return out

func _is_number(v) -> bool:
	return v is int or v is float

func _resolve_level_arg(p: Dictionary, args: Dictionary, key: String = "levelId") -> Dictionary:
	var raw := str(args.get(key, "")).strip_edges()
	if raw != "":
		if Schema.level_by_id(p, raw).is_empty():
			return {"ok": false, "levelId": "", "error": "Level “%s” was not found." % raw}
		return {"ok": true, "levelId": raw, "error": ""}
	var active: Dictionary = Schema.active_level(p, ui)
	return {"ok": true, "levelId": str(active.get("id", Schema.default_level_id())), "error": ""}

# --- Level commands ----------------------------------------------------------

func _cmd_add_level(args: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	var levels: Array = next.get("levels", [])
	var name := str(args.get("name", "")).strip_edges()
	var id := str(args.get("id", "")).strip_edges()
	if id == "":
		id = _unique_id(next, "levels", "level")
		if name != "":
			var slug := name.to_lower().replace(" ", "-")
			if slug != "" and not _has_id(levels, slug):
				id = slug
		else:
			name = "Level %d" % (levels.size() + 1)
	elif _has_id(levels, id):
		return _cmd_result(false, "A level with the ID “%s” already exists." % id)
	if name == "":
		name = "Level %d" % (levels.size() + 1)
	var level: Dictionary = Schema.make_level(
		id,
		name,
		int(round(float(args.get("elevation_mm", 300)))),
		int(round(float(args.get("ceiling_height_mm", 2700)))),
		int(round(float(args.get("floor_thickness_mm", 300)))),
		str(args.get("foundation_type", "slab-on-grade"))
	)
	var insert_at: int = clampi(int(round(float(args.get("index", levels.size())))), 0, levels.size())
	levels.insert(insert_at, level)
	next["levels"] = levels
	var res: Dictionary = _do_commit(next, "Add level", {"level": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_update_level(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var levels: Array = next.get("levels", [])
	var idx := _index_of_id(levels, id)
	if idx < 0:
		return _cmd_result(false, "Level “%s” was not found." % id)
	var merged: Dictionary = (levels[idx] as Dictionary).duplicate(true)
	if args.has("name"):
		merged["name"] = str(args["name"])
	if args.has("foundation_type"):
		var ft := str(args["foundation_type"])
		if not Schema.FOUNDATION_TYPES.has(ft):
			return _cmd_result(false, "Unknown foundation type: %s." % ft)
		merged["foundation_type"] = ft
	for key in ["elevation_mm", "ceiling_height_mm", "floor_thickness_mm"]:
		if args.has(key) and _is_number(args[key]):
			merged[key] = int(round(float(args[key])))
	var level: Dictionary = Schema.normalise_level(merged, id)
	level["id"] = id
	levels[idx] = level
	next["levels"] = levels
	var res: Dictionary = _do_commit(next, "Update level", {"level": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_level(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var levels: Array = next.get("levels", [])
	if _index_of_id(levels, id) < 0:
		return _cmd_result(false, "Level “%s” was not found." % id)
	if levels.size() <= 1:
		return _cmd_result(false, "A project needs at least one level.")
	for key in Schema.LEVELED_COLLECTIONS:
		for e in next.get(key, []):
			if e is Dictionary and str((e as Dictionary).get("levelId", "")) == id:
				return _cmd_result(false, "Level “%s” still has %s on it. Move or remove them first." % [id, str(key)])
	next["levels"] = levels.filter(func(l): return str((l as Dictionary).get("id", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove level", {"level": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_set_active_level(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	if Schema.level_by_id(project, id).is_empty():
		return _cmd_result(false, "Level “%s” was not found." % id)
	set_active_level(id)
	return _cmd_result(true, "", {"id": id})

# --- Wall commands -----------------------------------------------------------

func _cmd_upsert_wall(args: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	var walls: Array = next.get("walls", [])
	var id := str(args.get("id", "")).strip_edges()
	var idx := _index_of_id(walls, id)
	var is_new := idx < 0
	if is_new and id == "":
		id = _unique_id(next, "walls", "wall")
	if args.has("kind") and not ["exterior", "interior"].has(str(args["kind"])):
		return _cmd_result(false, "Wall kind must be “exterior” or “interior”.")
	if args.has("levelId") and str(args["levelId"]).strip_edges() != "" and Schema.level_by_id(next, str(args["levelId"]).strip_edges()).is_empty():
		return _cmd_result(false, "Level “%s” was not found." % str(args["levelId"]))
	var wall: Dictionary
	if is_new:
		var lv := _resolve_level_arg(next, args)
		if not bool(lv["ok"]):
			return _cmd_result(false, str(lv["error"]))
		var lid := str(lv["levelId"])
		var level: Dictionary = Schema.level_by_id(next, lid)
		var ceiling := Schema.level_ceiling_m(level) if not level.is_empty() else 2.7
		wall = {
			"id": id,
			"name": str(args.get("name", "Wall %s" % id)),
			"a": [0.0, 0.0],
			"b": [1.0, 0.0],
			"thickness": 0.12,
			"height": snappedf(ceiling, 0.01),
			"kind": "interior",
			"exteriorMaterial": "plaster",
			"interiorMaterial": "plaster",
			"levelId": lid,
			"entityType": "Wall",
		}
	else:
		wall = (walls[idx] as Dictionary).duplicate(true)
		if args.has("levelId") and str(args["levelId"]).strip_edges() != "":
			wall["levelId"] = str(args["levelId"]).strip_edges()
	for key in ["name", "kind", "exteriorMaterial", "interiorMaterial"]:
		if args.has(key):
			wall[key] = str(args[key])
	for key in ["thickness", "height"]:
		if args.has(key):
			if not _is_number(args[key]):
				return _cmd_result(false, "Wall %s must be a number in metres." % key)
			wall[key] = snappedf(float(args[key]), 0.0001)
	for key in ["a", "b"]:
		if args.has(key):
			var pt := _vec2_or_empty(args[key])
			if pt.is_empty():
				return _cmd_result(false, "Wall %s must be [x, z] in metres." % key)
			wall[key] = pt
	if args.has("accent"):
		if args["accent"] is Dictionary:
			wall["accent"] = (args["accent"] as Dictionary).duplicate(true)
		elif args["accent"] == null:
			wall.erase("accent")
	if args.has("featured"):
		wall["featured"] = bool(args["featured"])
	wall["entityType"] = "Wall"
	if str(wall.get("levelId", "")) == "":
		wall["levelId"] = Schema.first_level_id(next)
	if is_new:
		walls.append(wall)
	else:
		walls[idx] = wall
	next["walls"] = walls
	var res: Dictionary = _do_commit(next, "Add wall" if is_new else "Edit wall", {"wall": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_wall(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var walls: Array = next.get("walls", [])
	if _index_of_id(walls, id) < 0:
		return _cmd_result(false, "Wall “%s” was not found." % id)
	next["walls"] = walls.filter(func(w): return str((w as Dictionary).get("id", "")) != id)
	next["openings"] = next.get("openings", []).filter(func(o): return str((o as Dictionary).get("wallId", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove wall", {"wall": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

# --- Opening commands --------------------------------------------------------

func _opening_default_label(kind: String) -> String:
	match kind:
		"door": return "Door"
		"window": return "Window"
		"slider": return "Sliding glass doors"
	return "Opening"

func _cmd_place_opening(args: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	var openings: Array = next.get("openings", [])
	var wall_id := str(args.get("wallId", ""))
	if Geometry.find_wall(next, wall_id).is_empty():
		return _cmd_result(false, "Wall “%s” was not found." % wall_id)
	var kind := str(args.get("kind", ""))
	if not OPENING_KINDS.has(kind):
		return _cmd_result(false, "Opening kind must be door, window, slider or opening.")
	for key in ["offset", "width", "height"]:
		if not args.has(key) or not _is_number(args[key]):
			return _cmd_result(false, "An opening needs a numeric %s." % key)
	if args.has("sill") and not _is_number(args["sill"]):
		return _cmd_result(false, "An opening sill must be a number in metres.")
	var id := str(args.get("id", "")).strip_edges()
	if id == "":
		id = _unique_id(next, "openings", "opening")
	elif _has_id(openings, id):
		return _cmd_result(false, "An opening with the ID “%s” already exists." % id)
	var o: Dictionary = {
		"id": id,
		"wallId": wall_id,
		"kind": kind,
		"offset": snappedf(float(args["offset"]), 0.0001),
		"width": snappedf(float(args["width"]), 0.0001),
		"height": snappedf(float(args["height"]), 0.0001),
		"sill": snappedf(float(args.get("sill", 0.0)), 0.0001),
		"label": str(args.get("label", _opening_default_label(kind))),
		"swing": str(args.get("swing", "north")),
		"hinge": str(args.get("hinge", "start")),
		"gable": bool(args.get("gable", false)),
	}
	if float(o["width"]) <= 0.0 or float(o["height"]) <= 0.0:
		return _cmd_result(false, "An opening needs a positive width and height.")
	o["entityType"] = Schema.entity_type_of("openings", o)
	openings.append(o)
	next["openings"] = openings
	var res: Dictionary = _do_commit(next, "Place opening", {"opening": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_update_opening(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var openings: Array = next.get("openings", [])
	var idx := _index_of_id(openings, id)
	if idx < 0:
		return _cmd_result(false, "Opening “%s” was not found." % id)
	var o: Dictionary = (openings[idx] as Dictionary).duplicate(true)
	if args.has("kind"):
		if not OPENING_KINDS.has(str(args["kind"])):
			return _cmd_result(false, "Opening kind must be door, window, slider or opening.")
		o["kind"] = str(args["kind"])
	for key in ["offset", "width", "height", "sill"]:
		if args.has(key):
			if not _is_number(args[key]):
				return _cmd_result(false, "Opening %s must be a number in metres." % key)
			o[key] = snappedf(float(args[key]), 0.0001)
	for key in ["label", "swing", "hinge", "wallId"]:
		if args.has(key):
			o[key] = str(args[key])
	if args.has("gable"):
		o["gable"] = bool(args["gable"])
	o["entityType"] = Schema.entity_type_of("openings", o)
	openings[idx] = o
	next["openings"] = openings
	var res: Dictionary = _do_commit(next, "Edit opening", {"opening": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_opening(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var openings: Array = next.get("openings", [])
	if _index_of_id(openings, id) < 0:
		return _cmd_result(false, "Opening “%s” was not found." % id)
	next["openings"] = openings.filter(func(o): return str((o as Dictionary).get("id", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove opening", {"opening": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

# --- Furniture commands ------------------------------------------------------

func _cmd_place_furniture(args: Dictionary) -> Dictionary:
	var pos := _vec2_or_empty(args.get("position", null))
	if pos.is_empty():
		return _cmd_result(false, "Furniture needs a position [x, z] in metres.")
	var next: Dictionary = project.duplicate(true)
	var items: Array = next.get("furniture", [])
	var id := str(args.get("id", "")).strip_edges()
	if id == "":
		id = _unique_id(next, "furniture", "furniture")
	elif _has_id(items, id):
		return _cmd_result(false, "Furniture “%s” already exists. Use move_furniture to change it." % id)
	var lv := _resolve_level_arg(next, args)
	if not bool(lv["ok"]):
		return _cmd_result(false, str(lv["error"]))
	var width := float(args.get("width", 0.6))
	var depth := float(args.get("depth", 0.6))
	var height := float(args.get("height", 0.75))
	if width <= 0.0 or depth <= 0.0 or height <= 0.0:
		return _cmd_result(false, "Furniture needs a positive width, depth and height.")
	var item: Dictionary = {
		"id": id,
		"type": str(args.get("type", "side-table")),
		"name": str(args.get("name", "Furniture")),
		"position": pos,
		"rotation": float(args.get("rotation", 0.0)),
		"width": snappedf(width, 0.0001),
		"depth": snappedf(depth, 0.0001),
		"height": snappedf(height, 0.0001),
		"material": str(args.get("material", "oak-furniture")),
		"elevation": snappedf(float(args.get("elevation", 0.0)), 0.0001),
		"levelId": str(lv["levelId"]),
		"entityType": "Furniture",
	}
	for key in ["variant", "collision", "asset"]:
		if args.has(key):
			item[key] = args[key]
	items.append(item)
	next["furniture"] = items
	var res: Dictionary = _do_commit(next, "Place furniture", {"furniture": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_move_furniture(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	if _index_of_id(next.get("furniture", []), id) < 0:
		return _cmd_result(false, "Furniture “%s” was not found." % id)
	var has_pos := args.has("position")
	var has_rot := args.has("rotation")
	if not has_pos and not has_rot:
		return _cmd_result(false, "Give a new position [x, z] or rotation.")
	var cur: Dictionary = Geometry.find_furniture(next, id)
	var pos := Vector2(float(cur["position"][0]), float(cur["position"][1]))
	if has_pos:
		var p := _vec2_or_empty(args["position"])
		if p.is_empty():
			return _cmd_result(false, "Furniture position must be [x, z] in metres.")
		pos = Vector2(float(p[0]), float(p[1]))
	var rot = float(args["rotation"]) if has_rot else null
	next = Geometry.apply_furniture_move(next, id, pos, rot)
	var res: Dictionary = _do_commit(next, "Move furniture", {"furniture": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_furniture(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	if _index_of_id(next.get("furniture", []), id) < 0:
		return _cmd_result(false, "Furniture “%s” was not found." % id)
	next = Geometry.remove_object(next, "furniture", id)
	var res: Dictionary = _do_commit(next, "Remove furniture", {"furniture": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

# --- Stair commands ----------------------------------------------------------

func _cmd_place_stair(args: Dictionary) -> Dictionary:
	var pos := _vec2_or_empty(args.get("position", null))
	if pos.is_empty():
		return _cmd_result(false, "A stair needs a position [x, z] in metres.")
	var next: Dictionary = project.duplicate(true)
	var stairs: Array = next.get("stairs", [])
	var id := str(args.get("id", "")).strip_edges()
	if id == "":
		id = _unique_id(next, "stairs", "stair")
	elif _has_id(stairs, id):
		return _cmd_result(false, "A stair with the ID “%s” already exists." % id)
	var lv := _resolve_level_arg(next, args)
	if not bool(lv["ok"]):
		return _cmd_result(false, str(lv["error"]))
	var stair: Dictionary = Schema.default_stair(id, str(lv["levelId"]))
	stair["position"] = pos
	if args.has("name"):
		stair["name"] = str(args["name"])
	if args.has("kind"):
		if not Schema.STAIR_KINDS.has(str(args["kind"])):
			return _cmd_result(false, "Stair kind must be straight, l-shaped, u-shaped or winder.")
		stair["kind"] = str(args["kind"])
	if args.has("direction"):
		if not Schema.STAIR_DIRECTIONS.has(str(args["direction"])):
			return _cmd_result(false, "Stair direction must be “up” or “down”.")
		stair["direction"] = str(args["direction"])
	for key in ["rotation", "width", "run", "rise", "tread_depth", "rise_height"]:
		if args.has(key):
			if not _is_number(args[key]):
				return _cmd_result(false, "Stair %s must be a number." % key)
			stair[key] = snappedf(float(args[key]), 0.0001)
	for key in ["risers", "treads"]:
		if args.has(key):
			stair[key] = int(round(float(args[key])))
	if args.has("handrails"):
		stair["handrails"] = bool(args["handrails"])
	for key in ["landing", "well"]:
		if args.has(key) and args[key] is Dictionary:
			var merged: Dictionary = (stair[key] as Dictionary).duplicate(true)
			for sk in (args[key] as Dictionary):
				merged[sk] = args[key][sk]
			stair[key] = merged
	if float(stair["width"]) < 0.6:
		return _cmd_result(false, "A stair must be at least 0.6 m wide.")
	if float(stair["run"]) <= 0.0 or float(stair["rise"]) <= 0.0:
		return _cmd_result(false, "A stair needs a positive run and rise.")
	if int(stair["risers"]) < 2 or int(stair["treads"]) < 1:
		return _cmd_result(false, "A stair needs at least 2 risers and 1 tread.")
	stair["entityType"] = "Stair"
	stairs.append(stair)
	next["stairs"] = stairs
	var res: Dictionary = _do_commit(next, "Place stair", {"stair": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_stair(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var stairs: Array = next.get("stairs", [])
	if _index_of_id(stairs, id) < 0:
		return _cmd_result(false, "Stair “%s” was not found." % id)
	next["stairs"] = stairs.filter(func(s): return str((s as Dictionary).get("id", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove stair", {"stair": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

# --- MEP commands ------------------------------------------------------------

func _cmd_place_mep(args: Dictionary) -> Dictionary:
	var node_or_run := str(args.get("type", "")).strip_edges()
	if node_or_run == "":
		node_or_run = "run" if args.has("points") else "node"
	if not ["node", "run"].has(node_or_run):
		return _cmd_result(false, "MEP type must be “node” or “run”.")
	var system := str(args.get("system", ""))
	if not Schema.MEP_SYSTEMS.has(system):
		return _cmd_result(false, "MEP system must be electrical, plumbing or hvac.")
	var next: Dictionary = project.duplicate(true)
	var lv := _resolve_level_arg(next, args)
	if not bool(lv["ok"]):
		return _cmd_result(false, str(lv["error"]))
	var level_id := str(lv["levelId"])
	if node_or_run == "node":
		var collection := "mepNodes"
		var items: Array = next.get(collection, [])
		var id := str(args.get("id", "")).strip_edges()
		if id == "":
			id = _unique_id(next, collection, "mep-node")
		elif _has_id(items, id):
			return _cmd_result(false, "MEP item “%s” already exists." % id)
		var pos := _vec2_or_empty(args.get("position", null))
		if pos.is_empty():
			return _cmd_result(false, "An MEP node needs a position [x, z] in metres.")
		var nkind := str(args.get("kind", ""))
		var allowed_nodes: Array = Schema.MEP_NODE_KINDS.get(system, [])
		if not allowed_nodes.has(nkind):
			return _cmd_result(false, "Node kind for %s must be one of: %s." % [system, ", ".join(allowed_nodes)])
		var node: Dictionary = Schema.default_mep_node(id, level_id, system)
		node["position"] = pos
		node["kind"] = nkind
		node["name"] = str(args.get("name", "%s %s" % [nkind.capitalize(), id]))
		for key in ["circuit", "notes"]:
			if args.has(key):
				node[key] = str(args[key])
		for key in ["elevation", "rotation", "load_w"]:
			if args.has(key):
				if not _is_number(args[key]):
					return _cmd_result(false, "MEP node %s must be a number." % key)
				node[key] = snappedf(float(args[key]), 0.0001)
		node["entityType"] = "MEPNode"
		items.append(node)
		next[collection] = items
		var res: Dictionary = _do_commit(next, "Place MEP node", {"mep": id})
		if bool(res["ok"]):
			res["detail"]["id"] = id
			res["detail"]["type"] = "node"
		return res
	var runs_collection := "mepRuns"
	var runs: Array = next.get(runs_collection, [])
	var run_id := str(args.get("id", "")).strip_edges()
	if run_id == "":
		run_id = _unique_id(next, runs_collection, "mep-run")
	elif _has_id(runs, run_id):
		return _cmd_result(false, "MEP item “%s” already exists." % run_id)
	var pts := _vec2_list_or_empty(args.get("points", null))
	if pts.size() < 2:
		return _cmd_result(false, "An MEP run needs at least two plan points [[x, z], ...].")
	var rkind := str(args.get("kind", ""))
	var allowed_runs: Array = Schema.MEP_RUN_KINDS.get(system, [])
	if not allowed_runs.has(rkind):
		return _cmd_result(false, "Run kind for %s must be one of: %s." % [system, ", ".join(allowed_runs)])
	var run: Dictionary = Schema.default_mep_run(run_id, level_id, system)
	run["points"] = pts
	run["kind"] = rkind
	run["name"] = str(args.get("name", "%s %s" % [rkind.capitalize(), run_id]))
	for key in ["circuit", "notes"]:
		if args.has(key):
			run[key] = str(args[key])
	for key in ["elevation", "diameter_mm", "slope"]:
		if args.has(key):
			if not _is_number(args[key]):
				return _cmd_result(false, "MEP run %s must be a number." % key)
			run[key] = snappedf(float(args[key]), 0.0001)
	run["entityType"] = "MEPRun"
	runs.append(run)
	next[runs_collection] = runs
	var res2: Dictionary = _do_commit(next, "Place MEP run", {"mep": run_id})
	if bool(res2["ok"]):
		res2["detail"]["id"] = run_id
		res2["detail"]["type"] = "run"
	return res2

func _cmd_remove_mep(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var want := str(args.get("type", "")).strip_edges()
	var next: Dictionary = project.duplicate(true)
	var found_node := _index_of_id(next.get("mepNodes", []), id) >= 0
	var found_run := _index_of_id(next.get("mepRuns", []), id) >= 0
	if want == "node":
		found_run = false
	elif want == "run":
		found_node = false
	if not found_node and not found_run:
		return _cmd_result(false, "MEP item “%s” was not found." % id)
	if found_node:
		next["mepNodes"] = next["mepNodes"].filter(func(n): return str((n as Dictionary).get("id", "")) != id)
	if found_run:
		next["mepRuns"] = next["mepRuns"].filter(func(n): return str((n as Dictionary).get("id", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove MEP", {"mep": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

# --- Underlay commands -------------------------------------------------------

func _apply_underlay_fields(u: Dictionary, args: Dictionary) -> void:
	for key in ["position", "size", "origin"]:
		if args.has(key):
			var pt := _vec2_or_empty(args[key])
			if not pt.is_empty():
				u[key] = pt
	if args.has("rotation"):
		u["rotation"] = snappedf(float(args["rotation"]), 0.0001)
	if args.has("opacity"):
		u["opacity"] = clampf(float(args["opacity"]), 0.0, 1.0)
	if args.has("locked"):
		u["locked"] = bool(args["locked"])
	if args.has("calibrated"):
		u["calibrated"] = bool(args["calibrated"])
	if args.has("scale"):
		u["scale"] = maxf(float(args["scale"]), 0.0001)

func _cmd_upsert_underlay(args: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	var items: Array = next.get("underlays", [])
	var id := str(args.get("id", "")).strip_edges()
	var idx := _index_of_id(items, id)
	if idx < 0 and id == "":
		id = _unique_id(next, "underlays", "underlay")
	var is_new := idx < 0
	if is_new:
		var path := str(args.get("path", "")).strip_edges()
		if path == "":
			return _cmd_result(false, "An underlay needs an image path.")
		var lv := _resolve_level_arg(next, args)
		if not bool(lv["ok"]):
			return _cmd_result(false, str(lv["error"]))
		var u: Dictionary = Schema.default_underlay(id, str(lv["levelId"]), path)
		if args.has("name"):
			u["name"] = str(args["name"])
		_apply_underlay_fields(u, args)
		u["entityType"] = "Underlay"
		items.append(u)
	else:
		var cur: Dictionary = (items[idx] as Dictionary).duplicate(true)
		if args.has("path"):
			var new_path := str(args["path"]).strip_edges()
			if new_path == "":
				return _cmd_result(false, "An underlay needs an image path.")
			cur["path"] = new_path
		if args.has("name"):
			cur["name"] = str(args["name"])
		if args.has("levelId") and str(args["levelId"]).strip_edges() != "":
			var lid := str(args["levelId"]).strip_edges()
			if Schema.level_by_id(next, lid).is_empty():
				return _cmd_result(false, "Level “%s” was not found." % lid)
			cur["levelId"] = lid
		_apply_underlay_fields(cur, args)
		cur["entityType"] = "Underlay"
		items[idx] = cur
	next["underlays"] = items
	var res: Dictionary = _do_commit(next, "Add underlay" if is_new else "Edit underlay", {"underlay": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

func _cmd_remove_underlay(args: Dictionary) -> Dictionary:
	var id := str(args.get("id", ""))
	var next: Dictionary = project.duplicate(true)
	var items: Array = next.get("underlays", [])
	if _index_of_id(items, id) < 0:
		return _cmd_result(false, "Underlay “%s” was not found." % id)
	next["underlays"] = items.filter(func(u): return str((u as Dictionary).get("id", "")) != id)
	var res: Dictionary = _do_commit(next, "Remove underlay", {"underlay": id})
	if bool(res["ok"]):
		res["detail"]["id"] = id
	return res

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

const MAX_HISTORY := 80
const PREFS_PATH := "user://settings.cfg"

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
	var prev_workspace := workspace
	project = _normalise(p.duplicate(true))
	preview = {}
	preview_issues = []
	preview_valid = true
	past = []
	future = []
	baseline_project = project.duplicate(true)
	file_path = path
	dirty = false
	selection = {"kind": "", "id": ""}
	last_change = {}
	var keep_reduced := bool(view.get("reducedMotion", false))
	var keep_tour_done := bool(ui.get("tourDone", false))
	build = Schema.default_build()
	view = Schema.default_view()
	view["reducedMotion"] = keep_reduced
	ui = Schema.default_ui()
	ui["tourDone"] = keep_tour_done
	ui["activeBookmarkId"] = str(project.get("planCameraId", "cam-plan"))
	workspace = str(opts.get("workspace", "plan"))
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
	if not opts.get("defer_camera", false):
		call_deferred("_camera_after_load")

func _camera_after_load() -> void:
	focus_bookmark(str(project.get("planCameraId", "cam-plan")), {"immediate": true, "duration": 0.0, "lighting": false})

func _normalise(p: Dictionary) -> Dictionary:
	var out := p
	for key in ["walls", "openings", "rooms", "furniture", "decks", "roofs", "cameras"]:
		if not out.has(key) or not (out[key] is Array):
			out[key] = []
	if not out.has("site") or not (out["site"] is Dictionary):
		out["site"] = {"radius": 46.0, "treeCount": 120, "seed": 23, "clearingRadius": 11.6}
	if str(out.get("displayUnits", "")) != "metric":
		out["displayUnits"] = "imperial"
	if str(out.get("planCameraId", "")) == "" and not out["cameras"].is_empty():
		out["planCameraId"] = str(out["cameras"][0].get("id", "cam-plan"))
	if str(out.get("defaultCameraId", "")) == "" and not out["cameras"].is_empty():
		out["defaultCameraId"] = str(out["cameras"][0].get("id", "cam-approach"))
	if not out.has("schemaVersion"):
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

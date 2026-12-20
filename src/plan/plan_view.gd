extends Control
class_name HWPlanView
## Custom-drawn, interactive 2D floor plan (thin coordinator).
## Owns the view transform, input routing, selection and hit testing, drag editing, active
## level state and hint line. Drawing is delegated to HWPlanRenderer
## (src/plan/plan_renderer.gd), snapping to HWPlanSnap (src/plan/plan_snap.gd), reference images
## to HWPlanUnderlay (src/plan/plan_underlay.gd) and modal tools to the HWPlanTool subclasses in
## src/plan/plan_tools/ (wall, opening, opening-door, stair, mep, mep-plumbing, mep-hvac,
## measure). Reads AppState directly, never edits the project except through
## AppState.preview_* and AppState.commit_project / AppState.dispatch_command (inside tools).
##
## Levels: only entities on AppState.ui.activeLevelId are drawn as editable plan, hit-tested
## and snapped to; entities on the other levels draw as a translucent ghost overlay and their
## wall ends are still snap targets, so upper floors and split levels line up.

signal place_requested(type: String, pos: Vector2)
signal placement_cancelled
signal hint_changed(text: String, is_error: bool)
signal irc_diagnostic_clicked(id: String)
signal underlay_calibration_picked(underlay_id: String, p1: Vector2, p2: Vector2)
signal underlay_calibration_cancelled
signal clash_clicked(id: String)

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")
const ClashDetector = preload("res://src/core/clash_detector.gd")
const PlanRenderer = preload("res://src/plan/plan_renderer.gd")
const PlanSnap = preload("res://src/plan/plan_snap.gd")
const PlanUnderlay = preload("res://src/plan/plan_underlay.gd")
const WallTool = preload("res://src/plan/plan_tools/wall_tool.gd")
const OpeningTool = preload("res://src/plan/plan_tools/opening_tool.gd")
const StairTool = preload("res://src/plan/plan_tools/stair_tool.gd")
const MeasureTool = preload("res://src/plan/plan_tools/measure_tool.gd")
const MepTool = preload("res://src/plan/plan_tools/mep_tool.gd")

const GRID_STEP := 0.05
const FONT_ROOM := 17
const FONT_ROOM_SMALL := 15
const FONT_AREA := 11
const MIN_ZOOM := 22.0
const MAX_ZOOM := 200.0
const HIGHLIGHT_SECONDS := 3.0
## Tool ids accepted from AppState.ui.planTool / set_tool(). "select" is the default direct
## manipulation mode handled by this coordinator; every other id maps to one HWPlanTool.
const TOOL_IDS := ["select", "measure", "wall", "opening", "opening-door", "stair", "stair-l-shaped", "stair-u-shaped", "stair-winder", "mep", "mep-plumbing", "mep-hvac"]
## Short aliases accepted by set_tool() / AppState.ui.planTool.
const TOOL_ALIASES := {"stair-l": "stair-l-shaped", "stair-u": "stair-u-shaped"}

var _renderer: PlanRenderer
var _underlay: PlanUnderlay
var _tools: Dictionary = {}  # tool id -> HWPlanTool
var _tool := "select"
var _last_active_level := ""
var _placement_type := ""
var _zoom := 48.0
var _view_center := Vector2(0.0, 1.4)
var _user_view := false
var _space_down := false
var _pan_active := false
var _pan_button := 0
var _drag: Dictionary = {}
var _hover: Dictionary = {"kind": "", "id": ""}
var _mouse_screen := Vector2.ZERO
var _mouse_in := false
var _current_hint := ""
var _current_hint_error := false
var _built_once := false
var _irc_enabled: bool = false
var _irc_diags: Array = []
var _irc_selected: String = ""
var _irc_hover: String = ""
var _clash_enabled: bool = false
var _clash_diags: Array = []
var _clash_selected: String = ""
var _clash_hover: String = ""
var _clash_focus_seen: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	_renderer = PlanRenderer.new()
	_renderer.setup()
	_underlay = PlanUnderlay.new()
	_build_tools()
	_tool = _normalised_tool(str(AppState.ui.get("planTool", "select")))
	_last_active_level = _active_level_id()
	var start_tool = _tools.get(_tool)
	if start_tool != null:
		start_tool.on_activate()
	AppState.project_changed.connect(_on_project_changed)
	AppState.selection_changed.connect(_on_selection_changed)
	AppState.state_changed.connect(_on_state_changed)
	AppState.workspace_changed.connect(_on_workspace_changed)
	set_process(true)
	call_deferred("_initial_fit")


func _build_tools() -> void:
	var measure := MeasureTool.new()
	var wall := WallTool.new()
	var window_tool := OpeningTool.new()
	window_tool.kind = "window"
	var door_tool := OpeningTool.new()
	door_tool.kind = "door"
	var stair := StairTool.new()
	stair.kind = "straight"
	var stair_l := StairTool.new()
	stair_l.kind = "l-shaped"
	var stair_u := StairTool.new()
	stair_u.kind = "u-shaped"
	var stair_w := StairTool.new()
	stair_w.kind = "winder"
	var mep_electrical := MepTool.new()
	mep_electrical.system = "electrical"
	var mep_plumbing := MepTool.new()
	mep_plumbing.system = "plumbing"
	var mep_hvac := MepTool.new()
	mep_hvac.system = "hvac"
	_tools = {
		"measure": measure,
		"wall": wall,
		"opening": window_tool,
		"opening-door": door_tool,
		"stair": stair,
		"stair-l-shaped": stair_l,
		"stair-u-shaped": stair_u,
		"stair-winder": stair_w,
		"mep": mep_electrical,
		"mep-plumbing": mep_plumbing,
		"mep-hvac": mep_hvac,
	}
	for t in _tools.values():
		t.attach(self)


func _initial_fit() -> void:
	if size.x > 20.0 and size.y > 20.0:
		fit_view()
		_built_once = true
		_emit_hint_now()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and size.x > 20.0 and size.y > 20.0:
		_built_once = true
		if not _user_view:
			fit_view()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_mouse_in = false
		if str(_hover.get("kind", "")) != "" or _irc_hover != "" or _clash_hover != "":
			_hover = {"kind": "", "id": ""}
			_irc_hover = ""
			_clash_hover = ""
			_emit_hint_now()
			queue_redraw()


func _on_workspace_changed(_ws: String) -> void:
	if AppState.workspace != "plan":
		cancel_interaction()
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
	_irc_hover = ""
	_clash_hover = ""
	queue_redraw()


# ---------------------------------------------------------------------------
# Tools and active level
# ---------------------------------------------------------------------------

func _normalised_tool(raw: String) -> String:
	var id := str(TOOL_ALIASES.get(raw, raw))
	return id if TOOL_IDS.has(id) else "select"


func _active_level_id() -> String:
	return str(Schema.active_level(AppState.project, AppState.ui).get("id", Schema.default_level_id()))


func _active_tool():
	if _tool == "select":
		return null
	return _tools.get(_tool)


func _set_active_tool(id: String) -> void:
	if id == _tool:
		return
	var old_tool = _tools.get(_tool)
	if old_tool != null:
		old_tool.on_deactivate()
	_tool = id
	var new_tool = _tools.get(_tool)
	if new_tool != null:
		new_tool.on_activate()


func _any_tool_state() -> bool:
	for t in _tools.values():
		if t.has_state():
			return true
	return false


func _reset_tool_states() -> void:
	for t in _tools.values():
		t.on_cancel()


# --- Small public surface used by the tool modules -----------------------------

func hit_at(world: Vector2) -> Dictionary:
	## Public hit test for tools (active level only). See _hit_at().
	return _hit_at(world)


func begin_drag(hit: Dictionary, world: Vector2) -> void:
	## Lets a tool start a coordinator drag (used by the wall tool to slide a wall body).
	_begin_drag(hit, world)


func flash_error(msg: String) -> void:
	## Shows an error line in the plan status bar (toasts are sent by the caller).
	_current_hint = msg
	_current_hint_error = true
	hint_changed.emit(msg, true)


func emit_tool_hint() -> void:
	_emit_hint_now()


# ---------------------------------------------------------------------------
# IRC code-check overlay (diagnostics come from HWIRCValidator via HWPlanWorkspace)
# ---------------------------------------------------------------------------

func set_irc_enabled(enabled: bool) -> void:
	## Shows or hides the advisory IRC findings on the plan. Off leaves the plan unchanged.
	if _irc_enabled == enabled:
		return
	_irc_enabled = enabled
	if not enabled:
		_irc_selected = ""
		_irc_hover = ""
	_emit_hint_now()
	queue_redraw()


func is_irc_enabled() -> bool:
	return _irc_enabled


func set_irc_diagnostics(diagnostics: Array) -> void:
	## Replaces the diagnostics drawn on the plan. Only findings on the active level draw.
	_irc_diags = diagnostics.duplicate()
	if _irc_selected != "" and _irc_diag_by_id(_irc_selected).is_empty():
		_irc_selected = ""
	if _irc_hover != "" and _irc_diag_by_id(_irc_hover).is_empty():
		_irc_hover = ""
	queue_redraw()


func focus_irc(diag_id: String) -> bool:
	## Highlights one finding on the plan and pans it into view when its marker is off-screen.
	var d: Dictionary = _irc_diag_by_id(diag_id)
	if d.is_empty():
		return false
	_irc_selected = diag_id
	if size.x > 20.0 and size.y > 20.0:
		var sp := _irc_badge_screen(d)
		if sp.x < 24.0 or sp.y < 24.0 or sp.x > size.x - 24.0 or sp.y > size.y - 24.0:
			_view_center = _irc_rect_for(d).get_center()
			_user_view = true
	_emit_hint_now()
	queue_redraw()
	return true


func clear_irc_focus() -> void:
	if _irc_selected == "" and _irc_hover == "":
		return
	_irc_selected = ""
	_irc_hover = ""
	_emit_hint_now()
	queue_redraw()


func irc_selected_id() -> String:
	return _irc_selected


func _irc_diag_by_id(id: String) -> Dictionary:
	for d in _irc_diags:
		if d is Dictionary and str(d.get("id", "")) == id:
			return d
	return {}


func _irc_rect_for(d: Dictionary) -> Rect2:
	## Same normalisation as HWPlanRenderer._irc_world_rect: tiny rects grow to 0.5 m markers.
	var r: Rect2 = d.get("world_rect", Rect2())
	if r.size.x < 0.05 or r.size.y < 0.05:
		var c := r.position + r.size * 0.5
		r = Rect2(c - Vector2(0.25, 0.25), Vector2(0.5, 0.5))
	return r


func _irc_badge_screen(d: Dictionary) -> Vector2:
	## Screen position of a finding's marker badge (top-left corner of its world rect, -9 px).
	return world_to_screen(_irc_rect_for(d).position) + Vector2(-9.0, -9.0)


# ---------------------------------------------------------------------------
# MEP clash overlay (diagnostics come from HWClashDetector; toggled through
# AppState.ui["clashOverlay"] and the Build View "MEP CHECK" panel)
# ---------------------------------------------------------------------------

func set_clash_overlay(enabled: bool) -> void:
	## Shows or hides the MEP clash markers on the plan. Off leaves the plan unchanged.
	if _clash_enabled == enabled:
		return
	_clash_enabled = enabled
	if not enabled:
		_clash_selected = ""
		_clash_hover = ""
	_emit_hint_now()
	queue_redraw()

func is_clash_overlay_enabled() -> bool:
	return _clash_enabled

func set_clash_diagnostics(clashes: Array) -> void:
	## Replaces the clash markers drawn on the plan. Only clashes on the active level draw.
	_clash_diags = clashes.duplicate()
	if _clash_selected != "" and _clash_by_id(_clash_selected).is_empty():
		_clash_selected = ""
	if _clash_hover != "" and _clash_by_id(_clash_hover).is_empty():
		_clash_hover = ""
	queue_redraw()

func refresh_clash_diagnostics() -> void:
	## Recomputes clash diagnostics for the current project (only while the overlay is on).
	if not _clash_enabled:
		return
	set_clash_diagnostics(ClashDetector.detect(AppState.project))

func focus_clash(clash_id: String) -> bool:
	## Highlights one clash on the plan and pans it into view when its marker is off-screen.
	var d: Dictionary = _clash_by_id(clash_id)
	if d.is_empty():
		return false
	if not _clash_enabled:
		_clash_enabled = true
		refresh_clash_diagnostics()
	_clash_selected = clash_id
	if size.x > 20.0 and size.y > 20.0:
		var sp := _clash_marker_screen(d)
		if sp.x < 24.0 or sp.y < 24.0 or sp.x > size.x - 24.0 or sp.y > size.y - 24.0:
			_view_center = _clash_world_point(d)
			_user_view = true
	_emit_hint_now()
	queue_redraw()
	return true

func clash_selected_id() -> String:
	return _clash_selected

func _clash_by_id(id: String) -> Dictionary:
	for d in _clash_diags:
		if d is Dictionary and str(d.get("id", "")) == id:
			return d
	return {}

func _clash_world_point(d: Dictionary) -> Vector2:
	var wp = d.get("world_point", null)
	if wp is Vector3:
		return Vector2((wp as Vector3).x, (wp as Vector3).z)
	var r: Rect2 = d.get("world_rect", Rect2())
	return r.get_center()

func _clash_marker_screen(d: Dictionary) -> Vector2:
	return world_to_screen(_clash_world_point(d))

func _clash_badge_at(local: Vector2) -> String:
	## Id of the clash marker under a local canvas point, or "" when none.
	if not _clash_enabled:
		return ""
	var active_id := _active_level_id()
	var best := ""
	var best_dist := 16.0
	for d in _clash_diags:
		if not (d is Dictionary):
			continue
		var lid := str(d.get("level_id", ""))
		if lid != "" and lid != active_id:
			continue
		var dist := _clash_marker_screen(d).distance_to(local)
		if dist <= best_dist:
			best_dist = dist
			best = str(d.get("id", ""))
	return best


func _irc_badge_at(local: Vector2) -> String:
	## Id of the diagnostic marker badge under a local canvas point, or "" when none.
	if not _irc_enabled:
		return ""
	var active_id := _active_level_id()
	var best := ""
	var best_dist := 15.0
	for d in _irc_diags:
		if not (d is Dictionary):
			continue
		var lid := str(d.get("level_id", ""))
		if lid != "" and lid != active_id:
			continue
		var dist := _irc_badge_screen(d).distance_to(local)
		if dist <= best_dist:
			best_dist = dist
			best = str(d.get("id", ""))
	return best


# ---------------------------------------------------------------------------
# View transform
# ---------------------------------------------------------------------------

func fit_view() -> void:
	var project: Dictionary = AppState.effective_project()
	var bounds := _content_bounds(project)
	var pad_l := 58.0
	var pad_r := 58.0
	var pad_t := 42.0
	var pad_b := 48.0
	var avail := Vector2(maxf(60.0, size.x - pad_l - pad_r), maxf(60.0, size.y - pad_t - pad_b))
	_zoom = clampf(minf(avail.x / maxf(0.5, bounds.size.x), avail.y / maxf(0.5, bounds.size.y)), MIN_ZOOM, MAX_ZOOM)
	_view_center = bounds.position + bounds.size * 0.5
	_user_view = false
	queue_redraw()


func _content_bounds(project: Dictionary) -> Rect2:
	var b := Geometry.exterior_bounds(project)
	var has := false
	for w in project.get("walls", []):
		var r := Geometry.wall_rect(w)
		b = r if not has else b.merge(r)
		has = true
	for d in project.get("decks", []):
		var pts: Array = d.get("polygon", [])
		for p in pts:
			var v := Vector2(float(p[0]), float(p[1]))
			if not has:
				b = Rect2(v, Vector2.ZERO)
				has = true
			else:
				b = b.expand(v)
		if d.has("steps"):
			var st: Dictionary = d["steps"]
			var sx := float(st.get("x", 0.0))
			var sw := float(st.get("width", 1.6))
			var end_z := float(st.get("z", 7.0)) + float(st.get("depth", 0.3)) * float(st.get("count", 3))
			b = b.expand(Vector2(sx - sw * 0.5, end_z))
			b = b.expand(Vector2(sx + sw * 0.5, end_z))
	# Stairs, MEP and reference images extend the plan too, so Fit keeps them in view.
	for s in project.get("stairs", []):
		for p in PlanRenderer.stair_polygon(s):
			if not has:
				b = Rect2(p, Vector2.ZERO)
				has = true
			else:
				b = b.expand(p)
	for run in project.get("mepRuns", []):
		for p in run.get("points", []):
			var v2 := Vector2(float(p[0]), float(p[1]))
			if not has:
				b = Rect2(v2, Vector2.ZERO)
				has = true
			else:
				b = b.expand(v2)
	for n in project.get("mepNodes", []):
		var np: Array = n.get("position", [])
		if np.size() >= 2:
			var vn := Vector2(float(np[0]), float(np[1]))
			if not has:
				b = Rect2(vn, Vector2.ZERO)
				has = true
			else:
				b = b.expand(vn)
	for u in project.get("underlays", []):
		for c in _underlay.corner_points(u):
			if not has:
				b = Rect2(c, Vector2.ZERO)
				has = true
			else:
				b = b.expand(c)
	if not has:
		return Rect2(-8.0, -5.0, 16.0, 14.0)
	return b.grow_individual(1.15, 0.9, 1.15, 0.9)


func world_to_screen(p: Vector2) -> Vector2:
	return (p - _view_center) * _zoom + size * 0.5


func screen_to_world(p: Vector2) -> Vector2:
	return (p - size * 0.5) / _zoom + _view_center


func _snap_grid(p: Vector2) -> Vector2:
	return PlanSnap.snap_grid(p)


func _snap_with_endpoints(p: Vector2, project: Dictionary) -> Vector2:
	## Grid snap plus endpoint snap (any level, so ghost-level wall ends are snap targets).
	return PlanSnap.snap_with_endpoints(p, project)


# ---------------------------------------------------------------------------
# Hints and external controls (used by HWPlanWorkspace)
# ---------------------------------------------------------------------------

func set_tool(tool: String) -> void:
	## Activates a tool by id: "select", "measure", "wall", "opening", "opening-door", "stair",
	## "stair-l-shaped", "stair-u-shaped", "stair-winder", "mep", "mep-plumbing", "mep-hvac".
	## Aliases "stair-l" and "stair-u" are accepted. Unknown ids fall back to "select".
	if _drag.size() > 0:
		cancel_interaction()
	var id := _normalised_tool(tool)
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
	_set_active_tool(id)
	AppState.set_ui({"planTool": _tool})
	_update_cursor()
	_emit_hint_now()
	queue_redraw()


func set_placement_type(type: String) -> void:
	if _drag.size() > 0:
		cancel_interaction()
	_placement_type = type
	_set_active_tool("select")
	if _placement_type != "":
		AppState.set_ui({"planTool": "select"})
		grab_focus()
	_update_cursor()
	_emit_hint_now()
	queue_redraw()


func current_placement() -> String:
	return _placement_type


func cancel_interaction() -> void:
	var had := false
	if _drag.size() > 0:
		AppState.clear_preview()
		_drag = {}
		had = true
	if _underlay.is_dragging():
		_underlay.cancel_drag()
		had = true
	if _underlay.is_calibrating():
		_underlay.cancel_calibration()
		underlay_calibration_cancelled.emit()
		had = true
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
		had = true
	if _any_tool_state():
		_reset_tool_states()
		had = true
	_pan_active = false
	_space_down = false
	_update_cursor()
	if had:
		_emit_hint_now()
	queue_redraw()


func begin_underlay_calibration(underlay_id: String) -> bool:
	## Enters 2-point calibration for a reference image on the active level (Phase 2C). The next
	## two left clicks on the plan are routed to HWPlanUnderlay; when the second lands,
	## `underlay_calibration_picked(id, p1, p2)` is emitted and the caller asks for the real size.
	if _drag.size() > 0 or _underlay.is_dragging():
		cancel_interaction()
	if _any_tool_state():
		_reset_tool_states()
	if not _underlay.begin_calibration(AppState.project, underlay_id):
		return false
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
	_hover = {"kind": "", "id": ""}
	grab_focus()
	_update_cursor()
	_emit_hint_now()
	queue_redraw()
	return true


func cancel_underlay_calibration() -> void:
	## Leaves calibration mode without changing the underlay.
	if not _underlay.is_calibrating():
		return
	_underlay.cancel_calibration()
	underlay_calibration_cancelled.emit()
	_update_cursor()
	_emit_hint_now()
	queue_redraw()


func is_calibrating_underlay() -> bool:
	return _underlay.is_calibrating()


func _default_hint() -> String:
	if _underlay.is_calibrating():
		if _underlay.calibration_points().is_empty():
			return "Calibrate reference · click the first point on a known wall · Esc cancels"
		return "Calibrate reference · click the second point on the same wall · Esc cancels"
	if _placement_type != "":
		return "Click the plan to place a %s · Esc cancels" % _placement_type.replace("-", " ")
	if _tool != "select":
		var active_tool = _active_tool()
		if active_tool != null:
			var tool_hint: String = active_tool.status_hint()
			if tool_hint != "":
				return tool_hint
	var sel: Dictionary = AppState.selection
	if str(sel.get("kind", "")) == "wall":
		var w: Dictionary = Geometry.find_wall(AppState.project, str(sel.get("id", "")))
		if str(w.get("id", "")) == "w-feature":
			return "Featured wall selected · drag it to slide the partition · doors stay attached"
		if not w.is_empty():
			return "%s selected · drag it across its axis, or type an offset below" % str(w.get("name", "Wall"))
	var aid := str(AppState.ui.get("tourHint", ""))
	if aid != "" and bool(AppState.ui.get("tourActive", false)):
		return aid
	return "Drag a wall, opening or furnishing to edit · Scroll to zoom · Middle or Space-drag to pan"


func _emit_hint_now() -> void:
	var text := _default_hint()
	var err := false
	if _drag.size() > 0 and _drag.get("started", false):
		if not bool(_drag.get("valid", true)):
			text = _conflict_header() + ": " + str(_drag.get("error", "This edit would break the plan."))
			err = true
		elif str(_drag.get("warning", "")) != "":
			text = "Valid, with a note: " + str(_drag.get("warning", ""))
	if _irc_hover != "" and _drag.is_empty():
		var hd: Dictionary = _irc_diag_by_id(_irc_hover)
		if not hd.is_empty():
			text = "IRC Check · %s · %s · click the marker to inspect" % [str(hd.get("code_ref", "")), str(hd.get("title", ""))]
			err = false
	if _clash_hover != "" and _drag.is_empty():
		var cld: Dictionary = _clash_by_id(_clash_hover)
		if not cld.is_empty():
			text = "MEP clash · %s · click the marker to inspect" % str(cld.get("title", ""))
			err = false
	if text != _current_hint or err != _current_hint_error:
		_current_hint = text
		_current_hint_error = err
		hint_changed.emit(text, err)


func _conflict_header() -> String:
	match str(_drag.get("kind", "")):
		"wall": return "Cannot move %s" % str(_drag.get("name", "wall")).to_lower()
		"opening": return "Cannot move opening"
		"furniture": return "Cannot move furnishing"
	return "Conflict"


# ---------------------------------------------------------------------------
# State signal handlers
# ---------------------------------------------------------------------------

func _on_project_changed(reason: String) -> void:
	if reason in ["load", "undo", "redo"]:
		_drag = {}
		_hover = {"kind": "", "id": ""}
		_reset_tool_states()
		_underlay.cancel_drag()
		if _underlay.is_calibrating():
			_underlay.cancel_calibration()
			underlay_calibration_cancelled.emit()
		if reason == "load":
			_underlay.on_project_reloaded()
			_placement_type = ""
			placement_cancelled.emit()
			_user_view = false
			fit_view()
		_emit_hint_now()
	elif reason == "edit":
		_emit_hint_now()
	if _clash_enabled:
		refresh_clash_diagnostics()
	queue_redraw()


func _on_selection_changed() -> void:
	if _drag.is_empty():
		_emit_hint_now()
	queue_redraw()


func _on_state_changed() -> void:
	var st := _normalised_tool(str(AppState.ui.get("planTool", "select")))
	if st != _tool and _drag.is_empty() and _placement_type == "" and not _underlay.is_dragging():
		_set_active_tool(st)
		_update_cursor()
	var level_id := _active_level_id()
	if level_id != _last_active_level:
		# The active level changed: drop any drag or half-finished tool action from the old level.
		_last_active_level = level_id
		if _drag.size() > 0:
			AppState.clear_preview()
			_drag = {}
		_reset_tool_states()
		_underlay.cancel_drag()
		if _underlay.is_calibrating():
			_underlay.cancel_calibration()
			underlay_calibration_cancelled.emit()
		_irc_hover = ""
		_clash_hover = ""
	# MEP clash overlay (toggle lives in AppState.ui.clashOverlay).
	var co := bool(AppState.ui.get("clashOverlay", false))
	if co != _clash_enabled:
		set_clash_overlay(co)
		if co:
			refresh_clash_diagnostics()
	var cf := str(AppState.ui.get("clashFocus", ""))
	if cf != "" and cf != _clash_focus_seen:
		_clash_focus_seen = cf
		focus_clash(cf)
	if _drag.is_empty():
		_emit_hint_now()
	queue_redraw()


# ---------------------------------------------------------------------------
# Hit testing (active level only)
# ---------------------------------------------------------------------------

func _hit_at(world: Vector2) -> Dictionary:
	var project: Dictionary = AppState.project
	var active_id := _active_level_id()
	# 1. Openings on the active level first.
	var best_op := {}
	var best_op_dist := INF
	for o in project.get("openings", []):
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if w.is_empty():
			continue
		if Schema.entity_level_id(project, "walls", w) != active_id:
			continue
		var span: Array = Geometry.opening_world_span(project, o)
		var pa: Vector2 = span[0]
		var pb: Vector2 = span[1]
		var ab := pb - pa
		var l2 := ab.length_squared()
		if l2 < 1e-8:
			continue
		var t := clampf((world - pa).dot(ab) / l2, 0.0, 1.0)
		var closest := pa + ab * t
		var dist := closest.distance_to(world)
		var reach := maxf(float(w.get("thickness", 0.12)) * 0.5 + 0.13, 0.2)
		if dist <= reach and dist < best_op_dist:
			best_op_dist = dist
			best_op = {"kind": "opening", "id": str(o.get("id", ""))}
	if not best_op.is_empty():
		return best_op
	# 2. Furniture on the active level, non-rugs first, top-most last-added first.
	for pass_i in 2:
		var items: Array = project.get("furniture", [])
		for i in range(items.size() - 1, -1, -1):
			var f: Dictionary = items[i]
			if Schema.entity_level_id(project, "furniture", f) != active_id:
				continue
			var is_rug := str(f.get("type", "")) == "rug"
			if (pass_i == 0 and is_rug) or (pass_i == 1 and not is_rug):
				continue
			var fp: PackedVector2Array = Geometry.furniture_footprint(f)
			if Geometry2D.is_point_in_polygon(world, fp):
				# Ignore tiny pendant footprints unless close to their screen centre (>9 px).
				if str(f.get("type", "")) == "pendant":
					var c := Vector2(float(f["position"][0]), float(f["position"][1]))
					if c.distance_to(world) * _zoom > 11.0:
						continue
				return {"kind": "furniture", "id": str(f.get("id", ""))}
	# 3. Room labels on the active level only (not whole rooms).
	var rooms: Dictionary = Geometry.compute_rooms(project)
	for r in rooms.get("rooms", []):
		var def: Dictionary = Geometry.find_room(project, str(r.get("id", "")))
		if not def.is_empty() and Schema.entity_level_id(project, "rooms", def) != active_id:
			continue
		var rect := _room_label_rect(r)
		if rect.has_point(_mouse_screen):
			return {"kind": "room", "id": str(r.get("id", ""))}
	# 4. Walls on the active level.
	var best_wall := {}
	var best_wall_dist := INF
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) != active_id:
			continue
		var a := Geometry.wall_a(w)
		var b := Geometry.wall_b(w)
		var ab := b - a
		var l2 := ab.length_squared()
		if l2 < 1e-8:
			continue
		var t := clampf((world - a).dot(ab) / l2, 0.0, 1.0)
		var closest := a + ab * t
		var dist := closest.distance_to(world)
		var reach := float(w.get("thickness", 0.12)) * 0.5 + 0.07
		if dist <= reach and dist < best_wall_dist:
			best_wall_dist = dist
			best_wall = {"kind": "wall", "id": str(w.get("id", ""))}
	if not best_wall.is_empty():
		return best_wall
	return {"kind": "", "id": ""}


func _room_label_rect(r: Dictionary) -> Rect2:
	var units := str(AppState.effective_project().get("displayUnits", "imperial"))
	return _renderer.room_label_rect(r, units, _zoom, _view_center, size)


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_mouse_screen = event.position
		_mouse_world_update(event.position)
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, 1.12)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 1.0 / 1.12)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				grab_focus()
				_pan_active = true
				_pan_button = MOUSE_BUTTON_MIDDLE
				_update_cursor()
				accept_event()
			elif _pan_active and _pan_button == MOUSE_BUTTON_MIDDLE:
				_pan_active = false
				_update_cursor()
				accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_on_left_press(event.position)
				accept_event()
			else:
				_on_left_release(event.position)
				accept_event()
	elif event is InputEventMouseMotion:
		_mouse_screen = event.position
		_mouse_in = true
		_mouse_world_update(event.position)
		if _underlay.is_calibrating():
			_underlay.update_calibration_hover(screen_to_world(event.position))
			queue_redraw()
			accept_event()
		elif _pan_active:
			_view_center -= event.relative / _zoom
			_user_view = true
			queue_redraw()
			accept_event()
		elif _drag.size() > 0:
			_update_drag(screen_to_world(event.position))
			accept_event()
		elif _underlay.is_dragging():
			_underlay.update_drag(screen_to_world(event.position))
			queue_redraw()
			accept_event()
		else:
			_update_hover(event.position)
			queue_redraw()
	elif event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
		accept_event()
	elif event is InputEventPanGesture:
		_view_center += event.delta * 12.0 / _zoom
		_user_view = true
		queue_redraw()
		accept_event()


func _mouse_world_update(_local_pos: Vector2) -> void:
	pass


func _zoom_at(local: Vector2, factor: float) -> void:
	var before := screen_to_world(local)
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	var after := screen_to_world(local)
	_view_center += before - after
	_user_view = true
	queue_redraw()


func _handle_key(event: InputEventKey) -> void:
	var key := event.keycode
	if key == KEY_SPACE:
		_space_down = event.pressed
		_update_cursor()
		accept_event()
		return
	if not event.pressed or event.echo:
		return
	if _tool != "select" and key != KEY_ESCAPE:
		var active_tool = _active_tool()
		if active_tool != null and bool(active_tool.on_key(event)):
			accept_event()
			return
	if key == KEY_ESCAPE:
		var had_interaction := _drag.size() > 0 or _placement_type != "" or _underlay.is_dragging() or _underlay.is_calibrating() or _any_tool_state() or _clash_selected != "" or _clash_hover != ""
		if _clash_selected != "" or _clash_hover != "":
			_clash_selected = ""
			_clash_hover = ""
			_emit_hint_now()
			queue_redraw()
		cancel_interaction()
		if not had_interaction:
			AppState.clear_selection()
		accept_event()
	elif key == KEY_DELETE or key == KEY_BACKSPACE:
		_delete_selected()
		accept_event()
	elif key == KEY_R and not event.ctrl_pressed and not event.meta_pressed:
		_rotate_selected()
		accept_event()
	elif key == KEY_F and not event.ctrl_pressed and not event.meta_pressed:
		fit_view()
		accept_event()


func _on_left_press(local: Vector2) -> void:
	grab_focus()
	if _underlay.is_calibrating():
		var world_c := screen_to_world(local)
		var cres: Dictionary = _underlay.calibration_click(world_c)
		_update_cursor()
		_emit_hint_now()
		queue_redraw()
		if bool(cres.get("done", false)):
			underlay_calibration_picked.emit(str(cres["id"]), cres["p1"], cres["p2"])
		return
	if _space_down:
		_pan_active = true
		_pan_button = MOUSE_BUTTON_LEFT
		_update_cursor()
		return
	var world := screen_to_world(local)
	if _placement_type != "":
		var pos := _snap_with_endpoints(world, AppState.project)
		var t := _placement_type
		_placement_type = ""
		placement_cancelled.emit()
		place_requested.emit(t, pos)
		_emit_hint_now()
		queue_redraw()
		return
	if _tool != "select":
		var active_tool = _active_tool()
		if active_tool != null and bool(active_tool.on_left_press(local, world)):
			_update_cursor()
			_emit_hint_now()
			queue_redraw()
			return
	if _clash_enabled:
		var clash_hit := _clash_badge_at(local)
		if clash_hit != "":
			_clash_selected = clash_hit
			clash_clicked.emit(clash_hit)
			AppState.set_ui({"clashFocus": clash_hit})
			_emit_hint_now()
			queue_redraw()
			return
	if _irc_enabled:
		var irc_hit := _irc_badge_at(local)
		if irc_hit != "":
			_irc_selected = irc_hit
			irc_diagnostic_clicked.emit(irc_hit)
			_emit_hint_now()
			queue_redraw()
			return
	var hit := _hit_at(world)
	if str(hit.get("kind", "")) == "":
		# Empty spot: grab an unlocked reference image if one is under the cursor.
		if _underlay.begin_drag(AppState.project, world):
			AppState.clear_selection()
			_update_cursor()
			queue_redraw()
			return
		AppState.clear_selection()
		_pan_active = true
		_pan_button = MOUSE_BUTTON_LEFT
		_update_cursor()
		return
	AppState.set_selection(str(hit["kind"]), str(hit["id"]))
	_begin_drag(hit, world)
	_update_cursor()
	queue_redraw()


func _begin_drag(hit: Dictionary, world: Vector2) -> void:
	var kind := str(hit["kind"])
	var id := str(hit["id"])
	var project: Dictionary = AppState.project
	if not ["wall", "opening", "furniture"].has(kind):
		return
	var d := {"kind": kind, "id": id, "start_world": world, "started": false, "valid": true, "delta": Vector2.ZERO, "next": {}, "issues": [], "error": "", "warning": "", "base": project}
	if kind == "wall":
		var w: Dictionary = Geometry.find_wall(project, id)
		if w.is_empty():
			return
		d["name"] = str(w.get("name", id))
		d["orig_a"] = Geometry.wall_a(w)
		d["orig_b"] = Geometry.wall_b(w)
		d["horizontal"] = Geometry.is_horizontal(w)
	elif kind == "opening":
		var o: Dictionary = Geometry.find_opening(project, id)
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if o.is_empty() or w.is_empty():
			return
		d["orig_offset"] = float(o.get("offset", 0.0))
		d["half"] = float(o.get("width", 0.9)) * 0.5
		d["wall_len"] = Geometry.wall_len(w)
		d["dir"] = Geometry.wall_dir(w)
		d["name"] = str(o.get("label", id))
	elif kind == "furniture":
		var f: Dictionary = Geometry.find_furniture(project, id)
		if f.is_empty():
			return
		d["orig_pos"] = Vector2(float(f["position"][0]), float(f["position"][1]))
		d["name"] = str(f.get("name", id))
	_drag = d


func _update_drag(world: Vector2) -> void:
	if _drag.is_empty():
		return
	var kind := str(_drag["kind"])
	var id := str(_drag["id"])
	var project: Dictionary = AppState.project
	# If the project changed under us (undo/load while dragging), abort cleanly.
	if project != _drag["base"]:
		AppState.clear_preview()
		_drag = {}
		AppState.show_toast("info", "The plan changed during the drag, so the edit was cancelled.")
		_emit_hint_now()
		return
	var start_world: Vector2 = _drag["start_world"]
	if kind == "wall":
		var orig_a: Vector2 = _drag["orig_a"]
		var raw_delta := world - start_world
		var delta := Vector2.ZERO
		if bool(_drag["horizontal"]):
			var target_z := Geometry.round_to(orig_a.y + raw_delta.y, GRID_STEP)
			delta = Vector2(0.0, target_z - orig_a.y)
		else:
			var target_x := Geometry.round_to(orig_a.x + raw_delta.x, GRID_STEP)
			delta = Vector2(target_x - orig_a.x, 0.0)
		_drag["started"] = true
		_drag["delta"] = delta
		var result: Dictionary = AppState.preview_wall_move(id, delta)
		_apply_preview_result(result)
	elif kind == "opening":
		var raw := world - start_world
		var raw_off: float = float(_drag["orig_offset"]) + raw.dot(_drag["dir"])
		var snapped: float = snappedf(raw_off, GRID_STEP)
		_drag["started"] = true
		_drag["delta"] = Vector2(snapped - float(_drag["orig_offset"]), 0.0)
		var next: Dictionary = Geometry.apply_opening_edit(project, id, {"offset": snapped})
		_apply_preview_result(_check_project(next))
	elif kind == "furniture":
		var raw := world - start_world
		var target_pos := _snap_grid(_drag["orig_pos"] + raw)
		_drag["started"] = true
		_drag["delta"] = target_pos - _drag["orig_pos"]
		var next: Dictionary = Geometry.apply_furniture_move(project, id, target_pos, null)
		_apply_preview_result(_check_project(next))


func _check_project(next: Dictionary) -> Dictionary:
	var issues: Array = Geometry.validate_project(next)
	var errs: Array = Geometry.errors_only(issues)
	return {"project": next, "issues": issues, "errors": errs, "valid": errs.is_empty()}


func _apply_preview_result(result: Dictionary) -> void:
	_drag["next"] = result["project"]
	_drag["issues"] = result["issues"]
	_drag["valid"] = bool(result["valid"])
	var errs: Array = result.get("errors", [])
	_drag["error"] = Geometry.errors_text(errs, 1) if not errs.is_empty() else ""
	var warn := ""
	for i in result.get("issues", []):
		if str(i.get("severity", "error")) != "error":
			warn = str(i.get("message", ""))
			break
	_drag["warning"] = warn
	AppState.set_preview(result["project"], result["issues"], bool(result["valid"]))
	_emit_hint_now()
	queue_redraw()


func _on_left_release(local: Vector2) -> void:
	if _pan_active:
		_pan_active = false
		_update_cursor()
		return
	if _underlay.is_dragging():
		var ures: Dictionary = _underlay.end_drag()
		if not bool(ures.get("ok", true)):
			var umsg := str(ures.get("error", "The reference image could not be moved."))
			AppState.show_toast("error", umsg)
			flash_error(umsg)
		_update_cursor()
		_emit_hint_now()
		queue_redraw()
		return
	if _drag.is_empty():
		if _tool != "select":
			var active_tool = _active_tool()
			if active_tool != null and bool(active_tool.on_left_release(local, screen_to_world(local))):
				_update_cursor()
				_emit_hint_now()
				queue_redraw()
		return
	var d: Dictionary = _drag
	_drag = {}
	if not bool(d.get("started", false)):
		AppState.clear_preview()
		_emit_hint_now()
		_update_cursor()
		queue_redraw()
		return
	var kind := str(d["kind"])
	var id := str(d["id"])
	var delta: Vector2 = d.get("delta", Vector2.ZERO)
	var changed := delta.length() > 0.0005
	AppState.clear_preview()
	if not bool(d.get("valid", true)):
		var msg: String = str(d.get("error", "This edit would break the plan."))
		AppState.show_toast("error", msg)
		_current_hint = msg
		_current_hint_error = true
		hint_changed.emit(msg, true)
		_update_cursor()
		queue_redraw()
		return
	if not changed:
		_emit_hint_now()
		_update_cursor()
		queue_redraw()
		return
	# The user may have released after the project changed; do not clobber newer edits.
	if AppState.project != d["base"]:
		AppState.show_toast("info", "The plan changed during the drag, so the edit was cancelled.")
		_emit_hint_now()
		return
	var next: Dictionary = d["next"]
	var label := "Edit"
	var affected := {}
	match kind:
		"wall":
			label = "Move wall"
			affected = {"walls": [id]}
		"opening":
			label = "Move opening"
			affected = {"openings": [id]}
		"furniture":
			label = "Move furniture"
			affected = {"furniture": [id]}
	var res: Dictionary = AppState.commit_project(next, label, affected)
	if not bool(res.get("ok", false)):
		var msg2: String = Geometry.errors_text(res.get("errors", res.get("issues", [])), 1)
		AppState.show_toast("error", msg2)
		_current_hint = msg2
		_current_hint_error = true
		hint_changed.emit(msg2, true)
	else:
		_emit_hint_now()
	_update_cursor()
	queue_redraw()


func _update_hover(local: Vector2) -> void:
	var new_irc := ""
	if _irc_enabled and _tool == "select" and _placement_type == "" and _drag.is_empty() and not _pan_active:
		new_irc = _irc_badge_at(local)
	if new_irc != _irc_hover:
		_irc_hover = new_irc
		_emit_hint_now()
		queue_redraw()
	var new_clash := ""
	if _clash_enabled and new_irc == "" and _tool == "select" and _placement_type == "" and _drag.is_empty() and not _pan_active:
		new_clash = _clash_badge_at(local)
	if new_clash != _clash_hover:
		_clash_hover = new_clash
		_emit_hint_now()
		queue_redraw()
	if _underlay.is_calibrating():
		_hover = {"kind": "", "id": ""}
	elif _tool != "select" or _placement_type != "" or not _drag.is_empty() or _pan_active:
		_hover = {"kind": "", "id": ""}
		if _tool != "select" and _placement_type == "":
			var active_tool = _active_tool()
			if active_tool != null:
				active_tool.on_mouse_move(local, screen_to_world(local))
	elif _irc_hover != "" or _clash_hover != "":
		_hover = {"kind": "", "id": ""}
	else:
		var hit := _hit_at(screen_to_world(local))
		_hover = {"kind": str(hit.get("kind", "")), "id": str(hit.get("id", ""))}
	_update_cursor()


func _update_cursor() -> void:
	if _pan_active or not _drag.is_empty() or _underlay.is_dragging():
		mouse_default_cursor_shape = Control.CURSOR_DRAG
	elif _underlay.is_calibrating():
		mouse_default_cursor_shape = Control.CURSOR_CROSS
	elif _space_down:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif _irc_hover != "" or _clash_hover != "":
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif _placement_type != "":
		mouse_default_cursor_shape = Control.CURSOR_CROSS
	elif _tool != "select":
		var active_tool = _active_tool()
		mouse_default_cursor_shape = active_tool.cursor_shape() if active_tool != null else Control.CURSOR_CROSS
	elif str(_hover.get("kind", "")) != "":
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = Control.CURSOR_ARROW


# ---------------------------------------------------------------------------
# Keyboard object actions
# ---------------------------------------------------------------------------

func _delete_selected() -> void:
	if _drag.size() > 0:
		return
	var sel: Dictionary = AppState.selection
	var kind := str(sel.get("kind", ""))
	var id := str(sel.get("id", ""))
	if kind != "furniture" and kind != "opening":
		if kind == "wall" or kind == "room":
			AppState.show_toast("info", "Walls and rooms stay in the model. Move them instead of deleting them.")
		return
	var item: Dictionary = Geometry.find_furniture(AppState.project, id) if kind == "furniture" else Geometry.find_opening(AppState.project, id)
	if item.is_empty():
		return
	var next: Dictionary = Geometry.remove_object(AppState.project, kind, id)
	var label := "Delete furniture" if kind == "furniture" else "Delete opening"
	var res: Dictionary = AppState.commit_project(next, label, {("furniture" if kind == "furniture" else "openings"): [id]})
	if bool(res.get("ok", false)):
		AppState.clear_selection()
		AppState.show_toast("success", "%s removed. Undo brings it back." % str(item.get("name", item.get("label", "Item"))))
	else:
		AppState.show_toast("error", Geometry.errors_text(res.get("errors", []), 1))


func _rotate_selected() -> void:
	if _drag.size() > 0:
		return
	var sel: Dictionary = AppState.selection
	if str(sel.get("kind", "")) != "furniture":
		return
	var id := str(sel.get("id", ""))
	var f: Dictionary = Geometry.find_furniture(AppState.project, id)
	if f.is_empty():
		return
	var next: Dictionary = Geometry.apply_furniture_edit(AppState.project, id, {"rotation": float(f.get("rotation", 0.0)) + PI / 12.0})
	var res: Dictionary = AppState.commit_project(next, "Rotate furniture", {"furniture": [id]})
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", Geometry.errors_text(res.get("errors", []), 1))


# ---------------------------------------------------------------------------
# Draw: assemble the render context and delegate to the renderer, then tool overlays
# ---------------------------------------------------------------------------

func _draw() -> void:
	if _renderer == null:
		return
	var render_project: Dictionary = AppState.effective_project()
	var previewing := not AppState.preview.is_empty()
	var preview_invalid := previewing and not bool(AppState.preview_valid)
	var units := str(render_project.get("displayUnits", "imperial"))
	var computed: Dictionary = Geometry.compute_rooms(render_project)
	var base: Dictionary = AppState.baseline_project
	var compare_on := bool(AppState.ui.get("compare", false)) and not base.is_empty() and int(base.get("schemaVersion", 0)) >= 1
	var measure_tool = _tools.get("measure")
	var ctx: Dictionary = {
		"project": render_project,
		"snap_project": AppState.project,
		"zoom": _zoom,
		"center": _view_center,
		"size": size,
		"units": units,
		"computed": computed,
		"previewing": previewing,
		"preview_invalid": preview_invalid,
		"preview_issues": AppState.preview_issues,
		"compare_on": compare_on,
		"ui_compare": bool(AppState.ui.get("compare", false)),
		"baseline": base,
		"selection": AppState.selection,
		"hover": _hover,
		"drag": _drag,
		"drag_kind": str(_drag.get("kind", "")),
		"drag_id": str(_drag.get("id", "")),
		"conflict_header": _conflict_header(),
		"tool": _tool,
		"measure_start": measure_tool.start if measure_tool != null else null,
		"measure_end": measure_tool.end if measure_tool != null else null,
		"mouse_screen": _mouse_screen,
		"active_level_id": _active_level_id(),
		"last_change": AppState.last_change,
		"now_ms": Time.get_ticks_msec(),
		"reduced_motion": bool(AppState.view.get("reducedMotion", false)),
		"underlay": _underlay,
		"irc_enabled": _irc_enabled,
		"irc_diagnostics": _irc_diags,
		"irc_selected": _irc_selected,
		"irc_hover": _irc_hover,
		"clash_enabled": _clash_enabled,
		"clash_diagnostics": _clash_diags,
		"clash_selected": _clash_selected,
		"clash_hover": _clash_hover,
	}
	_renderer.draw_all(self, ctx)
	var active_tool = _active_tool()
	if active_tool != null:
		active_tool.draw_overlay(self, ctx)


func _process(_delta: float) -> void:
	# Only redraw while a highlight animation is live, so the idle plan is motion-free.
	var lc: Dictionary = AppState.last_change
	if not lc.is_empty() and int(lc.get("at", 0)) > 0:
		var age := float(Time.get_ticks_msec() - int(lc.get("at", 0))) / 1000.0
		if age <= HIGHLIGHT_SECONDS + 0.05:
			queue_redraw()

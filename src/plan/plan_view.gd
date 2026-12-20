extends Control
class_name HWPlanView
## Custom-drawn, interactive 2D floor plan. Reads AppState directly, never edits the project
## except through AppState.preview_* and AppState.commit_project.

signal place_requested(type: String, pos: Vector2)
signal placement_cancelled
signal hint_changed(text: String, is_error: bool)

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")

const GRID_STEP := 0.05
const FONT_ROOM := 17
const FONT_ROOM_SMALL := 15
const FONT_AREA := 11
const MIN_ZOOM := 22.0
const MAX_ZOOM := 200.0
const HIGHLIGHT_SECONDS := 3.0

# --- palette local to the paper plan
const C_WALL := Color(0.122, 0.169, 0.141, 1.0)
const C_WALL_HOVER := Color(0.176, 0.247, 0.2, 1.0)
const C_WALL_SELECTED := Color(0.2, 0.29, 0.23, 1.0)
const C_WALL_BAD := Color(0.6, 0.28, 0.21, 0.78)
const C_GLASS := Color(0.68, 0.78, 0.75, 0.95)
const C_GLASS_LINE := Color(0.24, 0.32, 0.29, 0.9)
const C_CUT := Color(0.953, 0.929, 0.878, 1.0)
const C_OAK_FLOOR := Color(0.818, 0.733, 0.6, 0.33)
const C_BATH_FLOOR := Color(0.63, 0.72, 0.63, 0.38)
const C_PLASTER_FLOOR := Color(0.79, 0.77, 0.72, 0.32)
const C_DECK := Color(0.8, 0.7, 0.55, 0.36)
const C_DECK_LINE := Color(0.45, 0.35, 0.24, 0.24)
const C_FURN := Color(0.985, 0.965, 0.925, 0.88)
const C_FURN_LINE := Color(0.22, 0.28, 0.24, 0.62)
const C_RUG := Color(0.73, 0.63, 0.46, 0.3)
const C_DIM := Color(0.33, 0.36, 0.32, 0.82)
const C_DIM_LINE := Color(0.33, 0.36, 0.32, 0.38)
const C_SAVED := Color(0.7, 0.36, 0.27, 0.92)

var _font_display: Font
var _font_regular: Font
var _font_medium: Font
var _font_bold: Font

var _tool := "select"
var _placement_type := ""
var _zoom := 48.0
var _view_center := Vector2(0.0, 1.4)
var _user_view := false
var _space_down := false
var _pan_active := false
var _pan_button := 0
var _drag: Dictionary = {}
var _hover: Dictionary = {"kind": "", "id": ""}
var _measure_start = null
var _measure_end = null
var _mouse_screen := Vector2.ZERO
var _mouse_in := false
var _current_hint := ""
var _current_hint_error := false
var _built_once := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	_font_display = UIKit.font("display")
	_font_regular = UIKit.font("regular")
	_font_medium = UIKit.font("medium")
	_font_bold = UIKit.font("bold")
	AppState.project_changed.connect(_on_project_changed)
	AppState.selection_changed.connect(_on_selection_changed)
	AppState.state_changed.connect(_on_state_changed)
	AppState.workspace_changed.connect(_on_workspace_changed)
	if AppState.ui.get("planTool", "select") == "measure":
		_tool = "measure"
	else:
		_tool = "select"
	set_process(true)
	call_deferred("_initial_fit")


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
		if str(_hover.get("kind", "")) != "":
			_hover = {"kind": "", "id": ""}
			queue_redraw()


func _on_workspace_changed(_ws: String) -> void:
	if AppState.workspace != "plan":
		cancel_interaction()
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
	if _tool == "measure":
		_measure_start = null
		_measure_end = null
	queue_redraw()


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
	if not has:
		return Rect2(-8.0, -5.0, 16.0, 14.0)
	return b.grow_individual(1.15, 0.9, 1.15, 0.9)


func world_to_screen(p: Vector2) -> Vector2:
	return (p - _view_center) * _zoom + size * 0.5


func screen_to_world(p: Vector2) -> Vector2:
	return (p - size * 0.5) / _zoom + _view_center


func _world_rect_to_screen(r: Rect2) -> Rect2:
	var a := world_to_screen(r.position)
	return Rect2(a, r.size * _zoom)


func _snap_grid(p: Vector2) -> Vector2:
	return Vector2(snappedf(p.x, GRID_STEP), snappedf(p.y, GRID_STEP))


func _snap_with_endpoints(p: Vector2, project: Dictionary) -> Vector2:
	## Grid snap plus endpoint snap when the cursor is close to a wall endpoint.
	var snapped := _snap_grid(p)
	var best := snapped
	var best_dist := 0.16
	for w in project.get("walls", []):
		for k in ["a", "b"]:
			var e := Vector2(float(w[k][0]), float(w[k][1]))
			var d := e.distance_to(p)
			if d < best_dist:
				best_dist = d
				best = e
	return best


# ---------------------------------------------------------------------------
# Hints and external controls (used by HWPlanWorkspace)
# ---------------------------------------------------------------------------

func set_tool(tool: String) -> void:
	if _drag.size() > 0:
		cancel_interaction()
	_tool = "measure" if tool == "measure" else "select"
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
	if _tool != "measure":
		_measure_start = null
		_measure_end = null
	AppState.set_ui({"planTool": _tool})
	_update_cursor()
	_emit_hint_now()
	queue_redraw()


func set_placement_type(type: String) -> void:
	if _drag.size() > 0:
		cancel_interaction()
	_placement_type = type
	_tool = "select"
	if _placement_type != "":
		_measure_start = null
		_measure_end = null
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
	if _placement_type != "":
		_placement_type = ""
		placement_cancelled.emit()
		had = true
	if _measure_start != null or _measure_end != null:
		_measure_start = null
		_measure_end = null
		had = true
	_pan_active = false
	_space_down = false
	_update_cursor()
	if had:
		_emit_hint_now()
	queue_redraw()


func _default_hint() -> String:
	if _placement_type != "":
		return "Click the plan to place a %s · Esc cancels" % _placement_type.replace("-", " ")
	if _tool == "measure":
		if _measure_start == null or _measure_end != null:
			return "Click a first point to measure · snaps to grid and wall ends · Esc cancels" if _measure_start == null else "Measurement set · click to start a new one · Esc clears"
		return "Click a second point · Esc cancels"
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
		_measure_start = null
		_measure_end = null
		if reason == "load":
			_placement_type = ""
			placement_cancelled.emit()
			_user_view = false
			fit_view()
		_emit_hint_now()
	elif reason == "edit":
		_emit_hint_now()
	queue_redraw()


func _on_selection_changed() -> void:
	if _drag.is_empty():
		_emit_hint_now()
	queue_redraw()


func _on_state_changed() -> void:
	var st := "measure" if str(AppState.ui.get("planTool", "select")) == "measure" else "select"
	if st != _tool and _drag.is_empty():
		_tool = st
	if _drag.is_empty():
		_emit_hint_now()
	queue_redraw()


# ---------------------------------------------------------------------------
# Hit testing
# ---------------------------------------------------------------------------

func _hit_at(world: Vector2) -> Dictionary:
	var project: Dictionary = AppState.project
	# 1. Openings first.
	var best_op := {}
	var best_op_dist := INF
	for o in project.get("openings", []):
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if w.is_empty():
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
	# 2. Furniture, non-rugs first, top-most last-added first.
	for pass_i in 2:
		var items: Array = project.get("furniture", [])
		for i in range(items.size() - 1, -1, -1):
			var f: Dictionary = items[i]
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
	# 3. Room labels only (not whole rooms).
	var rooms: Dictionary = Geometry.compute_rooms(project)
	for r in rooms.get("rooms", []):
		var rect := _room_label_rect(r)
		if rect.has_point(_mouse_screen):
			return {"kind": "room", "id": str(r.get("id", ""))}
	# 4. Walls.
	var best_wall := {}
	var best_wall_dist := INF
	for w in project.get("walls", []):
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


func _room_label_world(r: Dictionary) -> Vector2:
	var id := str(r.get("id", ""))
	if id == "room-living":
		# The open kitchen/living room seed sits near the dining table; put the label
		# in the clear strip beside the deck door.
		return Vector2(-1.35, 3.08)
	if id == "room-bath":
		return Vector2(-2.0, -2.15)
	return r.get("seed", Vector2.ZERO)


func _room_label_name_size(r: Dictionary) -> int:
	return FONT_ROOM if str(r.get("name", "")).length() <= 11 else FONT_ROOM_SMALL


func _room_label_rect(r: Dictionary) -> Rect2:
	var units := str(AppState.effective_project().get("displayUnits", "imperial"))
	var name_text := str(r.get("name", "Room"))
	var area_text := Geometry.format_area(float(r.get("areaM2", 0.0)), units, true)
	var fs := _room_label_name_size(r)
	var tw := maxf(_text_w(name_text, _font_display, fs), _text_w(area_text, _font_medium, FONT_AREA))
	var w := tw + 24.0
	var h := float(fs) + float(FONT_AREA) + 18.0
	var c := world_to_screen(_room_label_world(r))
	return Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)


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
		if _pan_active:
			_view_center -= event.relative / _zoom
			_user_view = true
			queue_redraw()
			accept_event()
		elif _drag.size() > 0:
			_update_drag(screen_to_world(event.position))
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


func _mouse_world_update(local_pos: Vector2) -> void:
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
	if key == KEY_ESCAPE:
		var had_interaction := _drag.size() > 0 or _measure_start != null or _measure_end != null or _placement_type != ""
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
	if _tool == "measure":
		var snapped := _snap_with_endpoints(world, AppState.project)
		if _measure_start == null or _measure_end != null:
			_measure_start = snapped
			_measure_end = null
		else:
			_measure_end = snapped
		_emit_hint_now()
		queue_redraw()
		return
	var hit := _hit_at(world)
	if str(hit.get("kind", "")) == "":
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


func _on_left_release(_local: Vector2) -> void:
	if _pan_active:
		_pan_active = false
		_update_cursor()
		return
	if _drag.is_empty():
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
	if _tool == "measure" or _placement_type != "" or not _drag.is_empty() or _pan_active:
		_hover = {"kind": "", "id": ""}
	else:
		var hit := _hit_at(screen_to_world(local))
		_hover = {"kind": str(hit.get("kind", "")), "id": str(hit.get("id", ""))}
	_update_cursor()


func _update_cursor() -> void:
	if _pan_active:
		mouse_default_cursor_shape = Control.CURSOR_DRAG
	elif not _drag.is_empty():
		mouse_default_cursor_shape = Control.CURSOR_DRAG
	elif _space_down:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif _tool == "measure" or _placement_type != "":
		mouse_default_cursor_shape = Control.CURSOR_CROSS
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
# Drawing helpers
# ---------------------------------------------------------------------------

func _text_w(text: String, font: Font, fs: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _draw_text(text: String, pos: Vector2, font: Font, fs: int, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(font, pos, text, align, width, fs, color)


func _draw_text_centered(text: String, center: Vector2, font: Font, fs: int, color: Color) -> void:
	var tw := _text_w(text, font, fs)
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	var base_y := center.y + (asc - desc) * 0.5
	draw_string(font, Vector2(center.x - tw * 0.5, base_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _draw_pill(rect: Rect2, bg: Color, border: Color, bw: int = 0, radius: int = 8) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = bw
	sb.border_width_top = bw
	sb.border_width_right = bw
	sb.border_width_bottom = bw
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.anti_aliasing = true
	draw_style_box(sb, rect)


func _draw_dashed_rect(rect: Rect2, color: Color, width: float = 1.6, dash: float = 6.0, gap: float = 4.0) -> void:
	var a := rect.position
	var b := Vector2(rect.end.x, rect.position.y)
	var c := rect.end
	var d := Vector2(rect.position.x, rect.end.y)
	draw_dashed_line(a, b, color, width, dash, true, true)
	draw_dashed_line(b, c, color, width, dash, true, true)
	draw_dashed_line(c, d, color, width, dash, true, true)
	draw_dashed_line(d, a, color, width, dash, true, true)


func _quad_screen(pa: Vector2, pb: Vector2, half_w: float) -> PackedVector2Array:
	var ab := pb - pa
	if ab.length() < 1e-8:
		return PackedVector2Array()
	var n := Vector2(ab.y, -ab.x).normalized() * half_w
	return PackedVector2Array([world_to_screen(pa + n), world_to_screen(pb + n), world_to_screen(pb - n), world_to_screen(pa - n)])


func _furniture_world_point(f: Dictionary, lx: float, lz: float) -> Vector2:
	var c := Vector2(float(f["position"][0]), float(f["position"][1]))
	return c + Vector2(lx, lz).rotated(-float(f.get("rotation", 0.0)))


func _f2s(f: Dictionary, lx: float, lz: float) -> Vector2:
	return world_to_screen(_furniture_world_point(f, lx, lz))


func _draw_fill_poly(points: PackedVector2Array, color: Color) -> void:
	if points.size() >= 3:
		draw_colored_polygon(points, color)


func _draw_poly_outline(points: PackedVector2Array, color: Color, width: float = 1.2) -> void:
	if points.size() >= 2:
		var closed := PackedVector2Array(points)
		closed.append(points[0])
		draw_polyline(closed, color, width, true)


func _draw_local_rect(f: Dictionary, lx: float, lz: float, rw: float, rd: float, fill: Color, outline: Color, width: float = 1.0, radius: float = 0.0) -> void:
	var pts := PackedVector2Array([_f2s(f, lx - rw * 0.5, lz - rd * 0.5), _f2s(f, lx + rw * 0.5, lz - rd * 0.5), _f2s(f, lx + rw * 0.5, lz + rd * 0.5), _f2s(f, lx - rw * 0.5, lz + rd * 0.5)])
	if fill.a > 0.001:
		_draw_fill_poly(pts, fill)
	if width > 0.0:
		_draw_poly_outline(pts, outline, width)


func _draw_local_ellipse(f: Dictionary, lx: float, lz: float, rx: float, rz: float, fill: Color, outline: Color, width: float = 1.0) -> void:
	var pts := PackedVector2Array()
	for i in 14:
		var ang := TAU * float(i) / 14.0
		pts.append(_f2s(f, lx + cos(ang) * rx, lz + sin(ang) * rz))
	if fill.a > 0.001:
		_draw_fill_poly(pts, fill)
	if width > 0.0:
		_draw_poly_outline(pts, outline, width)


func _draw_local_line(f: Dictionary, x1: float, z1: float, x2: float, z2: float, color: Color, width: float = 1.2) -> void:
	draw_line(_f2s(f, x1, z1), _f2s(f, x2, z2), color, width, true)


func _draw_local_dot(f: Dictionary, lx: float, lz: float, r: float, color: Color) -> void:
	draw_circle(_f2s(f, lx, lz), r, color)


# ---------------------------------------------------------------------------
# Main draw
# ---------------------------------------------------------------------------

func _draw() -> void:
	if _font_display == null:
		return
	var render_project: Dictionary = AppState.effective_project()
	var previewing := not AppState.preview.is_empty()
	var preview_invalid := previewing and not bool(AppState.preview_valid)
	var units := str(render_project.get("displayUnits", "imperial"))
	var computed: Dictionary = Geometry.compute_rooms(render_project)
	var compare_on := bool(AppState.ui.get("compare", false)) and not AppState.baseline_project.is_empty() and int(AppState.baseline_project.get("schemaVersion", 0)) >= 1

	_draw_dot_grid()
	_draw_corner_foliage()

	# 1. Floor cells from derived rooms.
	for r in computed.get("rooms", []):
		var col := _floor_color(str(r.get("floorMaterial", "oak-floor")))
		for c in r.get("cells", []):
			draw_rect(_world_rect_to_screen(c), col, true)

	# 2. Deck + steps.
	_draw_decks(render_project, units, computed)

	# 3. Furniture (rugs and low items first).
	_draw_furniture(render_project, preview_invalid)

	# 4. Walls.
	var sel: Dictionary = AppState.selection
	var drag_kind := str(_drag.get("kind", ""))
	var drag_id := str(_drag.get("id", ""))
	for w in render_project.get("walls", []):
		var wid := str(w.get("id", ""))
		var wr := _world_rect_to_screen(Geometry.wall_rect(w))
		var fill := C_WALL
		var is_sel := str(sel.get("kind", "")) == "wall" and str(sel.get("id", "")) == wid
		var is_hover := str(_hover.get("kind", "")) == "wall" and str(_hover.get("id", "")) == wid and _drag.is_empty()
		if is_sel:
			fill = C_WALL_SELECTED
		elif is_hover:
			fill = C_WALL_HOVER
		if previewing and drag_kind == "wall" and drag_id == wid:
			if preview_invalid:
				fill = C_WALL_BAD
			else:
				fill = Color(0.24, 0.34, 0.27, 1.0)
		draw_rect(wr, fill, true)

	# 5. Openings: cut gaps, glazing, door swings.
	for o in render_project.get("openings", []):
		_draw_opening(render_project, o, preview_invalid)

	# 6. Compare overlay with the saved version, same camera transform.
	if compare_on:
		_draw_compare_overlay(units)

	# 7. Room labels.
	for r in computed.get("rooms", []):
		_draw_room_label(r, units)

	# 8. Overall dimensions (follow the preview while dragging an outer wall).
	_draw_overall_dimensions(render_project, units)

	# 9. Selection outlines and handles.
	if not preview_invalid:
		_draw_selection_overlay(render_project)
	if previewing and drag_kind == "wall" and drag_id != "":
		var pw: Dictionary = Geometry.find_wall(render_project, drag_id)
		if not pw.is_empty():
			var pr := _world_rect_to_screen(Geometry.wall_rect(pw)).grow(3.0)
			_draw_dashed_rect(pr, C_WALL_BAD if preview_invalid else Schema.C_AMBER, 2.6, 7.0, 4.0)

	# 10. Last-change outline.
	_draw_last_change(render_project, units)

	# 11. Featured-wall affordance.
	if str(sel.get("kind", "")) == "wall" and str(sel.get("id", "")) == "w-feature" and _drag.is_empty() and _tool == "select" and _placement_type == "" and not compare_on:
		var fw: Dictionary = Geometry.find_wall(render_project, "w-feature")
		if not fw.is_empty():
			var mid := (Geometry.wall_a(fw) + Geometry.wall_b(fw)) * 0.5
			var sp := world_to_screen(mid)
			var txt := "Featured wall · drag to slide"
			var tw := _text_w(txt, _font_bold, 11)
			var pill := Rect2(sp.x - tw * 0.5 - 11.0, sp.y + 22.0, tw + 22.0, 25.0)
			_draw_pill(pill, Schema.C_AMBER_SOFT, Schema.C_AMBER, 1, 12)
			_draw_text_centered(txt, pill.position + pill.size * 0.5, _font_bold, 11, Schema.C_INK)

	# 12. Measure overlay.
	if _tool == "measure":
		_draw_measure(units)

	# 13. Invalid-drag explanation callout.
	if preview_invalid:
		_draw_conflict_callout()

	# 14. Compare legend.
	if compare_on:
		_draw_compare_legend()

	# 15. Empty-plan state.
	if render_project.get("walls", []).is_empty():
		_draw_text_centered("No walls on the plan yet", size * 0.5 + Vector2(0, -10), _font_display, 26, Schema.C_INK_SOFT)
		_draw_text_centered("Open the Woodland Cabin from the menu to start again.", size * 0.5 + Vector2(0, 18), _font_regular, 13, Schema.C_MUTED)


func _draw_dot_grid() -> void:
	var step := 0.5
	var px := step * _zoom
	if px < 13.0:
		step = 1.0
		px = _zoom
	if px < 9.0:
		return
	var top_left := screen_to_world(Vector2.ZERO)
	var bottom_right := screen_to_world(size)
	var x0: float = floorf(top_left.x / step) * step
	var z0: float = floorf(top_left.y / step) * step
	var col := Color(Schema.C_INK, 0.075)
	var x := x0
	while x <= bottom_right.x + step:
		var z := z0
		while z <= bottom_right.y + step:
			var sp := world_to_screen(Vector2(x, z))
			draw_circle(sp, 1.05, col)
			z += step
		x += step


func _draw_corner_foliage() -> void:
	# Restrained original line botanical decoration in the lower corners.
	var c := Color(0.33, 0.42, 0.33, 0.16)
	var c2 := Color(0.33, 0.42, 0.33, 0.1)
	# Lower-left sprig.
	var base := Vector2(26.0, size.y - 18.0)
	var tip := base + Vector2(118.0, -128.0)
	draw_line(base, tip, c, 1.4, true)
	for i in 6:
		var t := 0.18 + 0.13 * float(i)
		var p := base.lerp(tip, t)
		var side := 1.0 if i % 2 == 0 else -1.0
		var dir := (tip - base).normalized()
		var nrm := Vector2(-dir.y, dir.x) * side
		var leaf_tip := p + dir * 16.0 + nrm * (24.0 - float(i) * 1.6)
		draw_line(p, leaf_tip, c, 1.2, true)
		draw_line(p.lerp(leaf_tip, 0.55) + nrm * -3.0, p.lerp(leaf_tip, 0.55) + nrm * 3.0, c2, 1.0, true)
	# Lower-right fern arcs.
	var rb := Vector2(size.x - 20.0, size.y - 12.0)
	for k in 3:
		var a0 := -2.62 + float(k) * 0.17
		var length := 112.0 - float(k) * 20.0
		var prev := rb
		for j in range(1, 9):
			var t2 := float(j) / 8.0
			var ang := a0 + t2 * 0.55
			var p2 := rb + Vector2(cos(ang), sin(ang)) * length * t2
			draw_line(prev, p2, c, 1.3, true)
			if j % 2 == 0 and j < 8:
				var nrm2 := Vector2(-sin(ang), cos(ang))
				draw_line(p2, p2 + nrm2 * 9.0 + Vector2(cos(ang), sin(ang)) * 4.0, c2, 1.1, true)
			prev = p2


func _floor_color(mat: String) -> Color:
	match mat:
		"oak-floor": return C_OAK_FLOOR
		"bath-tile": return C_BATH_FLOOR
		"plaster": return C_PLASTER_FLOOR
		_: return Color(0.79, 0.77, 0.72, 0.28)


func _draw_decks(project: Dictionary, units: String, computed: Dictionary) -> void:
	for d in project.get("decks", []):
		var pts_w: Array = d.get("polygon", [])
		if pts_w.size() < 3:
			continue
		var pts := PackedVector2Array()
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for p in pts_w:
			var v := Vector2(float(p[0]), float(p[1]))
			pts.append(world_to_screen(v))
			mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.y))
			mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.y))
		_draw_fill_poly(pts, C_DECK)
		# Deck boards: thin parallel lines along X, only for the rectangular deck.
		var step_px := 0.25 * _zoom
		if pts_w.size() == 4 and step_px >= 5.0:
			var z := mn.y + 0.25
			while z < mx.y:
				draw_line(world_to_screen(Vector2(mn.x, z)), world_to_screen(Vector2(mx.x, z)), C_DECK_LINE, 0.9, true)
				z += 0.25
		_draw_poly_outline(pts, Color(0.45, 0.35, 0.24, 0.5), 1.2)
		# Steps.
		if d.has("steps"):
			var st: Dictionary = d["steps"]
			var sx := float(st.get("x", 0.0))
			var sw := float(st.get("width", 1.6))
			var sz := float(st.get("z", 7.0))
			var count := int(st.get("count", 3))
			var depth := float(st.get("depth", 0.32))
			for i in count:
				var r_w := Rect2(sx - sw * 0.5, sz + float(i) * depth, sw, depth)
				var r_s := _world_rect_to_screen(r_w)
				var shade := Color(0.74, 0.63, 0.48, 0.5 - float(i) * 0.05)
				draw_rect(r_s, shade, true)
				draw_rect(r_s, Color(0.45, 0.35, 0.24, 0.45), false, 1.0)
		# Deck label.
		var c_w: Vector2 = Geometry.polygon_centroid(pts_w)
		c_w += Vector2(0.0, 0.35)
		var label := "Deck"
		var area := Geometry.format_area(Geometry.polygon_area(pts_w), units, true)
		var c := world_to_screen(c_w)
		var w := maxf(_text_w(label, _font_display, FONT_ROOM_SMALL), _text_w(area, _font_medium, FONT_AREA)) + 24.0
		var h := float(FONT_ROOM_SMALL) + float(FONT_AREA) + 18.0
		var rect := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
		_draw_pill(rect, Color(Schema.C_PAPER, 0.8), Color(Schema.C_INK, 0.06), 1, 8)
		_draw_text_centered(label, Vector2(c.x, rect.position.y + 16.0), _font_display, FONT_ROOM_SMALL, Schema.C_INK_SOFT)
		_draw_text_centered(area, Vector2(c.x, rect.position.y + 33.0), _font_medium, FONT_AREA, Schema.C_MUTED)


func _furniture_draw_order(project: Dictionary) -> Array:
	var items: Array = project.get("furniture", []).duplicate()
	items.sort_custom(func(a, b):
		var pa := _furniture_rank(a)
		var pb := _furniture_rank(b)
		if pa == pb:
			return float(a.get("elevation", 0.0)) < float(b.get("elevation", 0.0))
		return pa < pb
	)
	return items


func _furniture_rank(f: Dictionary) -> int:
	match str(f.get("type", "")):
		"rug": return 0
		"bed": return 1
		"sofa", "armchair", "deck-chair": return 2
		"dining-table", "coffee-table", "side-table", "deck-table", "kitchen-island", "kitchen-run", "range", "fridge", "wardrobe", "dresser", "vanity", "bathtub", "toilet", "nightstand": return 3
		"dining-chair", "stool": return 4
		"plant", "floor-lamp", "pendant", "decor": return 5
		_: return 3


func _draw_furniture(project: Dictionary, preview_invalid: bool) -> void:
	var sel: Dictionary = AppState.selection
	var drag_kind := str(_drag.get("kind", ""))
	var drag_id := str(_drag.get("id", ""))
	for f in _furniture_draw_order(project):
		var fid := str(f.get("id", ""))
		var typ := str(f.get("type", ""))
		var is_sel := str(sel.get("kind", "")) == "furniture" and str(sel.get("id", "")) == fid
		var is_hover := str(_hover.get("kind", "")) == "furniture" and str(_hover.get("id", "")) == fid and _drag.is_empty()
		var is_bad := preview_invalid and drag_kind == "furniture" and drag_id == fid
		_draw_furniture_symbol(f, typ, is_sel, is_hover, is_bad)


func _draw_furniture_symbol(f: Dictionary, typ: String, is_sel: bool, is_hover: bool, is_bad: bool) -> void:
	var w := float(f.get("width", 0.8))
	var d := float(f.get("depth", 0.8))
	var hw := w * 0.5
	var hd := d * 0.5
	var poly := Geometry.furniture_footprint(f)
	var sp := PackedVector2Array()
	for p in poly:
		sp.append(world_to_screen(p))
	var line := C_FURN_LINE
	var fill := C_FURN
	var outline_w := 1.15
	if typ == "rug":
		_draw_fill_poly(sp, C_RUG)
		_draw_dashed_rect(_poly_bounds(sp), Color(0.45, 0.36, 0.25, 0.42), 1.1, 5.0, 4.0)
		_draw_dashed_rect(_poly_bounds(sp).grow(-7.0), Color(0.45, 0.36, 0.25, 0.26), 1.0, 4.0, 4.0)
		_draw_furniture_highlight(sp, is_sel, is_hover, is_bad)
		return
	if typ == "plant":
		var pot_r := minf(w, d) * 0.24
		_draw_local_ellipse(f, 0.0, 0.0, pot_r, pot_r, Color(0.74, 0.52, 0.4, 0.45), line, 1.1)
		for i in 7:
			var a := TAU * float(i) / 7.0 + 0.3
			var rr := minf(hw, hd) * (0.62 + 0.12 * float(i % 2))
			_draw_local_ellipse(f, cos(a) * rr * 0.62, sin(a) * rr * 0.62, rr * 0.42, rr * 0.3, Color(0.33, 0.45, 0.29, 0.36), Color(0.25, 0.35, 0.24, 0.55), 0.9)
		_draw_furniture_highlight(sp, is_sel, is_hover, is_bad)
		return
	if typ == "pendant" or typ == "floor-lamp":
		var r := maxf(hw, hd) * _zoom
		var c := _f2s(f, 0.0, 0.0)
		draw_circle(c, maxf(r, 5.0), Color(0.98, 0.93, 0.8, 0.6) if typ == "pendant" else fill, true)
		draw_arc(c, maxf(r, 5.0), 0.0, TAU, 20, line, 1.2, true)
		draw_circle(c, 2.2, line)
		if typ == "pendant":
			for k in 4:
				var a2 := TAU * float(k) / 4.0 + 0.4
				draw_line(c + Vector2(cos(a2), sin(a2)) * (r + 3.0), c + Vector2(cos(a2), sin(a2)) * (r + 8.0), Color(line, 0.45), 1.0, true)
		_draw_furniture_highlight(sp, is_sel, is_hover, is_bad)
		return
	# Generic body.
	_draw_fill_poly(sp, fill)
	_draw_poly_outline(sp, line, outline_w)
	match typ:
		"sofa":
			var back_z := -hd + minf(0.19, d * 0.22)
			_draw_local_line(f, -hw, back_z, hw, back_z, line, 1.0)
			_draw_local_line(f, -hw + 0.14, -hd, -hw + 0.14, hd, line, 0.9)
			_draw_local_line(f, hw - 0.14, -hd, hw - 0.14, hd, line, 0.9)
			var seats := 3 if w > 2.0 else 2
			for i in range(seats - 1):
				var x := -hw + 0.14 + (w - 0.28) * float(i + 1) / float(seats)
				_draw_local_line(f, x, back_z, x, hd, line, 0.9)
		"armchair", "deck-chair":
			var back_z2 := -hd + minf(0.16, d * 0.22)
			_draw_local_line(f, -hw, back_z2, hw, back_z2, line, 1.0)
			_draw_local_line(f, -hw + 0.12, -hd, -hw + 0.12, hd, line, 0.85)
			_draw_local_line(f, hw - 0.12, -hd, hw - 0.12, hd, line, 0.85)
			if typ == "deck-chair":
				for k in 3:
					var bz := -hd + 0.1 + float(k) * 0.11
					_draw_local_line(f, -hw + 0.16, bz, hw - 0.16, bz, Color(line, 0.5), 0.8)
		"bed":
			var hb_z := -hd + 0.12
			_draw_local_rect(f, 0.0, hb_z, w, 0.13, Color(0.36, 0.25, 0.17, 0.4), line, 1.0)
			var pillow_w := w * 0.34
			var pillow_d := d * 0.2
			_draw_local_rect(f, -w * 0.22, -hd + 0.34, pillow_w, pillow_d, Color(1, 0.99, 0.96, 0.9), line, 0.9)
			_draw_local_rect(f, w * 0.22, -hd + 0.34, pillow_w, pillow_d, Color(1, 0.99, 0.96, 0.9), line, 0.9)
			_draw_local_line(f, -hw, -hd + d * 0.56, hw, -hd + d * 0.56, line, 1.0)
			_draw_local_line(f, -hw, -hd + d * 0.62, hw, -hd + d * 0.62, Color(line, 0.45), 0.8)
		"dining-table", "coffee-table", "side-table", "deck-table":
			_draw_local_rect(f, 0.0, 0.0, w * 0.82, d * 0.78, Color(0, 0, 0, 0), Color(line, 0.42), 0.9)
			if typ == "dining-table":
				_draw_local_line(f, -hw * 0.82, 0.0, hw * 0.82, 0.0, Color(line, 0.22), 0.8)
		"dining-chair":
			var c := _f2s(f, 0.0, 0.03)
			var rad := minf(hw, hd) * 0.78 * _zoom
			draw_circle(c, rad, fill, true)
			draw_arc(c, rad, 0.0, TAU, 16, line, 1.05, true)
			var a := _f2s(f, -hw * 0.72, -hd * 0.72)
			var b := _f2s(f, hw * 0.72, -hd * 0.72)
			draw_line(a, b, line, 2.4, true)
			draw_arc((a + b) * 0.5, rad * 0.86, -PI * 0.86, -PI * 0.14, 10, Color(line, 0.6), 1.0, true)
		"stool":
			var cs := _f2s(f, 0.0, 0.0)
			var rs := minf(hw, hd) * 0.8 * _zoom
			draw_circle(cs, rs, Color(0.97, 0.94, 0.89, 0.95), true)
			draw_arc(cs, rs, 0.0, TAU, 16, line, 1.1, true)
			draw_arc(cs, rs * 0.55, 0.0, TAU, 12, Color(line, 0.35), 0.8, true)
		"kitchen-run", "kitchen-island":
			_draw_local_rect(f, 0.0, 0.0, w * 0.9, d * 0.8, Color(0, 0, 0, 0), Color(line, 0.55), 1.0)
			var n := maxi(2, int(round(w / 0.62)))
			for i in range(1, n):
				var x := -hw + w * float(i) / float(n)
				_draw_local_line(f, x, -hd + 0.05, x, hd - 0.05, Color(line, 0.35), 0.8)
			if str(f.get("variant", "")) == "sink":
				# Sink sits toward the wall (local +Z is the room side, so basin is near local -Z).
				_draw_local_rect(f, -w * 0.06, -0.03, 0.46, 0.32, Color(0.81, 0.86, 0.85, 0.75), line, 1.0)
				_draw_local_dot(f, -w * 0.06, -0.21, 2.4, line)
			if typ == "kitchen-island":
				_draw_local_line(f, 0.0, -hd + 0.04, 0.0, hd - 0.04, Color(line, 0.28), 0.8)
		"range":
			for bx in [-w * 0.23, w * 0.23]:
				for bz2 in [-d * 0.2, d * 0.2]:
					_draw_local_ellipse(f, bx, bz2, 0.085, 0.085, Color(0, 0, 0, 0), Color(line, 0.7), 0.9)
			for k in 3:
				_draw_local_dot(f, -w * 0.28 + float(k) * w * 0.28, d * 0.42, 1.8, Color(line, 0.6))
		"fridge":
			_draw_local_line(f, 0.0, -hd + 0.03, 0.0, hd - 0.03, Color(line, 0.5), 0.9)
			_draw_local_line(f, 0.2, -hd + 0.08, 0.2, -0.02, line, 1.4)
			_draw_local_line(f, -0.2, -hd + 0.08, -0.2, -0.02, line, 1.4)
		"nightstand", "dresser", "wardrobe", "vanity":
			_draw_local_rect(f, 0.0, 0.0, w * 0.86, d * 0.82, Color(0, 0, 0, 0), Color(line, 0.5), 0.9)
			if typ == "vanity":
				_draw_local_ellipse(f, 0.0, 0.0, w * 0.18, d * 0.24, Color(0.82, 0.86, 0.85, 0.7), line, 0.9)
			elif typ == "wardrobe":
				_draw_local_line(f, 0.0, -hd + 0.06, 0.0, hd - 0.06, Color(line, 0.45), 0.9)
				_draw_local_dot(f, -0.05, 0.0, 1.6, line)
				_draw_local_dot(f, 0.05, 0.0, 1.6, line)
			elif typ == "dresser":
				for k in 2:
					_draw_local_line(f, -hw + 0.05, -hd * 0.3 + float(k) * hd * 0.6, hw - 0.05, -hd * 0.3 + float(k) * hd * 0.6, Color(line, 0.35), 0.8)
			else:
				_draw_local_line(f, -hw + 0.05, 0.0, hw - 0.05, 0.0, Color(line, 0.35), 0.8)
		"bathtub":
			_draw_local_rect(f, 0.0, 0.0, w * 0.8, d * 0.7, Color(0.82, 0.88, 0.87, 0.45), line, 1.0)
			_draw_local_dot(f, w * 0.3, 0.0, 2.2, line)
		"toilet":
			_draw_local_rect(f, 0.0, -hd + 0.11, w * 0.86, 0.22, Color(0.95, 0.94, 0.91, 0.9), line, 0.9)
			_draw_local_ellipse(f, 0.0, 0.1, w * 0.35, d * 0.28, Color(0.97, 0.96, 0.93, 0.92), line, 1.0)
		"decor":
			_draw_local_ellipse(f, 0.0, 0.0, hw * 0.72, hd * 0.72, Color(0.82, 0.8, 0.74, 0.7), line, 0.9)
			_draw_local_dot(f, -hw * 0.2, 0.0, 2.2, Color(0.55, 0.62, 0.38, 0.8))
			_draw_local_dot(f, hw * 0.2, 0.05, 2.2, Color(0.55, 0.62, 0.38, 0.8))
		_:
			pass
	_draw_furniture_highlight(sp, is_sel, is_hover, is_bad)


func _poly_bounds(sp: PackedVector2Array) -> Rect2:
	if sp.is_empty():
		return Rect2()
	var r := Rect2(sp[0], Vector2.ZERO)
	for p in sp:
		r = r.expand(p)
	return r


func _draw_furniture_highlight(sp: PackedVector2Array, is_sel: bool, is_hover: bool, is_bad: bool) -> void:
	if sp.size() < 3:
		return
	if is_bad:
		_draw_poly_outline(sp, Schema.C_ERROR, 2.8)
	elif is_sel:
		_draw_poly_outline(sp, Schema.C_AMBER, 2.8)
		# Small corner ticks for a hand-drawn drafting feel.
		for p in sp:
			draw_circle(p, 2.6, Schema.C_AMBER)
	elif is_hover:
		_draw_poly_outline(sp, Color(Schema.C_AMBER, 0.75), 2.0)


func _draw_opening(project: Dictionary, o: Dictionary, preview_invalid: bool) -> void:
	var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
	if w.is_empty():
		return
	var span: Array = Geometry.opening_world_span(project, o)
	var pa: Vector2 = span[0]
	var pb: Vector2 = span[1]
	var th := float(w.get("thickness", 0.12))
	var t_scr := th * _zoom
	var kind := str(o.get("kind", "window"))
	var oid := str(o.get("id", ""))
	var sel: Dictionary = AppState.selection
	var is_sel := str(sel.get("kind", "")) == "opening" and str(sel.get("id", "")) == oid
	var is_hover := str(_hover.get("kind", "")) == "opening" and str(_hover.get("id", "")) == oid and _drag.is_empty()
	var bad := preview_invalid and str(_drag.get("kind", "")) == "opening" and str(_drag.get("id", "")) == oid

	# Cut the wall for the opening.
	var cut := _quad_screen(pa, pb, th * 0.5 + 0.2)
	_draw_fill_poly(cut, C_CUT)
	var dir := (pb - pa).normalized()
	var nrm := Vector2(dir.y, -dir.x)

	if kind == "door" or kind == "opening":
		# Jambs.
		draw_line(world_to_screen(pa - nrm * th * 0.5), world_to_screen(pa + nrm * th * 0.5), C_WALL, 1.6, true)
		draw_line(world_to_screen(pb - nrm * th * 0.5), world_to_screen(pb + nrm * th * 0.5), C_WALL, 1.6, true)
		if kind == "door":
			var offset := float(o.get("offset", 0.0))
			var width := float(o.get("width", 0.9))
			var hinge_a := str(o.get("hinge", "start")) != "end"
			var hinge_w := Geometry.wall_a(w) + dir * (offset + (-width * 0.5 if hinge_a else width * 0.5))
			var closed_dir := dir if hinge_a else -dir
			var swing_w := str(o.get("swing", "north"))
			var swing_vec := nrm if swing_w != "south" and swing_w != "back" else -nrm
			var open_end_w := hinge_w + swing_vec * width
			var hinge_s := world_to_screen(hinge_w)
			var open_s := world_to_screen(open_end_w)
			# Light sweep sector fill.
			var arc_pts := PackedVector2Array([hinge_s])
			var closed_ang := closed_dir.angle()
			var open_ang := swing_vec.angle()
			while open_ang - closed_ang > PI:
				open_ang -= TAU
			while open_ang - closed_ang < -PI:
				open_ang += TAU
			for i in range(1, 13):
				var a := lerpf(closed_ang, open_ang, float(i) / 12.0)
				arc_pts.append(hinge_s + Vector2(cos(a), sin(a)) * width * _zoom)
			_draw_fill_poly(arc_pts, Color(0.72, 0.62, 0.42, 0.13))
			draw_arc(hinge_s, width * _zoom, closed_ang, open_ang, 20, Color(C_WALL, 0.45), 1.25, true)
			draw_line(hinge_s, open_s, C_WALL if not bad else Schema.C_ERROR, 2.6, true)
			draw_circle(hinge_s, 2.6, C_WALL)
	else:
		# Glazing band in the middle of the wall.
		var glass_half := minf(th * 0.24, 0.045)
		var glass := _quad_screen(pa, pb, glass_half)
		_draw_fill_poly(glass, C_GLASS)
		# Outer glass lines.
		draw_line(world_to_screen(pa + nrm * glass_half), world_to_screen(pb + nrm * glass_half), C_GLASS_LINE, 1.2, true)
		draw_line(world_to_screen(pa - nrm * glass_half), world_to_screen(pb - nrm * glass_half), C_GLASS_LINE, 1.2, true)
		# End frames across the wall thickness.
		for p in [pa, pb]:
			draw_line(world_to_screen(p - nrm * (th * 0.5 + 0.03)), world_to_screen(p + nrm * (th * 0.5 + 0.03)), C_WALL, 3.0, true)
		var width_m := float(o.get("width", 1.0))
		if kind == "slider":
			var panels := 3 if width_m < 4.2 else 4
			for i in panels:
				var t0 := float(i) / float(panels)
				var t1 := float(i + 1) / float(panels)
				var q0 := pa.lerp(pb, t0)
				var q1 := pa.lerp(pb, t1)
				# Slight offset alternate panels to read as sliding leaves.
				var off := 0.012 if i % 2 == 0 else -0.012
				var pnl := _quad_screen(q0 + dir * 0.03 + nrm * off, q1 - dir * 0.03 + nrm * off, glass_half * 0.72)
				_draw_poly_outline(pnl, C_GLASS_LINE, 1.35)
			# Threshold line.
			draw_line(world_to_screen(pa - nrm * th * 0.38), world_to_screen(pb - nrm * th * 0.38), Color(C_GLASS_LINE, 0.45), 0.9, true)
			draw_line(world_to_screen(pa + nrm * th * 0.38), world_to_screen(pb + nrm * th * 0.38), Color(C_GLASS_LINE, 0.45), 0.9, true)
		else:
			var lites := maxi(1, int(round(width_m / 0.95)))
			if bool(o.get("gable", false)):
				lites = 4
			for i in range(1, lites):
				var q := pa.lerp(pb, float(i) / float(lites))
				draw_line(world_to_screen(q - nrm * (th * 0.28)), world_to_screen(q + nrm * (th * 0.28)), C_GLASS_LINE, 1.8, true)
			# Sill accent line on the room side for windows.
			if kind == "window":
				draw_line(world_to_screen(pa + nrm * th * 0.52), world_to_screen(pb + nrm * th * 0.52), Color(C_WALL, 0.3), 1.0, true)

	# Hover and selection outlines.
	if bad:
		_draw_poly_outline(_quad_screen(pa, pb, th * 0.5 + 0.08), Schema.C_ERROR, 2.6)
	elif is_sel:
		_draw_poly_outline(_quad_screen(pa, pb, th * 0.5 + 0.09), Schema.C_AMBER, 2.6)
	elif is_hover:
		draw_line(world_to_screen(pa - nrm * th * 0.5), world_to_screen(pa + nrm * th * 0.5), Schema.C_AMBER, 2.0, true)
		_draw_poly_outline(_quad_screen(pa, pb, th * 0.5 + 0.06), Color(Schema.C_AMBER, 0.6), 1.6)


func _draw_room_label(r: Dictionary, units: String) -> void:
	var name_text := str(r.get("name", "Room"))
	var area_text := Geometry.format_area(float(r.get("areaM2", 0.0)), units, true)
	var fs := _room_label_name_size(r)
	var rect := _room_label_rect(r)
	_draw_pill(rect, Color(Schema.C_PAPER, 0.9), Color(Schema.C_INK, 0.07), 1, 9)
	_draw_text_centered(name_text, Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 17.5), _font_display, fs, Schema.C_INK)
	_draw_text_centered(area_text, Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 17.5 + float(FONT_AREA) + 4.0), _font_medium, FONT_AREA, Schema.C_MUTED)


func _draw_overall_dimensions(project: Dictionary, units: String) -> void:
	if project.get("walls", []).is_empty():
		return
	var b: Rect2 = Geometry.exterior_bounds(project)
	var top_z := b.position.y - 0.92
	var x_left := b.position.x
	var x_right := b.end.x
	var s_left := world_to_screen(Vector2(x_left, top_z))
	var s_right := world_to_screen(Vector2(x_right, top_z))
	# Extension lines.
	draw_line(world_to_screen(Vector2(x_left, b.position.y - 0.25)), s_left + Vector2(0, -7), C_DIM_LINE, 1.0, true)
	draw_line(world_to_screen(Vector2(x_right, b.position.y - 0.25)), s_right + Vector2(0, -7), C_DIM_LINE, 1.0, true)
	draw_line(s_left, s_right, C_DIM, 1.0, true)
	# Architectural ticks.
	for sp in [s_left, s_right]:
		draw_line(sp + Vector2(-4.5, 4.5), sp + Vector2(4.5, -4.5), C_DIM, 1.7, true)
	var width_text := Geometry.format_length(b.size.x, units)
	var w_pos := (s_left + s_right) * 0.5 + Vector2(0, -8)
	var tw := _text_w(width_text, _font_medium, 11)
	_draw_pill(Rect2(w_pos.x - tw * 0.5 - 6, w_pos.y - 9, tw + 12, 17), Color(Schema.C_PAPER, 0.92), Color(0, 0, 0, 0), 0, 5)
	_draw_text_centered(width_text, w_pos, _font_medium, 11, C_DIM)
	# Depth dimension on the right.
	var right_x := b.end.x + 0.9
	var s_top := world_to_screen(Vector2(right_x, b.position.y))
	var s_bot := world_to_screen(Vector2(right_x, b.end.y))
	draw_line(world_to_screen(Vector2(b.end.x + 0.25, b.position.y)), s_top + Vector2(7, 0), C_DIM_LINE, 1.0, true)
	draw_line(world_to_screen(Vector2(b.end.x + 0.25, b.end.y)), s_bot + Vector2(7, 0), C_DIM_LINE, 1.0, true)
	draw_line(s_top, s_bot, C_DIM, 1.0, true)
	for sp in [s_top, s_bot]:
		draw_line(sp + Vector2(-4.5, 4.5), sp + Vector2(4.5, -4.5), C_DIM, 1.7, true)
	var depth_text := Geometry.format_length(b.size.y, units)
	var d_pos := (s_top + s_bot) * 0.5 + Vector2(6, 0)
	var dw := _text_w(depth_text, _font_medium, 11)
	_draw_pill(Rect2(d_pos.x - 4, d_pos.y - 9, dw + 10, 17), Color(Schema.C_PAPER, 0.92), Color(0, 0, 0, 0), 0, 5)
	_draw_text_centered(depth_text, d_pos + Vector2(dw * 0.5, 0), _font_medium, 11, C_DIM)


func _draw_selection_overlay(project: Dictionary) -> void:
	var sel: Dictionary = AppState.selection
	var kind := str(sel.get("kind", ""))
	if kind == "wall":
		var w: Dictionary = Geometry.find_wall(project, str(sel.get("id", "")))
		if w.is_empty():
			return
		draw_rect(_world_rect_to_screen(Geometry.wall_rect(w)).grow(2.6), Schema.C_AMBER, false, 2.4)
		var length := Geometry.wall_len(w)
		if length >= 0.1:
			var mid := (Geometry.wall_a(w) + Geometry.wall_b(w)) * 0.5
			# Put the size label on the room side: south for an east wall, east for a north wall.
			var side := Vector2(0.0, 1.0) if Geometry.is_horizontal(w) else Vector2(1.0, 0.0)
			var label := Geometry.format_length_both(length)
			var tw := _text_w(label, _font_medium, 11)
			var pos := world_to_screen(mid + side * (float(w.get("thickness", 0.12)) * 0.5 + 0.32))
			var rect := Rect2(pos.x - tw * 0.5 - 7, pos.y - 10, tw + 14, 19)
			_draw_pill(rect, Color(Schema.C_CARD, 0.95), Schema.C_AMBER, 1, 6)
			_draw_text_centered(label, pos, _font_medium, 11, Schema.C_INK)
	elif kind == "opening":
		var o: Dictionary = Geometry.find_opening(project, str(sel.get("id", "")))
		if o.is_empty():
			return
		var ww: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if ww.is_empty():
			return
		var c := world_to_screen(Geometry.opening_center(project, o))
		var label2 := Geometry.format_length_both(float(o.get("width", 0.0)))
		var tw2 := _text_w(label2, _font_medium, 11)
		var pos2 := c + Vector2(0, float(ww.get("thickness", 0.12)) * _zoom * 0.5 + 22)
		var rect2 := Rect2(pos2.x - tw2 * 0.5 - 7, pos2.y - 10, tw2 + 14, 19)
		_draw_pill(rect2, Color(Schema.C_CARD, 0.95), Schema.C_AMBER, 1, 6)
		_draw_text_centered(label2, pos2, _font_medium, 11, Schema.C_INK)


func _draw_compare_overlay(units: String) -> void:
	var base: Dictionary = AppState.baseline_project
	if base.is_empty():
		return
	for w in base.get("walls", []):
		var r := _world_rect_to_screen(Geometry.wall_rect(w))
		_draw_dashed_rect(r, C_SAVED, 1.8, 7.0, 4.5)
		draw_rect(r, Color(C_SAVED, 0.08), true)
	# Saved room names in light italic under the current labels if they moved? Keep walls only.
	# Saved openings as short dashed marks so a moved wall's doors read too.
	for o in base.get("openings", []):
		var span: Array = Geometry.opening_world_span(base, o)
		var sa := world_to_screen(span[0])
		var sb := world_to_screen(span[1])
		draw_dashed_line(sa, sb, Color(C_SAVED, 0.8), 1.5, 4.0, true, true)


func _draw_compare_legend() -> void:
	var t1 := "Saved version"
	var t2 := "Current"
	var w1 := _text_w(t1, _font_medium, 11)
	var w2 := _text_w(t2, _font_medium, 11)
	var total := 26.0 + w1 + 18.0 + 26.0 + w2 + 12.0
	var rect := Rect2(size.x - total - 14.0, 12.0, total, 28.0)
	_draw_pill(rect, Color(Schema.C_CARD, 0.94), Schema.C_LINE, 1, 14)
	var y := rect.position.y + 14.0
	var x := rect.position.x + 12.0
	draw_dashed_line(Vector2(x, y), Vector2(x + 18, y), C_SAVED, 2.0, 5.0, true, true)
	x += 24.0
	_draw_text(t1, Vector2(x, y + 4.0), _font_medium, 11, Schema.C_INK_SOFT)
	x += w1 + 16.0
	draw_line(Vector2(x, y), Vector2(x + 18, y), C_WALL, 2.6, true)
	x += 24.0
	_draw_text(t2, Vector2(x, y + 4.0), _font_medium, 11, Schema.C_INK_SOFT)


func _draw_measure(units: String) -> void:
	if _measure_start == null:
		return
	var a: Vector2 = _measure_start
	var b: Vector2
	if _measure_end != null:
		b = _measure_end
	else:
		b = _snap_with_endpoints(screen_to_world(_mouse_screen), AppState.project)
	var sa := world_to_screen(a)
	var sb := world_to_screen(b)
	var col := Schema.C_FOREST_3
	draw_dashed_line(sa, sb, col, 1.8, 6.0, true, true)
	var dir := (sb - sa)
	if dir.length() < 0.01:
		return
	var nrm := Vector2(-dir.y, dir.x).normalized()
	for p in [sa, sb]:
		draw_line(p - nrm * 7.0, p + nrm * 7.0, col, 2.0, true)
		draw_circle(p, 3.2, Schema.C_AMBER)
	var length := a.distance_to(b)
	var label := "%s  ·  %s" % [Geometry.format_length(length, "imperial"), Geometry.format_length(length, "metric")]
	var mid := (sa + sb) * 0.5
	var tw := _text_w(label, _font_bold, 11)
	var rect := Rect2(mid.x - tw * 0.5 - 10.0, mid.y - 13.0, tw + 20.0, 25.0)
	_draw_pill(rect, Color(Schema.C_FOREST, 0.94), Schema.C_AMBER, 1, 12)
	_draw_text_centered(label, mid, _font_bold, 11, Schema.C_CARD)


func _draw_last_change(project: Dictionary, units: String) -> void:
	var lc: Dictionary = AppState.last_change
	if lc.is_empty():
		return
	var at := int(lc.get("at", 0))
	if at <= 0:
		return
	var age := float(Time.get_ticks_msec() - at) / 1000.0
	if age < 0.0 or age > HIGHLIGHT_SECONDS:
		return
	var fade := clampf((HIGHLIGHT_SECONDS - age) / 0.7, 0.0, 1.0)
	var reduced := bool(AppState.view.get("reducedMotion", false))
	var pulse := 0.0 if reduced else (0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.007))
	var col := Color(Schema.C_AMBER, fade * (0.72 + 0.28 * pulse))
	var grow := 4.0 + (0.0 if reduced else pulse * 1.6)
	var affected: Dictionary = lc.get("affected", {})
	for id in affected.get("walls", []):
		var w: Dictionary = Geometry.find_wall(project, str(id))
		if not w.is_empty():
			draw_rect(_world_rect_to_screen(Geometry.wall_rect(w)).grow(grow), col, false, 2.8)
	for id in affected.get("openings", []):
		var o: Dictionary = Geometry.find_opening(project, str(id))
		if o.is_empty():
			continue
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if w.is_empty():
			continue
		var span: Array = Geometry.opening_world_span(project, o)
		var oq := _quad_screen(span[0], span[1], float(w.get("thickness", 0.12)) * 0.5 + 0.07)
		_draw_dashed_rect(_poly_bounds(oq).grow(grow * 0.6), col, 2.4, 6.0, 4.0)
	for id in affected.get("furniture", []):
		var f: Dictionary = Geometry.find_furniture(project, str(id))
		if f.is_empty():
			continue
		var sp := PackedVector2Array()
		for p in Geometry.furniture_footprint(f):
			sp.append(world_to_screen(p))
		_draw_poly_outline(sp, col, 2.8)
	# Rooms whose area changed: outline their floor cells subtly.
	for id in affected.get("rooms", []):
		for r in Geometry.compute_rooms(project).get("rooms", []):
			if str(r.get("id", "")) == str(id):
				for c in r.get("cells", []):
					draw_rect(_world_rect_to_screen(c).grow(1.0), Color(Schema.C_AMBER, fade * 0.12), true)


func _draw_conflict_callout() -> void:
	var errs: Array = AppState.preview_issues
	var msg := Geometry.errors_text(errs, 1)
	if msg == "":
		for i in _drag.get("issues", []):
			if str(i.get("severity", "error")) == "error":
				msg = str(i.get("message", ""))
				break
	if msg == "":
		msg = "This edit would break a wall joint or opening."
	var header := _conflict_header()
	var wrap := 350.0
	var body_lines_h := 38.0
	var rect := Rect2(14.0, 12.0, wrap + 28.0, 14.0 + 18.0 + body_lines_h + 12.0)
	# Keep the callout from overlapping the compare legend at top right.
	if bool(AppState.ui.get("compare", false)):
		rect.position.y = 48.0
	_draw_pill(rect, Color(0.988, 0.952, 0.912, 0.97), Schema.C_ERROR, 1, 10)
	_draw_text(header.to_upper(), rect.position + Vector2(14.0, 22.0), _font_bold, 10, Schema.C_ERROR)
	draw_multiline_string(_font_regular, rect.position + Vector2(14.0, 39.0), msg, HORIZONTAL_ALIGNMENT_LEFT, wrap, 12, 2, Schema.C_INK)
	_draw_text("Release to cancel · your last valid plan is kept", Vector2(rect.position.x + 14.0, rect.end.y - 7.0), _font_medium, 10, Schema.C_MUTED)


func _process(_delta: float) -> void:
	# Only redraw while a highlight animation is live, so the idle plan is motion-free.
	var lc: Dictionary = AppState.last_change
	if not lc.is_empty() and int(lc.get("at", 0)) > 0:
		var age := float(Time.get_ticks_msec() - int(lc.get("at", 0))) / 1000.0
		if age <= HIGHLIGHT_SECONDS + 0.05:
			queue_redraw()

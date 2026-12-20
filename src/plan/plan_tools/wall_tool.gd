extends "res://src/plan/plan_tools/tool_base.gd"
## Wall drawing tool.
## Click a wall (at an end or anywhere along its centre line) or any empty grid point to start a
## chain on the active level. Each further click adds one straight, orthogonal wall through
## AppState.dispatch_command("upsert_wall"). The live end snaps to:
##   - the grid and to wall endpoints on every level (so new walls line up with ghost outlines),
##   - the dominant axis from the previous chain point,
##   - a perpendicular (T) junction on an existing wall's centre line when the cursor is close.
## Housewright's joint rule needs both wall ends joined to the plan, so a segment that does not
## land on another wall is rejected with a toast and nothing is committed. Enter finishes the
## chain, Esc cancels it. Moving an existing wall is the job of the Select tool.

const THICKNESS := 0.12
const MIN_LENGTH := 0.25
const T_SNAP_REACH := 0.45
const WALL_COLOR := Color(0.122, 0.169, 0.141, 1.0)
const PREVIEW_COLOR := Color(0.83, 0.62, 0.3, 1.0)

var _chain_active := false
var _chain_last := Vector2.ZERO
var _hover_world := Vector2.ZERO
var _has_hover := false


func tool_id() -> String:
	return "wall"


func on_activate() -> void:
	_reset()


func on_cancel() -> void:
	_reset()


func _reset() -> void:
	_chain_active = false
	_has_hover = false


func has_state() -> bool:
	return _chain_active


func status_hint() -> String:
	if _chain_active:
		return "Click to add the next wall segment (ends snap to walls) · Enter finishes · Esc cancels"
	return "Wall tool · click a wall or empty point to start a wall · click another wall to finish the segment"


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func _start_point(world: Vector2) -> Vector2:
	## Chain start: the nearest wall centre line (T junction or end), else the snapped grid point.
	var near: Dictionary = PlanSnap.nearest_wall(AppState.project, world, 0.3, active_level_id())
	if not near.is_empty():
		var wall: Dictionary = near["wall"]
		return PlanSnap.snap_to_line(world, Geometry.wall_a(wall), Geometry.wall_b(wall))
	return snap_point(world)


func _candidate(world: Vector2) -> Dictionary:
	## Snapped live end point for the pending segment.
	## Returns {"point": Vector2, "on_wall": bool, "endpoint": bool}.
	var info: Dictionary = snap_info(world)
	var pt: Vector2 = info["point"]
	if not _chain_active:
		return {"point": pt, "on_wall": false, "endpoint": bool(info.get("endpoint", false))}
	if bool(info.get("endpoint", false)):
		return {"point": pt, "on_wall": true, "endpoint": true}
	var axis_pt: Vector2 = PlanSnap.snap_axis(_chain_last, pt)
	var vertical := absf(axis_pt.x - _chain_last.x) < 0.001
	var best := axis_pt
	var best_dist := T_SNAP_REACH
	var best_wall := ""
	for w in AppState.project.get("walls", []):
		if not (w is Dictionary):
			continue
		if Schema.entity_level_id(AppState.project, "walls", w) != active_level_id():
			continue
		if not Geometry.is_orthogonal(w):
			continue
		var a := Geometry.wall_a(w)
		var b := Geometry.wall_b(w)
		if vertical and Geometry.is_horizontal(w):
			# A perpendicular vertical segment meets a horizontal wall at (last.x, wall z).
			var lo := minf(a.x, b.x)
			var hi := maxf(a.x, b.x)
			if _chain_last.x >= lo - 0.001 and _chain_last.x <= hi + 0.001:
				var d := absf(a.y - axis_pt.y)
				if d <= best_dist:
					best_dist = d
					best = Vector2(_chain_last.x, a.y)
					best_wall = str(w.get("id", ""))
		elif (not vertical) and Geometry.is_vertical(w):
			# A perpendicular horizontal segment meets a vertical wall at (wall x, last.y).
			var lo2 := minf(a.y, b.y)
			var hi2 := maxf(a.y, b.y)
			if _chain_last.y >= lo2 - 0.001 and _chain_last.y <= hi2 + 0.001:
				var d2 := absf(a.x - axis_pt.x)
				if d2 <= best_dist:
					best_dist = d2
					best = Vector2(a.x, _chain_last.y)
					best_wall = str(w.get("id", ""))
	return {"point": best, "on_wall": best_wall != "", "endpoint": false}


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	if not _chain_active:
		_chain_active = true
		_chain_last = _start_point(world)
		_hover_world = world
		_has_hover = true
		flash_hint()
		return true
	var cand: Dictionary = _candidate(world)
	var next_pt: Vector2 = cand["point"]
	var seg := next_pt - _chain_last
	if seg.length() < MIN_LENGTH - 0.0001:
		return true
	if not bool(cand.get("on_wall", false)):
		# The far end does not meet another wall yet: explain instead of sending an invalid wall.
		if bool(cand.get("endpoint", false)):
			show_error("That wall end is not joined to the plan. End the segment on another wall.")
		else:
			show_error("A wall needs both ends joined to the plan. Move the cursor onto another wall, then click.")
		return true
	var level: Dictionary = active_level()
	var args: Dictionary = {
		"a": arr2(_chain_last),
		"b": arr2(next_pt),
		"kind": "interior",
		"thickness": THICKNESS,
		"height": snappedf(Schema.level_ceiling_m(level), 0.01),
		"exteriorMaterial": "plaster",
		"interiorMaterial": "plaster",
		"levelId": str(level.get("id", active_level_id())),
	}
	var res: Dictionary = AppState.dispatch_command("upsert_wall", args)
	if bool(res.get("ok", false)):
		var nid := str(res.get("detail", {}).get("id", ""))
		if nid != "":
			AppState.set_selection("wall", nid)
		show_success("Wall added. Click another wall to chain a segment, or press Enter to finish.")
		_chain_last = next_pt
	else:
		var msg := str(res.get("error", "The wall was rejected."))
		if msg == "":
			msg = "The wall was rejected."
		show_error(msg)
	flash_hint()
	return true


func on_mouse_move(_local: Vector2, world: Vector2) -> bool:
	_hover_world = world
	_has_hover = true
	return _chain_active


func on_key(event: InputEventKey) -> bool:
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if _chain_active:
			_reset()
			flash_hint()
		return true
	return false


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	if not _chain_active:
		return
	var cand: Dictionary = _candidate(_hover_world if _has_hover else _chain_last)
	var next_pt: Vector2 = cand["point"]
	var on_wall := bool(cand.get("on_wall", false))
	var color := PREVIEW_COLOR if on_wall else Schema.C_ERROR
	if next_pt.distance_to(_chain_last) > 0.001:
		var sa := to_screen(ctx, _chain_last)
		var sb := to_screen(ctx, next_pt)
		canvas.draw_line(sa, sb, Color(WALL_COLOR, 0.5), 8.0, true)
		canvas.draw_dashed_line(sa, sb, color, 2.0, 7.0, true, true)
		var mid := (sa + sb) * 0.5
		var length := _chain_last.distance_to(next_pt)
		var label := Geometry.format_length(length, str(ctx.get("units", "imperial")))
		if length >= MIN_LENGTH:
			var tw := text_width(label, 11)
			var rect := Rect2(mid.x - tw * 0.5 - 8.0, mid.y - 22.0, tw + 16.0, 20.0)
			canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), color, 10), rect)
			canvas.draw_string(font_bold(), Vector2(rect.position.x + 8.0, rect.position.y + 14.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))
		else:
			canvas.draw_string(font_medium(), Vector2(sb.x + 10.0, sb.y - 8.0), "At least 0.25 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, PREVIEW_COLOR)
		if not on_wall and length >= MIN_LENGTH:
			canvas.draw_string(font_medium(), Vector2(sb.x + 10.0, sb.y + 16.0), "End on another wall", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Schema.C_ERROR)
	# Highlight the snapped junction on the target wall.
	if on_wall:
		canvas.draw_arc(to_screen(ctx, next_pt), 7.0, 0.0, TAU, 16, PREVIEW_COLOR, 2.0, true)
	canvas.draw_circle(to_screen(ctx, _chain_last), 4.0, PREVIEW_COLOR)
	canvas.draw_circle(to_screen(ctx, next_pt), 3.5, Color(color, 0.9))

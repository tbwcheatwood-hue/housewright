extends "res://src/plan/plan_tools/tool_base.gd"
## Stair tool: drag on the plan to set the travel direction and run of a stair, or click once
## for a default stair running east. One tool instance per kind:
##   "stair" (straight), "stair-l-shaped", "stair-u-shaped", "stair-winder".
## The record comes from HWStairSolver.default_record so every placed stair satisfies the IRC
## stair limits (riser <= 7.75 in, tread >= 10 in, width >= 36 in) and rises from the active
## level's floor to its ceiling. The drag length sets the total going (`run`); short drags keep
## the solver's compliant default run. Committed through AppState.dispatch_command("place_stair").

const StairSolver = preload("res://src/core/stair_solver.gd")
const DEFAULT_WIDTH := 1.0
const MIN_DRAG := 0.5
const MAX_RUN := 9.0
const ACCENT := Color(0.83, 0.62, 0.3, 1.0)
const FILL := Color(0.83, 0.62, 0.3, 0.16)

## Stair kind of this tool instance: straight, l-shaped, u-shaped or winder.
var kind: String = "straight"
var _dragging := false
var _start := Vector2.ZERO
var _current := Vector2.ZERO


func tool_id() -> String:
	match kind:
		"l-shaped":
			return "stair-l-shaped"
		"u-shaped":
			return "stair-u-shaped"
		"winder":
			return "stair-winder"
	return "stair"


func _kind_label() -> String:
	match kind:
		"l-shaped":
			return "L-shaped"
		"u-shaped":
			return "U-shaped"
		"winder":
			return "Winder"
	return "Straight"


func on_activate() -> void:
	on_cancel()


func on_cancel() -> void:
	_dragging = false


func has_state() -> bool:
	return _dragging


func status_hint() -> String:
	if _dragging:
		return "Release to place the %s stair · Esc cancels" % _kind_label().to_lower()
	return "%s stair tool · drag on the plan to set direction and run · click for a default stair" % _kind_label()


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	_start = snap_point(world)
	_current = _start
	_dragging = true
	flash_hint()
	return true


func on_mouse_move(_local: Vector2, world: Vector2) -> bool:
	if _dragging:
		_current = snap_point(world)
		return true
	return false


func _stair_record() -> Dictionary:
	## Preview/placement record for the current drag (or the default stair on a simple click).
	var delta := _current - _start
	var length := delta.length()
	var rotation := 0.0
	var run := -1.0
	if length >= MIN_DRAG:
		rotation = snappedf(atan2(-delta.y, delta.x), 0.0001)
		run = snappedf(length, PlanSnap.GRID_STEP)
	var level: Dictionary = active_level()
	var rise := snappedf(Schema.level_ceiling_m(level), 0.01)
	if rise < 2.0:
		rise = 2.7
	var opts: Dictionary = {
		"rise": rise,
		"width": DEFAULT_WIDTH,
		"name": "%s stair" % _kind_label(),
	}
	if run > 0.0:
		opts["run"] = clampf(run, 0.0, MAX_RUN)
	return StairSolver.default_record(kind, "preview", str(level.get("id", active_level_id())), _start, rotation, opts)


func on_left_release(_local: Vector2, _world: Vector2) -> bool:
	if not _dragging:
		return false
	_dragging = false
	var rec: Dictionary = _stair_record()
	var solved: Dictionary = StairSolver.solve(rec)
	var level: Dictionary = active_level()
	var args: Dictionary = {
		"name": str(rec.get("name", "%s stair" % _kind_label())),
		"kind": str(rec.get("kind", "straight")),
		"direction": "up",
		"position": rec.get("position", arr2(_start)),
		"rotation": float(rec.get("rotation", 0.0)),
		"width": float(rec.get("width", DEFAULT_WIDTH)),
		"run": float(rec.get("run", 3.6)),
		"rise": float(rec.get("rise", 2.7)),
		"risers": int(rec.get("risers", solved.get("n_risers", 14))),
		"treads": int(rec.get("treads", 14)),
		"rise_height": float(rec.get("rise_height", 0.0)),
		"tread_depth": float(rec.get("tread_depth", 0.0)),
		"handrails": bool(rec.get("handrails", true)),
		"landing": rec.get("landing", {}),
		"well": rec.get("well", {}),
		"levelId": str(level.get("id", active_level_id())),
	}
	run_command(
		"place_stair", args,
		"%s stair placed: %.2f m run, %.2f m rise, %d risers." % [_kind_label(), float(args["run"]), float(args["rise"]), int(args["risers"])]
	)
	flash_hint()
	return true


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	if not _dragging:
		return
	var rec: Dictionary = _stair_record()
	var solved: Dictionary = StairSolver.solve(rec)
	var treads: Array = solved.get("treads", [])
	var landings: Array = solved.get("landings", [])
	for t_v in treads:
		var t: Dictionary = t_v
		var pts := _corners_screen(ctx, t.get("corners", PackedVector3Array()))
		if pts.size() >= 3:
			canvas.draw_colored_polygon(pts, FILL)
			var closed := PackedVector2Array(pts)
			closed.append(pts[0])
			canvas.draw_polyline(closed, Color(ACCENT, 0.55), 1.0, true)
	for l_v in landings:
		var l: Dictionary = l_v
		var pts_l := _corners_screen(ctx, l.get("corners", PackedVector3Array()))
		if pts_l.size() >= 3:
			var closed_l := PackedVector2Array(pts_l)
			closed_l.append(pts_l[0])
			canvas.draw_polyline(closed_l, ACCENT, 2.0, true)
	# Direction arrow along the walk line.
	var walk: PackedVector3Array = solved.get("walk_path", PackedVector3Array())
	if walk.size() >= 2:
		var a := to_screen(ctx, Vector2(walk[0].x, walk[0].z))
		var b := to_screen(ctx, Vector2(walk[walk.size() - 1].x, walk[walk.size() - 1].z))
		canvas.draw_line(a.lerp(b, 0.2), a.lerp(b, 0.8), ACCENT, 2.2, true)
	var bounds: Rect2 = solved.get("bounds", Rect2())
	var label := "Stair · %s · %.2f m · %d risers" % [_kind_label().to_lower(), float(solved.get("run", 0.0)), int(solved.get("n_risers", 0))]
	var tw := text_width(label, 11)
	var mid := to_screen(ctx, bounds.get_center()) + Vector2(0.0, bounds.size.y * float(ctx.get("zoom", 48.0)) * 0.5 + 18.0)
	var rect := Rect2(mid.x - tw * 0.5 - 8.0, mid.y - 12.0, tw + 16.0, 21.0)
	canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), ACCENT, 10), rect)
	canvas.draw_string(font_bold(), Vector2(rect.position.x + 8.0, rect.position.y + 15.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))


func _corners_screen(ctx: Dictionary, corners: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in corners:
		out.append(to_screen(ctx, Vector2(c.x, c.z)))
	return out

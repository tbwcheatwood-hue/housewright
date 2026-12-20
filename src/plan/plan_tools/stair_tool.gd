extends "res://src/plan/plan_tools/tool_base.gd"
## Stair tool: drag on the plan to set the run and travel direction of a straight stair, or
## click once for a default 3.6 m straight stair running east. The stair rises from the active
## level's floor to its ceiling; risers, treads, rise height and tread depth are derived so the
## stair always has whole risers between rise 2 and 9 m and treads of at least 0.18 m.
## Committed through AppState.dispatch_command("place_stair"). Phase 3 adds other stair kinds,
## landing geometry and floor cut-outs; the stored record already carries the kind.

const DEFAULT_WIDTH := 0.95
const DEFAULT_RUN := 3.6
const MIN_DRAG := 0.5
const MIN_RUN := 1.2
const MAX_RUN := 9.0
const TARGET_RISE := 0.18
const ACCENT := Color(0.83, 0.62, 0.3, 1.0)
const FILL := Color(0.83, 0.62, 0.3, 0.16)

var _dragging := false
var _start := Vector2.ZERO
var _current := Vector2.ZERO


func tool_id() -> String:
	return "stair"


func on_activate() -> void:
	on_cancel()


func on_cancel() -> void:
	_dragging = false


func has_state() -> bool:
	return _dragging


func status_hint() -> String:
	if _dragging:
		return "Release to place the stair · Esc cancels"
	return "Stair tool · drag on the plan to set the run and direction · click for a default 3.6 m straight stair"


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


func _stair_params() -> Dictionary:
	## Derived stair numbers for the current drag (or the default stair on a simple click).
	var delta := _current - _start
	var length := delta.length()
	var rotation := 0.0
	var run := DEFAULT_RUN
	if length >= MIN_DRAG:
		rotation = snappedf(atan2(-delta.y, delta.x), 0.0001)
		run = clampf(snappedf(length, PlanSnap.GRID_STEP), MIN_RUN, MAX_RUN)
	var level: Dictionary = active_level()
	var rise := snappedf(Schema.level_ceiling_m(level), 0.01)
	if rise < 2.0:
		rise = 2.7
	var risers := maxi(2, int(round(rise / TARGET_RISE)))
	var treads := risers - 1
	var rise_height := snappedf(rise / float(risers), 0.0001)
	var tread_depth := snappedf(run / float(maxi(1, treads)), 0.0001)
	return {
		"start": _start,
		"rotation": rotation,
		"run": run,
		"rise": rise,
		"risers": risers,
		"treads": treads,
		"rise_height": rise_height,
		"tread_depth": tread_depth,
		"width": DEFAULT_WIDTH,
	}


func on_left_release(_local: Vector2, _world: Vector2) -> bool:
	if not _dragging:
		return false
	_dragging = false
	var p: Dictionary = _stair_params()
	var level: Dictionary = active_level()
	var args: Dictionary = {
		"name": "Stair",
		"kind": "straight",
		"direction": "up",
		"position": arr2(p["start"]),
		"rotation": float(p["rotation"]),
		"width": float(p["width"]),
		"run": float(p["run"]),
		"rise": float(p["rise"]),
		"risers": int(p["risers"]),
		"treads": int(p["treads"]),
		"rise_height": float(p["rise_height"]),
		"tread_depth": float(p["tread_depth"]),
		"handrails": true,
		"levelId": str(level.get("id", active_level_id())),
	}
	run_command(
		"place_stair", args,
		"Stair placed: %.2f m run, %.2f m rise, %d risers." % [float(p["run"]), float(p["rise"]), int(p["risers"])]
	)
	flash_hint()
	return true


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	if not _dragging:
		return
	var p: Dictionary = _stair_params()
	var start: Vector2 = p["start"]
	var rot: float = float(p["rotation"])
	var run: float = float(p["run"])
	var width: float = float(p["width"])
	var treads: int = int(p["treads"])
	# Plan travel direction for rotation.y = rot is (cos, -sin) in (x, z).
	var dir := Vector2(cos(rot), -sin(rot))
	var perp := Vector2(-dir.y, dir.x) * (width * 0.5)
	var corners := PackedVector2Array([
		to_screen(ctx, start - perp),
		to_screen(ctx, start + dir * run - perp),
		to_screen(ctx, start + dir * run + perp),
		to_screen(ctx, start + perp),
	])
	canvas.draw_colored_polygon(corners, FILL)
	var closed := PackedVector2Array(corners)
	closed.append(corners[0])
	canvas.draw_polyline(closed, ACCENT, 2.0, true)
	if treads > 0 and run > 0.01:
		var step := run / float(treads)
		for i in range(1, treads):
			var a := to_screen(ctx, start + dir * (step * float(i)) - perp)
			var b := to_screen(ctx, start + dir * (step * float(i)) + perp)
			canvas.draw_line(a, b, Color(ACCENT, 0.55), 1.0, true)
	# Direction arrow.
	var from := to_screen(ctx, start + dir * (run * 0.22))
	var to := to_screen(ctx, start + dir * (run * 0.78))
	canvas.draw_line(from, to, ACCENT, 2.2, true)
	var s2 := to_screen(ctx, start + dir * run + perp + dir * 0.18)
	var s1 := to_screen(ctx, start + dir * run - perp + dir * 0.18)
	var label := "Stair · %.2f m · %d risers" % [run, int(p["risers"])]
	var tw := text_width(label, 11)
	var mid := (s1 + s2) * 0.5
	var rect := Rect2(mid.x - tw * 0.5 - 8.0, mid.y - 12.0, tw + 16.0, 21.0)
	canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), ACCENT, 10), rect)
	canvas.draw_string(font_bold(), Vector2(rect.position.x + 8.0, rect.position.y + 15.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))

extends "res://src/plan/plan_tools/tool_base.gd"
## Opening tool: click a wall on the active level to insert a window (tool id "opening") or a
## door (tool id "opening-door") at the clicked position.
## The offset along the wall is snapped to the grid and clamped to keep the required clearance
## from both wall ends, so a click near a corner places the opening next to it instead of
## failing. Everything is committed through AppState.dispatch_command("place_opening").

const DEFAULT_WIDTH := 1.2
const DEFAULT_HEIGHT := 1.2
const DEFAULT_SILL := 0.9
const DOOR_WIDTH := 0.9
const DOOR_HEIGHT := 2.1
const REACH := 0.4
const ACCENT := Color(0.83, 0.62, 0.3, 1.0)

var kind := "window"
var _hover_wall_id := ""
var _hover_valid := false
var _hover_offset := 0.0
var _hover_half := 0.0
var _has_hover := false


func tool_id() -> String:
	return "opening" if kind == "window" else "opening-door"


func on_activate() -> void:
	on_cancel()


func on_cancel() -> void:
	_hover_wall_id = ""
	_hover_valid = false
	_has_hover = false


func has_state() -> bool:
	return false


func _spec() -> Dictionary:
	if kind == "door":
		return {"width": DOOR_WIDTH, "height": DOOR_HEIGHT, "sill": 0.0, "label": "Door"}
	return {"width": DEFAULT_WIDTH, "height": DEFAULT_HEIGHT, "sill": DEFAULT_SILL, "label": "Window"}


func status_hint() -> String:
	if kind == "door":
		return "Door tool · click a wall to place a 0.9 m door · end clearance is kept automatically"
	return "Window tool · click a wall to place a 1.2 m window · end clearance is kept automatically"


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func _placement_for(world: Vector2) -> Dictionary:
	## Works out where an opening would land. ok=false carries the reason to show on click.
	var hit: Dictionary = PlanSnap.nearest_wall(AppState.project, world, REACH, active_level_id())
	if hit.is_empty():
		return {"ok": false, "hover": false, "error": "Click on a wall to place a %s." % kind}
	var wall: Dictionary = hit["wall"]
	var wall_name := str(wall.get("name", "this wall"))
	var length: float = float(hit["length"])
	var spec := _spec()
	var half := float(spec["width"]) * 0.5
	var clearance := Geometry.MIN_END_CLEARANCE
	if length < float(spec["width"]) + clearance * 2.0 + 0.0001:
		return {
			"ok": false, "hover": true, "wall": wall,
			"error": "%s is too short for a %.1f m %s with the required end clearance." % [wall_name.capitalize(), float(spec["width"]), kind],
		}
	# Keep the opening clear of other openings on the same wall: find the nearest free spot.
	var lo := half + clearance
	var hi := length - half - clearance
	var want: float = snappedf(float(hit["offset"]), PlanSnap.GRID_STEP)
	var off := _free_offset(wall, want, lo, hi, half, float(spec["width"]))
	if is_nan(off):
		return {
			"ok": false, "hover": true, "wall": wall,
			"error": "%s has no free space for another %.1f m %s." % [wall_name.capitalize(), float(spec["width"]), kind],
		}
	return {"ok": true, "hover": true, "wall": wall, "offset": off, "half": half, "spec": spec, "length": length}


func _free_offset(wall: Dictionary, want: float, lo: float, hi: float, half: float, width: float) -> float:
	## Closest offset to `want` inside [lo, hi] that does not overlap openings already on the wall.
	## Returns NAN when no gap is wide enough.
	var wid := str(wall.get("id", ""))
	var blocked: Array = []
	for o in AppState.project.get("openings", []):
		if str(o.get("wallId", "")) != wid:
			continue
		var o_half := float(o.get("width", 0.0)) * 0.5
		blocked.append([float(o.get("offset", 0.0)) - o_half - 0.10 - half, float(o.get("offset", 0.0)) + o_half + 0.10 + half])
	blocked.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var clamped := clampf(want, lo, hi)
	if not _blocked(clamped, blocked):
		return clamped
	# Candidate positions: just before or just after each blocked interval, plus the ends.
	var candidates: Array = [lo, hi]
	for iv in blocked:
		candidates.append(float(iv[0]) - 0.05)
		candidates.append(float(iv[1]) + 0.05)
	var best := NAN
	var best_dist := INF
	for c in candidates:
		var pos: float = snappedf(float(c), PlanSnap.GRID_STEP)
		if pos < lo - 0.0001 or pos > hi + 0.0001:
			continue
		if _blocked(pos, blocked):
			continue
		var d := absf(pos - want)
		if d < best_dist:
			best_dist = d
			best = pos
	if is_nan(best):
		return NAN
	return best


func _blocked(off: float, blocked: Array) -> bool:
	for iv in blocked:
		if off > float(iv[0]) and off < float(iv[1]):
			return true
	return false


func _sync_hover(world: Vector2) -> Dictionary:
	var place := _placement_for(world)
	_hover_valid = bool(place.get("ok", false))
	_has_hover = bool(place.get("hover", false))
	if _has_hover:
		_hover_wall_id = str((place["wall"] as Dictionary).get("id", ""))
		if _hover_valid:
			_hover_offset = float(place.get("offset", 0.0))
			_hover_half = float(place.get("half", 0.0))
	return place


func on_mouse_move(_local: Vector2, world: Vector2) -> bool:
	_sync_hover(world)
	return _has_hover


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	var place := _sync_hover(world)
	if not bool(place.get("ok", false)):
		if _has_hover or str(place.get("error", "")) != "":
			show_error(str(place.get("error", "The opening was rejected.")))
		flash_hint()
		return true
	var wall: Dictionary = place["wall"]
	var spec: Dictionary = place["spec"]
	var args: Dictionary = {
		"wallId": str(wall.get("id", "")),
		"kind": kind,
		"offset": snappedf(float(place["offset"]), 0.0001),
		"width": float(spec["width"]),
		"height": float(spec["height"]),
		"sill": float(spec["sill"]),
		"label": str(spec["label"]),
	}
	var res: Dictionary = run_command("place_opening", args, "%s placed on %s. Drag it along the wall in Select, or edit it below." % [str(spec["label"]), str(wall.get("name", "the wall"))], "opening")
	if bool(res.get("ok", false)):
		_hover_valid = false
	return true


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	if not _has_hover or _hover_wall_id == "":
		return
	var project: Dictionary = ctx.get("project", AppState.project)
	var wall: Dictionary = Geometry.find_wall(project, _hover_wall_id)
	if wall.is_empty():
		return
	var a := Geometry.wall_a(wall)
	var dir := Geometry.wall_dir(wall)
	var thickness := float(wall.get("thickness", 0.12))
	var color := ACCENT if _hover_valid else Schema.C_ERROR
	var zoom := float(ctx.get("zoom", 48.0))
	if _hover_valid:
		var p0 := a + dir * (_hover_offset - _hover_half)
		var p1 := a + dir * (_hover_offset + _hover_half)
		var s0 := to_screen(ctx, p0)
		var s1 := to_screen(ctx, p1)
		canvas.draw_line(s0, s1, Color(color, 0.9), maxf(5.0, thickness * zoom * 0.55), true)
		for k in [p0, p1]:
			var sk := to_screen(ctx, k)
			canvas.draw_line(sk + Vector2(0, -9), sk + Vector2(0, 9), color, 2.0, true)
		var label := "+ %s %.1f m" % [kind.capitalize(), _hover_half * 2.0]
		var tw := text_width(label, 11)
		var mid := (s0 + s1) * 0.5 + Vector2(0, -thickness * zoom * 0.5 - 16.0)
		var rect := Rect2(mid.x - tw * 0.5 - 8.0, mid.y - 13.0, tw + 16.0, 21.0)
		canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), color, 10), rect)
		canvas.draw_string(font_bold(), Vector2(rect.position.x + 8.0, rect.position.y + 15.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))

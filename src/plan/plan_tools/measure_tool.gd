extends "res://src/plan/plan_tools/tool_base.gd"
## Measure tool: click a first and a second point to read the distance in both units.
## Snaps to the grid and to wall endpoints (on every level). Esc clears the measurement.

var start = null  # Vector2 or null
var end = null  # Vector2 or null


func tool_id() -> String:
	return "measure"


func on_cancel() -> void:
	start = null
	end = null


func has_state() -> bool:
	return start != null or end != null


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	var snapped := snap_point(world)
	if start == null or end != null:
		start = snapped
		end = null
	else:
		end = snapped
	flash_hint()
	return true


func on_activate() -> void:
	on_cancel()


func status_hint() -> String:
	if start == null or end != null:
		if start == null:
			return "Click a first point to measure · snaps to grid and wall ends · Esc cancels"
		return "Measurement set · click to start a new one · Esc clears"
	return "Click a second point · Esc cancels"

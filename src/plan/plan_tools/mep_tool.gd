extends "res://src/plan/plan_tools/tool_base.gd"
## MEP run tool: click a start point and an end point to draw one wire run (electrical), water or
## drain line (plumbing) or duct run (hvac) on the active level. The system comes from the tool
## id: "mep" = electrical, "mep-plumbing" = plumbing, "mep-hvac" = hvac. The run kind is the first
## stored kind for that system (wire-run, supply-cold, supply-duct). Committed through
## AppState.dispatch_command("place_mep", {type: "run", ...}).

const SYSTEM_LABELS := {"electrical": "Electrical", "plumbing": "Plumbing", "hvac": "HVAC"}
const SYSTEM_COLORS := {
	"electrical": Color(0.83, 0.62, 0.3, 1.0),
	"plumbing": Color(0.31, 0.55, 0.74, 1.0),
	"hvac": Color(0.33, 0.55, 0.42, 1.0),
}

var system := "electrical"
var _has_first := false
var _first := Vector2.ZERO
var _hover_pt := Vector2.ZERO
var _has_hover := false


func tool_id() -> String:
	match system:
		"plumbing": return "mep-plumbing"
		"hvac": return "mep-hvac"
	return "mep"


func run_kind() -> String:
	var kinds: Array = Schema.MEP_RUN_KINDS.get(system, [])
	return str(kinds[0]) if not kinds.is_empty() else ""


func on_activate() -> void:
	on_cancel()


func on_cancel() -> void:
	_has_first = false
	_has_hover = false


func has_state() -> bool:
	return _has_first


func status_hint() -> String:
	var label := str(SYSTEM_LABELS.get(system, system.capitalize()))
	if _has_first:
		return "%s run: click the end point · Esc cancels" % label
	return "%s run tool · click a start point, then an end point · Esc returns to Select" % label


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func on_mouse_move(_local: Vector2, world: Vector2) -> bool:
	_hover_pt = snap_point(world)
	_has_hover = true
	return _has_first


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	var pt := snap_point(world)
	if not _has_first:
		_first = pt
		_hover_pt = pt
		_has_first = true
		flash_hint()
		return true
	if pt.distance_to(_first) < 0.05:
		return true
	var kind := run_kind()
	if kind == "":
		show_error("No run kind is defined for the %s system." % system)
		_has_first = false
		return true
	var args: Dictionary = {
		"type": "run",
		"system": system,
		"kind": kind,
		"points": [arr2(_first), arr2(pt)],
		"elevation": 0.0,
		"levelId": active_level_id(),
	}
	var length := _first.distance_to(pt)
	var res: Dictionary = run_command(
		"place_mep", args,
		"%s %s placed (%.2f m). Click to start another run." % [str(SYSTEM_LABELS.get(system, system)), kind, length]
	)
	if bool(res.get("ok", false)):
		_has_first = false
	flash_hint()
	return true


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	if not _has_first:
		return
	var color: Color = SYSTEM_COLORS.get(system, Color(0.83, 0.62, 0.3, 1.0))
	var end_pt := snap_point(_hover_pt) if _has_hover else _first
	var a := to_screen(ctx, _first)
	var b := to_screen(ctx, end_pt)
	canvas.draw_dashed_line(a, b, color, 2.6, 8.0, true, true)
	canvas.draw_circle(a, 4.0, color)
	canvas.draw_circle(b, 3.5, Color(color, 0.9))
	var length := _first.distance_to(end_pt)
	if length > 0.05:
		var label := "%s · %s · %s" % [str(SYSTEM_LABELS.get(system, system)), run_kind(), Geometry.format_length(length, str(ctx.get("units", "imperial")))]
		var tw := text_width(label, 11)
		var mid := (a + b) * 0.5 + Vector2(0.0, -16.0)
		var rect := Rect2(mid.x - tw * 0.5 - 8.0, mid.y - 12.0, tw + 16.0, 21.0)
		canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), color, 10), rect)
		canvas.draw_string(font_bold(), Vector2(rect.position.x + 8.0, rect.position.y + 15.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))

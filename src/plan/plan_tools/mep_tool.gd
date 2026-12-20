extends "res://src/plan/plan_tools/tool_base.gd"
## MEP placement and routing tool (Phase 3C). Places project MEP nodes and draws run routes on
## the active level. The system comes from the tool id: "mep" = electrical, "mep-plumbing" =
## plumbing, "mep-hvac" = hvac. Each system has an ordered list of placements (node kinds and
## run kinds); press K to cycle to the next placement. Node placement is a single click; run
## routing is click start, click end (Esc cancels). Commits go through
## AppState.dispatch_command("place_mep", ...). Defaults (elevation, diameter, slope, circuit,
## load) come from HWMEPBuilder so the 3D builder, the clash detector and the electrical
## summary agree. All placement is a design-study estimate, not a trade instruction.

const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")

const SYSTEM_LABELS := {"electrical": "Electrical", "plumbing": "Plumbing", "hvac": "HVAC"}
const SYSTEM_COLORS := {
	"electrical": Color(0.83, 0.62, 0.3, 1.0),
	"plumbing": Color(0.31, 0.55, 0.74, 1.0),
	"hvac": Color(0.33, 0.55, 0.42, 1.0),
}
## Ordered "mode:kind" placements per system; K cycles through them.
const PLACEMENTS := {
	"electrical": ["run:wire-run", "node:outlet", "node:switch", "node:fixture", "node:panel"],
	"plumbing": ["run:supply-cold", "run:supply-hot", "run:drain", "run:vent", "node:fixture", "node:supply", "node:drain", "node:stack", "node:cleanout"],
	"hvac": ["run:supply-duct", "run:return-duct", "node:equipment", "node:supply-register", "node:return-register", "node:thermostat"],
}
## Default circuit labels for placed electrical nodes (15 A general lighting / receptacles).
const NODE_CIRCUIT := {"outlet": "15A-1", "switch": "15A-1", "fixture": "15A-2", "panel": ""}
const RUN_CIRCUIT := "15A-1"

var system := "electrical"
var _placement_index := 0
var _has_first := false
var _first := Vector2.ZERO
var _hover_pt := Vector2.ZERO
var _has_hover := false


func tool_id() -> String:
	match system:
		"plumbing": return "mep-plumbing"
		"hvac": return "mep-hvac"
	return "mep"


func on_activate() -> void:
	_placement_index = 0
	on_cancel()


func on_cancel() -> void:
	_has_first = false
	_has_hover = false


func has_state() -> bool:
	return _has_first


func _placements() -> Array:
	return PLACEMENTS.get(system, [])


func _placement() -> Dictionary:
	var list: Array = _placements()
	if list.is_empty():
		return {"mode": "run", "kind": ""}
	_placement_index = posmod(_placement_index, list.size())
	var raw := str(list[_placement_index])
	var parts: PackedStringArray = raw.split(":", true, 1)
	return {"mode": parts[0], "kind": parts[1] if parts.size() > 1 else ""}


func _advance_placement() -> void:
	var list: Array = _placements()
	if list.is_empty():
		return
	_placement_index = posmod(_placement_index + 1, list.size())
	_has_first = false
	flash_hint()


func run_kind() -> String:
	return str(_placement().get("kind", ""))


func status_hint() -> String:
	var p: Dictionary = _placement()
	var label := str(SYSTEM_LABELS.get(system, system.capitalize()))
	var kind := str(p.get("kind", "")).replace("-", " ")
	if str(p.get("mode", "run")) == "node":
		return "%s: click to place a %s · K changes kind · Esc returns to Select" % [label, kind]
	if _has_first:
		return "%s %s: click the end point · Esc cancels" % [label, kind]
	return "%s %s: click a start point, then an end point · K changes kind" % [label, kind]


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func on_key(event: InputEventKey) -> bool:
	if event.pressed and not event.echo and event.keycode == KEY_K:
		_advance_placement()
		return true
	return false


func on_mouse_move(_local: Vector2, world: Vector2) -> bool:
	_hover_pt = snap_point(world)
	_has_hover = true
	return _has_first or str(_placement().get("mode", "run")) == "node"


func on_left_press(_local: Vector2, world: Vector2) -> bool:
	var pt := snap_point(world)
	var p: Dictionary = _placement()
	var kind := str(p.get("kind", ""))
	if kind == "":
		show_error("No placement is defined for the %s system." % system)
		return true
	if str(p.get("mode", "run")) == "node":
		_place_node(kind, pt)
		flash_hint()
		return true
	if not _has_first:
		_first = pt
		_hover_pt = pt
		_has_first = true
		flash_hint()
		return true
	if pt.distance_to(_first) < 0.05:
		return true
	_place_run(kind, _first, pt)
	_has_first = false
	flash_hint()
	return true


func _place_node(kind: String, pt: Vector2) -> void:
	var level: Dictionary = active_level()
	var ceiling_m: float = Schema.level_ceiling_m(level)
	var elev: float = MEPBuilder.node_default_elevation(kind, system, ceiling_m)
	var args: Dictionary = {
		"type": "node",
		"system": system,
		"kind": kind,
		"position": arr2(pt),
		"elevation": snappedf(elev, 0.001),
		"levelId": str(level.get("id", active_level_id())),
	}
	if system == "electrical":
		args["circuit"] = str(NODE_CIRCUIT.get(kind, ""))
		var load: float = float(MEPBuilder.ELECTRICAL_LOAD_DEFAULTS.get(kind, 0.0))
		if load > 0.0:
			args["load_w"] = load
	run_command("place_mep", args, "%s %s placed." % [str(SYSTEM_LABELS.get(system, system)), kind.replace("-", " ")])


func _place_run(kind: String, a: Vector2, b: Vector2) -> void:
	var level: Dictionary = active_level()
	var ceiling_m: float = Schema.level_ceiling_m(level)
	var args: Dictionary = {
		"type": "run",
		"system": system,
		"kind": kind,
		"points": [arr2(a), arr2(b)],
		"elevation": snappedf(MEPBuilder.run_default_elevation(kind, system, ceiling_m), 0.001),
		"diameter_mm": MEPBuilder.run_default_diameter(kind, system),
		"slope": snappedf(MEPBuilder.run_default_slope(kind, system), 0.0001),
		"levelId": str(level.get("id", active_level_id())),
	}
	if system == "electrical":
		args["circuit"] = RUN_CIRCUIT
	var length := a.distance_to(b)
	run_command("place_mep", args, "%s %s placed (%.2f m)." % [str(SYSTEM_LABELS.get(system, system)), kind.replace("-", " "), length])


func draw_overlay(canvas: CanvasItem, ctx: Dictionary) -> void:
	var p: Dictionary = _placement()
	var color: Color = SYSTEM_COLORS.get(system, Color(0.83, 0.62, 0.3, 1.0))
	if str(p.get("mode", "run")) == "node":
		if not _has_hover:
			return
		var sp := to_screen(ctx, snap_point(_hover_pt))
		canvas.draw_arc(sp, 9.0, 0.0, TAU, 18, color, 2.2, true)
		canvas.draw_circle(sp, 3.0, color)
		var glabel := "%s · %s" % [str(SYSTEM_LABELS.get(system, system)), str(p.get("kind", "")).replace("-", " ")]
		var gtw := text_width(glabel, 11)
		var grect := Rect2(sp.x - gtw * 0.5 - 8.0, sp.y - 34.0, gtw + 16.0, 21.0)
		canvas.draw_style_box(pill_style(Color(0.06, 0.09, 0.075, 0.92), color, 10), grect)
		canvas.draw_string(font_bold(), Vector2(grect.position.x + 8.0, grect.position.y + 15.0), glabel, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.95, 0.9))
		return
	if not _has_first:
		return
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

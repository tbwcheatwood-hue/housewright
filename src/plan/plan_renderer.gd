extends RefCounted
class_name HWPlanRenderer
## 2D drawing pass for the floor plan. Owns every plan colour, font and drawing helper.
## HWPlanView calls draw_all() from its _draw() and passes a context dictionary:
##   project (render project, may be a preview), units, computed (derived rooms),
##   previewing, preview_invalid, preview_issues, compare_on, ui_compare, baseline,
##   selection, hover, drag, drag_kind, drag_id, conflict_header, tool, active_tool,
##   measure_start, measure_end, mouse_screen, active_level_id, last_change, now_ms,
##   reduced_motion, underlay, zoom, center, size.
## Only the active level is drawn as editable plan; other levels appear as a translucent ghost
## overlay (dashed walls and faint footprints) so multi-story and split-level plans line up.
## The renderer never edits the project and never reads AppState.

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")
const StairSolver = preload("res://src/core/stair_solver.gd")
const PlanSnap = preload("res://src/plan/plan_snap.gd")
const UIKit = preload("res://src/ui/uikit.gd")

const GRID_STEP := 0.05
const FONT_ROOM := 17
const FONT_ROOM_SMALL := 15
const FONT_AREA := 11
const HIGHLIGHT_SECONDS := 3.0

# --- palette local to the paper plan
const C_INK := Color(0.122, 0.169, 0.141, 1.0)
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
const C_STAIR := Color(0.52, 0.37, 0.23, 0.95)
const C_STAIR_FILL := Color(0.86, 0.78, 0.62, 0.42)
const C_MEP := {
	"electrical": Color(0.83, 0.55, 0.22, 0.95),
	"plumbing": Color(0.27, 0.5, 0.72, 0.95),
	"hvac": Color(0.3, 0.52, 0.4, 0.95),
}
const C_IRC_ERROR := Color(0.7, 0.25, 0.2, 1.0)
const C_IRC_WARNING := Color(0.76, 0.43, 0.2, 1.0)
const C_IRC_INFO := Color(0.33, 0.42, 0.33, 1.0)
const IRC_BADGE_OFFSET := Vector2(-9.0, -9.0)

var _font_display: Font
var _font_regular: Font
var _font_medium: Font
var _font_bold: Font


func setup() -> void:
	if _font_display != null:
		return
	_font_display = UIKit.font("display")
	_font_regular = UIKit.font("regular")
	_font_medium = UIKit.font("medium")
	_font_bold = UIKit.font("bold")


# ---------------------------------------------------------------------------
# Transform helpers (plan metres -> local canvas pixels)
# ---------------------------------------------------------------------------

func _w2s(ctx: Dictionary, p: Vector2) -> Vector2:
	var center: Vector2 = ctx.get("center", Vector2.ZERO)
	var zoom := float(ctx.get("zoom", 48.0))
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	return (p - center) * zoom + canvas_size * 0.5


func _rect_s(ctx: Dictionary, r: Rect2) -> Rect2:
	var a := _w2s(ctx, r.position)
	return Rect2(a, r.size * float(ctx.get("zoom", 48.0)))


func _zoom_of(ctx: Dictionary) -> float:
	return float(ctx.get("zoom", 48.0))


func _text_w(text: String, font: Font, fs: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _draw_text(canvas: CanvasItem, text: String, pos: Vector2, font: Font, fs: int, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	canvas.draw_string(font, pos, text, align, width, fs, color)


func _draw_text_centered(canvas: CanvasItem, text: String, center: Vector2, font: Font, fs: int, color: Color) -> void:
	var tw := _text_w(text, font, fs)
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	var base_y := center.y + (asc - desc) * 0.5
	canvas.draw_string(font, Vector2(center.x - tw * 0.5, base_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _draw_pill(canvas: CanvasItem, rect: Rect2, bg: Color, border: Color, bw: int = 0, radius: int = 8) -> void:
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
	canvas.draw_style_box(sb, rect)


func _draw_dashed_rect(canvas: CanvasItem, rect: Rect2, color: Color, width: float = 1.6, dash: float = 6.0, gap: float = 4.0) -> void:
	var a := rect.position
	var b := Vector2(rect.end.x, rect.position.y)
	var c := rect.end
	var d := Vector2(rect.position.x, rect.end.y)
	canvas.draw_dashed_line(a, b, color, width, dash, true, true)
	canvas.draw_dashed_line(b, c, color, width, dash, true, true)
	canvas.draw_dashed_line(c, d, color, width, dash, true, true)
	canvas.draw_dashed_line(d, a, color, width, dash, true, true)


func _quad_screen(ctx: Dictionary, pa: Vector2, pb: Vector2, half_w: float) -> PackedVector2Array:
	var ab := pb - pa
	if ab.length() < 1e-8:
		return PackedVector2Array()
	var n := Vector2(ab.y, -ab.x).normalized() * half_w
	return PackedVector2Array([_w2s(ctx, pa + n), _w2s(ctx, pb + n), _w2s(ctx, pb - n), _w2s(ctx, pa - n)])


func _furniture_world_point(f: Dictionary, lx: float, lz: float) -> Vector2:
	var c := Vector2(float(f["position"][0]), float(f["position"][1]))
	return c + Vector2(lx, lz).rotated(-float(f.get("rotation", 0.0)))


func _f2s(ctx: Dictionary, f: Dictionary, lx: float, lz: float) -> Vector2:
	return _w2s(ctx, _furniture_world_point(f, lx, lz))


func _draw_fill_poly(canvas: CanvasItem, points: PackedVector2Array, color: Color) -> void:
	if points.size() >= 3:
		canvas.draw_colored_polygon(points, color)


func _draw_poly_outline(canvas: CanvasItem, points: PackedVector2Array, color: Color, width: float = 1.2) -> void:
	if points.size() >= 2:
		var closed := PackedVector2Array(points)
		closed.append(points[0])
		canvas.draw_polyline(closed, color, width, true)


func _draw_local_rect(canvas: CanvasItem, ctx: Dictionary, f: Dictionary, lx: float, lz: float, rw: float, rd: float, fill: Color, outline: Color, width: float = 1.0) -> void:
	var pts := PackedVector2Array([
		_f2s(ctx, f, lx - rw * 0.5, lz - rd * 0.5),
		_f2s(ctx, f, lx + rw * 0.5, lz - rd * 0.5),
		_f2s(ctx, f, lx + rw * 0.5, lz + rd * 0.5),
		_f2s(ctx, f, lx - rw * 0.5, lz + rd * 0.5),
	])
	if fill.a > 0.001:
		_draw_fill_poly(canvas, pts, fill)
	if width > 0.0:
		_draw_poly_outline(canvas, pts, outline, width)


func _draw_local_ellipse(canvas: CanvasItem, ctx: Dictionary, f: Dictionary, lx: float, lz: float, rx: float, rz: float, fill: Color, outline: Color, width: float = 1.0) -> void:
	var pts := PackedVector2Array()
	for i in 14:
		var ang := TAU * float(i) / 14.0
		pts.append(_f2s(ctx, f, lx + cos(ang) * rx, lz + sin(ang) * rz))
	if fill.a > 0.001:
		_draw_fill_poly(canvas, pts, fill)
	if width > 0.0:
		_draw_poly_outline(canvas, pts, outline, width)


func _draw_local_line(canvas: CanvasItem, ctx: Dictionary, f: Dictionary, x1: float, z1: float, x2: float, z2: float, color: Color, width: float = 1.2) -> void:
	canvas.draw_line(_f2s(ctx, f, x1, z1), _f2s(ctx, f, x2, z2), color, width, true)


func _draw_local_dot(canvas: CanvasItem, ctx: Dictionary, f: Dictionary, lx: float, lz: float, r: float, color: Color) -> void:
	canvas.draw_circle(_f2s(ctx, f, lx, lz), r, color)


func _poly_bounds(sp: PackedVector2Array) -> Rect2:
	if sp.is_empty():
		return Rect2()
	var r := Rect2(sp[0], Vector2.ZERO)
	for p in sp:
		r = r.expand(p)
	return r


# ---------------------------------------------------------------------------
# Room labels (shared with the coordinator for hit testing)
# ---------------------------------------------------------------------------

func room_label_world(r: Dictionary) -> Vector2:
	var id := str(r.get("id", ""))
	if id == "room-living":
		# The open kitchen/living room seed sits near the dining table; put the label
		# in the clear strip beside the deck door.
		return Vector2(-1.35, 3.08)
	if id == "room-bath":
		return Vector2(-2.0, -2.15)
	var seed_pt = r.get("seed", Vector2.ZERO)
	if seed_pt is Vector2:
		return seed_pt
	if seed_pt is Array and (seed_pt as Array).size() >= 2:
		return Vector2(float(seed_pt[0]), float(seed_pt[1]))
	return Vector2.ZERO


func _room_label_name_size(r: Dictionary) -> int:
	return FONT_ROOM if str(r.get("name", "")).length() <= 11 else FONT_ROOM_SMALL


func room_label_rect(r: Dictionary, units: String, zoom: float, center: Vector2, canvas_size: Vector2) -> Rect2:
	## Screen rectangle of a room's name + area pill. Used by drawing and by plan hit testing.
	setup()
	var name_text := str(r.get("name", "Room"))
	var area_text := Geometry.format_area(float(r.get("areaM2", 0.0)), units, true)
	var fs := _room_label_name_size(r)
	var tw := maxf(_text_w(name_text, _font_display, fs), _text_w(area_text, _font_medium, FONT_AREA))
	var w := tw + 24.0
	var h := float(fs) + float(FONT_AREA) + 18.0
	var c := (room_label_world(r) - center) * zoom + canvas_size * 0.5
	return Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)


# ---------------------------------------------------------------------------
# Main draw
# ---------------------------------------------------------------------------

func draw_all(canvas: CanvasItem, ctx: Dictionary) -> void:
	setup()
	var project: Dictionary = ctx["project"]
	var units := str(ctx.get("units", "imperial"))
	var computed: Dictionary = ctx.get("computed", {})
	var previewing := bool(ctx.get("previewing", false))
	var preview_invalid := bool(ctx.get("preview_invalid", false))
	var compare_on := bool(ctx.get("compare_on", false))
	var active_id := str(ctx.get("active_level_id", Schema.default_level_id()))
	var sel: Dictionary = ctx.get("selection", {})
	var hover: Dictionary = ctx.get("hover", {})
	var drag: Dictionary = ctx.get("drag", {})
	var drag_kind := str(ctx.get("drag_kind", ""))
	var drag_id := str(ctx.get("drag_id", ""))
	var tool := str(ctx.get("tool", "select"))

	# 0. Paper decoration, reference underlays, then ghost outlines of the other levels.
	_draw_dot_grid(canvas, ctx)
	_draw_lot_markers(canvas, ctx, project)
	_draw_corner_foliage(canvas, ctx)
	var underlay = ctx.get("underlay")
	if underlay != null:
		underlay.draw(canvas, ctx)
	_draw_ghost_levels(canvas, ctx, project, active_id)

	# 1. Floor cells from derived rooms on the active level.
	for r in computed.get("rooms", []):
		if not _room_on_level(project, r, active_id):
			continue
		var col := _floor_color(str(r.get("floorMaterial", "oak-floor")))
		for c in r.get("cells", []):
			canvas.draw_rect(_rect_s(ctx, c), col, true)

	# 2. Deck + steps on the active level.
	_draw_decks(canvas, ctx, project, units, active_id)

	# 3. Furniture on the active level (rugs and low items first).
	_draw_furniture(canvas, ctx, project, active_id, preview_invalid)

	# 4. Walls on the active level.
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) != active_id:
			continue
		var wid := str(w.get("id", ""))
		var wr := _rect_s(ctx, Geometry.wall_rect(w))
		var fill := C_WALL
		var is_sel := str(sel.get("kind", "")) == "wall" and str(sel.get("id", "")) == wid
		var is_hover := str(hover.get("kind", "")) == "wall" and str(hover.get("id", "")) == wid and drag.is_empty()
		if is_sel:
			fill = C_WALL_SELECTED
		elif is_hover:
			fill = C_WALL_HOVER
		if previewing and drag_kind == "wall" and drag_id == wid:
			if preview_invalid:
				fill = C_WALL_BAD
			else:
				fill = Color(0.24, 0.34, 0.27, 1.0)
		canvas.draw_rect(wr, fill, true)

	# 5. Openings on the active level: cut gaps, glazing, door swings.
	for o in project.get("openings", []):
		if Schema.entity_level_id(project, "openings", o) != active_id:
			continue
		_draw_opening(canvas, ctx, project, o, preview_invalid)

	# 5b. Stairs and MEP runs / nodes on the active level.
	_draw_stairs(canvas, ctx, project, active_id)
	_draw_mep(canvas, ctx, project, active_id)

	# 6. Compare overlay with the saved version, same camera transform.
	if compare_on:
		_draw_compare_overlay(canvas, ctx, active_id)

	# 7. Room labels for the active level.
	for r in computed.get("rooms", []):
		if not _room_on_level(project, r, active_id):
			continue
		_draw_room_label(canvas, ctx, r, units)

	# 8. Overall dimensions (follow the preview while dragging an outer wall).
	_draw_overall_dimensions(canvas, ctx, project, units, active_id)

	# 9. Selection outlines and handles.
	if not preview_invalid:
		_draw_selection_overlay(canvas, ctx, project)
	if previewing and drag_kind == "wall" and drag_id != "":
		var pw: Dictionary = Geometry.find_wall(project, drag_id)
		if not pw.is_empty():
			var pr := _rect_s(ctx, Geometry.wall_rect(pw)).grow(3.0)
			_draw_dashed_rect(canvas, pr, C_WALL_BAD if preview_invalid else Schema.C_AMBER, 2.6, 7.0, 4.0)

	# 9b. IRC code-check overlay (advisory; only when the workspace toggle is on).
	if bool(ctx.get("irc_enabled", false)):
		_draw_irc_overlay(canvas, ctx, project, active_id)

	# 9c. MEP clash overlay (advisory; only while AppState.ui.clashOverlay is on).
	if bool(ctx.get("clash_enabled", false)):
		_draw_clash_overlay(canvas, ctx, project, active_id)

	# 10. Last-change outline.
	_draw_last_change(canvas, ctx, project)

	# 11. Featured-wall affordance.
	if str(sel.get("kind", "")) == "wall" and str(sel.get("id", "")) == "w-feature" and drag.is_empty() and tool == "select" and not compare_on:
		var fw: Dictionary = Geometry.find_wall(project, "w-feature")
		if not fw.is_empty() and Schema.entity_level_id(project, "walls", fw) == active_id:
			var mid := (Geometry.wall_a(fw) + Geometry.wall_b(fw)) * 0.5
			var sp := _w2s(ctx, mid)
			var txt := "Featured wall · drag to slide"
			var tw := _text_w(txt, _font_bold, 11)
			var pill := Rect2(sp.x - tw * 0.5 - 11.0, sp.y + 22.0, tw + 22.0, 25.0)
			_draw_pill(canvas, pill, Schema.C_AMBER_SOFT, Schema.C_AMBER, 1, 12)
			_draw_text_centered(canvas, txt, pill.position + pill.size * 0.5, _font_bold, 11, Schema.C_INK)

	# 12. Measure overlay, then the reference-image calibration guide (2-point scaling tool).
	_draw_measure(canvas, ctx)
	var underlay_tool = ctx.get("underlay")
	if underlay_tool != null and underlay_tool.has_method("draw_calibration"):
		underlay_tool.draw_calibration(canvas, ctx)

	# 13. Invalid-drag explanation callout.
	if preview_invalid:
		_draw_conflict_callout(canvas, ctx)

	# 14. Compare legend.
	if compare_on:
		_draw_compare_legend(canvas, ctx)

	# 15. Level chip when the project has more than one level.
	if project.get("levels", []).size() > 1:
		_draw_level_chip(canvas, ctx, project, active_id)

	# 16. Empty-plan state.
	if _active_walls(project, active_id).is_empty():
		var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
		if project.get("walls", []).is_empty():
			_draw_text_centered(canvas, "No walls on the plan yet", canvas_size * 0.5 + Vector2(0, -10), _font_display, 26, Schema.C_INK_SOFT)
			_draw_text_centered(canvas, "Open the Woodland Cabin from the menu to start again.", canvas_size * 0.5 + Vector2(0, 18), _font_regular, 13, Schema.C_MUTED)
		else:
			_draw_text_centered(canvas, "No walls on this level yet", canvas_size * 0.5 + Vector2(0, -10), _font_display, 26, Schema.C_INK_SOFT)
			_draw_text_centered(canvas, "Pick another level or start the wall tool to draw here.", canvas_size * 0.5 + Vector2(0, 18), _font_regular, 13, Schema.C_MUTED)


func _room_on_level(project: Dictionary, computed_room: Dictionary, active_id: String) -> bool:
	var def: Dictionary = Geometry.find_room(project, str(computed_room.get("id", "")))
	if def.is_empty():
		return true
	return Schema.entity_level_id(project, "rooms", def) == active_id


func _active_walls(project: Dictionary, active_id: String) -> Array:
	var out: Array = []
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) == active_id:
			out.append(w)
	return out


func _active_project(project: Dictionary, active_id: String) -> Dictionary:
	## Lightweight project view holding only the active level's walls and decks (for bounds).
	var walls: Array = []
	var decks: Array = []
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) == active_id:
			walls.append(w)
	for d in project.get("decks", []):
		if Schema.entity_level_id(project, "decks", d) == active_id:
			decks.append(d)
	return {"walls": walls, "decks": decks}


# ---------------------------------------------------------------------------
# Paper decoration
# ---------------------------------------------------------------------------

func _draw_dot_grid(canvas: CanvasItem, ctx: Dictionary) -> void:
	var zoom := _zoom_of(ctx)
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var step := 0.5
	var px := step * zoom
	if px < 13.0:
		step = 1.0
		px = zoom
	if px < 9.0:
		return
	var top_left := _w2s_inv(ctx, Vector2.ZERO)
	var bottom_right := _w2s_inv(ctx, canvas_size)
	var x0: float = floorf(top_left.x / step) * step
	var z0: float = floorf(top_left.y / step) * step
	var col := Color(Schema.C_INK, 0.075)
	var x := x0
	while x <= bottom_right.x + step:
		var z := z0
		while z <= bottom_right.y + step:
			var sp := _w2s(ctx, Vector2(x, z))
			canvas.draw_circle(sp, 1.05, col)
			z += step
		x += step


func _draw_lot_markers(canvas: CanvasItem, ctx: Dictionary, project: Dictionary) -> void:
	## Blank custom lot: dashed lot boundary, setback buildable envelope, size label and north arrow.
	var site: Dictionary = project.get("site", {})
	var lot_v: Variant = site.get("lot", null)
	if not (lot_v is Dictionary):
		return
	var lot: Dictionary = lot_v
	var ft := 0.3048
	var w_ft := float(lot.get("width_ft", 60.0))
	var d_ft := float(lot.get("depth_ft", 120.0))
	var front_ft := float(lot.get("front_ft", 25.0))
	var rear_ft := float(lot.get("rear_ft", 20.0))
	var side_ft := float(lot.get("side_ft", 8.0))
	var w := w_ft * ft
	var d := d_ft * ft
	if w < 1.0 or d < 1.0:
		return
	var rect := Rect2(-w * 0.5, -d * 0.5, w, d)
	_dashed_rect(canvas, _rect_s(ctx, rect), Color(Schema.C_INK, 0.5), 8.0, 6.0, 1.6)
	var inner := Rect2(rect.position.x + side_ft * ft, rect.position.y + rear_ft * ft, w - 2.0 * side_ft * ft, d - (rear_ft + front_ft) * ft)
	if inner.size.x > 0.2 and inner.size.y > 0.2:
		_dashed_rect(canvas, _rect_s(ctx, inner), Color(Schema.C_TERRACOTTA, 0.55), 5.0, 4.0, 1.4)
		_draw_text_centered(canvas, "SETBACK · BUILDABLE AREA", _w2s(ctx, inner.get_center()), _font_bold, 10, Color(Schema.C_TERRACOTTA, 0.8))
	var tl := _w2s(ctx, Vector2(rect.position.x, rect.position.y))
	_draw_text(canvas, "LOT %.0f × %.0f ft  ·  SETBACKS %.0f FRONT / %.0f REAR / %.0f SIDE" % [w_ft, d_ft, front_ft, rear_ft, side_ft], tl + Vector2(0.0, -9.0), _font_bold, 10, Color(Schema.C_INK, 0.62))
	# North arrow at the north-east corner (plan +Z is south, so north is up).
	var np := _w2s(ctx, Vector2(rect.end.x - 1.0, rect.position.y + 1.0))
	canvas.draw_line(np, np + Vector2(0.0, -26.0), Color(Schema.C_INK), 1.6, true)
	canvas.draw_colored_polygon(PackedVector2Array([np + Vector2(0.0, -35.0), np + Vector2(-5.0, -23.0), np + Vector2(5.0, -23.0)]), Color(Schema.C_INK))
	_draw_text_centered(canvas, "N", np + Vector2(0.0, -45.0), _font_bold, 11, Schema.C_INK)


func _dashed_rect(canvas: CanvasItem, r: Rect2, col: Color, dash: float, gap: float, width: float) -> void:
	_dashed_line(canvas, r.position, Vector2(r.end.x, r.position.y), col, dash, gap, width)
	_dashed_line(canvas, Vector2(r.end.x, r.position.y), r.end, col, dash, gap, width)
	_dashed_line(canvas, r.end, Vector2(r.position.x, r.end.y), col, dash, gap, width)
	_dashed_line(canvas, Vector2(r.position.x, r.end.y), r.position, col, dash, gap, width)


func _dashed_line(canvas: CanvasItem, a: Vector2, b: Vector2, col: Color, dash: float, gap: float, width: float) -> void:
	var total := a.distance_to(b)
	if total <= 0.01:
		return
	var dir := (b - a) / total
	var pos := 0.0
	while pos < total:
		var seg := minf(dash, total - pos)
		canvas.draw_line(a + dir * pos, a + dir * (pos + seg), col, width, true)
		pos += dash + gap


func _w2s_inv(ctx: Dictionary, p: Vector2) -> Vector2:
	var center: Vector2 = ctx.get("center", Vector2.ZERO)
	var zoom := float(ctx.get("zoom", 48.0))
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	return (p - canvas_size * 0.5) / zoom + center


func _draw_corner_foliage(canvas: CanvasItem, ctx: Dictionary) -> void:
	# Restrained original line botanical decoration in the lower corners.
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var c := Color(0.33, 0.42, 0.33, 0.16)
	var c2 := Color(0.33, 0.42, 0.33, 0.1)
	# Lower-left sprig.
	var base := Vector2(26.0, canvas_size.y - 18.0)
	var tip := base + Vector2(118.0, -128.0)
	canvas.draw_line(base, tip, c, 1.4, true)
	for i in 6:
		var t := 0.18 + 0.13 * float(i)
		var p := base.lerp(tip, t)
		var side := 1.0 if i % 2 == 0 else -1.0
		var dir := (tip - base).normalized()
		var nrm := Vector2(-dir.y, dir.x) * side
		var leaf_tip := p + dir * 16.0 + nrm * (24.0 - float(i) * 1.6)
		canvas.draw_line(p, leaf_tip, c, 1.2, true)
		canvas.draw_line(p.lerp(leaf_tip, 0.55) + nrm * -3.0, p.lerp(leaf_tip, 0.55) + nrm * 3.0, c2, 1.0, true)
	# Lower-right fern arcs.
	var rb := Vector2(canvas_size.x - 20.0, canvas_size.y - 12.0)
	for k in 3:
		var a0 := -2.62 + float(k) * 0.17
		var length := 112.0 - float(k) * 20.0
		var prev := rb
		for j in range(1, 9):
			var t2 := float(j) / 8.0
			var ang := a0 + t2 * 0.55
			var p2 := rb + Vector2(cos(ang), sin(ang)) * length * t2
			canvas.draw_line(prev, p2, c, 1.3, true)
			if j % 2 == 0 and j < 8:
				var nrm2 := Vector2(-sin(ang), cos(ang))
				canvas.draw_line(p2, p2 + nrm2 * 9.0 + Vector2(cos(ang), sin(ang)) * 4.0, c2, 1.1, true)
			prev = p2


# ---------------------------------------------------------------------------
# Ghost overlay of the other levels
# ---------------------------------------------------------------------------

func _draw_ghost_levels(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String) -> void:
	var levels: Array = project.get("levels", [])
	if levels.size() <= 1:
		return
	var ghost_wall := Color(C_INK, 0.085)
	var ghost_line := Color(C_INK, 0.34)
	for lvl in levels:
		if not (lvl is Dictionary):
			continue
		var lid := str(lvl.get("id", ""))
		if lid == "" or lid == active_id:
			continue
		# Walls as dashed translucent outlines.
		for w in project.get("walls", []):
			if Schema.entity_level_id(project, "walls", w) != lid:
				continue
			var r := _rect_s(ctx, Geometry.wall_rect(w))
			canvas.draw_rect(r, ghost_wall, true)
			_draw_dashed_rect(canvas, r, ghost_line, 1.2, 5.0, 3.5)
		# Deck / slab footprints.
		for d in project.get("decks", []):
			if Schema.entity_level_id(project, "decks", d) != lid:
				continue
			var pts := PackedVector2Array()
			for p in d.get("polygon", []):
				pts.append(_w2s(ctx, Vector2(float(p[0]), float(p[1]))))
			_draw_fill_poly(canvas, pts, Color(C_INK, 0.045))
			_draw_poly_outline(canvas, pts, Color(C_INK, 0.24), 1.0)
		# Openings as short dashed marks on their wall.
		for o in project.get("openings", []):
			if Schema.entity_level_id(project, "openings", o) != lid:
				continue
			var span: Array = Geometry.opening_world_span(project, o)
			canvas.draw_dashed_line(_w2s(ctx, span[0]), _w2s(ctx, span[1]), Color(C_INK, 0.32), 1.2, 4.0, true, true)
		# Furniture footprints.
		for f in project.get("furniture", []):
			if Schema.entity_level_id(project, "furniture", f) != lid:
				continue
			var sp := PackedVector2Array()
			for p in Geometry.furniture_footprint(f):
				sp.append(_w2s(ctx, p))
			_draw_poly_outline(canvas, sp, Color(C_INK, 0.2), 1.0)
		# Stairs outlines.
		for s in project.get("stairs", []):
			if Schema.entity_level_id(project, "stairs", s) != lid:
				continue
			var sp2 := PackedVector2Array()
			for p in stair_polygon(s):
				sp2.append(_w2s(ctx, p))
			_draw_fill_poly(canvas, sp2, Color(C_INK, 0.04))
			_draw_poly_outline(canvas, sp2, Color(C_INK, 0.26), 1.0)
		# MEP runs.
		for run in project.get("mepRuns", []):
			if Schema.entity_level_id(project, "mepRuns", run) != lid:
				continue
			var pts_r: Array = run.get("points", [])
			for i in range(1, pts_r.size()):
				var a := _w2s(ctx, Vector2(float(pts_r[i - 1][0]), float(pts_r[i - 1][1])))
				var b := _w2s(ctx, Vector2(float(pts_r[i][0]), float(pts_r[i][1])))
				canvas.draw_dashed_line(a, b, Color(C_INK, 0.22), 1.2, 4.0, true, true)


# ---------------------------------------------------------------------------
# Floors, decks, furniture
# ---------------------------------------------------------------------------

func _floor_color(mat: String) -> Color:
	match mat:
		"oak-floor": return C_OAK_FLOOR
		"bath-tile": return C_BATH_FLOOR
		"plaster": return C_PLASTER_FLOOR
		_: return Color(0.79, 0.77, 0.72, 0.28)


func _draw_decks(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, units: String, active_id: String) -> void:
	for d in project.get("decks", []):
		if Schema.entity_level_id(project, "decks", d) != active_id:
			continue
		var pts_w: Array = d.get("polygon", [])
		if pts_w.size() < 3:
			continue
		var pts := PackedVector2Array()
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for p in pts_w:
			var v := Vector2(float(p[0]), float(p[1]))
			pts.append(_w2s(ctx, v))
			mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.y))
			mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.y))
		_draw_fill_poly(canvas, pts, C_DECK)
		# Deck boards: thin parallel lines along X, only for the rectangular deck.
		var zoom := _zoom_of(ctx)
		var step_px := 0.25 * zoom
		if pts_w.size() == 4 and step_px >= 5.0:
			var z := mn.y + 0.25
			while z < mx.y:
				canvas.draw_line(_w2s(ctx, Vector2(mn.x, z)), _w2s(ctx, Vector2(mx.x, z)), C_DECK_LINE, 0.9, true)
				z += 0.25
		_draw_poly_outline(canvas, pts, Color(0.45, 0.35, 0.24, 0.5), 1.2)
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
				var r_s := _rect_s(ctx, r_w)
				var shade := Color(0.74, 0.63, 0.48, 0.5 - float(i) * 0.05)
				canvas.draw_rect(r_s, shade, true)
				canvas.draw_rect(r_s, Color(0.45, 0.35, 0.24, 0.45), false, 1.0)
		# Deck label.
		var c_w: Vector2 = Geometry.polygon_centroid(pts_w)
		c_w += Vector2(0.0, 0.35)
		var label := "Deck"
		var area := Geometry.format_area(Geometry.polygon_area(pts_w), units, true)
		var c := _w2s(ctx, c_w)
		var w := maxf(_text_w(label, _font_display, FONT_ROOM_SMALL), _text_w(area, _font_medium, FONT_AREA)) + 24.0
		var h := float(FONT_ROOM_SMALL) + float(FONT_AREA) + 18.0
		var rect := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
		_draw_pill(canvas, rect, Color(Schema.C_PAPER, 0.8), Color(Schema.C_INK, 0.06), 1, 8)
		_draw_text_centered(canvas, label, Vector2(c.x, rect.position.y + 16.0), _font_display, FONT_ROOM_SMALL, Schema.C_INK_SOFT)
		_draw_text_centered(canvas, area, Vector2(c.x, rect.position.y + 33.0), _font_medium, FONT_AREA, Schema.C_MUTED)


func _furniture_draw_order(project: Dictionary, active_id: String) -> Array:
	var items: Array = []
	for f in project.get("furniture", []):
		if not (f is Dictionary):
			continue
		if Schema.entity_level_id(project, "furniture", f) != active_id:
			continue
		items.append(f)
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


func _draw_furniture(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String, preview_invalid: bool) -> void:
	var sel: Dictionary = ctx.get("selection", {})
	var drag: Dictionary = ctx.get("drag", {})
	var drag_kind := str(ctx.get("drag_kind", ""))
	var drag_id := str(ctx.get("drag_id", ""))
	for f in _furniture_draw_order(project, active_id):
		var fid := str(f.get("id", ""))
		var typ := str(f.get("type", ""))
		var is_sel := str(sel.get("kind", "")) == "furniture" and str(sel.get("id", "")) == fid
		var is_hover := str(ctx.get("hover", {}).get("kind", "")) == "furniture" and str(ctx.get("hover", {}).get("id", "")) == fid and drag.is_empty()
		var is_bad := preview_invalid and drag_kind == "furniture" and drag_id == fid
		_draw_furniture_symbol(canvas, ctx, f, typ, is_sel, is_hover, is_bad)


func _draw_furniture_symbol(canvas: CanvasItem, ctx: Dictionary, f: Dictionary, typ: String, is_sel: bool, is_hover: bool, is_bad: bool) -> void:
	var zoom := _zoom_of(ctx)
	var w := float(f.get("width", 0.8))
	var d := float(f.get("depth", 0.8))
	var hw := w * 0.5
	var hd := d * 0.5
	var poly := Geometry.furniture_footprint(f)
	var sp := PackedVector2Array()
	for p in poly:
		sp.append(_w2s(ctx, p))
	var line := C_FURN_LINE
	var fill := C_FURN
	var outline_w := 1.15
	if typ == "rug":
		_draw_fill_poly(canvas, sp, C_RUG)
		_draw_dashed_rect(canvas, _poly_bounds(sp), Color(0.45, 0.36, 0.25, 0.42), 1.1, 5.0, 4.0)
		_draw_dashed_rect(canvas, _poly_bounds(sp).grow(-7.0), Color(0.45, 0.36, 0.25, 0.26), 1.0, 4.0, 4.0)
		_draw_furniture_highlight(canvas, sp, is_sel, is_hover, is_bad)
		return
	if typ == "plant":
		var pot_r := minf(w, d) * 0.24
		_draw_local_ellipse(canvas, ctx, f, 0.0, 0.0, pot_r, pot_r, Color(0.74, 0.52, 0.4, 0.45), line, 1.1)
		for i in 7:
			var a := TAU * float(i) / 7.0 + 0.3
			var rr := minf(hw, hd) * (0.62 + 0.12 * float(i % 2))
			_draw_local_ellipse(canvas, ctx, f, cos(a) * rr * 0.62, sin(a) * rr * 0.62, rr * 0.42, rr * 0.3, Color(0.33, 0.45, 0.29, 0.36), Color(0.25, 0.35, 0.24, 0.55), 0.9)
		_draw_furniture_highlight(canvas, sp, is_sel, is_hover, is_bad)
		return
	if typ == "pendant" or typ == "floor-lamp":
		var r := maxf(hw, hd) * zoom
		var c := _f2s(ctx, f, 0.0, 0.0)
		canvas.draw_circle(c, maxf(r, 5.0), Color(0.98, 0.93, 0.8, 0.6) if typ == "pendant" else fill, true)
		canvas.draw_arc(c, maxf(r, 5.0), 0.0, TAU, 20, line, 1.2, true)
		canvas.draw_circle(c, 2.2, line)
		if typ == "pendant":
			for k in 4:
				var a2 := TAU * float(k) / 4.0 + 0.4
				canvas.draw_line(c + Vector2(cos(a2), sin(a2)) * (r + 3.0), c + Vector2(cos(a2), sin(a2)) * (r + 8.0), Color(line, 0.45), 1.0, true)
		_draw_furniture_highlight(canvas, sp, is_sel, is_hover, is_bad)
		return
	# Generic body.
	_draw_fill_poly(canvas, sp, fill)
	_draw_poly_outline(canvas, sp, line, outline_w)
	match typ:
		"sofa":
			var back_z := -hd + minf(0.19, d * 0.22)
			_draw_local_line(canvas, ctx, f, -hw, back_z, hw, back_z, line, 1.0)
			_draw_local_line(canvas, ctx, f, -hw + 0.14, -hd, -hw + 0.14, hd, line, 0.9)
			_draw_local_line(canvas, ctx, f, hw - 0.14, -hd, hw - 0.14, hd, line, 0.9)
			var seats := 3 if w > 2.0 else 2
			for i in range(seats - 1):
				var x := -hw + 0.14 + (w - 0.28) * float(i + 1) / float(seats)
				_draw_local_line(canvas, ctx, f, x, back_z, x, hd, line, 0.9)
		"armchair", "deck-chair":
			var back_z2 := -hd + minf(0.16, d * 0.22)
			_draw_local_line(canvas, ctx, f, -hw, back_z2, hw, back_z2, line, 1.0)
			_draw_local_line(canvas, ctx, f, -hw + 0.12, -hd, -hw + 0.12, hd, line, 0.85)
			_draw_local_line(canvas, ctx, f, hw - 0.12, -hd, hw - 0.12, hd, line, 0.85)
			if typ == "deck-chair":
				for k in 3:
					var bz := -hd + 0.1 + float(k) * 0.11
					_draw_local_line(canvas, ctx, f, -hw + 0.16, bz, hw - 0.16, bz, Color(line, 0.5), 0.8)
		"bed":
			var hb_z := -hd + 0.12
			_draw_local_rect(canvas, ctx, f, 0.0, hb_z, w, 0.13, Color(0.36, 0.25, 0.17, 0.4), line, 1.0)
			var pillow_w := w * 0.34
			var pillow_d := d * 0.2
			_draw_local_rect(canvas, ctx, f, -w * 0.22, -hd + 0.34, pillow_w, pillow_d, Color(1, 0.99, 0.96, 0.9), line, 0.9)
			_draw_local_rect(canvas, ctx, f, w * 0.22, -hd + 0.34, pillow_w, pillow_d, Color(1, 0.99, 0.96, 0.9), line, 0.9)
			_draw_local_line(canvas, ctx, f, -hw, -hd + d * 0.56, hw, -hd + d * 0.56, line, 1.0)
			_draw_local_line(canvas, ctx, f, -hw, -hd + d * 0.62, hw, -hd + d * 0.62, Color(line, 0.45), 0.8)
		"dining-table", "coffee-table", "side-table", "deck-table":
			_draw_local_rect(canvas, ctx, f, 0.0, 0.0, w * 0.82, d * 0.78, Color(0, 0, 0, 0), Color(line, 0.42), 0.9)
			if typ == "dining-table":
				_draw_local_line(canvas, ctx, f, -hw * 0.82, 0.0, hw * 0.82, 0.0, Color(line, 0.22), 0.8)
		"dining-chair":
			var c := _f2s(ctx, f, 0.0, 0.03)
			var rad := minf(hw, hd) * 0.78 * zoom
			canvas.draw_circle(c, rad, fill, true)
			canvas.draw_arc(c, rad, 0.0, TAU, 16, line, 1.05, true)
			var a := _f2s(ctx, f, -hw * 0.72, -hd * 0.72)
			var b := _f2s(ctx, f, hw * 0.72, -hd * 0.72)
			canvas.draw_line(a, b, line, 2.4, true)
			canvas.draw_arc((a + b) * 0.5, rad * 0.86, -PI * 0.86, -PI * 0.14, 10, Color(line, 0.6), 1.0, true)
		"stool":
			var cs := _f2s(ctx, f, 0.0, 0.0)
			var rs := minf(hw, hd) * 0.8 * zoom
			canvas.draw_circle(cs, rs, Color(0.97, 0.94, 0.89, 0.95), true)
			canvas.draw_arc(cs, rs, 0.0, TAU, 16, line, 1.1, true)
			canvas.draw_arc(cs, rs * 0.55, 0.0, TAU, 12, Color(line, 0.35), 0.8, true)
		"kitchen-run", "kitchen-island":
			_draw_local_rect(canvas, ctx, f, 0.0, 0.0, w * 0.9, d * 0.8, Color(0, 0, 0, 0), Color(line, 0.55), 1.0)
			var n := maxi(2, int(round(w / 0.62)))
			for i in range(1, n):
				var x := -hw + w * float(i) / float(n)
				_draw_local_line(canvas, ctx, f, x, -hd + 0.05, x, hd - 0.05, Color(line, 0.35), 0.8)
			if str(f.get("variant", "")) == "sink":
				# Sink sits toward the wall (local +Z is the room side, so basin is near local -Z).
				_draw_local_rect(canvas, ctx, f, -w * 0.06, -0.03, 0.46, 0.32, Color(0.81, 0.86, 0.85, 0.75), line, 1.0)
				_draw_local_dot(canvas, ctx, f, -w * 0.06, -0.21, 2.4, line)
			if typ == "kitchen-island":
				_draw_local_line(canvas, ctx, f, 0.0, -hd + 0.04, 0.0, hd - 0.04, Color(line, 0.28), 0.8)
		"range":
			for bx in [-w * 0.23, w * 0.23]:
				for bz2 in [-d * 0.2, d * 0.2]:
					_draw_local_ellipse(canvas, ctx, f, bx, bz2, 0.085, 0.085, Color(0, 0, 0, 0), Color(line, 0.7), 0.9)
			for k in 3:
				_draw_local_dot(canvas, ctx, f, -w * 0.28 + float(k) * w * 0.28, d * 0.42, 1.8, Color(line, 0.6))
		"fridge":
			_draw_local_line(canvas, ctx, f, 0.0, -hd + 0.03, 0.0, hd - 0.03, Color(line, 0.5), 0.9)
			_draw_local_line(canvas, ctx, f, 0.2, -hd + 0.08, 0.2, -0.02, line, 1.4)
			_draw_local_line(canvas, ctx, f, -0.2, -hd + 0.08, -0.2, -0.02, line, 1.4)
		"nightstand", "dresser", "wardrobe", "vanity":
			_draw_local_rect(canvas, ctx, f, 0.0, 0.0, w * 0.86, d * 0.82, Color(0, 0, 0, 0), Color(line, 0.5), 0.9)
			if typ == "vanity":
				_draw_local_ellipse(canvas, ctx, f, 0.0, 0.0, w * 0.18, d * 0.24, Color(0.82, 0.86, 0.85, 0.7), line, 0.9)
			elif typ == "wardrobe":
				_draw_local_line(canvas, ctx, f, 0.0, -hd + 0.06, 0.0, hd - 0.06, Color(line, 0.45), 0.9)
				_draw_local_dot(canvas, ctx, f, -0.05, 0.0, 1.6, line)
				_draw_local_dot(canvas, ctx, f, 0.05, 0.0, 1.6, line)
			elif typ == "dresser":
				for k in 2:
					_draw_local_line(canvas, ctx, f, -hw + 0.05, -hd * 0.3 + float(k) * hd * 0.6, hw - 0.05, -hd * 0.3 + float(k) * hd * 0.6, Color(line, 0.35), 0.8)
			else:
				_draw_local_line(canvas, ctx, f, -hw + 0.05, 0.0, hw - 0.05, 0.0, Color(line, 0.35), 0.8)
		"bathtub":
			_draw_local_rect(canvas, ctx, f, 0.0, 0.0, w * 0.8, d * 0.7, Color(0.82, 0.88, 0.87, 0.45), line, 1.0)
			_draw_local_dot(canvas, ctx, f, w * 0.3, 0.0, 2.2, line)
		"toilet":
			_draw_local_rect(canvas, ctx, f, 0.0, -hd + 0.11, w * 0.86, 0.22, Color(0.95, 0.94, 0.91, 0.9), line, 0.9)
			_draw_local_ellipse(canvas, ctx, f, 0.0, 0.1, w * 0.35, d * 0.28, Color(0.97, 0.96, 0.93, 0.92), line, 1.0)
		"decor":
			_draw_local_ellipse(canvas, ctx, f, 0.0, 0.0, hw * 0.72, hd * 0.72, Color(0.82, 0.8, 0.74, 0.7), line, 0.9)
			_draw_local_dot(canvas, ctx, f, -hw * 0.2, 0.0, 2.2, Color(0.55, 0.62, 0.38, 0.8))
			_draw_local_dot(canvas, ctx, f, hw * 0.2, 0.05, 2.2, Color(0.55, 0.62, 0.38, 0.8))
		_:
			pass
	_draw_furniture_highlight(canvas, sp, is_sel, is_hover, is_bad)


func _draw_furniture_highlight(canvas: CanvasItem, sp: PackedVector2Array, is_sel: bool, is_hover: bool, is_bad: bool) -> void:
	if sp.size() < 3:
		return
	if is_bad:
		_draw_poly_outline(canvas, sp, Schema.C_ERROR, 2.8)
	elif is_sel:
		_draw_poly_outline(canvas, sp, Schema.C_AMBER, 2.8)
		# Small corner ticks for a hand-drawn drafting feel.
		for p in sp:
			canvas.draw_circle(p, 2.6, Schema.C_AMBER)
	elif is_hover:
		_draw_poly_outline(canvas, sp, Color(Schema.C_AMBER, 0.75), 2.0)


# ---------------------------------------------------------------------------
# Openings
# ---------------------------------------------------------------------------

func _draw_opening(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, o: Dictionary, preview_invalid: bool) -> void:
	var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
	if w.is_empty():
		return
	var span: Array = Geometry.opening_world_span(project, o)
	var pa: Vector2 = span[0]
	var pb: Vector2 = span[1]
	var th := float(w.get("thickness", 0.12))
	var zoom := _zoom_of(ctx)
	var kind := str(o.get("kind", "window"))
	var oid := str(o.get("id", ""))
	var sel: Dictionary = ctx.get("selection", {})
	var drag: Dictionary = ctx.get("drag", {})
	var is_sel := str(sel.get("kind", "")) == "opening" and str(sel.get("id", "")) == oid
	var is_hover := str(ctx.get("hover", {}).get("kind", "")) == "opening" and str(ctx.get("hover", {}).get("id", "")) == oid and drag.is_empty()
	var bad := preview_invalid and str(ctx.get("drag_kind", "")) == "opening" and str(ctx.get("drag_id", "")) == oid

	# Cut the wall for the opening.
	var cut := _quad_screen(ctx, pa, pb, th * 0.5 + 0.2)
	_draw_fill_poly(canvas, cut, C_CUT)
	var dir := (pb - pa).normalized()
	var nrm := Vector2(dir.y, -dir.x)

	if kind == "door" or kind == "opening":
		# Jambs.
		canvas.draw_line(_w2s(ctx, pa - nrm * th * 0.5), _w2s(ctx, pa + nrm * th * 0.5), C_WALL, 1.6, true)
		canvas.draw_line(_w2s(ctx, pb - nrm * th * 0.5), _w2s(ctx, pb + nrm * th * 0.5), C_WALL, 1.6, true)
		if kind == "door":
			var offset := float(o.get("offset", 0.0))
			var width := float(o.get("width", 0.9))
			var hinge_a := str(o.get("hinge", "start")) != "end"
			var hinge_w := Geometry.wall_a(w) + dir * (offset + (-width * 0.5 if hinge_a else width * 0.5))
			var closed_dir := dir if hinge_a else -dir
			var swing_w := str(o.get("swing", "north"))
			var swing_vec := nrm if swing_w != "south" and swing_w != "back" else -nrm
			var open_end_w := hinge_w + swing_vec * width
			var hinge_s := _w2s(ctx, hinge_w)
			var open_s := _w2s(ctx, open_end_w)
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
				arc_pts.append(hinge_s + Vector2(cos(a), sin(a)) * width * zoom)
			_draw_fill_poly(canvas, arc_pts, Color(0.72, 0.62, 0.42, 0.13))
			canvas.draw_arc(hinge_s, width * zoom, closed_ang, open_ang, 20, Color(C_WALL, 0.45), 1.25, true)
			canvas.draw_line(hinge_s, open_s, C_WALL if not bad else Schema.C_ERROR, 2.6, true)
			canvas.draw_circle(hinge_s, 2.6, C_WALL)
	else:
		# Glazing band in the middle of the wall.
		var glass_half := minf(th * 0.24, 0.045)
		var glass := _quad_screen(ctx, pa, pb, glass_half)
		_draw_fill_poly(canvas, glass, C_GLASS)
		# Outer glass lines.
		canvas.draw_line(_w2s(ctx, pa + nrm * glass_half), _w2s(ctx, pb + nrm * glass_half), C_GLASS_LINE, 1.2, true)
		canvas.draw_line(_w2s(ctx, pa - nrm * glass_half), _w2s(ctx, pb - nrm * glass_half), C_GLASS_LINE, 1.2, true)
		# End frames across the wall thickness.
		for p in [pa, pb]:
			canvas.draw_line(_w2s(ctx, p - nrm * (th * 0.5 + 0.03)), _w2s(ctx, p + nrm * (th * 0.5 + 0.03)), C_WALL, 3.0, true)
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
				var pnl := _quad_screen(ctx, q0 + dir * 0.03 + nrm * off, q1 - dir * 0.03 + nrm * off, glass_half * 0.72)
				_draw_poly_outline(canvas, pnl, C_GLASS_LINE, 1.35)
			# Threshold line.
			canvas.draw_line(_w2s(ctx, pa - nrm * th * 0.38), _w2s(ctx, pb - nrm * th * 0.38), Color(C_GLASS_LINE, 0.45), 0.9, true)
			canvas.draw_line(_w2s(ctx, pa + nrm * th * 0.38), _w2s(ctx, pb + nrm * th * 0.38), Color(C_GLASS_LINE, 0.45), 0.9, true)
		else:
			var lites := maxi(1, int(round(width_m / 0.95)))
			if bool(o.get("gable", false)):
				lites = 4
			for i in range(1, lites):
				var q := pa.lerp(pb, float(i) / float(lites))
				canvas.draw_line(_w2s(ctx, q - nrm * (th * 0.28)), _w2s(ctx, q + nrm * (th * 0.28)), C_GLASS_LINE, 1.8, true)
			# Sill accent line on the room side for windows.
			if kind == "window":
				canvas.draw_line(_w2s(ctx, pa + nrm * th * 0.52), _w2s(ctx, pb + nrm * th * 0.52), Color(C_WALL, 0.3), 1.0, true)

	# Hover and selection outlines.
	if bad:
		_draw_poly_outline(canvas, _quad_screen(ctx, pa, pb, th * 0.5 + 0.08), Schema.C_ERROR, 2.6)
	elif is_sel:
		_draw_poly_outline(canvas, _quad_screen(ctx, pa, pb, th * 0.5 + 0.09), Schema.C_AMBER, 2.6)
	elif is_hover:
		canvas.draw_line(_w2s(ctx, pa - nrm * th * 0.5), _w2s(ctx, pa + nrm * th * 0.5), Schema.C_AMBER, 2.0, true)
		_draw_poly_outline(canvas, _quad_screen(ctx, pa, pb, th * 0.5 + 0.06), Color(Schema.C_AMBER, 0.6), 1.6)


# ---------------------------------------------------------------------------
# Stairs and MEP on the plan
# ---------------------------------------------------------------------------

static func stair_dir(s: Dictionary) -> Vector2:
	## Plan travel direction for a stair's rotation.y (Godot rotation about Y maps local +X to
	## (cos, 0, -sin) in world XZ, so plan z is -sin).
	var rot := float(s.get("rotation", 0.0))
	return Vector2(cos(rot), -sin(rot))


static func stair_polygon(s: Dictionary) -> PackedVector2Array:
	## Plan bounding quad of a stair (all flights and landings) for ghost overlays, hit
	## outlines and selection highlights. Falls back to the simple straight footprint when the
	## solver rejects the record.
	var solved: Dictionary = StairSolver.solve(s)
	var bounds: Rect2 = solved.get("bounds", Rect2())
	if bool(solved.get("ok", false)) and bounds.size.x > 0.01 and bounds.size.y > 0.01:
		return PackedVector2Array([
			bounds.position,
			Vector2(bounds.end.x, bounds.position.y),
			bounds.end,
			Vector2(bounds.position.x, bounds.end.y),
		])
	var pos_raw: Array = s.get("position", [0.0, 0.0])
	var pos := Vector2(float(pos_raw[0]), float(pos_raw[1]))
	var dir := stair_dir(s)
	var perp := Vector2(-dir.y, dir.x) * (float(s.get("width", 0.95)) * 0.5)
	var run := float(s.get("run", 3.6))
	return PackedVector2Array([pos - perp, pos + dir * run - perp, pos + dir * run + perp, pos + perp])

static func stair_footprints(s: Dictionary) -> Array:
	## Tread and landing plan polygons from HWStairSolver (empty when the record is invalid).
	var solved: Dictionary = StairSolver.solve(s)
	var out: Array = []
	if not bool(solved.get("ok", false)):
		return out
	for p_v in solved.get("footprints", []):
		out.append(p_v)
	return out


func _draw_stairs(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String) -> void:
	for s in project.get("stairs", []):
		if not (s is Dictionary):
			continue
		if Schema.entity_level_id(project, "stairs", s) != active_id:
			continue
		_draw_stair(canvas, ctx, s)


func _draw_stair(canvas: CanvasItem, ctx: Dictionary, s: Dictionary) -> void:
	## Draws the solved stair: every tread/landing footprint (straight, L, U or winder), a walk
	## arrow along the solver walk line and an UP/DN label pill.
	var solved: Dictionary = StairSolver.solve(s)
	if not bool(solved.get("ok", false)):
		# Invalid record: keep a readable placeholder footprint.
		var poly_bad := stair_polygon(s)
		var pts_bad := PackedVector2Array()
		for p in poly_bad:
			pts_bad.append(_w2s(ctx, p))
		_draw_fill_poly(canvas, pts_bad, C_STAIR_FILL)
		_draw_poly_outline(canvas, pts_bad, C_STAIR, 1.5)
		return
	var is_winder: bool = str(solved.get("kind", "straight")) == "winder"
	for t_v in solved.get("treads", []):
		var t: Dictionary = t_v
		var corners: PackedVector3Array = t.get("corners", PackedVector3Array())
		var pts := PackedVector2Array()
		for c in corners:
			pts.append(_w2s(ctx, Vector2(c.x, c.z)))
		if pts.size() >= 3:
			var fill := C_STAIR_FILL
			if is_winder and bool(t.get("winder", false)):
				fill = Color(0.86, 0.72, 0.5, 0.52)
			_draw_fill_poly(canvas, pts, fill)
			_draw_poly_outline(canvas, pts, Color(C_STAIR, 0.5), 0.8)
	for l_v in solved.get("landings", []):
		var l: Dictionary = l_v
		var corners_l: PackedVector3Array = l.get("corners", PackedVector3Array())
		var pts_l := PackedVector2Array()
		for c in corners_l:
			pts_l.append(_w2s(ctx, Vector2(c.x, c.z)))
		if pts_l.size() >= 3:
			_draw_fill_poly(canvas, pts_l, Color(0.86, 0.78, 0.62, 0.58))
			_draw_poly_outline(canvas, pts_l, C_STAIR, 1.2)
	# Direction arrow along the walk line (walk_path runs bottom to top; for down stairs it
	# starts at this floor and descends, so the arrow keeps the travel direction).
	var walk: PackedVector3Array = solved.get("walk_path", PackedVector3Array())
	if walk.size() >= 2:
		var start_w := Vector2(walk[0].x, walk[0].z)
		var end_w := Vector2(walk[walk.size() - 1].x, walk[walk.size() - 1].z)
		var from := _w2s(ctx, start_w.lerp(end_w, 0.2))
		var to := _w2s(ctx, start_w.lerp(end_w, 0.8))
		canvas.draw_line(from, to, Color(C_STAIR, 0.85), 1.6, true)
		var head := (to - from).normalized()
		if head.length() > 0.5:
			var nrm := Vector2(-head.y, head.x)
			canvas.draw_line(to, to - head * 7.0 + nrm * 3.5, C_STAIR, 1.6, true)
			canvas.draw_line(to, to - head * 7.0 - nrm * 3.5, C_STAIR, 1.6, true)
		# Label pill beside the middle of the walk line: UP / DN, riser count, kind.
		var bounds: Rect2 = solved.get("bounds", Rect2())
		var mid_w := start_w.lerp(end_w, 0.5)
		var perp := Vector2(-(end_w.y - start_w.y), end_w.x - start_w.x)
		if perp.length() > 0.001:
			perp = perp.normalized() * maxf(0.35, bounds.size.y * 0.5 + 0.18)
		var mid := _w2s(ctx, mid_w + perp)
		var label := "%s · %d R" % [("DN" if str(solved.get("direction", "up")) == "down" else "UP"), int(solved.get("n_risers", 0))]
		var tw := _text_w(label, _font_bold, 10)
		var rect := Rect2(mid.x - tw * 0.5 - 6.0, mid.y - 9.0, tw + 12.0, 18.0)
		_draw_pill(canvas, rect, Color(Schema.C_PAPER, 0.9), Color(C_STAIR, 0.6), 1, 6)
		_draw_text_centered(canvas, label, rect.position + rect.size * 0.5, _font_bold, 10, Schema.C_INK_SOFT)


func _draw_mep(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String) -> void:
	for run in project.get("mepRuns", []):
		if not (run is Dictionary):
			continue
		if Schema.entity_level_id(project, "mepRuns", run) != active_id:
			continue
		_draw_mep_run(canvas, ctx, run)
	for n in project.get("mepNodes", []):
		if not (n is Dictionary):
			continue
		if Schema.entity_level_id(project, "mepNodes", n) != active_id:
			continue
		_draw_mep_node(canvas, ctx, n)


func _mep_color(system: String) -> Color:
	return C_MEP.get(system, C_MEP["electrical"])


func _draw_mep_run(canvas: CanvasItem, ctx: Dictionary, run: Dictionary) -> void:
	var pts: Array = run.get("points", [])
	if pts.size() < 2:
		return
	var sys := str(run.get("system", "electrical"))
	var col := _mep_color(sys)
	var prev := _w2s(ctx, Vector2(float(pts[0][0]), float(pts[0][1])))
	for i in range(1, pts.size()):
		var cur := _w2s(ctx, Vector2(float(pts[i][0]), float(pts[i][1])))
		canvas.draw_dashed_line(prev, cur, col, 2.2, 8.0, true, true)
		prev = cur
	# Small caption at the midpoint of the first leg: kind and diameter when known.
	var a := Vector2(float(pts[0][0]), float(pts[0][1]))
	var b := Vector2(float(pts[1][0]), float(pts[1][1]))
	var mid := _w2s(ctx, (a + b) * 0.5) + Vector2(0.0, -10.0)
	var label := str(run.get("kind", sys)).replace("-", " ")
	var dia := float(run.get("diameter_mm", 0.0))
	if dia > 0.0:
		label += " Ø%.0f" % dia
	var slope := float(run.get("slope", 0.0))
	if slope > 0.0:
		label += " · %.1f%%" % (slope * 100.0)
	var tw := _text_w(label, _font_medium, 9)
	var rect := Rect2(mid.x - tw * 0.5 - 5.0, mid.y - 8.0, tw + 10.0, 16.0)
	_draw_pill(canvas, rect, Color(Schema.C_PAPER, 0.92), Color(col, 0.5), 1, 5)
	_draw_text_centered(canvas, label, rect.position + rect.size * 0.5, _font_medium, 9, Schema.C_INK_SOFT)


func _draw_mep_node(canvas: CanvasItem, ctx: Dictionary, n: Dictionary) -> void:
	var sys := str(n.get("system", "electrical"))
	var col := _mep_color(sys)
	var pos_raw: Array = n.get("position", [0.0, 0.0])
	var c := _w2s(ctx, Vector2(float(pos_raw[0]), float(pos_raw[1])))
	var kind := str(n.get("kind", ""))
	var paper := Color(Schema.C_PAPER, 0.95)
	match sys:
		"electrical":
			match kind:
				"panel":
					var r := Rect2(c.x - 6.0, c.y - 8.0, 12.0, 16.0)
					canvas.draw_rect(r, Color(0.15, 0.18, 0.16, 0.95), true)
					canvas.draw_rect(r, col, false, 1.6)
					canvas.draw_line(Vector2(c.x - 3.0, c.y - 3.0), Vector2(c.x + 3.0, c.y - 3.0), col, 1.2, true)
					canvas.draw_line(Vector2(c.x - 3.0, c.y + 1.0), Vector2(c.x + 3.0, c.y + 1.0), col, 1.2, true)
				"switch":
					var d := 6.0
					var pts := PackedVector2Array([c + Vector2(0, -d), c + Vector2(d, 0), c + Vector2(0, d), c + Vector2(-d, 0)])
					_draw_fill_poly(canvas, pts, paper)
					_draw_poly_outline(canvas, pts, col, 1.5)
					canvas.draw_circle(c, 1.4, col)
				"fixture":
					canvas.draw_circle(c, 6.0, paper, true)
					canvas.draw_arc(c, 6.0, 0.0, TAU, 18, col, 1.5, true)
					canvas.draw_line(c + Vector2(-8.5, 0), c + Vector2(8.5, 0), col, 1.2, true)
					canvas.draw_line(c + Vector2(0, -8.5), c + Vector2(0, 8.5), col, 1.2, true)
				_:
					# Outlet (and unknown electrical nodes): round socket symbol.
					canvas.draw_circle(c, 5.5, paper, true)
					canvas.draw_arc(c, 5.5, 0.0, TAU, 16, col, 1.5, true)
					canvas.draw_circle(c + Vector2(-1.8, 0.0), 1.1, col)
					canvas.draw_circle(c + Vector2(1.8, 0.0), 1.1, col)
		"plumbing":
			canvas.draw_circle(c, 5.5, paper, true)
			canvas.draw_arc(c, 5.5, 0.0, TAU, 16, col, 1.5, true)
			if kind == "stack" or kind == "drain" or kind == "cleanout":
				canvas.draw_line(c + Vector2(-3.2, -3.2), c + Vector2(3.2, 3.2), col, 1.3, true)
				canvas.draw_line(c + Vector2(-3.2, 3.2), c + Vector2(3.2, -3.2), col, 1.3, true)
			else:
				canvas.draw_circle(c, 1.5, col)
		"hvac":
			var r2 := Rect2(c.x - 6.0, c.y - 6.0, 12.0, 12.0)
			canvas.draw_rect(r2, paper, true)
			canvas.draw_rect(r2, col, false, 1.5)
			for k in 3:
				var y := c.y - 3.0 + float(k) * 3.0
				canvas.draw_line(Vector2(c.x - 4.0, y), Vector2(c.x + 4.0, y), col, 1.1, true)
		_:
			canvas.draw_circle(c, 5.0, paper, true)
			canvas.draw_arc(c, 5.0, 0.0, TAU, 14, col, 1.4, true)


# ---------------------------------------------------------------------------
# Labels, dimensions, selection
# ---------------------------------------------------------------------------

func _draw_room_label(canvas: CanvasItem, ctx: Dictionary, r: Dictionary, units: String) -> void:
	var name_text := str(r.get("name", "Room"))
	var area_text := Geometry.format_area(float(r.get("areaM2", 0.0)), units, true)
	var fs := _room_label_name_size(r)
	var rect := room_label_rect(r, units, _zoom_of(ctx), ctx.get("center", Vector2.ZERO), ctx.get("size", Vector2.ZERO))
	_draw_pill(canvas, rect, Color(Schema.C_PAPER, 0.9), Color(Schema.C_INK, 0.07), 1, 9)
	_draw_text_centered(canvas, name_text, Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 17.5), _font_display, fs, Schema.C_INK)
	_draw_text_centered(canvas, area_text, Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 17.5 + float(FONT_AREA) + 4.0), _font_medium, FONT_AREA, Schema.C_MUTED)


func _draw_overall_dimensions(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, units: String, active_id: String) -> void:
	var active: Dictionary = _active_project(project, active_id)
	if active.get("walls", []).is_empty():
		return
	var b: Rect2 = Geometry.exterior_bounds(active)
	var top_z := b.position.y - 0.92
	var x_left := b.position.x
	var x_right := b.end.x
	var s_left := _w2s(ctx, Vector2(x_left, top_z))
	var s_right := _w2s(ctx, Vector2(x_right, top_z))
	# Extension lines.
	canvas.draw_line(_w2s(ctx, Vector2(x_left, b.position.y - 0.25)), s_left + Vector2(0, -7), C_DIM_LINE, 1.0, true)
	canvas.draw_line(_w2s(ctx, Vector2(x_right, b.position.y - 0.25)), s_right + Vector2(0, -7), C_DIM_LINE, 1.0, true)
	canvas.draw_line(s_left, s_right, C_DIM, 1.0, true)
	# Architectural ticks.
	for sp in [s_left, s_right]:
		canvas.draw_line(sp + Vector2(-4.5, 4.5), sp + Vector2(4.5, -4.5), C_DIM, 1.7, true)
	var width_text := Geometry.format_length(b.size.x, units)
	var w_pos := (s_left + s_right) * 0.5 + Vector2(0, -8)
	var tw := _text_w(width_text, _font_medium, 11)
	_draw_pill(canvas, Rect2(w_pos.x - tw * 0.5 - 6, w_pos.y - 9, tw + 12, 17), Color(Schema.C_PAPER, 0.92), Color(0, 0, 0, 0), 0, 5)
	_draw_text_centered(canvas, width_text, w_pos, _font_medium, 11, C_DIM)
	# Depth dimension on the right.
	var right_x := b.end.x + 0.9
	var s_top := _w2s(ctx, Vector2(right_x, b.position.y))
	var s_bot := _w2s(ctx, Vector2(right_x, b.end.y))
	canvas.draw_line(_w2s(ctx, Vector2(b.end.x + 0.25, b.position.y)), s_top + Vector2(7, 0), C_DIM_LINE, 1.0, true)
	canvas.draw_line(_w2s(ctx, Vector2(b.end.x + 0.25, b.end.y)), s_bot + Vector2(7, 0), C_DIM_LINE, 1.0, true)
	canvas.draw_line(s_top, s_bot, C_DIM, 1.0, true)
	for sp in [s_top, s_bot]:
		canvas.draw_line(sp + Vector2(-4.5, 4.5), sp + Vector2(4.5, -4.5), C_DIM, 1.7, true)
	var depth_text := Geometry.format_length(b.size.y, units)
	var d_pos := (s_top + s_bot) * 0.5 + Vector2(6, 0)
	var dw := _text_w(depth_text, _font_medium, 11)
	_draw_pill(canvas, Rect2(d_pos.x - 4, d_pos.y - 9, dw + 10, 17), Color(Schema.C_PAPER, 0.92), Color(0, 0, 0, 0), 0, 5)
	_draw_text_centered(canvas, depth_text, d_pos + Vector2(dw * 0.5, 0), _font_medium, 11, C_DIM)


func _draw_selection_overlay(canvas: CanvasItem, ctx: Dictionary, project: Dictionary) -> void:
	var sel: Dictionary = ctx.get("selection", {})
	var kind := str(sel.get("kind", ""))
	if kind == "wall":
		var w: Dictionary = Geometry.find_wall(project, str(sel.get("id", "")))
		if w.is_empty():
			return
		canvas.draw_rect(_rect_s(ctx, Geometry.wall_rect(w)).grow(2.6), Schema.C_AMBER, false, 2.4)
		var length := Geometry.wall_len(w)
		if length >= 0.1:
			var mid := (Geometry.wall_a(w) + Geometry.wall_b(w)) * 0.5
			# Put the size label on the room side: south for an east wall, east for a north wall.
			var side := Vector2(0.0, 1.0) if Geometry.is_horizontal(w) else Vector2(1.0, 0.0)
			var label := Geometry.format_length_both(length)
			var tw := _text_w(label, _font_medium, 11)
			var pos := _w2s(ctx, mid + side * (float(w.get("thickness", 0.12)) * 0.5 + 0.32))
			var rect := Rect2(pos.x - tw * 0.5 - 7, pos.y - 10, tw + 14, 19)
			_draw_pill(canvas, rect, Color(Schema.C_CARD, 0.95), Schema.C_AMBER, 1, 6)
			_draw_text_centered(canvas, label, pos, _font_medium, 11, Schema.C_INK)
	elif kind == "opening":
		var o: Dictionary = Geometry.find_opening(project, str(sel.get("id", "")))
		if o.is_empty():
			return
		var ww: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if ww.is_empty():
			return
		var c := _w2s(ctx, Geometry.opening_center(project, o))
		var label2 := Geometry.format_length_both(float(o.get("width", 0.0)))
		var tw2 := _text_w(label2, _font_medium, 11)
		var pos2 := c + Vector2(0, float(ww.get("thickness", 0.12)) * _zoom_of(ctx) * 0.5 + 22)
		var rect2 := Rect2(pos2.x - tw2 * 0.5 - 7, pos2.y - 10, tw2 + 14, 19)
		_draw_pill(canvas, rect2, Color(Schema.C_CARD, 0.95), Schema.C_AMBER, 1, 6)
		_draw_text_centered(canvas, label2, pos2, _font_medium, 11, Schema.C_INK)


# ---------------------------------------------------------------------------
# Compare, measure, last change, callouts, level chip
# ---------------------------------------------------------------------------

func _draw_compare_overlay(canvas: CanvasItem, ctx: Dictionary, active_id: String) -> void:
	var base: Dictionary = ctx.get("baseline", {})
	if base.is_empty():
		return
	for w in base.get("walls", []):
		if Schema.entity_level_id(base, "walls", w) != active_id:
			continue
		var r := _rect_s(ctx, Geometry.wall_rect(w))
		_draw_dashed_rect(canvas, r, C_SAVED, 1.8, 7.0, 4.5)
		canvas.draw_rect(r, Color(C_SAVED, 0.08), true)
	# Saved openings as short dashed marks so a moved wall's doors read too.
	for o in base.get("openings", []):
		if Schema.entity_level_id(base, "openings", o) != active_id:
			continue
		var span: Array = Geometry.opening_world_span(base, o)
		var sa := _w2s(ctx, span[0])
		var sb := _w2s(ctx, span[1])
		canvas.draw_dashed_line(sa, sb, Color(C_SAVED, 0.8), 1.5, 4.0, true, true)


func _draw_compare_legend(canvas: CanvasItem, ctx: Dictionary) -> void:
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var t1 := "Saved version"
	var t2 := "Current"
	var w1 := _text_w(t1, _font_medium, 11)
	var w2 := _text_w(t2, _font_medium, 11)
	var total := 26.0 + w1 + 18.0 + 26.0 + w2 + 12.0
	var rect := Rect2(canvas_size.x - total - 14.0, 12.0, total, 28.0)
	_draw_pill(canvas, rect, Color(Schema.C_CARD, 0.94), Schema.C_LINE, 1, 14)
	var y := rect.position.y + 14.0
	var x := rect.position.x + 12.0
	canvas.draw_dashed_line(Vector2(x, y), Vector2(x + 18, y), C_SAVED, 2.0, 5.0, true, true)
	x += 24.0
	_draw_text(canvas, t1, Vector2(x, y + 4.0), _font_medium, 11, Schema.C_INK_SOFT)
	x += w1 + 16.0
	canvas.draw_line(Vector2(x, y), Vector2(x + 18, y), C_WALL, 2.6, true)
	x += 24.0
	_draw_text(canvas, t2, Vector2(x, y + 4.0), _font_medium, 11, Schema.C_INK_SOFT)


func _draw_level_chip(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String) -> void:
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var active_name := active_id
	var ghosts: Array = []
	for lvl in project.get("levels", []):
		if not (lvl is Dictionary):
			continue
		var lid := str(lvl.get("id", ""))
		if lid == active_id:
			active_name = str(lvl.get("name", lid))
		elif lid != "":
			ghosts.append(str(lvl.get("name", lid)))
	var text := "Level · %s" % active_name
	if not ghosts.is_empty():
		text += "   ghost: %s" % ", ".join(ghosts)
	var tw := _text_w(text, _font_medium, 11)
	var y := 48.0 if bool(ctx.get("compare_on", false)) else 12.0
	var rect := Rect2(canvas_size.x - tw - 40.0, y, tw + 28.0, 26.0)
	_draw_pill(canvas, rect, Color(Schema.C_CARD, 0.94), Schema.C_LINE, 1, 13)
	_draw_text_centered(canvas, text, rect.position + rect.size * 0.5, _font_medium, 11, Schema.C_INK_SOFT)


func _draw_measure(canvas: CanvasItem, ctx: Dictionary) -> void:
	var start = ctx.get("measure_start", null)
	var end = ctx.get("measure_end", null)
	if start == null:
		return
	var a: Vector2 = start
	var b: Vector2
	if end != null:
		b = end
	else:
		b = _w2s_inv(ctx, ctx.get("mouse_screen", Vector2.ZERO))
		# Snap the live end point to the grid / wall ends while moving.
		b = _snap_live(ctx, b)
	var sa := _w2s(ctx, a)
	var sb := _w2s(ctx, b)
	var col := Schema.C_FOREST_3
	canvas.draw_dashed_line(sa, sb, col, 1.8, 6.0, true, true)
	var dir := (sb - sa)
	if dir.length() < 0.01:
		return
	var nrm := Vector2(-dir.y, dir.x).normalized()
	for p in [sa, sb]:
		canvas.draw_line(p - nrm * 7.0, p + nrm * 7.0, col, 2.0, true)
		canvas.draw_circle(p, 3.2, Schema.C_AMBER)
	var length := a.distance_to(b)
	var label := "%s  ·  %s" % [Geometry.format_length(length, "imperial"), Geometry.format_length(length, "metric")]
	var mid := (sa + sb) * 0.5
	var tw := _text_w(label, _font_bold, 11)
	var rect := Rect2(mid.x - tw * 0.5 - 10.0, mid.y - 13.0, tw + 20.0, 25.0)
	_draw_pill(canvas, rect, Color(Schema.C_FOREST, 0.94), Schema.C_AMBER, 1, 12)
	_draw_text_centered(canvas, label, mid, _font_bold, 11, Schema.C_CARD)


func _snap_live(ctx: Dictionary, world: Vector2) -> Vector2:
	## Live measure endpoint: grid snap plus nearest wall endpoint (same rule as the measure tool).
	var snap_project = ctx.get("snap_project", null)
	if snap_project is Dictionary:
		return PlanSnap.snap_with_endpoints(world, snap_project)
	return world


# ---------------------------------------------------------------------------
# IRC code-check overlay
# ---------------------------------------------------------------------------

func _irc_color(sev: String) -> Color:
	match sev:
		"error": return C_IRC_ERROR
		"warning": return C_IRC_WARNING
	return C_IRC_INFO


func _irc_world_rect(d: Dictionary) -> Rect2:
	## Tiny or empty rects (for example a project-wide note) become a 0.5 m marker square.
	var r: Rect2 = d.get("world_rect", Rect2())
	if r.size.x < 0.05 or r.size.y < 0.05:
		var c := r.position + r.size * 0.5
		r = Rect2(c - Vector2(0.25, 0.25), Vector2(0.5, 0.5))
	return r


func _irc_badge_center(ctx: Dictionary, d: Dictionary) -> Vector2:
	## Marker badge position; HWPlanView._irc_badge_screen() uses the same formula for hit testing.
	return _w2s(ctx, _irc_world_rect(d).position) + IRC_BADGE_OFFSET


func _draw_irc_overlay(canvas: CanvasItem, ctx: Dictionary, project: Dictionary, active_id: String) -> void:
	var all_diags: Array = ctx.get("irc_diagnostics", [])
	if all_diags.is_empty():
		return
	var sel_id := str(ctx.get("irc_selected", ""))
	var hover_id := str(ctx.get("irc_hover", ""))
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var active: Array = []
	for d_any in all_diags:
		if not (d_any is Dictionary):
			continue
		var d: Dictionary = d_any
		var lid := str(d.get("level_id", ""))
		if lid != "" and lid != active_id:
			continue
		active.append(d)
	if active.is_empty():
		return
	# 1. Region outlines on the plan (dashed and quiet unless hovered or selected).
	for d_any in active:
		var d: Dictionary = d_any
		var did := str(d.get("id", ""))
		var col := _irc_color(str(d.get("severity", "info")))
		var sr := _rect_s(ctx, _irc_world_rect(d))
		var is_sel := did == sel_id
		var is_hover := did == hover_id
		canvas.draw_rect(sr, Color(col, 0.11 if is_sel else 0.045), true)
		if is_sel:
			canvas.draw_rect(sr.grow(2.0), col, false, 2.6)
			canvas.draw_rect(sr.grow(4.5), Color(col, 0.2), false, 1.2)
		else:
			_draw_dashed_rect(canvas, sr.grow(1.0), Color(col, 0.95 if is_hover else 0.55), 2.2 if is_hover else 1.5, 7.0 if is_hover else 5.0, 4.0)
	# 2. Marker badges, drawn on top so they stay clickable above walls and furniture.
	for d_any in active:
		var d: Dictionary = d_any
		var did := str(d.get("id", ""))
		var sev := str(d.get("severity", "info"))
		var col := _irc_color(sev)
		var is_sel := did == sel_id
		var is_hover := did == hover_id
		var bc := _irc_badge_center(ctx, d)
		var radius := 11.0 if (is_sel or is_hover) else 9.5
		if is_sel:
			canvas.draw_circle(bc, radius + 4.0, Color(col, 0.24))
		canvas.draw_circle(bc, radius + 1.5, Schema.C_CARD)
		canvas.draw_circle(bc, radius, col)
		var glyph := "i" if sev == "info" else "!"
		_draw_text_centered(canvas, glyph, bc + Vector2(0.0, 0.5), _font_bold, 13, Schema.C_CARD)
	# 3. One info card for the hovered finding, or the selected one when nothing is hovered.
	var tip_id := hover_id if hover_id != "" else sel_id
	var tip: Dictionary = {}
	for d_any in active:
		var d: Dictionary = d_any
		if str(d.get("id", "")) == tip_id:
			tip = d
			break
	if tip.is_empty() or tip_id == "":
		return
	_draw_irc_card(canvas, ctx, tip, canvas_size)


func _draw_irc_card(canvas: CanvasItem, ctx: Dictionary, tip: Dictionary, canvas_size: Vector2) -> void:
	var col := _irc_color(str(tip.get("severity", "info")))
	var head := "IRC %s  ·  %s" % [str(tip.get("code_ref", "")), str(tip.get("title", ""))]
	var body := str(tip.get("message", ""))
	var foot := "Suggested fix: %s" % str(tip.get("suggested_fix", ""))
	var foot_short := foot if foot.length() <= 96 else foot.substr(0, 95) + "…"
	var pad := 12.0
	var card_w := clampf(maxf(300.0, _text_w(head, _font_bold, 11) + pad * 2.0), 260.0, maxf(260.0, canvas_size.x - 16.0))
	var text_w := card_w - pad * 2.0
	var body_size := _font_regular.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11)
	var line_h := 11.0 * 1.45
	var body_h := minf(body_size.y, line_h * 4.0 + 4.0)
	var card_h := pad + 14.0 + 5.0 + body_h + 6.0 + 13.0 + pad
	var bc := _irc_badge_center(ctx, tip)
	var pos := Vector2(bc.x + 16.0, bc.y + 14.0)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, canvas_size.x - card_w - 8.0))
	if pos.y + card_h > canvas_size.y - 8.0:
		pos.y = maxf(8.0, bc.y - 14.0 - card_h)
	var rect := Rect2(pos, Vector2(card_w, card_h))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.988, 0.972, 0.94, 0.98)
	sb.border_color = col
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	sb.shadow_color = Color(0.05, 0.07, 0.05, 0.22)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	canvas.draw_style_box(sb, rect)
	_draw_text(canvas, head, rect.position + Vector2(pad, pad + 11.0), _font_bold, 11, col)
	canvas.draw_multiline_string(_font_regular, rect.position + Vector2(pad, pad + 14.0 + 5.0 + 10.0), body, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, 4, Schema.C_INK)
	_draw_text(canvas, foot_short, Vector2(rect.position.x + pad, rect.end.y - pad), _font_medium, 10, Schema.C_INK_SOFT)


# ---------------------------------------------------------------------------
# MEP clash overlay (Phase 3C): ring markers at clash world points, hover/selected card.
# ---------------------------------------------------------------------------

func _clash_severity_color(sev: String) -> Color:
	if sev == "error":
		return C_IRC_ERROR
	if sev == "warning":
		return C_IRC_WARNING
	return C_IRC_INFO


func _clash_screen_center(ctx: Dictionary, d: Dictionary) -> Vector2:
	var wp = d.get("world_point", null)
	var p2 := Vector2.ZERO
	if wp is Vector3:
		p2 = Vector2((wp as Vector3).x, (wp as Vector3).z)
	else:
		p2 = (d.get("world_rect", Rect2()) as Rect2).get_center()
	return _w2s(ctx, p2)


func _draw_clash_overlay(canvas: CanvasItem, ctx: Dictionary, _project: Dictionary, active_id: String) -> void:
	var diags: Array = ctx.get("clash_diagnostics", [])
	var sel_id := str(ctx.get("clash_selected", ""))
	var hover_id := str(ctx.get("clash_hover", ""))
	var active: Array = []
	for d_any in diags:
		if not (d_any is Dictionary):
			continue
		var d: Dictionary = d_any
		var lid := str(d.get("level_id", ""))
		if lid != "" and lid != active_id:
			continue
		active.append(d)
	if active.is_empty():
		return
	for d_any in active:
		var d: Dictionary = d_any
		var did := str(d.get("id", ""))
		var col := _clash_severity_color(str(d.get("severity", "warning")))
		var c := _clash_screen_center(ctx, d)
		var is_sel := did == sel_id
		var is_hover := did == hover_id
		var r := 12.0 if (is_sel or is_hover) else 10.0
		if is_sel:
			canvas.draw_circle(c, r + 6.0, Color(col, 0.2))
			canvas.draw_arc(c, r + 4.0, 0.0, TAU, 28, col, 2.4, true)
		canvas.draw_line(c + Vector2(-r - 5.0, 0.0), c + Vector2(-r * 0.45, 0.0), col, 2.0, true)
		canvas.draw_line(c + Vector2(r * 0.45, 0.0), c + Vector2(r + 5.0, 0.0), col, 2.0, true)
		canvas.draw_line(c + Vector2(0.0, -r - 5.0), c + Vector2(0.0, -r * 0.45), col, 2.0, true)
		canvas.draw_line(c + Vector2(0.0, r * 0.45), c + Vector2(0.0, r + 5.0), col, 2.0, true)
		canvas.draw_circle(c, r + 1.5, Schema.C_CARD)
		canvas.draw_circle(c, r - 0.5, col)
		var glyph := "x" if str(d.get("severity", "")) == "error" else "!"
		_draw_text_centered(canvas, glyph, c + Vector2(0.0, 0.5), _font_bold, 12, Schema.C_CARD)
	var tip_id := hover_id if hover_id != "" else sel_id
	var tip: Dictionary = {}
	for d_any in active:
		var d: Dictionary = d_any
		if str(d.get("id", "")) == tip_id:
			tip = d
			break
	if tip.is_empty() or tip_id == "":
		return
	_draw_clash_card(canvas, ctx, tip)


func _draw_clash_card(canvas: CanvasItem, ctx: Dictionary, tip: Dictionary) -> void:
	var col := _clash_severity_color(str(tip.get("severity", "warning")))
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var head := "MEP clash  ·  %s" % str(tip.get("title", ""))
	var body := str(tip.get("message", ""))
	var foot := "Suggested fix: %s" % str(tip.get("suggested_fix", ""))
	var foot_short := foot if foot.length() <= 104 else foot.substr(0, 103) + "…"
	var pad := 12.0
	var card_w := clampf(maxf(300.0, _text_w(head, _font_bold, 11) + pad * 2.0), 260.0, maxf(260.0, canvas_size.x - 16.0))
	var text_w := card_w - pad * 2.0
	var body_size := _font_regular.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11)
	var line_h := 11.0 * 1.45
	var body_h := minf(body_size.y, line_h * 4.0 + 4.0)
	var card_h := pad + 14.0 + 5.0 + body_h + 6.0 + 13.0 + pad
	var bc := _clash_screen_center(ctx, tip)
	var pos := Vector2(bc.x + 18.0, bc.y + 16.0)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, canvas_size.x - card_w - 8.0))
	if pos.y + card_h > canvas_size.y - 8.0:
		pos.y = maxf(8.0, bc.y - 16.0 - card_h)
	var rect := Rect2(pos, Vector2(card_w, card_h))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.988, 0.972, 0.94, 0.98)
	sb.border_color = col
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	sb.shadow_color = Color(0.05, 0.07, 0.05, 0.22)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	canvas.draw_style_box(sb, rect)
	_draw_text(canvas, head, rect.position + Vector2(pad, pad + 11.0), _font_bold, 11, col)
	canvas.draw_multiline_string(_font_regular, rect.position + Vector2(pad, pad + 14.0 + 5.0 + 10.0), body, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, 4, Schema.C_INK)
	_draw_text(canvas, foot_short, Vector2(rect.position.x + pad, rect.end.y - pad), _font_medium, 10, Schema.C_INK_SOFT)


func _draw_last_change(canvas: CanvasItem, ctx: Dictionary, project: Dictionary) -> void:
	var lc: Dictionary = ctx.get("last_change", {})
	if lc.is_empty():
		return
	var at := int(lc.get("at", 0))
	if at <= 0:
		return
	var now_ms := int(ctx.get("now_ms", Time.get_ticks_msec()))
	var age := float(now_ms - at) / 1000.0
	if age < 0.0 or age > HIGHLIGHT_SECONDS:
		return
	var fade := clampf((HIGHLIGHT_SECONDS - age) / 0.7, 0.0, 1.0)
	var reduced := bool(ctx.get("reduced_motion", false))
	var pulse := 0.0 if reduced else (0.5 + 0.5 * sin(float(now_ms) * 0.007))
	var col := Color(Schema.C_AMBER, fade * (0.72 + 0.28 * pulse))
	var grow := 4.0 + (0.0 if reduced else pulse * 1.6)
	var affected: Dictionary = lc.get("affected", {})
	for id in affected.get("walls", []):
		var w: Dictionary = Geometry.find_wall(project, str(id))
		if not w.is_empty():
			canvas.draw_rect(_rect_s(ctx, Geometry.wall_rect(w)).grow(grow), col, false, 2.8)
	for id in affected.get("openings", []):
		var o: Dictionary = Geometry.find_opening(project, str(id))
		if o.is_empty():
			continue
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if w.is_empty():
			continue
		var span: Array = Geometry.opening_world_span(project, o)
		var oq := _quad_screen(ctx, span[0], span[1], float(w.get("thickness", 0.12)) * 0.5 + 0.07)
		_draw_dashed_rect(canvas, _poly_bounds(oq).grow(grow * 0.6), col, 2.4, 6.0, 4.0)
	for id in affected.get("furniture", []):
		var f: Dictionary = Geometry.find_furniture(project, str(id))
		if f.is_empty():
			continue
		var sp := PackedVector2Array()
		for p in Geometry.furniture_footprint(f):
			sp.append(_w2s(ctx, p))
		_draw_poly_outline(canvas, sp, col, 2.8)
	# Rooms whose area changed: outline their floor cells subtly.
	for id in affected.get("rooms", []):
		for r in Geometry.compute_rooms(project).get("rooms", []):
			if str(r.get("id", "")) == str(id):
				for c in r.get("cells", []):
					canvas.draw_rect(_rect_s(ctx, c).grow(1.0), Color(Schema.C_AMBER, fade * 0.12), true)


func _draw_conflict_callout(canvas: CanvasItem, ctx: Dictionary) -> void:
	var errs: Array = ctx.get("preview_issues", [])
	var msg := Geometry.errors_text(errs, 1)
	var drag: Dictionary = ctx.get("drag", {})
	if msg == "":
		for i in drag.get("issues", []):
			if str(i.get("severity", "error")) == "error":
				msg = str(i.get("message", ""))
				break
	if msg == "":
		msg = "This edit would break a wall joint or opening."
	var header := str(ctx.get("conflict_header", "Conflict"))
	var wrap := 350.0
	var body_lines_h := 38.0
	var rect := Rect2(14.0, 12.0, wrap + 28.0, 14.0 + 18.0 + body_lines_h + 12.0)
	# Keep the callout from overlapping the compare legend at top right.
	if bool(ctx.get("ui_compare", false)):
		rect.position.y = 48.0
	_draw_pill(canvas, rect, Color(0.988, 0.952, 0.912, 0.97), Schema.C_ERROR, 1, 10)
	_draw_text(canvas, header.to_upper(), rect.position + Vector2(14.0, 22.0), _font_bold, 10, Schema.C_ERROR)
	canvas.draw_multiline_string(_font_regular, rect.position + Vector2(14.0, 39.0), msg, HORIZONTAL_ALIGNMENT_LEFT, wrap, 12, 2, Schema.C_INK)
	_draw_text(canvas, "Release to cancel · your last valid plan is kept", Vector2(rect.position.x + 14.0, rect.end.y - 7.0), _font_medium, 10, Schema.C_MUTED)

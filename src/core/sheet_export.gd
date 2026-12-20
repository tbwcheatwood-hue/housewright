extends RefCounted
class_name HWSheetExport
## Scaled 2D architectural sheet exporter (Phase 2C).
##
## Produces an A3 landscape (420 x 297 mm) SVG sheet containing:
##   - the floor plan at a stated scale (default 1:100) with room fills, furniture footprints,
##     walls, door swings, windows/sliders (tagged D1.. / W1..), stairs, MEP runs, room labels and
##     areas, overall dimension strings, a graphic scale bar and a north arrow;
##   - a south elevation and an east gable elevation derived from the project geometry
##     (floor level, wall height, roof slope/eave/ridge, openings projected on the walls);
##   - a longitudinal building section A-A cut through the building centre line (floor slabs,
##     cut walls, roof band at the cut plane);
##   - an auto-generated door/window schedule (tag, type, width, height, sill, qty, location) and
##     a room schedule (finish, area m2 / sq ft);
##   - a title block (project, sheet title, drawing number, scale, date, units, disclaimer).
##
## Everything is derived from the project dictionary through HWSchema / HWGeometry /
## HWRoofBuilder helpers. Nothing is measured from pixels and nothing is invented: when a
## gable roof is missing the elevations fall back to a flat wall top and the section has no
## roof band.
##
## API:
##   build_svg(project, opts = {})  -> {ok, error, svg, openings, rooms, tags}
##   export_svg(project, path, opts = {})  -> {ok, error, path, size, sheets, openings, rooms, tags}
##   export_html(project, path, opts = {}) -> {ok, error, path, size, sheets, openings, rooms, tags}
## opts: scale_denom (number, default 100), date (String, default today ISO), project_name.
## Lengths on the sheet use the project's displayUnits (imperial -> ft-in, else metres).

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")

const SHEET_W := 420.0
const SHEET_H := 297.0
const MARGIN := 7.0
const PLAN := Rect2(12.0, 14.0, 240.0, 172.0)
const SECT := Rect2(12.0, 196.0, 240.0, 88.0)
const ELEV_FRONT := Rect2(258.0, 14.0, 152.0, 76.0)
const ELEV_SIDE := Rect2(258.0, 94.0, 152.0, 66.0)
const SCHED := Rect2(258.0, 164.0, 152.0, 78.0)
const TITLE := Rect2(258.0, 247.0, 152.0, 43.0)

const INK := "#1f2b24"
const INK_SOFT := "#4f5a52"
const PAPER := "#fbf8f2"
const LINE := "#b9b3a5"
const AMBER := "#b07a2c"
const TERRACOTTA := "#9c4a35"
const ROOF := "#2f3833"
const CEDAR := "#e7d5b4"
const GLASS := "#b7cfcb"
const CONCRETE := "#dcd9d2"


class Sheet:
	## Tiny SVG writer: every method appends one element to `out`.
	var out: PackedStringArray = PackedStringArray()

	static func n(v: float) -> String:
		return String.num(v, 2)

	static func esc(text: String) -> String:
		return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

	static func font_family(kind: String) -> String:
		if kind == "serif":
			return "'DM Serif Display', Georgia, 'DejaVu Serif', serif"
		return "'Lato', 'DejaVu Sans', Arial, Helvetica, sans-serif"

	func line(x1: float, y1: float, x2: float, y2: float, stroke: String = INK, width: float = 0.25, dash: String = "") -> void:
		var extra := ""
		if dash != "":
			extra = " stroke-dasharray=\"%s\"" % dash
		out.append("<line x1=\"%s\" y1=\"%s\" x2=\"%s\" y2=\"%s\" stroke=\"%s\" stroke-width=\"%s\"%s/>" % [n(x1), n(y1), n(x2), n(y2), stroke, n(width), extra])

	func rect(x: float, y: float, w: float, h: float, fill: String = "none", stroke: String = "none", width: float = 0.25, rx: float = 0.0) -> void:
		var extra := ""
		if rx > 0.0:
			extra = " rx=\"%s\"" % n(rx)
		out.append("<rect x=\"%s\" y=\"%s\" width=\"%s\" height=\"%s\" fill=\"%s\" stroke=\"%s\" stroke-width=\"%s\"%s/>" % [n(x), n(y), n(w), n(h), fill, stroke, n(width), extra])

	func poly(points: Array, fill: String = "none", stroke: String = INK, width: float = 0.25, closed: bool = true) -> void:
		if points.size() < 2:
			return
		var parts: PackedStringArray = PackedStringArray()
		for p in points:
			var v: Vector2 = p
			parts.append("%s,%s" % [n(v.x), n(v.y)])
		var tag := "polygon" if closed else "polyline"
		out.append("<%s points=\"%s\" fill=\"%s\" stroke=\"%s\" stroke-width=\"%s\" stroke-linejoin=\"round\"/>" % [tag, " ".join(parts), fill, stroke, n(width)])

	func circle(cx: float, cy: float, r: float, fill: String = "none", stroke: String = INK, width: float = 0.25) -> void:
		out.append("<circle cx=\"%s\" cy=\"%s\" r=\"%s\" fill=\"%s\" stroke=\"%s\" stroke-width=\"%s\"/>" % [n(cx), n(cy), n(r), fill, stroke, n(width)])

	func path(d: String, fill: String = "none", stroke: String = INK, width: float = 0.25, dash: String = "") -> void:
		var extra := ""
		if dash != "":
			extra = " stroke-dasharray=\"%s\"" % dash
		out.append("<path d=\"%s\" fill=\"%s\" stroke=\"%s\" stroke-width=\"%s\" stroke-linecap=\"round\"%s/>" % [d, fill, stroke, n(width), extra])

	func text(x: float, y: float, value: String, size: float = 2.6, fill: String = INK, anchor: String = "start", weight: String = "normal", family: String = "sans", rot: float = 0.0) -> void:
		var rot_attr := ""
		if absf(rot) > 0.01:
			rot_attr = " transform=\"rotate(%s %s %s)\"" % [n(rot), n(x), n(y)]
		out.append("<text x=\"%s\" y=\"%s\" font-family=\"%s\" font-size=\"%s\" fill=\"%s\" text-anchor=\"%s\" font-weight=\"%s\"%s>%s</text>" % [n(x), n(y), font_family(family), n(size), fill, anchor, weight, rot_attr, esc(value)])


class PlanMap:
	## Plan metres -> sheet millimetres (x right, z down, uniform scale).
	var ox: float = 0.0
	var oy: float = 0.0
	var mpm: float = 10.0
	var cx: float = 0.0
	var cz: float = 0.0

	func x(wx: float) -> float:
		return ox + (wx - cx) * mpm

	func y(wz: float) -> float:
		return oy + (wz - cz) * mpm

	func p(v: Vector2) -> Vector2:
		return Vector2(x(v.x), y(v.y))

	func r(b: Rect2) -> Rect2:
		return Rect2(x(b.position.x), y(b.position.y), b.size.x * mpm, b.size.y * mpm)


class ElevMap:
	## Elevation/section metres -> sheet millimetres: horizontal along one plan axis, vertical
	## world Y upwards (screen Y is inverted).
	var ox: float = 0.0
	var base_y: float = 0.0
	var mpm: float = 10.0
	var c: float = 0.0

	func h(w: float) -> float:
		return ox + (w - c) * mpm

	func v(world_y: float) -> float:
		return base_y - world_y * mpm

	func p(w: float, world_y: float) -> Vector2:
		return Vector2(h(w), v(world_y))


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

static func build_svg(project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Builds the sheet SVG in memory: {ok, error, svg, openings, rooms, tags}.
	var out: Dictionary = {"ok": false, "error": "", "svg": "", "openings": 0, "rooms": 0, "tags": {}}
	if project.is_empty():
		out["error"] = "There is no project to export."
		return out
	var units := str(project.get("displayUnits", "imperial"))
	var denom := float(opts.get("scale_denom", 100.0))
	if denom <= 0.0:
		denom = 100.0
	var mpm: float = 1000.0 / denom
	var date_text := str(opts.get("date", Time.get_date_string_from_system()))
	var project_name := str(opts.get("project_name", project.get("name", "Untitled project")))
	var levels: Array = project.get("levels", [])
	if levels.is_empty():
		levels = Schema.default_levels()
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var computed: Dictionary = Geometry.compute_rooms(project)
	var rooms: Array = computed.get("rooms", [])
	var sched: Dictionary = _schedule_openings(project)
	var rows: Array = sched["rows"]
	var tags: Dictionary = sched["tags"]
	var roof_info: Dictionary = _roof_info(project)

	var sh := Sheet.new()
	sh.out.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%dmm\" height=\"%dmm\" viewBox=\"0 0 %s %s\">" % [int(SHEET_W), int(SHEET_H), Sheet.n(SHEET_W), Sheet.n(SHEET_H)])
	sh.out.append("<title>%s - Housewright sheet</title>" % Sheet.esc(project_name))
	sh.rect(0.0, 0.0, SHEET_W, SHEET_H, PAPER, "none", 0.0)
	sh.rect(MARGIN, MARGIN, SHEET_W - MARGIN * 2.0, SHEET_H - MARGIN * 2.0, "none", INK, 0.45)
	sh.rect(MARGIN + 1.4, MARGIN + 1.4, SHEET_W - MARGIN * 2.0 - 2.8, SHEET_H - MARGIN * 2.0 - 2.8, "none", INK_SOFT, 0.15)

	_draw_plan(sh, project, ext, rooms, tags, units, mpm, PLAN)
	_draw_front_elevation(sh, project, ext, roof_info, mpm, ELEV_FRONT)
	_draw_side_elevation(sh, project, ext, roof_info, mpm, ELEV_SIDE)
	_draw_section(sh, project, ext, levels, roof_info, mpm, SECT)
	_draw_schedules(sh, rows, rooms, units, SCHED)
	_draw_title_block(sh, project_name, project, denom, date_text, units, TITLE)

	sh.out.append("</svg>")
	out["ok"] = true
	out["svg"] = "\n".join(sh.out)
	out["openings"] = rows.size()
	out["rooms"] = rooms.size()
	out["tags"] = tags
	return out


static func export_svg(project: Dictionary, path: String, opts: Dictionary = {}) -> Dictionary:
	## Writes a standalone SVG sheet: {ok, error, path, size, sheets, openings, rooms, tags}.
	var built: Dictionary = build_svg(project, opts)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": str(built.get("error", "The sheet could not be built.")), "path": "", "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	var p := _prepare_path(path)
	if p == "":
		return {"ok": false, "error": "No export path was given.", "path": "", "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not write %s." % p, "path": p, "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	f.store_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + str(built["svg"]) + "\n")
	f.flush()
	f.close()
	return {"ok": true, "error": "", "path": p, "size": FileAccess.get_file_as_bytes(p).size(), "sheets": 1, "openings": int(built["openings"]), "rooms": int(built["rooms"]), "tags": built["tags"]}


static func export_html(project: Dictionary, path: String, opts: Dictionary = {}) -> Dictionary:
	## Writes a print-ready HTML page (A3 landscape @page rule) that embeds the same SVG sheet.
	var built: Dictionary = build_svg(project, opts)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": str(built.get("error", "The sheet could not be built.")), "path": "", "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	var p := _prepare_path(path)
	if p == "":
		return {"ok": false, "error": "No export path was given.", "path": "", "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var title_html := Sheet.esc(str(project.get("name", "Housewright sheet")))
	var html := "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<title>%s - Housewright sheet</title>\n<style>\n@page { size: A3 landscape; margin: 0; }\nhtml, body { margin: 0; padding: 0; background: #e9e1d1; }\n.sheet { width: 100%%; max-width: 420mm; margin: 0 auto; }\n.sheet svg { display: block; width: 100%%; height: auto; }\n.note { font: 12px/1.4 Arial, sans-serif; color: #4f5a52; text-align: center; padding: 6px; }\n@media print { html, body { background: #fff; } .sheet { width: 420mm; max-width: none; margin: 0; } .note { display: none; } }\n</style>\n</head>\n<body>\n<div class=\"sheet\">\n%s\n</div>\n<div class=\"note\">Print at A3 landscape, scale 100%%, for the exact sheet scale.</div>\n</body>\n</html>\n" % [title_html, str(built["svg"])]
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not write %s." % p, "path": p, "size": 0, "sheets": 0, "openings": 0, "rooms": 0, "tags": {}}
	f.store_string(html)
	f.flush()
	f.close()
	return {"ok": true, "error": "", "path": p, "size": FileAccess.get_file_as_bytes(p).size(), "sheets": 1, "openings": int(built["openings"]), "rooms": int(built["rooms"]), "tags": built["tags"]}


static func _prepare_path(path: String) -> String:
	var p := path.strip_edges()
	if p == "":
		return ""
	if p.begins_with("res://") or p.begins_with("user://"):
		p = ProjectSettings.globalize_path(p)
	return p


# ---------------------------------------------------------------------------
# Data helpers
# ---------------------------------------------------------------------------

static func _first_floor_y(project: Dictionary) -> float:
	var levels: Array = project.get("levels", [])
	if levels.is_empty():
		return Schema.FLOOR_Y
	var lv: Dictionary = Schema.normalise_level(levels[0], Schema.default_level_id())
	return Schema.level_elevation_m(lv)


static func _roof_info(project: Dictionary) -> Dictionary:
	## First supported gable roof (ridge along X): Fitted values shared by the elevations and the
	## section. Empty when the project has no such roof.
	var roof: Dictionary = RoofBuilder.first_gable_roof(project)
	if roof.is_empty():
		return {}
	var metrics: Dictionary = RoofBuilder.roof_metrics(project, roof)
	var ext: Rect2 = metrics["ext"]
	var half: float = float(metrics["halfDepth"])
	var slope: float = float(metrics["slope"])
	var overhang: float = float(roof.get("overhang", 0.62))
	var gable_overhang: float = float(roof.get("gableOverhang", 0.46))
	var run_full: float = half + overhang
	var ridge_y: float = float(metrics["ridgeY"])
	var eave_y: float = ridge_y - slope * run_full
	var thick: float = float(roof.get("thickness", 0.16))
	var angle: float = atan(slope)
	return {
		"roof": roof,
		"ext": ext,
		"zc": float(metrics["zc"]),
		"ridge_y": ridge_y,
		"eave_y": eave_y,
		"slope": slope,
		"half": half,
		"run": run_full,
		"angle": angle,
		"thick": thick,
		"t_v": thick / maxf(0.2, cos(angle)),
		"base_y": float(metrics["baseY"]),
		"x_start": ext.position.x - gable_overhang,
		"x_end": ext.end.x + gable_overhang,
		"z_start": ext.position.y - overhang,
		"z_end": ext.end.y + overhang,
	}


static func _tag_order(tag: String) -> int:
	var prefix := tag.substr(0, 1)
	var num := int(tag.substr(1))
	return (0 if prefix == "D" else 10000) + num


static func _kind_label(kind: String) -> String:
	match kind:
		"window":
			return "Window"
		"door":
			return "Door"
		"slider":
			return "Slider"
		"opening":
			return "Opening"
	return kind.capitalize()


static func _schedule_openings(project: Dictionary) -> Dictionary:
	## Groups openings into door/window schedule types (same kind, width, height, sill and gable
	## flag share one tag) and returns {rows, tags: {opening_id: tag}}.
	var by_key: Dictionary = {}
	var tags: Dictionary = {}
	var d_count := 0
	var w_count := 0
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		var op: Dictionary = o
		var oid := str(op.get("id", ""))
		var kind := str(op.get("kind", "window"))
		var width := float(op.get("width", 1.0))
		var height := float(op.get("height", 1.0))
		var sill := float(op.get("sill", 0.0))
		var gable := bool(op.get("gable", false))
		var key := "%s|%.3f|%.3f|%.3f|%s" % [kind, width, height, sill, "gable" if gable else ""]
		var wall: Dictionary = Geometry.find_wall(project, str(op.get("wallId", "")))
		var wall_name := str(wall.get("name", wall.get("id", ""))) if not wall.is_empty() else ""
		if not by_key.has(key):
			var tag := ""
			if kind == "window":
				w_count += 1
				tag = "W%d" % w_count
			else:
				d_count += 1
				tag = "D%d" % d_count
			by_key[key] = {"tag": tag, "kind": kind, "width": width, "height": height, "sill": sill, "gable": gable, "qty": 0, "location": wall_name, "walls": [wall_name], "ids": []}
		var entry: Dictionary = by_key[key]
		entry["qty"] = int(entry["qty"]) + 1
		var walls_list: Array = entry["walls"]
		if not walls_list.has(wall_name):
			walls_list.append(wall_name)
			entry["location"] = wall_name if walls_list.size() == 1 else "Various"
		(entry["ids"] as Array).append(oid)
		tags[oid] = str(entry["tag"])
	var rows: Array = []
	for k in by_key:
		rows.append(by_key[k])
	rows.sort_custom(func(a, b): return _tag_order(str((a as Dictionary)["tag"])) < _tag_order(str((b as Dictionary)["tag"])))
	return {"rows": rows, "tags": tags}


static func _len(value_m: float, units: String) -> String:
	return Geometry.format_length(value_m, units, 2)


# ---------------------------------------------------------------------------
# Plan
# ---------------------------------------------------------------------------

static func _draw_plan(sh: Sheet, project: Dictionary, ext: Rect2, rooms: Array, tags: Dictionary, units: String, mpm: float, region: Rect2) -> void:
	var denom := int(round(1000.0 / mpm))
	sh.text(region.position.x, region.position.y + 3.2, "FLOOR PLAN", 3.8, INK, "start", "bold", "serif")
	sh.text(region.end.x, region.position.y + 3.2, "SCALE 1:%d" % denom, 2.0, INK_SOFT, "end", "bold", "sans")
	var m := PlanMap.new()
	m.ox = region.position.x + region.size.x * 0.5
	m.oy = region.position.y + region.size.y * 0.5 + 2.5
	m.mpm = mpm
	m.cx = ext.get_center().x
	m.cz = ext.get_center().y

	# 1. Room floor fills.
	for r in rooms:
		var room: Dictionary = r
		var b: Rect2 = room.get("bounds", Rect2())
		if b.size.x <= 0.01 or b.size.y <= 0.01:
			continue
		var mat := str(room.get("floorMaterial", "oak-floor"))
		var fill := "#f3ead7"
		if mat.begins_with("bath") or mat.contains("tile"):
			fill = "#e3ebe1"
		elif mat.contains("plaster"):
			fill = "#efede7"
		var sr := m.r(b)
		sh.rect(sr.position.x, sr.position.y, sr.size.x, sr.size.y, fill, "none", 0.0)

	# 2. Decks.
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		var deck: Dictionary = d
		var poly_pts: Array = []
		for p in deck.get("polygon", []):
			if p is Array and (p as Array).size() >= 2:
				poly_pts.append(m.p(Vector2(float(p[0]), float(p[1]))))
		sh.poly(poly_pts, "#ece1c8", "#8f8168", 0.22, true)

	# 3. Furniture footprints.
	for f in project.get("furniture", []):
		if not (f is Dictionary):
			continue
		var item: Dictionary = f
		var fp: PackedVector2Array = Geometry.furniture_footprint(item)
		if fp.size() < 3:
			continue
		var pts: Array = []
		for p in fp:
			pts.append(m.p(p))
		var is_rug := str(item.get("type", "")) == "rug"
		if is_rug:
			sh.poly(pts, "#e6d8bd", "#b8a88b", 0.15, true)
		else:
			sh.poly(pts, "#faf6ee", "#8e958b", 0.18, true)

	# 4. MEP runs and nodes (if any).
	for run in project.get("mepRuns", []):
		if not (run is Dictionary):
			continue
		var rd: Dictionary = run
		var col := _mep_color(str(rd.get("system", "electrical")))
		var pts2: Array = []
		for p in rd.get("points", []):
			if p is Array and (p as Array).size() >= 2:
				pts2.append(m.p(Vector2(float(p[0]), float(p[1]))))
		sh.poly(pts2, "none", col, 0.4, false)
	for n in project.get("mepNodes", []):
		if not (n is Dictionary):
			continue
		var nd: Dictionary = n
		var np: Array = nd.get("position", [])
		if np.size() < 2:
			continue
		var c: Vector2 = m.p(Vector2(float(np[0]), float(np[1])))
		sh.circle(c.x, c.y, 0.9, PAPER, _mep_color(str(nd.get("system", "electrical"))), 0.3)

	# 5. Walls (filled plan footprint).
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		var wr: Rect2 = m.r(Geometry.wall_rect(w as Dictionary))
		sh.rect(wr.position.x, wr.position.y, wr.size.x, wr.size.y, INK, "none", 0.0)

	# 6. Openings: cut the wall and draw the symbol.
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		var op: Dictionary = o
		var wall: Dictionary = Geometry.find_wall(project, str(op.get("wallId", "")))
		if wall.is_empty():
			continue
		var span: Array = Geometry.opening_world_span(project, op)
		var pa: Vector2 = span[0]
		var pb: Vector2 = span[1]
		var dir := (pb - pa).normalized()
		if dir == Vector2.ZERO:
			continue
		var nrm := Vector2(dir.y, -dir.x)
		var th_mm := float(wall.get("thickness", 0.12)) * mpm
		var sa: Vector2 = m.p(pa)
		var sb: Vector2 = m.p(pb)
		var kind := str(op.get("kind", "window"))
		var width_mm := float(op.get("width", 1.0)) * mpm
		var cut: Array = [sa + nrm * (th_mm * 0.5 + 0.25), sb + nrm * (th_mm * 0.5 + 0.25), sb - nrm * (th_mm * 0.5 + 0.25), sa - nrm * (th_mm * 0.5 + 0.25)]
		sh.poly(cut, PAPER, "none", 0.0, true)
		if kind == "door" or kind == "opening":
			sh.line(sa.x - nrm.x * th_mm * 0.5, sa.y - nrm.y * th_mm * 0.5, sa.x + nrm.x * th_mm * 0.5, sa.y + nrm.y * th_mm * 0.5, INK, 0.35)
			sh.line(sb.x - nrm.x * th_mm * 0.5, sb.y - nrm.y * th_mm * 0.5, sb.x + nrm.x * th_mm * 0.5, sb.y + nrm.y * th_mm * 0.5, INK, 0.35)
			if kind == "door":
				var offset := float(op.get("offset", 0.0))
				var hinge_a := str(op.get("hinge", "start")) != "end"
				var hinge_w: Vector2 = Geometry.wall_a(wall) + dir * (offset + (-float(op.get("width", 0.9)) * 0.5 if hinge_a else float(op.get("width", 0.9)) * 0.5))
				var closed_dir := dir if hinge_a else -dir
				var swing_w := str(op.get("swing", "north"))
				var swing_vec := nrm if swing_w != "south" and swing_w != "back" else -nrm
				var hs: Vector2 = m.p(hinge_w)
				var os: Vector2 = hs + Vector2(swing_vec.x, swing_vec.y) * width_mm
				var cs: Vector2 = hs + Vector2(closed_dir.x, closed_dir.y) * width_mm
				sh.line(hs.x, hs.y, os.x, os.y, INK, 0.45)
				sh.circle(hs.x, hs.y, 0.55, INK, INK, 0.1)
				var cross := closed_dir.x * swing_vec.y - closed_dir.y * swing_vec.x
				if absf(cross) > 0.0001:
					var sweep := 1 if cross > 0.0 else 0
					sh.path("M %s %s A %s %s 0 0 %d %s %s" % [Sheet.n(cs.x), Sheet.n(cs.y), Sheet.n(width_mm), Sheet.n(width_mm), sweep, Sheet.n(os.x), Sheet.n(os.y)], "none", INK, 0.22)
		elif kind == "slider":
			var gh := minf(float(wall.get("thickness", 0.12)) * 0.24, 0.045) * mpm
			sh.line(sa.x + nrm.x * gh, sa.y + nrm.y * gh, sb.x + nrm.x * gh, sb.y + nrm.y * gh, INK, 0.3)
			sh.line(sa.x - nrm.x * gh, sa.y - nrm.y * gh, sb.x - nrm.x * gh, sb.y - nrm.y * gh, INK, 0.3)
			var panels := 3 if float(op.get("width", 1.0)) < 4.2 else 4
			for i in range(1, panels):
				var q: Vector2 = sa.lerp(sb, float(i) / float(panels))
				sh.line(q.x - nrm.x * gh * 0.72, q.y - nrm.y * gh * 0.72, q.x + nrm.x * gh * 0.72, q.y + nrm.y * gh * 0.72, INK, 0.2)
		else:
			var gh2 := minf(float(wall.get("thickness", 0.12)) * 0.24, 0.045) * mpm
			sh.line(sa.x + nrm.x * gh2, sa.y + nrm.y * gh2, sb.x + nrm.x * gh2, sb.y + nrm.y * gh2, INK, 0.35)
			sh.line(sa.x - nrm.x * gh2, sa.y - nrm.y * gh2, sb.x - nrm.x * gh2, sb.y - nrm.y * gh2, INK, 0.35)
			var lites := maxi(1, int(round(float(op.get("width", 1.0)) / 0.95)))
			if bool(op.get("gable", false)):
				lites = 4
			for i in range(1, lites):
				var q2: Vector2 = sa.lerp(sb, float(i) / float(lites))
				sh.line(q2.x - nrm.x * th_mm * 0.28, q2.y - nrm.y * th_mm * 0.28, q2.x + nrm.x * th_mm * 0.28, q2.y + nrm.y * th_mm * 0.28, INK, 0.2)
		# Opening tag.
		var tag := str(tags.get(str(op.get("id", "")), ""))
		if tag != "":
			var tp: Vector2 = (sa + sb) * 0.5 + nrm * (th_mm * 0.5 + 2.6)
			sh.text(tp.x, tp.y + 0.8, tag, 1.9, AMBER, "middle", "bold", "sans")

	# 7. Stairs.
	for s in project.get("stairs", []):
		if not (s is Dictionary):
			continue
		var st: Dictionary = s
		var pos_raw: Array = st.get("position", [0.0, 0.0])
		var pos := Vector2(float(pos_raw[0]), float(pos_raw[1]))
		var rot := float(st.get("rotation", 0.0))
		var sdir := Vector2(cos(rot), -sin(rot))
		var perp := Vector2(-sdir.y, sdir.x) * (float(st.get("width", 0.95)) * 0.5)
		var run := float(st.get("run", 3.6))
		var stair_poly: Array = [m.p(pos - perp), m.p(pos + sdir * run - perp), m.p(pos + sdir * run + perp), m.p(pos + perp)]
		sh.poly(stair_poly, "#efe2c8", "#6b5433", 0.3, true)
		var treads := int(st.get("treads", 0))
		if treads < 1:
			treads = maxi(1, int(round(run / 0.28)))
		for i in range(1, treads):
			var a_pt: Vector2 = m.p(pos + sdir * (run * float(i) / float(treads)) - perp)
			var b_pt: Vector2 = m.p(pos + sdir * (run * float(i) / float(treads)) + perp)
			sh.line(a_pt.x, a_pt.y, b_pt.x, b_pt.y, "#6b5433", 0.18)
		var arrow_a: Vector2 = m.p(pos)
		var arrow_b: Vector2 = m.p(pos + sdir * run)
		sh.line(arrow_a.x, arrow_a.y, arrow_b.x, arrow_b.y, "#6b5433", 0.3)

	# 8. Room labels (name + area).
	for r in rooms:
		var room2: Dictionary = r
		var b2: Rect2 = room2.get("bounds", Rect2())
		if b2.size.x <= 0.01 or b2.size.y <= 0.01:
			continue
		var c2: Vector2 = m.p(b2.get_center())
		sh.text(c2.x, c2.y - 0.4, str(room2.get("name", "")), 3.0, INK, "middle", "normal", "serif")
		sh.text(c2.x, c2.y + 2.6, Geometry.format_area(float(room2.get("areaM2", 0.0)), units, true), 2.0, INK_SOFT, "middle", "normal", "sans")

	# 9. Overall dimension strings: south (width) and west (depth).
	var dim_off := 0.85
	var ydim := m.y(ext.end.y + dim_off)
	var yext := m.y(ext.end.y) + 1.0
	var x1 := m.x(ext.position.x)
	var x2 := m.x(ext.end.x)
	sh.line(x1, yext, x1, ydim + 1.6, INK_SOFT, 0.18)
	sh.line(x2, yext, x2, ydim + 1.6, INK_SOFT, 0.18)
	sh.line(x1 - 1.5, ydim, x2 + 1.5, ydim, INK_SOFT, 0.2)
	for tx in [x1, x2]:
		sh.line(tx - 1.0, ydim + 1.0, tx + 1.0, ydim - 1.0, INK, 0.4)
	sh.text((x1 + x2) * 0.5, ydim - 1.1, _len(ext.size.x, units), 2.3, INK, "middle", "bold", "sans")
	var xdim := m.x(ext.position.x - dim_off)
	var xext := m.x(ext.position.x) - 1.0
	var y1 := m.y(ext.position.y)
	var y2 := m.y(ext.end.y)
	sh.line(xext, y1, xdim - 1.6, y1, INK_SOFT, 0.18)
	sh.line(xext, y2, xdim - 1.6, y2, INK_SOFT, 0.18)
	sh.line(xdim, y1 - 1.5, xdim, y2 + 1.5, INK_SOFT, 0.2)
	for ty in [y1, y2]:
		sh.line(xdim - 1.0, ty + 1.0, xdim + 1.0, ty - 1.0, INK, 0.4)
	sh.text(xdim - 1.2, (y1 + y2) * 0.5, _len(ext.size.y, units), 2.3, INK, "middle", "bold", "sans", -90.0)

	# 10. Graphic scale bar (metres) and north arrow.
	var sbx := region.position.x + 4.0
	var sby := region.end.y - 7.5
	var seg := 1.0 * mpm
	sh.text(sbx, sby - 2.2, "SCALE BAR", 1.8, INK_SOFT, "start", "bold", "sans")
	for i in 6:
		var fill2 := INK if i % 2 == 0 else PAPER
		sh.rect(sbx + float(i) * seg, sby, seg, 1.7, fill2, INK, 0.18)
		sh.text(sbx + float(i) * seg, sby + 4.4, ("%d m" % i) if i == 5 else str(i), 1.9, INK_SOFT, "middle", "normal", "sans")
	sh.rect(sbx, sby, seg * 5.0, 1.7, "none", INK, 0.18)
	var nx := region.end.x - 9.0
	var ny := region.position.y + 21.0
	sh.circle(nx, ny, 5.6, PAPER, INK_SOFT, 0.25)
	sh.poly([Vector2(nx, ny - 4.6), Vector2(nx + 2.0, ny + 2.6), Vector2(nx, ny + 1.0), Vector2(nx - 2.0, ny + 2.6)], INK, INK, 0.15, true)
	sh.text(nx, ny - 6.4, "N", 2.6, INK, "middle", "bold", "sans")


static func _mep_color(system: String) -> String:
	match system:
		"plumbing":
			return "#2f6a94"
		"hvac":
			return "#3f7a55"
	return "#c07a25"


# ---------------------------------------------------------------------------
# Elevations and section
# ---------------------------------------------------------------------------

static func _wall_named(project: Dictionary, kind: String, horizontal: bool, on_edge: String, ext: Rect2) -> Dictionary:
	## Finds the exterior wall on the requested edge ("south", "east", ...) so its height and
	## openings can be projected on an elevation.
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		var wd: Dictionary = w
		if str(wd.get("kind", "exterior")) != "exterior":
			continue
		var r: Rect2 = Geometry.wall_rect(wd)
		if horizontal and not Geometry.is_horizontal(wd):
			continue
		if not horizontal and not Geometry.is_vertical(wd):
			continue
		if on_edge == "south" and absf(r.get_center().y - ext.end.y) < 0.08:
			return wd
		if on_edge == "east" and absf(r.get_center().x - ext.end.x) < 0.08:
			return wd
		if on_edge == "west" and absf(r.get_center().x - ext.position.x) < 0.08:
			return wd
		if on_edge == "north" and absf(r.get_center().y - ext.position.y) < 0.08:
			return wd
	return {}


static func _ground(sh: Sheet, region: Rect2, x0: float, x1: float, y: float) -> void:
	sh.line(x0, y, x1, y, INK, 0.5)
	var x := x0 + 2.0
	while x < x1 - 1.0:
		sh.line(x, y, x - 1.6, y + 1.6, INK_SOFT, 0.18)
		x += 3.2


static func _draw_front_elevation(sh: Sheet, project: Dictionary, ext: Rect2, info: Dictionary, mpm: float, region: Rect2) -> void:
	sh.text(region.position.x, region.position.y + 3.0, "SOUTH ELEVATION", 3.0, INK, "start", "bold", "serif")
	sh.text(region.end.x, region.position.y + 3.0, "1:%d" % int(round(1000.0 / mpm)), 2.0, INK_SOFT, "end", "normal", "sans")
	var fy: float = _first_floor_y(project)
	var em := ElevMap.new()
	em.ox = region.position.x + region.size.x * 0.5
	em.base_y = region.end.y - 8.0
	em.mpm = mpm
	em.c = ext.get_center().x
	var wall: Dictionary = _wall_named(project, "exterior", true, "south", ext)
	var wall_h: float = float(wall.get("height", 3.0))
	var wall_top: float = fy + wall_h
	if not info.is_empty():
		wall_top = minf(wall_top, maxf(fy + 2.0, float(info["eave_y"])))
	var x0: float = float(info["x_start"]) if not info.is_empty() else ext.position.x
	var x1: float = float(info["x_end"]) if not info.is_empty() else ext.end.x

	_ground(sh, region, em.h(x0) - 2.0, em.h(x1) + 2.0, em.v(0.0))
	# Slab from ground to finished floor.
	sh.rect(em.h(ext.position.x), em.v(fy), em.h(ext.end.x) - em.h(ext.position.x), em.v(0.0) - em.v(fy), CONCRETE, INK_SOFT, 0.25)
	# Deck in front of the south wall (drawn over the slab so the deck band stays visible).
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		var deck: Dictionary = d
		var poly: Array = deck.get("polygon", [])
		if poly.is_empty():
			continue
		var zmin := INF
		var zmax := -INF
		var xmin := INF
		var xmax := -INF
		for p in poly:
			if p is Array and (p as Array).size() >= 2:
				zmin = minf(zmin, float(p[1]))
				zmax = maxf(zmax, float(p[1]))
				xmin = minf(xmin, float(p[0]))
				xmax = maxf(xmax, float(p[0]))
		if zmin == INF:
			continue
		if zmin <= ext.end.y - 0.05:
			continue
		var deck_top := float(deck.get("elevation", Schema.DECK_Y))
		sh.rect(em.h(xmin), em.v(deck_top), em.h(xmax) - em.h(xmin), em.v(0.0) - em.v(deck_top), "#e3d3b4", INK_SOFT, 0.3)
	# Wall.
	sh.rect(em.h(ext.position.x), em.v(wall_top), em.h(ext.end.x) - em.h(ext.position.x), em.v(fy) - em.v(wall_top), CEDAR, INK, 0.35)
	# Openings on the south wall.
	if not wall.is_empty():
		var wid := str(wall.get("id", ""))
		for o in project.get("openings", []):
			if not (o is Dictionary):
				continue
			var op: Dictionary = o
			if str(op.get("wallId", "")) != wid or bool(op.get("gable", false)):
				continue
			var c: Vector2 = Geometry.opening_center(project, op)
			var half_w := float(op.get("width", 1.0)) * 0.5
			var y0: float = fy + float(op.get("sill", 0.0))
			var y1: float = minf(wall_top, y0 + float(op.get("height", 1.0)))
			if y1 <= y0 + 0.05:
				continue
			var kind := str(op.get("kind", "window"))
			var sx0 := em.h(c.x - half_w)
			var sx1 := em.h(c.x + half_w)
			if kind == "door":
				sh.rect(sx0, em.v(y1), sx1 - sx0, em.v(y0) - em.v(y1), "#3d4b45", INK, 0.3)
			else:
				sh.rect(sx0, em.v(y1), sx1 - sx0, em.v(y0) - em.v(y1), GLASS, INK, 0.3)
				var lites := maxi(1, int(round(float(op.get("width", 1.0)) / 0.95)))
				if kind == "slider":
					lites = 3 if float(op.get("width", 1.0)) < 4.2 else 4
				for i in range(1, lites):
					var mx := lerpf(sx0, sx1, float(i) / float(lites))
					sh.line(mx, em.v(y1), mx, em.v(y0), INK, 0.2)
	# Gable roof: from the south you see the south slope face between the eave and the ridge.
	if not info.is_empty():
		var eave_y: float = float(info["eave_y"])
		var ridge_y: float = float(info["ridge_y"])
		sh.rect(em.h(x0), em.v(ridge_y), em.h(x1) - em.h(x0), em.v(eave_y) - em.v(ridge_y), ROOF, INK, 0.3)
		var rx := x0 + 0.23
		while rx < x1 - 0.1:
			sh.line(em.h(rx), em.v(ridge_y) + 0.5, em.h(rx), em.v(eave_y) - 0.5, "#5a655e", 0.14)
			rx += 0.46
		sh.line(em.h(x0), em.v(ridge_y), em.h(x1), em.v(ridge_y), "#161c19", 0.55)
		sh.rect(em.h(x0), em.v(eave_y), em.h(x1) - em.h(x0), 2.0, "#1d2421", "none", 0.0)
	else:
		sh.line(em.h(ext.position.x), em.v(wall_top), em.h(ext.end.x), em.v(wall_top), INK, 0.45)
	sh.text(em.h(ext.position.x) - 1.5, em.v(0.0) - 0.8, "0.00", 1.8, INK_SOFT, "end", "normal", "sans")


static func _draw_side_elevation(sh: Sheet, project: Dictionary, ext: Rect2, info: Dictionary, mpm: float, region: Rect2) -> void:
	sh.text(region.position.x, region.position.y + 3.0, "EAST ELEVATION", 3.0, INK, "start", "bold", "serif")
	sh.text(region.end.x, region.position.y + 3.0, "1:%d" % int(round(1000.0 / mpm)), 2.0, INK_SOFT, "end", "normal", "sans")
	var fy: float = _first_floor_y(project)
	var em := ElevMap.new()
	em.ox = region.position.x + region.size.x * 0.5
	em.base_y = region.end.y - 7.0
	em.mpm = mpm
	em.c = ext.get_center().y
	var wall: Dictionary = _wall_named(project, "exterior", false, "east", ext)
	var wall_h: float = float(wall.get("height", 3.0))
	var wall_top: float = fy + wall_h
	var zmin: float = ext.position.y
	var zmax: float = ext.end.y
	var ridge_y: float = wall_top
	var zc_roof: float = ext.get_center().y
	if not info.is_empty():
		ridge_y = float(info["ridge_y"])
		zc_roof = float(info["zc"])
		zmin = float(info["z_start"])
		zmax = float(info["z_end"])
		wall_top = minf(wall_top, maxf(fy + 2.0, float(info["base_y"])))
	_ground(sh, region, em.h(zmin) - 2.0, em.h(zmax) + 2.0, em.v(0.0))
	# Slab.
	sh.rect(em.h(ext.position.y), em.v(fy), em.h(ext.end.y) - em.h(ext.position.y), em.v(0.0) - em.v(fy), CONCRETE, INK_SOFT, 0.25)
	# East wall rectangle and gable triangle up to the ridge.
	sh.rect(em.h(ext.position.y), em.v(wall_top), em.h(ext.end.y) - em.h(ext.position.y), em.v(fy) - em.v(wall_top), CEDAR, INK, 0.35)
	sh.poly([Vector2(em.h(ext.position.y), em.v(wall_top)), Vector2(em.h(ext.end.y), em.v(wall_top)), Vector2(em.h(zc_roof), em.v(ridge_y))], CEDAR, INK, 0.35, true)
	# Openings on the east wall, including the gable glazing.
	if not wall.is_empty():
		var wid := str(wall.get("id", ""))
		for o in project.get("openings", []):
			if not (o is Dictionary):
				continue
			var op: Dictionary = o
			if str(op.get("wallId", "")) != wid:
				continue
			var c: Vector2 = Geometry.opening_center(project, op)
			var half_w := float(op.get("width", 1.0)) * 0.5
			if bool(op.get("gable", false)):
				var top_y := fy + 3.0
				var slope: float = float(info.get("slope", 0.0))
				var g0: float = maxf(ext.position.y + 0.2, c.y - half_w * 0.9)
				var g1: float = minf(ext.end.y - 0.2, c.y + half_w * 0.9)
				if g1 <= g0 + 0.2:
					continue
				var gtop := func(z: float) -> float:
					return ridge_y - slope * absf(z - zc_roof) - 0.15
				if slope > 0.001 and zc_roof > g0 and zc_roof < g1:
					var gp: Array = [Vector2(em.h(g0), em.v(top_y)), Vector2(em.h(g1), em.v(top_y)), Vector2(em.h(g1), em.v(float(gtop.call(g1)))), Vector2(em.h(zc_roof), em.v(float(gtop.call(zc_roof)) + 0.08)), Vector2(em.h(g0), em.v(float(gtop.call(g0))))]
					sh.poly(gp, GLASS, INK, 0.3, true)
				else:
					var top_g: float = float(gtop.call(c.y)) if slope > 0.001 else top_y + 1.0
					sh.rect(em.h(g0), em.v(maxf(top_y + 0.3, top_g)), em.h(g1) - em.h(g0), em.v(top_y) - em.v(maxf(top_y + 0.3, top_g)), GLASS, INK, 0.3)
				continue
			var y0: float = fy + float(op.get("sill", 0.0))
			var y1: float = y0 + float(op.get("height", 1.0))
			if y0 >= wall_top:
				continue
			y1 = minf(y1, wall_top + (ridge_y - wall_top) * 0.0)
			if y1 <= y0 + 0.05:
				continue
			var sx0 := em.h(c.y - half_w)
			var sx1 := em.h(c.y + half_w)
			if str(op.get("kind", "window")) == "door":
				sh.rect(sx0, em.v(y1), sx1 - sx0, em.v(y0) - em.v(y1), "#3d4b45", INK, 0.3)
			else:
				sh.rect(sx0, em.v(y1), sx1 - sx0, em.v(y0) - em.v(y1), GLASS, INK, 0.3)
				var lites := maxi(1, int(round(float(op.get("width", 1.0)) / 0.95)))
				for i in range(1, lites):
					var mx := lerpf(sx0, sx1, float(i) / float(lites))
					sh.line(mx, em.v(y1), mx, em.v(y0), INK, 0.2)
	# Roof profile: rake edges seen from the east.
	if not info.is_empty():
		var eave_y: float = float(info["eave_y"])
		var tv: float = float(info["t_v"])
		var zp0: float = float(info["z_start"])
		var zp1: float = float(info["z_end"])
		var band: Array = [
			Vector2(em.h(zp0), em.v(eave_y)),
			Vector2(em.h(zc_roof), em.v(ridge_y)),
			Vector2(em.h(zp1), em.v(eave_y)),
			Vector2(em.h(zp1), em.v(eave_y - tv)),
			Vector2(em.h(zc_roof), em.v(ridge_y - tv)),
			Vector2(em.h(zp0), em.v(eave_y - tv)),
		]
		sh.poly(band, ROOF, INK, 0.3, true)
		sh.line(em.h(zp0), em.v(eave_y), em.h(zp0), em.v(eave_y) - 2.0, "#1d2421", 0.8)
		sh.line(em.h(zp1), em.v(eave_y), em.h(zp1), em.v(eave_y) - 2.0, "#1d2421", 0.8)


static func _draw_section(sh: Sheet, project: Dictionary, ext: Rect2, levels: Array, info: Dictionary, mpm: float, region: Rect2) -> void:
	## Longitudinal building section A-A: cut at the roof centre line (z = zc) looking north.
	var zc: float = float(info["zc"]) if not info.is_empty() else ext.get_center().y
	sh.text(region.position.x, region.position.y + 3.0, "BUILDING SECTION A-A", 3.0, INK, "start", "bold", "serif")
	sh.text(region.end.x, region.position.y + 3.0, "1:%d" % int(round(1000.0 / mpm)), 2.0, INK_SOFT, "end", "normal", "sans")
	sh.text(region.position.x, region.position.y + 6.3, "Cut at z = %.2f m · looking north" % zc, 1.9, INK_SOFT, "start", "normal", "sans")
	var em := ElevMap.new()
	em.ox = region.position.x + region.size.x * 0.5
	em.base_y = region.end.y - 11.0
	em.mpm = mpm
	em.c = ext.get_center().x
	var x0: float = float(info["x_start"]) if not info.is_empty() else ext.position.x
	var x1: float = float(info["x_end"]) if not info.is_empty() else ext.end.x
	_ground(sh, region, em.h(x0) - 3.0, em.h(x1) + 3.0, em.v(0.0))
	# Ground fill below the line.
	sh.rect(em.h(x0) - 3.0, em.v(0.0), em.h(x1) - em.h(x0) + 6.0, 2.2, "#e7e1d4", "none", 0.0)
	var max_top := 0.0
	for lv in levels:
		if not (lv is Dictionary):
			continue
		var level: Dictionary = lv
		var lid := str(level.get("id", ""))
		var fy: float = Schema.level_elevation_m(level)
		var th: float = maxf(0.05, Schema.level_floor_thickness_m(level))
		# Floor slab at this level.
		sh.rect(em.h(ext.position.x - 0.14), em.v(fy), em.h(ext.end.x + 0.14) - em.h(ext.position.x - 0.14), th * mpm, CONCRETE, INK_SOFT, 0.25)
		# Cut walls that cross the section plane.
		for w in project.get("walls", []):
			if not (w is Dictionary):
				continue
			var wd: Dictionary = w
			if Schema.entity_level_id(project, "walls", wd) != lid:
				continue
			var wr: Rect2 = Geometry.wall_rect(wd)
			if zc < wr.position.y - 0.02 or zc > wr.end.y + 0.02:
				continue
			var top: float = fy + float(wd.get("height", 3.0))
			max_top = maxf(max_top, top)
			sh.rect(em.h(wr.position.x), em.v(top), em.h(wr.end.x) - em.h(wr.position.x), em.v(fy) - em.v(top), INK, INK, 0.2)
		sh.text(em.h(ext.position.x - 0.3), em.v(fy) - 1.0, "+%.2f" % fy, 1.8, INK_SOFT, "end", "normal", "sans")
	# Roof band at the cut plane.
	if not info.is_empty():
		var slope: float = float(info["slope"])
		var ridge_y: float = float(info["ridge_y"])
		var tv: float = float(info["t_v"])
		var h_cut: float = ridge_y - slope * absf(zc - float(info["zc"]))
		sh.rect(em.h(x0), em.v(h_cut + tv * 0.6), em.h(x1) - em.h(x0), maxf(1.2, tv * mpm * 0.9), ROOF, INK, 0.25)
		sh.line(em.h(ext.position.x), em.v(h_cut - 0.24), em.h(ext.end.x), em.v(h_cut - 0.24), INK_SOFT, 0.2, "1.2 0.8")
	else:
		sh.line(em.h(ext.position.x), em.v(max_top), em.h(ext.end.x), em.v(max_top), INK, 0.45)
	sh.text(em.h(ext.position.x) - 1.0, em.v(0.0) - 0.8, "0.00", 1.8, INK_SOFT, "end", "normal", "sans")
	sh.text(em.h(x1) + 2.0, em.v(0.0) - 0.8, "GROUND", 1.8, INK_SOFT, "start", "bold", "sans")


# ---------------------------------------------------------------------------
# Schedules and title block
# ---------------------------------------------------------------------------

static func _table(sh: Sheet, x: float, y: float, width: float, title: String, cols: Array, rows: Array, row_h: float) -> float:
	sh.text(x, y + 2.5, title, 2.5, INK, "start", "bold", "sans")
	var top := y + 3.5
	var header_h := 3.2
	var total_h := header_h + float(rows.size()) * row_h
	sh.rect(x, top, width, total_h, "none", INK_SOFT, 0.25)
	sh.line(x, top + header_h, x + width, top + header_h, INK_SOFT, 0.2)
	var cx := x
	for ci in cols.size():
		var col: Dictionary = cols[ci]
		var cw := float(col["w"])
		var align := str(col.get("align", "start"))
		var tx := cx + 1.0
		if align == "end":
			tx = cx + cw - 1.0
		sh.text(tx, top + 2.25, str(col["label"]), 1.75, INK_SOFT, align, "bold", "sans")
		cx += cw
		if ci < cols.size() - 1:
			sh.line(cx, top, cx, top + total_h, INK_SOFT, 0.12)
	for ri in rows.size():
		var row: Array = rows[ri]
		var ry := top + header_h + float(ri) * row_h
		if ri > 0:
			sh.line(x, ry, x + width, ry, "#c9c4b8", 0.12)
		var cx2 := x
		for ci2 in cols.size():
			var col2: Dictionary = cols[ci2]
			var cw2 := float(col2["w"])
			var align2 := str(col2.get("align", "start"))
			var tx2 := cx2 + 1.0
			if align2 == "end":
				tx2 = cx2 + cw2 - 1.0
			var val := str(row[ci2]) if ci2 < row.size() else ""
			sh.text(tx2, ry + row_h - 0.95, val, 1.9, INK, align2, "normal", "sans")
			cx2 += cw2
	return top + total_h


static func _draw_schedules(sh: Sheet, rows: Array, rooms: Array, units: String, region: Rect2) -> void:
	var x := region.position.x
	var y := region.position.y
	var w := region.size.x
	# Door and window schedule.
	var dw_cols: Array = [
		{"label": "TAG", "w": 9.0, "align": "start"},
		{"label": "TYPE", "w": 16.0, "align": "start"},
		{"label": "W", "w": 15.0, "align": "end"},
		{"label": "H", "w": 15.0, "align": "end"},
		{"label": "SILL", "w": 15.0, "align": "end"},
		{"label": "QTY", "w": 8.0, "align": "end"},
		{"label": "LOCATION", "w": w - 78.0, "align": "start"},
	]
	var dw_rows: Array = []
	for r in rows:
		var e: Dictionary = r
		var typ := _kind_label(str(e.get("kind", "window")))
		if bool(e.get("gable", false)):
			typ += " (gable)"
		dw_rows.append([str(e["tag"]), typ, _len(float(e["width"]), units), _len(float(e["height"]), units), _len(float(e["sill"]), units), str(int(e["qty"])), str(e["location"])])
	var dw_row_h := 3.2
	if dw_rows.size() > 14:
		dw_row_h = clampf((50.0 - 6.8) / float(dw_rows.size()), 1.8, 3.2)
	var bottom := _table(sh, x, y, w, "DOOR & WINDOW SCHEDULE", dw_cols, dw_rows, dw_row_h)
	# Room schedule.
	var room_cols: Array = [
		{"label": "ROOM", "w": w - 82.0, "align": "start"},
		{"label": "FINISH", "w": 32.0, "align": "start"},
		{"label": "AREA m2", "w": 24.0, "align": "end"},
		{"label": "AREA sq ft", "w": 26.0, "align": "end"},
	]
	var room_rows: Array = []
	var total_m2 := 0.0
	for r in rooms:
		var room: Dictionary = r
		var fin := str(room.get("floorMaterial", "")).replace("-", " ")
		var a2 := float(room.get("areaM2", 0.0))
		total_m2 += a2
		room_rows.append([str(room.get("name", "")), fin, "%.1f" % a2, "%d" % int(round(a2 * 10.7639))])
	room_rows.append(["TOTAL", "", "%.1f" % total_m2, "%d" % int(round(total_m2 * 10.7639))])
	var room_row_h := clampf((region.end.y - bottom - 9.0) / float(maxi(1, room_rows.size())), 2.0, 3.4)
	_table(sh, x, bottom + 5.0, w, "ROOM SCHEDULE", room_cols, room_rows, room_row_h)


static func _draw_title_block(sh: Sheet, project_name: String, project: Dictionary, denom: float, date_text: String, units: String, r: Rect2) -> void:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	sh.rect(x, y, w, h, "#f5efe2", INK, 0.4)
	sh.line(x, y + 17.5, x + w, y + 17.5, INK_SOFT, 0.2)
	sh.line(x, y + 30.5, x + w, y + 30.5, INK_SOFT, 0.2)
	sh.line(x, y + 36.0, x + w, y + 36.0, INK_SOFT, 0.2)
	# Row 1: project identity.
	sh.text(x + 4.0, y + 7.6, project_name, 6.2, INK, "start", "normal", "serif")
	var sub := str(project.get("subtitle", ""))
	if sub == "":
		sub = "Housewright design study"
	sh.text(x + 4.0, y + 13.6, "%s · single-family cabin study" % sub, 2.2, INK_SOFT, "start", "normal", "sans")
	sh.text(x + w - 4.0, y + 7.0, "HOUSEWRIGHT", 2.2, AMBER, "end", "bold", "sans")
	sh.text(x + w - 4.0, y + 11.4, "Design exploration sheet", 2.0, INK_SOFT, "end", "normal", "sans")
	# Row 2: sheet title and drawing number.
	sh.text(x + 4.0, y + 21.2, "SHEET", 1.7, INK_SOFT, "start", "bold", "sans")
	sh.text(x + 4.0, y + 27.0, "Floor Plan, Elevations & Schedules", 3.6, INK, "start", "bold", "serif")
	sh.text(x + w - 4.0, y + 21.2, "DRAWING", 1.7, INK_SOFT, "end", "bold", "sans")
	sh.text(x + w - 4.0, y + 28.4, "A-101", 6.4, INK, "end", "bold", "serif")
	# Row 3: scale, date, units.
	sh.text(x + 4.0, y + 34.4, "SCALE 1:%d @ A3" % int(round(denom)), 2.1, INK, "start", "bold", "sans")
	sh.text(x + w * 0.5, y + 34.4, "DATE %s" % date_text, 2.1, INK, "middle", "normal", "sans")
	var unit_label := "FEET-INCHES" if units == "imperial" else "METRES"
	sh.text(x + w - 4.0, y + 34.4, "UNITS %s" % unit_label, 2.1, INK, "end", "normal", "sans")
	# Row 4: disclaimer.
	sh.text(x + 4.0, y + 40.3, "NOT FOR CONSTRUCTION - DESIGN STUDY FOR EDUCATION ONLY", 2.0, TERRACOTTA, "start", "bold", "sans")

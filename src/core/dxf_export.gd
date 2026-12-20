extends RefCounted
class_name HWDxfExport
## Pure-GDScript ASCII DXF exporter (R12 / AC1009 format).
##
## Writes a plan drawing with clean CAD layers so it opens in LibreCAD, QCAD or AutoCAD:
##   A-WALL  walls (plan footprint, every level)          A-DOOR  doors, swings, cased openings
##   A-WIND  windows                                      A-GLAZ  sliding glass doors
##   A-FURN  furniture footprints                         A-STAIR stairs, treads, travel line
##   S-FRAME illustrative framing members (see below)    S-FOUND slab, strip footings, deck piers
##   A-DIMS  overall and room dimension strings           A-ANNO  room names/areas, opening tags, level tags
##   M-E-LEC / M-E-PLB / M-E-HVAC   MEP nodes and runs
##
## Coordinates are metres. Plan +X is DXF +X and plan +Z (south) is DXF -Y, so north points up
## like the plan board. Walls, openings, furniture, stairs, MEP, dimensions and labels come from
## the project data through the shared schema/geometry helpers.
##
## S-FRAME is DERIVED, not read from the 3D builder: the structure builder's `members` list has
## no plan positions, so this exporter repeats the deterministic layout rules of
## src/scene/builders/framing_builder.gd (0.6 m stud/joist module, 0.62 m rafter spacing, header
## and sill extents) and src/scene/builders/roof_builder.gd (roof metrics) in plan projection.
## S-FOUND repeats the v1 rules of src/scene/builders/foundation_builder.gd (slab + 0.14 m,
## 0.42 m strip footings, 0.32 m deck piers at the 3 x 2 grid). Keep those two files in sync if
## the 3D framing or foundation rules change.
##
## API:
##   export_dxf(project, path, opts = {}) -> {ok, error, path, entities, layers, size, counts}
##   export(project, path, opts = {})     -> alias of export_dxf
##   build_dxf(project, opts = {})        -> {ok, error, text, entities, layers, counts} (no file I/O)
## opts: include_framing (bool, default true), include_foundation (bool, default true).

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")
const FoundationBuilder = preload("res://src/scene/builders/foundation_builder.gd")

const LAYERS: Array = [
	{"name": "A-WALL", "color": 7},
	{"name": "A-DOOR", "color": 3},
	{"name": "A-WIND", "color": 5},
	{"name": "A-GLAZ", "color": 4},
	{"name": "A-FURN", "color": 8},
	{"name": "A-STAIR", "color": 6},
	{"name": "S-FRAME", "color": 30},
	{"name": "S-FOUND", "color": 9},
	{"name": "A-DIMS", "color": 8},
	{"name": "A-ANNO", "color": 7},
	{"name": "M-E-LEC", "color": 2},
	{"name": "M-E-PLB", "color": 5},
	{"name": "M-E-HVAC", "color": 3},
]


class DxfWriter:
	## Collects DXF ENTITIES records as strings and counts them per layer.
	var parts: PackedStringArray = PackedStringArray()
	var counts: Dictionary = {}
	var total: int = 0

	static func num(v: float) -> String:
		return String.num(v, 4)

	static func clean_text(value: String) -> String:
		## R12 ASCII text: newlines removed and non-ASCII glyphs mapped to plain ASCII.
		var out := ""
		for i in value.length():
			var code := value.unicode_at(i)
			if code == 10 or code == 13 or code == 9:
				out += " "
			elif code < 32:
				continue
			elif code < 127:
				out += value.substr(i, 1)
			else:
				match code:
					0x00B7, 0x2022, 0x2013, 0x2014: out += "-"
					0x00D7: out += "x"
					0x00B2: out += "2"
					0x00B3: out += "3"
					0x00B0: out += " deg"
					0x2018, 0x2019: out += "'"
					0x201C, 0x201D: out += "\""
					_: out += "?"
		return out.strip_edges()

	func _count(layer: String) -> void:
		counts[layer] = int(counts.get(layer, 0)) + 1
		total += 1

	func line(layer: String, a: Vector2, b: Vector2) -> void:
		_count(layer)
		parts.append("0\nLINE\n8\n%s\n10\n%s\n20\n%s\n30\n0.0\n11\n%s\n21\n%s\n31\n0.0" % [layer, num(a.x), num(a.y), num(b.x), num(b.y)])

	func polyline(layer: String, pts: Array, closed: bool) -> void:
		if pts.size() < 2:
			return
		_count(layer)
		var chunk: PackedStringArray = PackedStringArray()
		chunk.append("0\nPOLYLINE\n8\n%s\n66\n1\n70\n%d" % [layer, 1 if closed else 0])
		for p in pts:
			var v: Vector2 = p
			chunk.append("0\nVERTEX\n8\n%s\n10\n%s\n20\n%s\n30\n0.0" % [layer, num(v.x), num(v.y)])
		chunk.append("0\nSEQEND\n8\n%s" % layer)
		parts.append("\n".join(chunk))

	func arc(layer: String, center: Vector2, radius: float, start_deg: float, end_deg: float) -> void:
		_count(layer)
		parts.append("0\nARC\n8\n%s\n10\n%s\n20\n%s\n30\n0.0\n40\n%s\n50\n%s\n51\n%s" % [layer, num(center.x), num(center.y), num(radius), num(start_deg), num(end_deg)])

	func circle(layer: String, center: Vector2, radius: float) -> void:
		_count(layer)
		parts.append("0\nCIRCLE\n8\n%s\n10\n%s\n20\n%s\n30\n0.0\n40\n%s" % [layer, num(center.x), num(center.y), num(radius)])

	func text(layer: String, pos: Vector2, height: float, value: String, rotation_deg: float = 0.0) -> void:
		var clean := clean_text(value)
		if clean == "":
			return
		_count(layer)
		var rot := ""
		if absf(rotation_deg) > 0.001:
			rot = "\n50\n%s" % num(rotation_deg)
		parts.append("0\nTEXT\n8\n%s\n10\n%s\n20\n%s\n30\n0.0\n40\n%s\n1\n%s%s" % [layer, num(pos.x), num(pos.y), num(height), clean, rot])


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

static func export(project: Dictionary, path: String, opts: Dictionary = {}) -> Dictionary:
	return export_dxf(project, path, opts)


static func export_dxf(project: Dictionary, path: String, opts: Dictionary = {}) -> Dictionary:
	## Writes the DXF to `path` (filesystem, user:// or res://) and returns
	## {ok, error, path, entities, layers, size, counts}.
	var built: Dictionary = build_dxf(project, opts)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": str(built.get("error", "The DXF could not be built.")), "path": "", "entities": 0, "layers": [], "size": 0, "counts": {}}
	var p := path.strip_edges()
	if p == "":
		return {"ok": false, "error": "No export path was given.", "path": "", "entities": 0, "layers": [], "size": 0, "counts": {}}
	if p.begins_with("res://") or p.begins_with("user://"):
		p = ProjectSettings.globalize_path(p)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not write %s." % p, "path": p, "entities": 0, "layers": [], "size": 0, "counts": {}}
	f.store_string(str(built["text"]))
	f.flush()
	f.close()
	return {
		"ok": true,
		"error": "",
		"path": p,
		"entities": int(built["entities"]),
		"layers": built["layers"],
		"size": FileAccess.get_file_as_bytes(p).size(),
		"counts": built["counts"],
	}


static func build_dxf(project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Builds the DXF text in memory: {ok, error, text, entities, layers, counts}.
	var out: Dictionary = {"ok": false, "error": "", "text": "", "entities": 0, "layers": [] as Array, "counts": {} as Dictionary}
	if project.is_empty():
		out["error"] = "There is no project to export."
		return out
	var units := str(project.get("displayUnits", "imperial"))
	var levels: Array = project.get("levels", [])
	if levels.is_empty():
		levels = Schema.default_levels()
	var w := DxfWriter.new()
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var include_framing: bool = bool(opts.get("include_framing", true))
	var include_foundation: bool = bool(opts.get("include_foundation", true))
	for lv in levels:
		if not (lv is Dictionary):
			continue
		var level: Dictionary = lv
		var lid := str(level.get("id", Schema.default_level_id()))
		var lname := str(level.get("name", lid))
		_emit_walls(w, project, lid)
		_emit_openings(w, project, lid)
		_emit_stairs(w, project, lid)
		_emit_mep(w, project, lid)
		if include_framing:
			_emit_framing(w, project, level)
		w.text("A-ANNO", _dy(Vector2(ext.position.x, ext.position.y - 0.45)), 0.16, "LEVEL: %s (+%.2f m)" % [lname, Schema.level_elevation_m(level)])
	_emit_furniture(w, project)
	_emit_dims(w, project, units)
	_emit_room_labels(w, project, units)
	if include_foundation:
		_emit_foundation(w, project)
	var minp: Vector2 = _dy(Vector2(ext.position.x - 1.6, ext.end.y + 1.4))
	var maxp: Vector2 = _dy(Vector2(ext.end.x + 1.6, ext.position.y - 1.2))
	var text := _header(minp, maxp) + "\n" + _tables() + "\n0\nSECTION\n2\nBLOCKS\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n"
	if w.parts.size() > 0:
		text += "\n".join(w.parts) + "\n"
	text += "0\nENDSEC\n0\nEOF\n"
	var layer_names: Array = []
	for l in LAYERS:
		layer_names.append(str((l as Dictionary)["name"]))
	out["ok"] = true
	out["text"] = text
	out["entities"] = w.total
	out["layers"] = layer_names
	out["counts"] = w.counts
	return out


# ---------------------------------------------------------------------------
# Header and tables
# ---------------------------------------------------------------------------

static func _header(minp: Vector2, maxp: Vector2) -> String:
	var lines: PackedStringArray = PackedStringArray(["0", "SECTION", "2", "HEADER"])
	lines.append_array(PackedStringArray(["9", "$ACADVER", "1", "AC1009"]))
	lines.append_array(PackedStringArray(["9", "$INSUNITS", "70", "6"]))
	lines.append_array(PackedStringArray(["9", "$MEASUREMENT", "70", "1"]))
	lines.append_array(PackedStringArray(["9", "$EXTMIN", "10", DxfWriter.num(minp.x), "20", DxfWriter.num(minp.y), "30", "0.0"]))
	lines.append_array(PackedStringArray(["9", "$EXTMAX", "10", DxfWriter.num(maxp.x), "20", DxfWriter.num(maxp.y), "30", "0.0"]))
	lines.append_array(PackedStringArray(["0", "ENDSEC"]))
	return "\n".join(lines)


static func _tables() -> String:
	var lines: PackedStringArray = PackedStringArray(["0", "SECTION", "2", "TABLES"])
	lines.append_array(PackedStringArray(["0", "TABLE", "2", "LTYPE", "70", "1",
		"0", "LTYPE", "2", "CONTINUOUS", "70", "0", "3", "Solid line", "72", "65", "73", "0", "40", "0.0",
		"0", "ENDTAB"]))
	lines.append_array(PackedStringArray(["0", "TABLE", "2", "LAYER", "70", str(LAYERS.size())]))
	for l in LAYERS:
		var layer: Dictionary = l
		lines.append_array(PackedStringArray(["0", "LAYER", "2", str(layer["name"]), "70", "0", "62", str(int(layer["color"])), "6", "CONTINUOUS"]))
	lines.append("0")
	lines.append("ENDTAB")
	lines.append_array(PackedStringArray(["0", "TABLE", "2", "STYLE", "70", "1",
		"0", "STYLE", "2", "STANDARD", "70", "0", "40", "0.0", "41", "1.0", "50", "0.0", "71", "0", "42", "0.2", "3", "txt", "4", "",
		"0", "ENDTAB"]))
	lines.append_array(PackedStringArray(["0", "ENDSEC"]))
	return "\n".join(lines)


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

static func _dy(p: Vector2) -> Vector2:
	## Plan (x, z) -> DXF (x, -z): north stays up.
	return Vector2(p.x, -p.y)


static func _rect_pts(r: Rect2) -> Array:
	return [_dy(r.position), _dy(Vector2(r.end.x, r.position.y)), _dy(r.end), _dy(Vector2(r.position.x, r.end.y))]


static func _openings_on_wall(project: Dictionary, wall_id: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if o is Dictionary and str((o as Dictionary).get("wallId", "")) == wall_id:
			out.append(o)
	out.sort_custom(func(x, y): return float((x as Dictionary).get("offset", 0.0)) < float((y as Dictionary).get("offset", 0.0)))
	return out


static func _stair_dir(s: Dictionary) -> Vector2:
	## Plan travel direction for a stair's rotation.y (same rule as HWPlanRenderer.stair_dir).
	var rot := float(s.get("rotation", 0.0))
	return Vector2(cos(rot), -sin(rot))


static func _mep_layer(system: String) -> String:
	match system:
		"plumbing":
			return "M-E-PLB"
		"hvac":
			return "M-E-HVAC"
	return "M-E-LEC"


# ---------------------------------------------------------------------------
# Emitters
# ---------------------------------------------------------------------------

static func _emit_walls(w: DxfWriter, project: Dictionary, level_id: String) -> void:
	for wall in project.get("walls", []):
		if not (wall is Dictionary):
			continue
		var wd: Dictionary = wall
		if Schema.entity_level_id(project, "walls", wd) != level_id:
			continue
		w.polyline("A-WALL", _rect_pts(Geometry.wall_rect(wd)), true)


static func _emit_openings(w: DxfWriter, project: Dictionary, level_id: String) -> void:
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		var op: Dictionary = o
		if Schema.entity_level_id(project, "openings", op) != level_id:
			continue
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
		var th := float(wall.get("thickness", 0.12))
		var kind := str(op.get("kind", "window"))
		var width := float(op.get("width", 1.0))
		var tag := str(op.get("label", ""))
		if tag == "":
			tag = str(op.get("id", ""))
		var label_at: Vector2 = (pa + pb) * 0.5 + nrm * (th * 0.5 + 0.24)
		if kind == "door" or kind == "opening":
			# Jambs across the wall thickness.
			w.line("A-DOOR", _dy(pa - nrm * th * 0.5), _dy(pa + nrm * th * 0.5))
			w.line("A-DOOR", _dy(pb - nrm * th * 0.5), _dy(pb + nrm * th * 0.5))
			if kind == "door":
				var offset := float(op.get("offset", 0.0))
				var hinge_a := str(op.get("hinge", "start")) != "end"
				var hinge_w: Vector2 = Geometry.wall_a(wall) + dir * (offset + (-width * 0.5 if hinge_a else width * 0.5))
				var closed_dir := dir if hinge_a else -dir
				var swing_w := str(op.get("swing", "north"))
				var swing_vec := nrm if swing_w != "south" and swing_w != "back" else -nrm
				var open_end: Vector2 = hinge_w + swing_vec * width
				w.line("A-DOOR", _dy(hinge_w), _dy(open_end))
				var closed_ang := closed_dir.angle()
				var open_ang := swing_vec.angle()
				while open_ang - closed_ang > PI:
					open_ang -= TAU
				while open_ang - closed_ang < -PI:
					open_ang += TAU
				var delta := open_ang - closed_ang
				var a_closed := rad_to_deg(closed_ang)
				var a_open := rad_to_deg(open_ang)
				# DXF Y is plan -Z, so DXF angles are the negative of plan angles. DXF arcs run
				# counter-clockwise from the start angle to the end angle; pick the order that
				# draws the short (<= 180 degree) sweep of the door.
				var start_deg := 0.0
				var end_deg := 0.0
				if delta >= 0.0:
					start_deg = fposmod(-a_open, 360.0)
					end_deg = fposmod(-a_closed, 360.0)
				else:
					start_deg = fposmod(-a_closed, 360.0)
					end_deg = fposmod(-a_open, 360.0)
				w.arc("A-DOOR", _dy(hinge_w), width, start_deg, end_deg)
			w.text("A-ANNO", _dy(label_at), 0.12, tag)
		elif kind == "slider":
			var glass_half := minf(th * 0.24, 0.045)
			w.line("A-GLAZ", _dy(pa + nrm * glass_half), _dy(pb + nrm * glass_half))
			w.line("A-GLAZ", _dy(pa - nrm * glass_half), _dy(pb - nrm * glass_half))
			w.line("A-GLAZ", _dy(pa - nrm * (th * 0.5 + 0.03)), _dy(pa + nrm * (th * 0.5 + 0.03)))
			w.line("A-GLAZ", _dy(pb - nrm * (th * 0.5 + 0.03)), _dy(pb + nrm * (th * 0.5 + 0.03)))
			var panels := 3 if width < 4.2 else 4
			for i in range(1, panels):
				var q: Vector2 = pa.lerp(pb, float(i) / float(panels))
				w.line("A-GLAZ", _dy(q - nrm * glass_half * 0.72), _dy(q + nrm * glass_half * 0.72))
			w.text("A-ANNO", _dy(label_at), 0.12, tag)
		else:
			var glass_half2 := minf(th * 0.24, 0.045)
			w.line("A-WIND", _dy(pa + nrm * glass_half2), _dy(pb + nrm * glass_half2))
			w.line("A-WIND", _dy(pa - nrm * glass_half2), _dy(pb - nrm * glass_half2))
			w.line("A-WIND", _dy(pa - nrm * (th * 0.5 + 0.03)), _dy(pa + nrm * (th * 0.5 + 0.03)))
			w.line("A-WIND", _dy(pb - nrm * (th * 0.5 + 0.03)), _dy(pb + nrm * (th * 0.5 + 0.03)))
			var lites := maxi(1, int(round(width / 0.95)))
			if bool(op.get("gable", false)):
				lites = 4
			for i in range(1, lites):
				var q2: Vector2 = pa.lerp(pb, float(i) / float(lites))
				w.line("A-WIND", _dy(q2 - nrm * (th * 0.28)), _dy(q2 + nrm * (th * 0.28)))
			w.text("A-ANNO", _dy(label_at), 0.12, tag)


static func _emit_stairs(w: DxfWriter, project: Dictionary, level_id: String) -> void:
	for s in project.get("stairs", []):
		if not (s is Dictionary):
			continue
		var stair: Dictionary = s
		if Schema.entity_level_id(project, "stairs", stair) != level_id:
			continue
		var pos_raw: Array = stair.get("position", [0.0, 0.0])
		var pos := Vector2(float(pos_raw[0]), float(pos_raw[1]))
		var dir := _stair_dir(stair)
		var perp := Vector2(-dir.y, dir.x) * (float(stair.get("width", 0.95)) * 0.5)
		var run := float(stair.get("run", 3.6))
		w.polyline("A-STAIR", [_dy(pos - perp), _dy(pos + dir * run - perp), _dy(pos + dir * run + perp), _dy(pos + perp)], true)
		w.line("A-STAIR", _dy(pos), _dy(pos + dir * run))
		var treads := int(stair.get("treads", 0))
		if treads < 1:
			treads = maxi(1, int(round(run / 0.28)))
		for i in range(1, treads):
			var c: Vector2 = pos + dir * (run * float(i) / float(treads))
			w.line("A-STAIR", _dy(c - perp), _dy(c + perp))
		var tag := str(stair.get("name", stair.get("id", "Stair")))
		w.text("A-ANNO", _dy(pos + dir * run * 0.5) + Vector2(0.0, 0.26), 0.12, tag)


static func _emit_mep(w: DxfWriter, project: Dictionary, level_id: String) -> void:
	for r in project.get("mepRuns", []):
		if not (r is Dictionary):
			continue
		var run: Dictionary = r
		if Schema.entity_level_id(project, "mepRuns", run) != level_id:
			continue
		var layer := _mep_layer(str(run.get("system", "electrical")))
		var pts: Array = []
		for p in run.get("points", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(_dy(Vector2(float(p[0]), float(p[1]))))
		w.polyline(layer, pts, false)
		if pts.size() >= 2:
			var mid: Vector2 = ((pts[0] as Vector2) + (pts[pts.size() - 1] as Vector2)) * 0.5 + Vector2(0.0, 0.18)
			w.text("A-ANNO", mid, 0.11, "%s %s" % [str(run.get("name", "")), str(run.get("kind", ""))])
	for n in project.get("mepNodes", []):
		if not (n is Dictionary):
			continue
		var node: Dictionary = n
		if Schema.entity_level_id(project, "mepNodes", node) != level_id:
			continue
		var np: Array = node.get("position", [])
		if np.size() < 2:
			continue
		var layer2 := _mep_layer(str(node.get("system", "electrical")))
		var c: Vector2 = _dy(Vector2(float(np[0]), float(np[1])))
		w.circle(layer2, c, 0.12)
		w.line(layer2, c + Vector2(-0.2, 0.0), c + Vector2(0.2, 0.0))
		w.line(layer2, c + Vector2(0.0, -0.2), c + Vector2(0.0, 0.2))
		var tag := str(node.get("kind", ""))
		if str(node.get("circuit", "")) != "":
			tag += " " + str(node.get("circuit", ""))
		w.text("A-ANNO", c + Vector2(0.16, 0.32), 0.11, tag)


static func _emit_furniture(w: DxfWriter, project: Dictionary) -> void:
	for f in project.get("furniture", []):
		if not (f is Dictionary):
			continue
		var fp: PackedVector2Array = Geometry.furniture_footprint(f)
		if fp.size() < 3:
			continue
		var pts: Array = []
		for p in fp:
			pts.append(_dy(p))
		w.polyline("A-FURN", pts, true)


static func _emit_dims(w: DxfWriter, project: Dictionary, units: String) -> void:
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var off := 0.8
	# Overall width on the south side.
	var zs := ext.end.y + off
	w.line("A-DIMS", _dy(Vector2(ext.position.x, zs)), _dy(Vector2(ext.end.x, zs)))
	w.line("A-DIMS", _dy(Vector2(ext.position.x, ext.end.y + 0.2)), _dy(Vector2(ext.position.x, zs + 0.18)))
	w.line("A-DIMS", _dy(Vector2(ext.end.x, ext.end.y + 0.2)), _dy(Vector2(ext.end.x, zs + 0.18)))
	for x in [ext.position.x, ext.end.x]:
		w.line("A-DIMS", _dy(Vector2(float(x) - 0.08, zs - 0.08)), _dy(Vector2(float(x) + 0.08, zs + 0.08)))
	w.text("A-DIMS", _dy(Vector2(ext.get_center().x, zs + 0.22)), 0.16, Geometry.format_length(ext.size.x, units, 2))
	# Overall depth on the west side.
	var xw := ext.position.x - off
	w.line("A-DIMS", _dy(Vector2(xw, ext.position.y)), _dy(Vector2(xw, ext.end.y)))
	w.line("A-DIMS", _dy(Vector2(ext.position.x - 0.2, ext.position.y)), _dy(Vector2(xw - 0.18, ext.position.y)))
	w.line("A-DIMS", _dy(Vector2(ext.position.x - 0.2, ext.end.y)), _dy(Vector2(xw - 0.18, ext.end.y)))
	for z in [ext.position.y, ext.end.y]:
		w.line("A-DIMS", _dy(Vector2(xw - 0.08, float(z) - 0.08)), _dy(Vector2(xw + 0.08, float(z) + 0.08)))
	w.text("A-DIMS", _dy(Vector2(xw - 0.22, ext.get_center().y)), 0.16, Geometry.format_length(ext.size.y, units, 2), 90.0)
	# Room dimension strings.
	var computed: Dictionary = Geometry.compute_rooms(project)
	for r in computed.get("rooms", []):
		var room: Dictionary = r
		var b: Rect2 = room.get("bounds", Rect2())
		if b.size.x <= 0.01 or b.size.y <= 0.01:
			continue
		var zt := b.position.y + 0.3
		w.line("A-DIMS", _dy(Vector2(b.position.x + 0.15, zt)), _dy(Vector2(b.end.x - 0.15, zt)))
		w.text("A-DIMS", _dy(Vector2(b.get_center().x, zt - 0.05)), 0.12, Geometry.format_length(b.size.x, units, 2))
		var xl := b.position.x + 0.3
		w.line("A-DIMS", _dy(Vector2(xl, b.position.y + 0.15)), _dy(Vector2(xl, b.end.y - 0.15)))
		w.text("A-DIMS", _dy(Vector2(xl - 0.05, b.get_center().y)), 0.12, Geometry.format_length(b.size.y, units, 2), 90.0)


static func _emit_room_labels(w: DxfWriter, project: Dictionary, units: String) -> void:
	var computed: Dictionary = Geometry.compute_rooms(project)
	for r in computed.get("rooms", []):
		var room: Dictionary = r
		var b: Rect2 = room.get("bounds", Rect2())
		if b.size.x <= 0.01:
			continue
		var c: Vector2 = b.get_center()
		w.text("A-ANNO", _dy(c + Vector2(0.0, -0.12)), 0.22, str(room.get("name", "")))
		w.text("A-ANNO", _dy(c + Vector2(0.0, 0.26)), 0.14, Geometry.format_area(float(room.get("areaM2", 0.0)), units))


static func _emit_framing(w: DxfWriter, project: Dictionary, level: Dictionary) -> void:
	## Plan projection of the illustrative framing. Layout rules mirror framing_builder.gd and
	## roof_builder.gd so the member counts and positions match the 3D model.
	var level_id := str(level.get("id", ""))
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cz := ext.get_center().y
	# Floor joists spanning north-south, 0.6 m module.
	var joist_count: int = int(floor((ext.size.x - 0.4) / 0.6))
	var joist_len: float = ext.size.y - 0.24
	for i in joist_count + 1:
		var jx: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
		w.line("S-FRAME", _dy(Vector2(jx, cz - joist_len * 0.5)), _dy(Vector2(jx, cz + joist_len * 0.5)))
	# Rim boards.
	for side in [-1.0, 1.0]:
		var rz: float = cz + float(side) * (ext.size.y * 0.5 - 0.05)
		w.line("S-FRAME", _dy(Vector2(ext.position.x, rz)), _dy(Vector2(ext.end.x, rz)))
	# Wall studs, plates, headers and sills on this level.
	for wall in project.get("walls", []):
		if not (wall is Dictionary):
			continue
		var wd: Dictionary = wall
		if Schema.entity_level_id(project, "walls", wd) != level_id:
			continue
		if not Geometry.is_orthogonal(wd):
			continue
		var wid := str(wd.get("id", ""))
		var a: Vector2 = Geometry.wall_a(wd)
		var dir: Vector2 = Geometry.wall_dir(wd)
		var length: float = Geometry.wall_len(wd)
		var t: float = float(wd.get("thickness", 0.12))
		var depth: float = t * 0.55
		var nrm := Vector2(-dir.y, dir.x)
		var ops: Array = _openings_on_wall(project, wid)
		var spans: Array = []
		for o in ops:
			var sp: Vector2 = Geometry.opening_span(o)
			spans.append(Vector2(sp.x, sp.y))
		var s: float = 0.055
		while s < length - 0.03:
			var blocked := false
			for sp2 in spans:
				var run_s: Vector2 = sp2
				if s > run_s.x - 0.045 and s < run_s.y + 0.045:
					blocked = true
					break
			if not blocked:
				var p: Vector2 = a + dir * s
				w.line("S-FRAME", _dy(p - nrm * depth * 0.5), _dy(p + nrm * depth * 0.5))
			s += 0.6
		for sp3 in spans:
			var run_e: Vector2 = sp3
			for edge in [run_e.x - 0.035, run_e.y + 0.035]:
				if float(edge) > 0.03 and float(edge) < length - 0.03:
					var p2: Vector2 = a + dir * float(edge)
					w.line("S-FRAME", _dy(p2 - nrm * depth * 0.5), _dy(p2 + nrm * depth * 0.5))
		# Top plate.
		w.line("S-FRAME", _dy(a), _dy(a + dir * length))
		# Bottom plate segments around floor-level doors.
		var cursor := 0.0
		for o2 in ops:
			var op2: Dictionary = o2
			if float(op2.get("sill", 0.0)) > 0.12:
				continue
			var sp4: Vector2 = Geometry.opening_span(op2)
			if sp4.x > cursor + 0.02:
				w.line("S-FRAME", _dy(a + dir * cursor), _dy(a + dir * sp4.x))
			cursor = maxf(cursor, sp4.y)
		if cursor < length - 0.02:
			w.line("S-FRAME", _dy(a + dir * cursor), _dy(a + dir * length))
		# Headers and sills over and under openings.
		for o3 in ops:
			var op3: Dictionary = o3
			var sp5: Vector2 = Geometry.opening_span(op3)
			var sill: float = float(op3.get("sill", 0.0))
			var hdr_len: float = sp5.y - sp5.x + 0.2
			var hs: float = float(op3.get("offset", 0.0))
			var hp: Vector2 = a + dir * hs
			w.line("S-FRAME", _dy(hp - dir * hdr_len * 0.5), _dy(hp + dir * hdr_len * 0.5))
			if sill > 0.12:
				w.line("S-FRAME", _dy(hp - dir * hdr_len * 0.5 + nrm * 0.12), _dy(hp + dir * hdr_len * 0.5 + nrm * 0.12))
	# Rafters and ridge for a gable roof (ridge along X) on this level.
	var roof: Dictionary = {}
	for r in project.get("roofs", []):
		if not (r is Dictionary):
			continue
		var rd: Dictionary = r
		if Schema.entity_level_id(project, "roofs", rd) != level_id:
			continue
		if str(rd.get("type", "")) == "gable" and str(rd.get("ridgeAxis", "x")) == "x":
			roof = rd
			break
	if roof.is_empty():
		return
	var m: Dictionary = RoofBuilder.roof_metrics(project, roof)
	var rext: Rect2 = m["ext"]
	var zc: float = float(m["zc"])
	var half: float = float(m["halfDepth"])
	var overhang: float = float(roof.get("overhang", 0.62))
	var gable_overhang: float = float(roof.get("gableOverhang", 0.46))
	var run_full: float = half + overhang
	var x_start: float = rext.position.x - gable_overhang
	var x_end: float = rext.end.x + gable_overhang
	var roof_len_x: float = rext.size.x + gable_overhang * 2.0
	var xmid: float = rext.position.x + rext.size.x * 0.5
	for side2 in [1.0, -1.0]:
		var sgn: float = float(side2)
		var rafter_spacing := 0.62
		var rafter_count: int = int(floor((roof_len_x - 0.4) / rafter_spacing))
		for i2 in rafter_count + 1:
			var x: float = x_start + 0.3 + float(i2) * rafter_spacing
			if x > x_end - 0.2:
				break
			w.line("S-FRAME", _dy(Vector2(x, zc)), _dy(Vector2(x, zc + sgn * run_full)))
	w.line("S-FRAME", _dy(Vector2(xmid - (roof_len_x - 0.24) * 0.5, zc)), _dy(Vector2(xmid + (roof_len_x - 0.24) * 0.5, zc)))


static func _emit_foundation(w: DxfWriter, project: Dictionary) -> void:
	## Slab outline, four strip footings and the deck piers, as built by foundation_builder.gd.
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cx := ext.get_center().x
	var cz := ext.get_center().y
	w.polyline("S-FOUND", _rect_pts(Rect2(ext.position - Vector2(0.14, 0.14), ext.size + Vector2(0.28, 0.28))), true)
	for side in [-1.0, 1.0]:
		var f1 := Rect2(cx - (ext.size.x + 0.55) * 0.5, cz + float(side) * (ext.size.y * 0.5 + 0.06) - 0.21, ext.size.x + 0.55, 0.42)
		w.polyline("S-FOUND", _rect_pts(f1), true)
		var f2 := Rect2(cx + float(side) * (ext.size.x * 0.5 + 0.06) - 0.21, cz - (ext.size.y + 0.55) * 0.5, 0.42, ext.size.y + 0.55)
		w.polyline("S-FOUND", _rect_pts(f2), true)
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		var deck: Dictionary = d
		var b: Rect2 = FoundationBuilder.poly_bounds(deck.get("polygon", []))
		if b.size.x <= 0.0 or b.size.y <= 0.0:
			continue
		var xs_d: Array = [b.position.x + 0.34, b.get_center().x, b.end.x - 0.34]
		var zs_d: Array = [b.position.y + 0.38, b.end.y - 0.34]
		for px in xs_d:
			for pz in zs_d:
				w.polyline("S-FOUND", _rect_pts(Rect2(float(px) - 0.16, float(pz) - 0.16, 0.32, 0.32)), true)

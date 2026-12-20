extends RefCounted
class_name HWCabinBuilder
## Builds the entire house from the project dictionary. No geometry is stored in the project.
## Every mesh is tagged with hw_layer / hw_roof / hw_kind / hw_id / hw_pickable so the scene
## view can clip, ghost, isolate, fade and pick it without rebuilding the forest.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Assets = preload("res://src/core/assets.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Furniture = preload("res://src/art/furniture.gd")
const Collision = preload("res://src/walkthrough/collision.gd")

const LYR_SITE := "site"
const LYR_FOUNDATION := "foundation"
const LYR_FRAMING := "framing"
const LYR_SERVICES := "services"
const LYR_ENVELOPE := "envelope"
const LYR_FINISHES := "finishes"
const LYR_FURNISHINGS := "furnishings"

static var _preview_mode: bool = false

static func build_house(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	_preview_mode = bool(opts.get("preview", false))
	for c in parent.get_children():
		parent.remove_child(c)
		c.free()
	var root := Node3D.new()
	root.name = "HouseRoot"
	parent.add_child(root)
	var missing: Array = []
	var roof := _first_roof(project)
	if roof.is_empty():
		missing.append("Roof: no gable roof is defined for this layout.")
	_build_floors(root, project, missing)
	_build_walls(root, project, missing)
	_build_openings(root, project, missing)
	_build_gables(root, project, roof, missing)
	_build_roof(root, project, roof, missing)
	_build_foundation(root, project)
	_build_deck(root, project)
	_build_framing(root, project, missing)
	_build_services(root, project)
	_build_furniture(root, project, missing)
	var pickables: Array = []
	var all_meshes: Array = []
	_collect(root, pickables, all_meshes)
	var ext := Geometry.exterior_bounds(project)
	var bounds := AABB(Vector3(ext.position.x - 1.0, -0.4, ext.position.y - 1.0), Vector3(ext.size.x + 2.0, 5.6, ext.size.y + 4.8))
	return {"root": root, "pickables": pickables, "all_meshes": all_meshes, "bounds": bounds, "missing_parts": missing}

static func _collect(node: Node, pickables: Array, all_meshes: Array) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D and c.has_meta("hw_layer"):
			all_meshes.append(c)
			if bool(c.get_meta("hw_pickable", false)):
				pickables.append(c)
		_collect(c, pickables, all_meshes)

static func _first_roof(project: Dictionary) -> Dictionary:
	for r in project.get("roofs", []):
		if str(r.get("type", "")) == "gable" and str(r.get("ridgeAxis", "x")) == "x":
			return r
	return {}

static func _roof_metrics(project: Dictionary, roof: Dictionary) -> Dictionary:
	var ext := Geometry.exterior_bounds(project)
	var zmin: float = ext.position.y
	var zmax: float = ext.end.y
	var zc: float = (zmin + zmax) * 0.5
	var half_depth: float = (zmax - zmin) * 0.5
	var base_y: float = float(roof.get("baseHeight", 3.30))
	var ridge_y: float = float(roof.get("ridgeHeight", 5.15))
	var slope: float = (ridge_y - base_y) / maxf(0.01, half_depth)
	return {"ext": ext, "zmin": zmin, "zmax": zmax, "zc": zc, "halfDepth": half_depth, "slope": slope, "baseY": base_y, "ridgeY": ridge_y}

static func _ceiling_y(project: Dictionary, x: float, z: float) -> float:
	var roof := _first_roof(project)
	if roof.is_empty():
		return Schema.FLOOR_Y + 2.9
	var m := _roof_metrics(project, roof)
	return float(m["ridgeY"]) - float(m["slope"]) * absf(z - float(m["zc"])) - 0.24

# ---------------------------------------------------------------------------
# Floors and walls
# ---------------------------------------------------------------------------

static func _build_floors(root: Node3D, project: Dictionary, missing: Array) -> void:
	var comp: Dictionary = Geometry.compute_rooms(project)
	var rooms: Array = comp.get("rooms", [])
	if rooms.is_empty():
		missing.append("Floor: room floor cells are not available for this layout.")
		return
	for r in rooms:
		var rid := str(r.get("id", ""))
		var mat := str(r.get("floorMaterial", "oak-floor"))
		for cell_v in r.get("cells", []):
			var cell: Rect2 = cell_v
			var c := cell.get_center()
			Kit.box(root, Vector3(cell.size.x, 0.045, cell.size.y), Vector3(c.x, Schema.FLOOR_Y - 0.0225, c.y), mat, LYR_FINISHES, false, "room", rid, true)
	var ext := Geometry.exterior_bounds(project)
	var inner := ext.grow(-0.16)
	Kit.box(root, Vector3(inner.size.x, 0.06, inner.size.y), Vector3(inner.get_center().x, Schema.FLOOR_Y - 0.075, inner.get_center().y), "subfloor", LYR_FRAMING, false, "none", "", false)

static func _openings_on_wall(project: Dictionary, wall_id: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if str(o.get("wallId", "")) == wall_id:
			out.append(o)
	out.sort_custom(func(a, b): return float(a.get("offset", 0.0)) < float(b.get("offset", 0.0)))
	return out

static func _build_walls(root: Node3D, project: Dictionary, missing: Array) -> void:
	var ext := Geometry.exterior_bounds(project)
	var center := ext.get_center()
	for w in project.get("walls", []):
		var wid := str(w.get("id", ""))
		var wname := str(w.get("name", wid))
		if not Geometry.is_orthogonal(w):
			missing.append("%s: angled walls are not supported in 3D." % wname)
			continue
		var a := Geometry.wall_a(w)
		var b := Geometry.wall_b(w)
		var dir := Geometry.wall_dir(w)
		var normal := Vector2(dir.y, -dir.x)
		var mid := (a + b) * 0.5
		var to_center := center - mid
		var sign_in: float = 1.0 if to_center.dot(normal) >= 0.0 else -1.0
		var n_in := normal * sign_in
		var n_out := -n_in
		var t: float = float(w.get("thickness", 0.12))
		var height: float = float(w.get("height", 3.0))
		var ops := _openings_on_wall(project, wid)
		var is_ext := str(w.get("kind", "interior")) == "exterior"
		if is_ext:
			var ext_mat := str(w.get("exteriorMaterial", "cedar"))
			_build_wall_side(root, w, ops, n_out, n_out * (t * 0.25), t * 0.5, ext_mat, {}, LYR_ENVELOPE, "wall", wid, true, height, a, dir)
			var int_mat := str(w.get("interiorMaterial", "plaster"))
			_build_wall_side(root, w, ops, n_in, n_in * (t * 0.25), t * 0.5, int_mat, {}, LYR_FINISHES, "wall", wid, true, height, a, dir)
		else:
			var int_mat2 := str(w.get("interiorMaterial", "plaster"))
			var accent: Dictionary = w.get("accent", {})
			_build_wall_side(root, w, ops, n_in, n_in * (t * 0.25), t * 0.5, int_mat2, accent, LYR_FINISHES, "wall", wid, true, height, a, dir)
			_build_wall_side(root, w, ops, n_out, n_out * (t * 0.25), t * 0.5, str(w.get("exteriorMaterial", "plaster")), {}, LYR_FINISHES, "wall", wid, true, height, a, dir)
	# Corner boards for the cedar envelope.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var x: float = ext.position.x if sx < 0.0 else ext.end.x
			var z: float = ext.position.y if sz < 0.0 else ext.end.y
			Kit.box(root, Vector3(0.1, 3.02, 0.1), Vector3(x + sx * 0.085, Schema.FLOOR_Y + 1.51, z + sz * 0.085), "cedar-dark", LYR_ENVELOPE, false, "wall", "w-north", false)

static func _build_wall_side(root: Node3D, wall: Dictionary, ops: Array, side: Vector2, off: Vector2, thick: float, base_mat: String, accent: Dictionary, layer: String, kind: String, wid: String, pickable: bool, height: float, a: Vector2, dir: Vector2) -> void:
	var length := Geometry.wall_len(wall)
	var spans: Array = []
	for o in ops:
		var sp := Geometry.opening_span(o)
		spans.append({"s0": float(sp.x), "s1": float(sp.y), "sill": float(o.get("sill", 0.0)), "top": float(o.get("sill", 0.0)) + float(o.get("height", 1.0))})
	spans.sort_custom(func(x, y): return float(x["s0"]) < float(y["s0"]))
	var cursor := 0.0
	for sp in spans:
		if float(sp["s0"]) > cursor + 0.005:
			_emit_wall_piece(root, a, dir, side, off, thick, cursor, float(sp["s0"]), 0.0, height, base_mat, accent, layer, kind, wid, pickable)
		var s0: float = clampf(float(sp["s0"]), 0.0, length)
		var s1: float = clampf(float(sp["s1"]), 0.0, length)
		if float(sp["sill"]) > 0.025:
			_emit_wall_piece(root, a, dir, side, off, thick, s0, s1, 0.0, float(sp["sill"]), base_mat, accent, layer, kind, wid, pickable)
		if float(sp["top"]) < height - 0.005:
			_emit_wall_piece(root, a, dir, side, off, thick, s0, s1, float(sp["top"]), height, base_mat, accent, layer, kind, wid, pickable)
		cursor = maxf(cursor, float(sp["s1"]))
	if cursor < length - 0.005:
		_emit_wall_piece(root, a, dir, side, off, thick, cursor, length, 0.0, height, base_mat, accent, layer, kind, wid, pickable)

static func _emit_wall_piece(root: Node3D, a: Vector2, dir: Vector2, side: Vector2, off: Vector2, thick: float, s0: float, s1: float, y0: float, y1: float, base_mat: String, accent: Dictionary, layer: String, kind: String, wid: String, pickable: bool) -> void:
	if s1 - s0 < 0.004 or y1 - y0 < 0.004:
		return
	var cuts: Array = [s0, s1]
	if not accent.is_empty():
		var af: float = float(accent.get("from", -999.0))
		var at: float = float(accent.get("to", -999.0))
		for v in [af, at]:
			if float(v) > s0 + 0.004 and float(v) < s1 - 0.004:
				cuts.append(float(v))
	cuts.sort()
	for i in range(cuts.size() - 1):
		var p0: float = float(cuts[i])
		var p1: float = float(cuts[i + 1])
		if p1 - p0 < 0.003:
			continue
		var mat := base_mat
		if not accent.is_empty():
			var mid_s: float = (p0 + p1) * 0.5
			if mid_s >= float(accent.get("from", -999.0)) and mid_s <= float(accent.get("to", -999.0)):
				mat = str(accent.get("material", base_mat))
		var mid := a + dir * ((p0 + p1) * 0.5) + side * 0.0 + off
		var cy: float = Schema.FLOOR_Y + (y0 + y1) * 0.5
		if Geometry.is_horizontal({"a": [a.x, a.y], "b": [a.x + dir.x, a.y + dir.y]}):
			Kit.box(root, Vector3(p1 - p0, y1 - y0, thick), Vector3(mid.x, cy, mid.y), mat, layer, false, kind, wid, pickable)
		else:
			Kit.box(root, Vector3(thick, y1 - y0, p1 - p0), Vector3(mid.x, cy, mid.y), mat, layer, false, kind, wid, pickable)

# ---------------------------------------------------------------------------
# Windows, doors and sliders
# ---------------------------------------------------------------------------

static func _local_pos(a: Vector2, dir: Vector2, normal: Vector2, s: float, n: float, y: float) -> Vector3:
	var p := a + dir * s + normal * n
	return Vector3(p.x, y, p.y)

static func _local_box(root: Node3D, a: Vector2, dir: Vector2, normal: Vector2, s: float, n: float, y: float, size_s: float, size_n: float, size_y: float, mat: String, layer: String, kind: String, oid: String, pickable: bool, roof: bool = false, shadow: bool = true) -> MeshInstance3D:
	var pos := _local_pos(a, dir, normal, s, n, y)
	if absf(dir.x) > 0.5:
		return Kit.box(root, Vector3(size_s, size_y, size_n), pos, mat, layer, roof, kind, oid, pickable, Vector3.ZERO, shadow)
	return Kit.box(root, Vector3(size_n, size_y, size_s), pos, mat, layer, roof, kind, oid, pickable, Vector3.ZERO, shadow)

static func _build_openings(root: Node3D, project: Dictionary, missing: Array) -> void:
	for o in project.get("openings", []):
		var oid := str(o.get("id", ""))
		var wall := Geometry.find_wall(project, str(o.get("wallId", "")))
		if wall.is_empty() or not Geometry.is_orthogonal(wall):
			missing.append("%s: opening has no usable wall." % str(o.get("label", oid)))
			continue
		var a := Geometry.wall_a(wall)
		var dir := Geometry.wall_dir(wall)
		var normal := Vector2(dir.y, -dir.x)
		var t: float = float(wall.get("thickness", 0.12))
		var off: float = float(o.get("offset", 0.0))
		var w: float = float(o.get("width", 0.9))
		var h: float = float(o.get("height", 1.2))
		var sill_y: float = Schema.FLOOR_Y + float(o.get("sill", 0.0))
		var top_y: float = sill_y + h
		var kind := str(o.get("kind", "window"))
		var frame := "charcoal-metal"
		var fd := t + 0.05
		var fw := 0.065
		# Frame: two jambs, head and sill/track.
		_local_box(root, a, dir, normal, off - w * 0.5 + fw * 0.5, 0.0, (sill_y + top_y) * 0.5, fw, fd, h, frame, LYR_ENVELOPE, "opening", oid, true)
		_local_box(root, a, dir, normal, off + w * 0.5 - fw * 0.5, 0.0, (sill_y + top_y) * 0.5, fw, fd, h, frame, LYR_ENVELOPE, "opening", oid, true)
		_local_box(root, a, dir, normal, off, 0.0, top_y - fw * 0.5, w, fd, fw, frame, LYR_ENVELOPE, "opening", oid, true)
		if kind == "window":
			_local_box(root, a, dir, normal, off, 0.0, sill_y + fw * 0.5, w, fd, fw, frame, LYR_ENVELOPE, "opening", oid, true)
			# Interior stool and exterior sill board.
			_local_box(root, a, dir, normal, off, -fd * 0.55, sill_y - 0.018, w + 0.1, 0.16, 0.036, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
		elif kind == "slider":
			_local_box(root, a, dir, normal, off, 0.0, sill_y + 0.028, w, fd + 0.03, 0.055, frame, LYR_ENVELOPE, "opening", oid, true)
			_local_box(root, a, dir, normal, off, 0.0, top_y - 0.035, w, fd + 0.03, 0.07, frame, LYR_ENVELOPE, "opening", oid, true)
		else:
			_local_box(root, a, dir, normal, off, 0.0, sill_y + 0.018, w, fd + 0.02, 0.036, frame, LYR_ENVELOPE, "opening", oid, true)
		# Clear glazed area.
		var gh: float = h - fw * 2.0
		var gy: float = (sill_y + top_y) * 0.5
		if kind == "door":
			var leaf_w: float = w - fw * 2.0 - 0.006
			var leaf_h: float = h - fw - 0.012
			var leaf_y: float = sill_y + leaf_h * 0.5 + 0.006
			_local_box(root, a, dir, normal, off, 0.0, leaf_y, leaf_w, 0.052, leaf_h, "cedar-dark", LYR_FINISHES, "opening", oid, true)
			if oid == "o-deck-door" or float(o.get("sill", 0.0)) > 0.15:
				_local_box(root, a, dir, normal, off, 0.028, sill_y + leaf_h * 0.64, leaf_w * 0.62, 0.018, leaf_h * 0.52, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
				_local_box(root, a, dir, normal, off, -0.028, sill_y + leaf_h * 0.64, leaf_w * 0.62, 0.018, leaf_h * 0.52, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
			else:
				_local_box(root, a, dir, normal, off, 0.03, sill_y + leaf_h * 0.3, leaf_w * 0.74, 0.012, leaf_h * 0.42, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
				_local_box(root, a, dir, normal, off, 0.03, sill_y + leaf_h * 0.74, leaf_w * 0.74, 0.012, leaf_h * 0.36, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
			var hand_side: float = off - leaf_w * 0.35 if str(o.get("hinge", "start")) == "start" else off + leaf_w * 0.35
			for nb in [-0.045, 0.045]:
				_local_box(root, a, dir, normal, hand_side, nb, sill_y + 1.02, 0.13, 0.024, 0.024, "brass", LYR_FINISHES, "opening", oid, true, false, false)
				Kit.beam_between(root, _local_pos(a, dir, normal, hand_side, nb, sill_y + 1.02), _local_pos(a, dir, normal, hand_side, 0.03 * signf(nb), sill_y + 1.02), 0.012, "brass", LYR_FINISHES, false, "opening", oid, true, 8, false)
		elif kind == "slider":
			var panels: int = maxi(2, int(round(w / 0.95)))
			var pw: float = w / float(panels)
			for i in panels:
				var ps: float = off - w * 0.5 + pw * (float(i) + 0.5)
				var n_off: float = 0.024 if i % 2 == 0 else -0.024
				_local_box(root, a, dir, normal, ps, n_off, gy, pw - 0.035, 0.02, gh, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
				_local_box(root, a, dir, normal, ps - pw * 0.5 + 0.028, 0.0, gy, 0.056, 0.085, gh, frame, LYR_ENVELOPE, "opening", oid, true)
				if i < panels - 1:
					_local_box(root, a, dir, normal, ps + pw * 0.5, 0.0, gy, 0.056, 0.085, gh, frame, LYR_ENVELOPE, "opening", oid, true)
				_local_box(root, a, dir, normal, ps, 0.0, gy + gh * 0.5 + 0.026, pw, 0.085, 0.052, frame, LYR_ENVELOPE, "opening", oid, true)
				_local_box(root, a, dir, normal, ps, 0.0, gy - gh * 0.5 - 0.026, pw, 0.085, 0.052, frame, LYR_ENVELOPE, "opening", oid, true)
			var handle_s: float = off - pw * 0.5 + 0.06
			_local_box(root, a, dir, normal, handle_s, -0.06, sill_y + 1.02, 0.03, 0.03, 0.34, "brass", LYR_ENVELOPE, "opening", oid, true, false, false)
		else:
			# Glazing pane slightly inset.
			_local_box(root, a, dir, normal, off, 0.0, gy, w - fw * 2.0, 0.02, gh, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
			var inner_w: float = w - fw * 2.0
			var mullions: int = 0 if inner_w < 1.35 else maxi(1, int(round(inner_w / 1.15)))
			for i in mullions:
				var ms: float = off - inner_w * 0.5 + inner_w * float(i + 1) / float(mullions + 1)
				_local_box(root, a, dir, normal, ms, 0.0, gy, 0.048, 0.075, gh, frame, LYR_ENVELOPE, "opening", oid, true)
			if h >= 1.85:
				_local_box(root, a, dir, normal, off, 0.0, top_y - minf(0.72, h * 0.32), inner_w, 0.075, 0.055, frame, LYR_ENVELOPE, "opening", oid, true)
			# A casing trim around the frame in cedar adds depth on the facade.
			_local_box(root, a, dir, normal, off - w * 0.5 - 0.035, 0.0, gy, 0.07, t + 0.1, h + 0.14, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)
			_local_box(root, a, dir, normal, off + w * 0.5 + 0.035, 0.0, gy, 0.07, t + 0.1, h + 0.14, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)
			_local_box(root, a, dir, normal, off, 0.0, top_y + 0.05, w + 0.14, t + 0.1, 0.08, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)

# ---------------------------------------------------------------------------
# Gable ends (with the big triangular gable glazing on the east end)
# ---------------------------------------------------------------------------

static func _build_gables(root: Node3D, project: Dictionary, roof: Dictionary, missing: Array) -> void:
	if roof.is_empty():
		return
	var m := _roof_metrics(project, roof)
	var ext: Rect2 = m["ext"]
	var zmin: float = float(m["zmin"]) - 0.11
	var zmax: float = float(m["zmax"]) + 0.11
	var zc: float = float(m["zc"])
	var top_y: float = Schema.FLOOR_Y + 3.0
	var ridge_y: float = float(m["ridgeY"])
	var slope: float = float(m["slope"])
	var gable_window: Dictionary = {}
	for o in project.get("openings", []):
		if bool(o.get("gable", false)):
			gable_window = o
			break
	for end in ["east", "west"]:
		var x_wall: float = ext.end.x if end == "east" else ext.position.x
		var x_out: float = x_wall - 0.022 if end == "east" else x_wall + 0.022
		var x_in: float = x_wall - 0.065 if end == "east" else x_wall + 0.065
		var kind_id: String = ""
		var wid: String = ""
		var w_here: Dictionary = {}
		for w in project.get("walls", []):
			if end == "east" and str(w.get("id", "")) == "w-east":
				w_here = w
			elif end == "west" and str(w.get("id", "")) == "w-west":
				w_here = w
		if not w_here.is_empty():
			wid = str(w_here.get("id", ""))
		if end == "east" and not gable_window.is_empty():
			var gid := str(gable_window.get("id", ""))
			var ga := Vector2(float(gable_window.get("offset", 0.0)) - float(gable_window.get("width", 4.0)) * 0.5, 0.0)
			# Gable window is on the east wall running south (+Z).
			var z0: float = minf(float(ext.position.y) + float(gable_window.get("offset", 4.8)) - float(gable_window.get("width", 4.4)) * 0.5 + 0.11, zmax - 0.2)
			var z1: float = maxf(float(ext.position.y) + float(gable_window.get("offset", 4.8)) + float(gable_window.get("width", 4.4)) * 0.5 - 0.11, zmin + 0.2)
			# Clamp so the glazing stays inside this gable.
			z0 = clampf(z0, zmin + 0.1, zmax - 0.3)
			z1 = clampf(z1, z0 + 0.5, zmax - 0.1)
			var gtop := func(z: float) -> float:
				return ridge_y - slope * absf(z - zc) - 0.15
			var apex_exists: bool = zc > z0 and zc < z1
			var left_poly := PackedVector2Array()
			var right_poly := PackedVector2Array()
			var hole := PackedVector2Array()
			if apex_exists:
				var left_top: float = float(gtop.call(z0))
				var right_top: float = float(gtop.call(z1))
				var apex_top: float = float(gtop.call(zc)) + 0.08
				left_poly = PackedVector2Array([Vector2(zmin, top_y), Vector2(z0, top_y), Vector2(z0, left_top), Vector2(zc, apex_top)])
				right_poly = PackedVector2Array([Vector2(z1, top_y), Vector2(zmax, top_y), Vector2(zc, apex_top), Vector2(z1, right_top)])
				hole = PackedVector2Array([Vector2(z0, top_y), Vector2(z1, top_y), Vector2(z1, right_top), Vector2(zc, float(gtop.call(zc))), Vector2(z0, left_top)])
			else:
				# Window sits to one side of the ridge: one solid trapezoid above it.
				var h0: float = float(gtop.call(z0))
				var h1: float = float(gtop.call(z1))
				hole = PackedVector2Array([Vector2(z0, top_y), Vector2(z1, top_y), Vector2(z1, h1), Vector2(z0, h0)])
				left_poly = PackedVector2Array([Vector2(zmin, top_y), Vector2(z0, top_y), Vector2(z0, h0), Vector2(zmin, top_y)])
				right_poly = PackedVector2Array([Vector2(z1, top_y), Vector2(zmax, top_y), Vector2(zmax, top_y)])
				# Not expected for the cabin; keep a simple full gable fallback.
				left_poly = PackedVector2Array()
				right_poly = PackedVector2Array()
				hole = PackedVector2Array()
			if not left_poly.is_empty():
				Kit.prism_along_x(root, left_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
				Kit.prism_along_x(root, right_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
				Kit.prism_along_x(root, left_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
				Kit.prism_along_x(root, right_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
				Kit.prism_along_x(root, hole, x_wall - 0.08, 0.022, "glass", LYR_ENVELOPE, false, "opening", gid, true, false)
				# Gable screen mullions and a transom railing line.
				var cols := 4
				for i in range(1, cols):
					var mz: float = lerpf(z0, z1, float(i) / float(cols))
					var top_m: float = float(gtop.call(mz))
					var mh: float = maxf(0.1, top_m - top_y + 0.02)
					Kit.box(root, Vector3(0.075, mh, 0.055), Vector3(x_wall - 0.08, top_y + mh * 0.5 - 0.01, mz), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
				Kit.box(root, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, top_y + 0.035, (z0 + z1) * 0.5), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
				Kit.box(root, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, float(gtop.call(z0)) + 0.06, (z0 + z1) * 0.5 - 0.3), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true, Vector3(0.0, 0.0, 0.0))
				# Side infill next to the irregular hole top along the roof slopes.
				var lfill_top: float = float(gtop.call(z0))
				var rfill_top: float = float(gtop.call(z1))
				if zc - z0 > 0.02:
					Kit.prism_along_x(root, PackedVector2Array([Vector2(z0, lfill_top), Vector2(z0, ridge_y - slope * absf(z0 - zc)), Vector2(z0 + 0.01, ridge_y - slope * absf(z0 + 0.01 - zc)), Vector2(z0 + 0.01, lfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
				if z1 - zc > 0.02:
					Kit.prism_along_x(root, PackedVector2Array([Vector2(z1 - 0.01, rfill_top), Vector2(z1 - 0.01, ridge_y - slope * absf(z1 - 0.01 - zc)), Vector2(z1, ridge_y - slope * absf(z1 - zc)), Vector2(z1, rfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
				kind_id = gid
				continue
		var full := PackedVector2Array([Vector2(zmin, top_y), Vector2(zmax, top_y), Vector2(zc, ridge_y)])
		Kit.prism_along_x(root, full, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
		Kit.prism_along_x(root, full, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)

# ---------------------------------------------------------------------------
# Roof
# ---------------------------------------------------------------------------

static func _build_roof(root: Node3D, project: Dictionary, roof: Dictionary, missing: Array) -> void:
	if roof.is_empty():
		return
	var rid := str(roof.get("id", "roof-main"))
	var m := _roof_metrics(project, roof)
	var ext: Rect2 = m["ext"]
	var zc: float = float(m["zc"])
	var half: float = float(m["halfDepth"])
	var slope: float = float(m["slope"])
	var ridge_y: float = float(m["ridgeY"])
	var overhang: float = float(roof.get("overhang", 0.62))
	var gable_overhang: float = float(roof.get("gableOverhang", 0.46))
	var thick: float = float(roof.get("thickness", 0.16))
	var angle: float = atan(slope)
	var run: float = half + overhang
	var eave_y: float = ridge_y - slope * run
	var slope_len: float = sqrt(run * run + (ridge_y - eave_y) * (ridge_y - eave_y))
	var xmid: float = ext.position.x + ext.size.x * 0.5
	var roof_len_x: float = ext.size.x + gable_overhang * 2.0
	var x_start: float = ext.position.x - gable_overhang
	var x_end: float = ext.end.x + gable_overhang
	var mat_roof := str(roof.get("material", "standing-seam"))
	var mat_fascia := str(roof.get("fasciaMaterial", "charcoal-metal"))
	var mat_soffit := str(roof.get("soffitMaterial", "cedar"))
	var inside_len: float = ext.size.x - 0.26
	var inside_run: float = half
	var inside_len_slope: float = sqrt(inside_run * inside_run + (slope * inside_run) * (slope * inside_run))

	for side in [1.0, -1.0]:
		var sgn: float = float(side)
		var rot_x: float = angle * sgn
		var sdir := Vector3(0.0, -sin(angle), sgn * cos(angle))
		var nrm := Vector3(0.0, cos(angle), sgn * sin(angle))
		var ridge_pt := Vector3(xmid, ridge_y, zc)
		var top_center := ridge_pt + sdir * (slope_len * 0.5)
		var panel_center := top_center - nrm * (thick * 0.5)
		Kit.box(root, Vector3(roof_len_x, thick, slope_len + 0.02), panel_center, mat_roof, LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
		# Sheathing sheet just below the metal.
		Kit.box(root, Vector3(roof_len_x - 0.04, 0.045, slope_len - 0.04), top_center - nrm * (thick + 0.025), "roof-sheathing", LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
		if _preview_mode:
			continue
		# Standing seams.
		var spacing := 0.46
		var rib_count: int = int(floor((roof_len_x - 0.2) / spacing))
		for i in rib_count + 1:
			var rx: float = x_start + 0.12 + float(i) * spacing
			if rx > x_end - 0.06:
				break
			var rp := top_center + Vector3(rx - xmid, 0.0, 0.0) + nrm * 0.026
			Kit.box(root, Vector3(0.034, 0.045, slope_len - 0.02), rp, mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0), false)
		# Ridge cap and eave fascia / gutter.
		Kit.box(root, Vector3(roof_len_x + 0.05, 0.1, 0.28), Vector3(xmid, ridge_y + 0.035, zc), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
		var eave_z: float = zc + sgn * run
		Kit.box(root, Vector3(roof_len_x + 0.06, 0.18, 0.06), Vector3(xmid, eave_y - 0.035, eave_z + sgn * 0.01), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
		Kit.cyl(root, 0.06, 0.06, roof_len_x - 0.1, Vector3(xmid, eave_y - 0.13, eave_z + sgn * 0.08), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(0.0, 0.0, PI * 0.5), 10, true, true, false)
		# Soffit under the overhang.
		var soffit_z: float = zc + sgn * (half + overhang * 0.5)
		var soffit_y: float = eave_y + slope * (overhang * 0.5) - thick - 0.075
		Kit.box(root, Vector3(inside_len + gable_overhang * 1.4, 0.035, overhang + 0.12), Vector3(xmid, soffit_y, soffit_z), mat_soffit, LYR_ENVELOPE, true, "roof", rid, true)
		# Warm timber ceiling below the rafters.
		var ceil_center := ridge_pt + sdir * (inside_len_slope * 0.5) - nrm * (thick + 0.175)
		Kit.box(root, Vector3(inside_len, 0.04, inside_len_slope + 0.04), ceil_center, "oak-furniture", LYR_FINISHES, true, "roof", rid, false, Vector3(rot_x, 0.0, 0.0))
		# Rafters in the framing layer.
		var rafter_spacing := 0.62
		var rafter_count: int = int(floor((roof_len_x - 0.4) / rafter_spacing))
		for i in rafter_count + 1:
			var x: float = x_start + 0.3 + float(i) * rafter_spacing
			if x > x_end - 0.2:
				break
			var rc := ridge_pt + Vector3(x - xmid, 0.0, 0.0) + sdir * (slope_len * 0.5) - nrm * (thick + 0.1)
			Kit.box(root, Vector3(0.055, 0.17, slope_len - 0.05), rc, "timber-frame", LYR_FRAMING, true, "none", "", false, Vector3(rot_x, 0.0, 0.0))
		# Gable end barge boards.
		for gx in [x_start + 0.02, x_end - 0.02]:
			var bc := ridge_pt + Vector3(gx - xmid, 0.0, 0.0) + sdir * (slope_len * 0.5) - nrm * (thick + 0.06)
			Kit.box(root, Vector3(0.065, 0.2, slope_len + 0.04), bc, mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
	if _preview_mode:
		return
	# Ridge board.
	Kit.box(root, Vector3(roof_len_x - 0.24, 0.24, 0.07), Vector3(xmid, ridge_y - 0.06, zc), "timber-frame", LYR_FRAMING, true, "none", "", false)

# ---------------------------------------------------------------------------
# Foundation and deck
# ---------------------------------------------------------------------------

static func _build_foundation(root: Node3D, project: Dictionary) -> void:
	if _preview_mode:
		return
	var ext := Geometry.exterior_bounds(project)
	var cx: float = ext.get_center().x
	var cz: float = ext.get_center().y
	Kit.box(root, Vector3(ext.size.x + 0.28, 0.22, ext.size.y + 0.28), Vector3(cx, 0.12, cz), "concrete", LYR_FOUNDATION, false, "none", "", false)
	# Perimeter strip footings.
	for side in [-1.0, 1.0]:
		Kit.box(root, Vector3(ext.size.x + 0.55, 0.18, 0.42), Vector3(cx, 0.05, cz + float(side) * (ext.size.y * 0.5 + 0.06)), "concrete", LYR_FOUNDATION, false, "none", "", false)
		Kit.box(root, Vector3(0.42, 0.18, ext.size.y + 0.55), Vector3(cx + float(side) * (ext.size.x * 0.5 + 0.06), 0.05, cz), "concrete", LYR_FOUNDATION, false, "none", "", false)
	# Deck piers.
	for d in project.get("decks", []):
		var b := _poly_bounds(d.get("polygon", []))
		var xs_d: Array = [b.position.x + 0.34, b.get_center().x, b.end.x - 0.34]
		var zs_d: Array = [b.position.y + 0.38, b.end.y - 0.34]
		for px in xs_d:
			for pz in zs_d:
				Kit.box(root, Vector3(0.32, 0.22, 0.32), Vector3(float(px), 0.09, float(pz)), "concrete", LYR_FOUNDATION, false, "none", "", false)

static func _poly_bounds(poly: Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var first := Vector2(float(poly[0][0]), float(poly[0][1]))
	var mn := first
	var mx := first
	for p in poly:
		var v := Vector2(float(p[0]), float(p[1]))
		mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.y))
		mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.y))
	return Rect2(mn, mx - mn)

static func _build_deck(root: Node3D, project: Dictionary) -> void:
	for d in project.get("decks", []):
		var did := str(d.get("id", "deck-main"))
		var poly: Array = d.get("polygon", [])
		if poly.size() < 3:
			continue
		var b := _poly_bounds(poly)
		var elev: float = float(d.get("elevation", Schema.DECK_Y))
		var thick: float = float(d.get("thickness", 0.14))
		var mat := str(d.get("material", "deck-wood"))
		var cx: float = b.get_center().x
		var cz: float = b.get_center().y
		Kit.box(root, Vector3(b.size.x, thick, b.size.y), Vector3(cx, elev - thick * 0.5, cz), mat, LYR_FINISHES, false, "deck", did, true)
		if _preview_mode:
			continue
		# Rim beams.
		for side in [-1.0, 1.0]:
			Kit.box(root, Vector3(b.size.x + 0.06, 0.17, 0.075), Vector3(cx, elev - thick - 0.085, cz + float(side) * (b.size.y * 0.5 - 0.04)), "timber-frame", LYR_FRAMING, false, "deck", did, false)
			Kit.box(root, Vector3(0.075, 0.17, b.size.y + 0.06), Vector3(cx + float(side) * (b.size.x * 0.5 - 0.04), elev - thick - 0.085, cz), "timber-frame", LYR_FRAMING, false, "deck", did, false)
		# Joists.
		var joist_count: int = int(floor((b.size.x - 0.24) / 0.46))
		for i in joist_count + 1:
			var jx: float = b.position.x + 0.16 + float(i) * ((b.size.x - 0.32) / float(maxi(1, joist_count)))
			Kit.box(root, Vector3(0.05, 0.15, b.size.y - 0.08), Vector3(jx, elev - thick - 0.08, cz), "timber-frame", LYR_FRAMING, false, "deck", did, false)
		# Posts from piers up to the deck frame.
		for px in [b.position.x + 0.34, cx, b.end.x - 0.34]:
			for pz in [b.position.y + 0.38, b.end.y - 0.34]:
				var ph: float = elev - thick - 0.2
				if ph > 0.04:
					Kit.box(root, Vector3(0.13, ph, 0.13), Vector3(float(px), 0.2 + ph * 0.5, float(pz)), "timber-frame", LYR_FRAMING, false, "deck", did, false)
		# Railing segments (the steps gap is already excluded by the project railings).
		for rail in d.get("railings", []):
			var ra := Vector2(float(rail["a"][0]), float(rail["a"][1]))
			var rb := Vector2(float(rail["b"][0]), float(rail["b"][1]))
			var seg := rb - ra
			var length: float = seg.length()
			if length < 0.2:
				continue
			var dir2 := seg / length
			var along_x: bool = absf(dir2.x) > 0.5
			var mid := (ra + rb) * 0.5
			# Top rail, bottom rail and slender cable rails.
			Kit.box(root, Vector3(length, 0.06, 0.105) if along_x else Vector3(0.105, 0.06, length), Vector3(mid.x, elev + 1.02, mid.y), "cedar-dark", LYR_FINISHES, false, "deck", did, true)
			Kit.box(root, Vector3(length, 0.045, 0.07) if along_x else Vector3(0.07, 0.045, length), Vector3(mid.x, elev + 0.12, mid.y), "charcoal-metal", LYR_FINISHES, false, "deck", did, false)
			for ci in 4:
				var cy: float = elev + 0.28 + float(ci) * 0.17
				Kit.box(root, Vector3(length, 0.017, 0.017) if along_x else Vector3(0.017, 0.017, length), Vector3(mid.x, cy, mid.y), "charcoal-metal", LYR_FINISHES, false, "deck", did, false, Vector3.ZERO, false)
			var posts: int = maxi(2, int(ceil(length / 1.65)) + 1)
			for i in posts:
				var t: float = float(i) / float(posts - 1)
				var p := ra.lerp(rb, t)
				Kit.box(root, Vector3(0.095, 1.05, 0.095), Vector3(p.x, elev + 0.525, p.y), "cedar-dark", LYR_FINISHES, false, "deck", did, true)
				Kit.box(root, Vector3(0.115, 0.035, 0.115), Vector3(p.x, elev + 1.065, p.y), "charcoal-metal", LYR_FINISHES, false, "deck", did, true, Vector3.ZERO, false)
		# Steps.
		var st: Dictionary = d.get("steps", {})
		if not st.is_empty():
			var count: int = int(st.get("count", 3))
			var depth: float = float(st.get("depth", 0.32))
			var sw: float = float(st.get("width", 1.8))
			var sx: float = float(st.get("x", cx))
			var sz: float = float(st.get("z", b.end.y))
			for i in count:
				var top: float = elev * (1.0 - float(i + 1) / float(count + 1))
				Kit.box(root, Vector3(sw, 0.06, depth + 0.02), Vector3(sx, top - 0.03, sz + depth * (float(i) + 0.5)), mat, LYR_FINISHES, false, "deck", did, true)
				Kit.box(root, Vector3(sw - 0.12, 0.12, 0.05), Vector3(sx, top - 0.12, sz + depth * (float(i) + 0.92)), "timber-frame", LYR_FRAMING, false, "deck", did, false)
			for sxx in [-1.0, 1.0]:
				var total_depth: float = float(count) * depth
				var stringer_len: float = sqrt(total_depth * total_depth + elev * elev)
				var ang: float = atan2(elev, total_depth)
				Kit.box(root, Vector3(0.065, 0.2, stringer_len), Vector3(sx + float(sxx) * (sw * 0.5 - 0.16), elev * 0.5 - 0.15, sz + total_depth * 0.5), "timber-frame", LYR_FRAMING, false, "deck", did, false, Vector3(ang, 0.0, 0.0))

# ---------------------------------------------------------------------------
# Illustrative framing
# ---------------------------------------------------------------------------

static func _build_framing(root: Node3D, project: Dictionary, missing: Array) -> void:
	if _preview_mode:
		return
	var ext := Geometry.exterior_bounds(project)
	# Floor joists spanning north-south.
	var floor_h: float = 3.0
	var joist_count: int = int(floor((ext.size.x - 0.4) / 0.6))
	for i in joist_count + 1:
		var jx: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
		Kit.box(root, Vector3(0.05, 0.19, ext.size.y - 0.24), Vector3(jx, Schema.FLOOR_Y - 0.18, ext.get_center().y), "timber-frame", LYR_FRAMING, false, "none", "", false)
	for side in [-1.0, 1.0]:
		Kit.box(root, Vector3(ext.size.x, 0.2, 0.055), Vector3(ext.get_center().x, Schema.FLOOR_Y - 0.18, ext.get_center().y + float(side) * (ext.size.y * 0.5 - 0.05)), "timber-frame", LYR_FRAMING, false, "none", "", false)
	# Wall studs, plates and headers.
	for w in project.get("walls", []):
		if not Geometry.is_orthogonal(w):
			continue
		var wid := str(w.get("id", ""))
		var a := Geometry.wall_a(w)
		var b := Geometry.wall_b(w)
		var dir := Geometry.wall_dir(w)
		var length := Geometry.wall_len(w)
		var t: float = float(w.get("thickness", 0.12))
		var wall_h: float = float(w.get("height", 3.0))
		var depth: float = t * 0.55
		var horizontal := Geometry.is_horizontal(w)
		var stud_mesh := BoxMesh.new()
		stud_mesh.size = Vector3(0.045, wall_h - 0.08, depth) if horizontal else Vector3(depth, wall_h - 0.08, 0.045)
		var transforms: Array = []
		var ops := _openings_on_wall(project, wid)
		var spans: Array = []
		for o in ops:
			var sp := Geometry.opening_span(o)
			spans.append(Vector2(float(sp.x), float(sp.y)))
		var s := 0.055
		while s < length - 0.03:
			var blocked := false
			for sp in spans:
				if s > sp.x - 0.045 and s < sp.y + 0.045:
					blocked = true
					break
			if not blocked:
				var p := a + dir * s
				transforms.append(Transform3D(Basis.IDENTITY, Vector3(p.x, Schema.FLOOR_Y + 0.04 + (wall_h - 0.08) * 0.5, p.y)))
			s += 0.6
		for sp in spans:
			for edge in [sp.x - 0.035, sp.y + 0.035]:
				if edge > 0.03 and edge < length - 0.03:
					var p2 := a + dir * float(edge)
					transforms.append(Transform3D(Basis.IDENTITY, Vector3(p2.x, Schema.FLOOR_Y + 0.04 + (wall_h - 0.08) * 0.5, p2.y)))
		Kit.multimesh(root, stud_mesh, transforms, "timber-frame", LYR_FRAMING, false, "wall", wid, false)
		# Top plate.
		Kit.box(root, Vector3(length, 0.045, depth) if horizontal else Vector3(depth, 0.045, length), Vector3(a.x + dir.x * length * 0.5, Schema.FLOOR_Y + wall_h - 0.0225, a.y + dir.y * length * 0.5), "timber-frame", LYR_FRAMING, false, "wall", wid, false)
		# Bottom plate segments around floor-level doors.
		var cursor := 0.0
		for o in ops:
			if float(o.get("sill", 0.0)) > 0.12:
				continue
			var sp2 := Geometry.opening_span(o)
			if float(sp2.x) > cursor + 0.02:
				_add_plate(root, a, dir, horizontal, cursor, float(sp2.x), depth, wall_h, wid)
			cursor = maxf(cursor, float(sp2.y))
		if cursor < length - 0.02:
			_add_plate(root, a, dir, horizontal, cursor, length, depth, wall_h, wid)
		# Headers and sills over/under openings.
		for o in ops:
			var sp3 := Geometry.opening_span(o)
			var sill: float = float(o.get("sill", 0.0))
			var top: float = sill + float(o.get("height", 1.0))
			var hdr_len: float = float(sp3.y - sp3.x) + 0.2
			var hs: float = float(o.get("offset", 0.0))
			var hp := a + dir * hs
			var hy: float = Schema.FLOOR_Y + top + 0.08
			Kit.box(root, Vector3(hdr_len, 0.16, depth + 0.015) if horizontal else Vector3(depth + 0.015, 0.16, hdr_len), Vector3(hp.x, hy, hp.y), "timber-frame", LYR_FRAMING, false, "none", "", false)
			if sill > 0.12:
				var sy: float = Schema.FLOOR_Y + sill - 0.035
				Kit.box(root, Vector3(hdr_len, 0.07, depth + 0.015) if horizontal else Vector3(depth + 0.015, 0.07, hdr_len), Vector3(hp.x, sy, hp.y), "timber-frame", LYR_FRAMING, false, "none", "", false)

static func _add_plate(root: Node3D, a: Vector2, dir: Vector2, horizontal: bool, s0: float, s1: float, depth: float, wall_h: float, wid: String) -> void:
	var p := a + dir * ((s0 + s1) * 0.5)
	var l: float = s1 - s0
	if l < 0.02:
		return
	Kit.box(root, Vector3(l, 0.045, depth) if horizontal else Vector3(depth, 0.045, l), Vector3(p.x, Schema.FLOOR_Y + 0.0225, p.y), "timber-frame", LYR_FRAMING, false, "wall", wid, false)

# ---------------------------------------------------------------------------
# Generic, illustrative services
# ---------------------------------------------------------------------------

static func _polyline_tube(root: Node3D, pts: Array, radius: float, mat_id: String) -> void:
	for i in range(pts.size() - 1):
		Kit.beam_between(root, pts[i], pts[i + 1], radius, mat_id, LYR_SERVICES, false, "none", "", false, 8, false)
	# Small spheres at elbows so bends read as continuous.
	for i in range(1, pts.size() - 1):
		Kit.sphere(root, radius * 1.15, pts[i], Vector3.ONE, mat_id, LYR_SERVICES, false, "none", "", false, 8, Vector3.ZERO, false)

static func _build_services(root: Node3D, project: Dictionary) -> void:
	if _preview_mode:
		return
	var fy: float = Schema.FLOOR_Y
	var fz: float = 0.0
	var has_feature := false
	for w in project.get("walls", []):
		if str(w.get("id", "")) == "w-feature":
			fz = (float(w["a"][1]) + float(w["b"][1])) * 0.5
			has_feature = true
			break
	if not has_feature:
		for w in project.get("walls", []):
			if str(w.get("kind", "")) == "interior" and Geometry.is_horizontal(w):
				fz = (float(w["a"][1]) + float(w["b"][1])) * 0.5
				break
	var zf: float = fz + 0.095
	# Cold water (blue): bath side -> along the partition -> up to the kitchen sink run.
	_polyline_tube(root, [
		Vector3(-2.35, fy + 0.1, zf), Vector3(-2.35, fy + 0.3, zf), Vector3(-6.0, fy + 0.3, zf),
		Vector3(-6.0, fy + 0.62, zf), Vector3(-6.0, fy + 0.62, 0.72), Vector3(-6.0, fy + 0.84, 0.72),
	], 0.022, "blue-service")
	# Hot water (copper): parallel run slightly higher, with a branch into the bath.
	_polyline_tube(root, [
		Vector3(-2.08, fy + 0.1, zf + 0.028), Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-5.86, fy + 0.37, zf + 0.028),
		Vector3(-5.86, fy + 0.56, zf + 0.028), Vector3(-5.86, fy + 0.56, 0.9), Vector3(-5.86, fy + 0.84, 0.9),
	], 0.02, "copper")
	_polyline_tube(root, [
		Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-2.08, fy + 0.4, zf - 0.03), Vector3(-2.08, fy + 0.4, -2.7),
		Vector3(-2.08, fy + 0.95, -2.7), Vector3(-2.5, fy + 0.95, -2.7),
	], 0.018, "copper")
	_polyline_tube(root, [
		Vector3(-2.35, fy + 0.3, zf), Vector3(-2.35, fy + 0.3, -2.82), Vector3(-2.35, fy + 0.9, -2.82),
	], 0.02, "blue-service")
	# Electrical (yellow): upper trunk along the partition, branches and a small board.
	_polyline_tube(root, [
		Vector3(-6.15, fy + 2.55, zf + 0.01), Vector3(6.05, fy + 2.55, zf + 0.01),
	], 0.021, "yellow-service")
	for bx in [-6.05, -4.85, -2.0, 0.35, 0.85, 3.4, 5.75]:
		_polyline_tube(root, [
			Vector3(bx, fy + 2.55, zf + 0.01), Vector3(bx, fy + 1.25, zf + 0.01),
		], 0.015, "yellow-service")
	# Ceiling / attic distribution from the board toward the east rooms.
	_polyline_tube(root, [
		Vector3(6.02, fy + 2.55, zf + 0.01), Vector3(6.02, fy + 2.6, fz - 0.35), Vector3(6.02, fy + 2.6, -2.4),
		Vector3(3.2, fy + 2.6, -2.4), Vector3(3.2, fy + 1.3, -2.4),
	], 0.016, "yellow-service")
	_polyline_tube(root, [
		Vector3(6.02, fy + 2.6, -0.4), Vector3(4.4, fy + 2.6, -0.4), Vector3(4.4, fy + 2.15, fz + 0.12),
	], 0.016, "yellow-service")
	# Small distribution board.
	Kit.box(root, Vector3(0.3, 0.4, 0.085), Vector3(6.02, fy + 1.62, fz + 0.08), "smoked-metal", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)
	Kit.box(root, Vector3(0.22, 0.08, 0.02), Vector3(6.02, fy + 1.73, fz + 0.13), "brass", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)

# ---------------------------------------------------------------------------
# Furniture placement
# ---------------------------------------------------------------------------

static func _tag_descendants(node: Node, layer: String, kind: String, id: String, pickable: bool) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D and not c.has_meta("hw_layer"):
			Kit.tag(c, layer, false, kind, id, pickable)
		_tag_descendants(c, layer, kind, id, pickable)

static func _build_furniture(root: Node3D, project: Dictionary, missing: Array) -> void:
	if _preview_mode:
		return
	var cworld := Collision.build(project)
	for item in project.get("furniture", []):
		var fid := str(item.get("id", ""))
		var fname := str(item.get("name", fid))
		var px: float = float(item["position"][0])
		var pz: float = float(item["position"][1])
		var elev: float = float(item.get("elevation", 0.0))
		var base: float = Collision.floor_height_at(cworld, Vector2(px, pz))
		var asset_path := str(item.get("asset", ""))
		if asset_path != "" and not FileAccess.file_exists(asset_path):
			missing.append("Missing asset for %s: %s. A placeholder is shown; the project was not changed." % [fname, asset_path])
			var ph := Node3D.new()
			ph.name = "Missing_%s" % fid
			Kit.box(ph, Vector3(float(item.get("width", 0.5)), 0.55, float(item.get("depth", 0.5))), Vector3(0, 0.28, 0), "missing", LYR_FURNISHINGS, false, "furniture", fid, true)
			ph.position = Vector3(px, base + elev, pz)
			ph.rotation.y = float(item.get("rotation", 0.0))
			root.add_child(ph)
			continue
		var cy: float = _ceiling_y(project, px, pz)
		var context := {"ceiling_local": cy - (base + elev)}
		var item_root: Node3D = Furniture.build_item(item, context)
		item_root.position = Vector3(px, base + elev, pz)
		item_root.rotation.y = float(item.get("rotation", 0.0))
		root.add_child(item_root)
		_tag_descendants(item_root, LYR_FURNISHINGS, "furniture", fid, true)

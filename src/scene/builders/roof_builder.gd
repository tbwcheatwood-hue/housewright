extends RefCounted
class_name HWRoofBuilder
## Roof geometry, gable-end walls, rafters and roof trims for one level (Phase 3B).
##
## Geometry comes from HWRoofSolver (src/core/roof_solver.gd): gable, shed, hip, intersecting
## valley roofs and gable/shed dormers. Each solver facet becomes a roof surface panel with
## sheathing; ridges/hips/valleys get caps; eaves get fascia, gutter and soffit; rake edges get
## barge boards; rafters are logged as members and batched through HWBuildBatch (MultiMesh).
## The demo gable roof keeps the v1 look and member list (44 rafters, 1 ridge).
##
## Metal trim (charcoal metal fascia/rake boards) is not logged as lumber. Hip and valley
## framing members are logged when present ("hip"/"valley", 2x8). Dormer front and cheek walls
## are simple cedar prisms.
##
## Pickable roof parts (panels, sheathing, caps, eave trims, barge boards) stay individual
## MeshInstance3D nodes tagged hw_layer="envelope", hw_roof=true, hw_kind="roof", hw_id=<roof>.
## Rafters and standing seams are non-pickable MultiMesh batches.
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Mats = preload("res://src/scene/materials.gd")
const Batch = preload("res://src/scene/builders/build_batch.gd")
const Log = preload("res://src/scene/builders/member_log.gd")
const Solver = preload("res://src/core/roof_solver.gd")

const LYR_ENVELOPE := "envelope"
const LYR_FINISHES := "finishes"
const LYR_FRAMING := "framing"

const RAFTER_SPACING := 0.62
const RAFTER_START := 0.3
const RAFTER_END_MARGIN := 0.2
const SEAM_SPACING := 0.46

static var _cache_key: String = ""
static var _cache_res: Dictionary = {}

# ---------------------------------------------------------------------------
# Legacy helpers kept for takeoff / sheet / dxf exporters and structure_builder
# ---------------------------------------------------------------------------

static func first_gable_roof(project: Dictionary) -> Dictionary:
	## First supported roof record (gable, shed, hip, cross-gable) or {} when there is none.
	## The historical name is kept for callers; it no longer requires ridgeAxis "x".
	for r in project.get("roofs", []):
		if r is Dictionary and Solver.SUPPORTED_TYPES.has(str(r.get("type", "")).to_lower()):
			return r
	return {}

static func roof_metrics(project: Dictionary, roof: Dictionary) -> Dictionary:
	## Legacy single-gable metrics (plan drawings, exports). For the demo gable-x roof these
	## match the v1 builder exactly.
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var zmin: float = ext.position.y
	var zmax: float = ext.end.y
	var zc: float = (zmin + zmax) * 0.5
	var half_depth: float = (zmax - zmin) * 0.5
	var base_y: float = float(roof.get("baseHeight", 3.30))
	var ridge_y: float = float(roof.get("ridgeHeight", 5.15))
	if str(roof.get("ridgeAxis", "x")).to_lower() == "z":
		half_depth = ext.size.x * 0.5
	var slope: float = (ridge_y - base_y) / maxf(0.01, half_depth)
	return {"ext": ext, "zmin": zmin, "zmax": zmax, "zc": zc, "halfDepth": half_depth, "slope": slope, "baseY": base_y, "ridgeY": ridge_y}

static func _solve_cached(project: Dictionary, level: Dictionary) -> Dictionary:
	var key: String = JSON.stringify(project.get("roofs", [])) + "|" + str(level.get("id", "")) + "|" + str(level.get("elevation_mm", "")) + "|" + str(level.get("ceiling_height_mm", "")) + "|" + str(Geometry.exterior_bounds(project))
	if key == _cache_key and not _cache_res.is_empty():
		return _cache_res
	_cache_key = key
	_cache_res = Solver.solve_all(project, level)
	return _cache_res

static func ceiling_y(project: Dictionary, x: float, z: float) -> float:
	## Ceiling height at plan (x, z) under the roof surface, or the legacy fallback.
	var lv: Array = project.get("levels", [])
	var level: Dictionary = lv[0] if lv.size() > 0 and lv[0] is Dictionary else {}
	var res: Dictionary = _solve_cached(project, level)
	if (res.get("facets", []) as Array).is_empty():
		return Schema.FLOOR_Y + 2.9
	var h: float = Solver.height_at(res["blocks"], x, z)
	if is_inf(h) or h < -1000.0:
		return Schema.FLOOR_Y + 2.9
	return h - 0.24

# ---------------------------------------------------------------------------
# Build entry point
# ---------------------------------------------------------------------------

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	var preview: bool = bool(opts.get("preview", false))
	var fy: float = Schema.level_elevation_m(level)
	var has_any: bool = false
	for r in project.get("roofs", []):
		if r is Dictionary and Schema.entity_level_id(project, "roofs", r) == level_id:
			has_any = true
			break
	if not has_any:
		return {"members": members, "missing": missing}
	var res: Dictionary = Solver.solve_all(project, level)
	missing.append_array(res.get("missing", []))
	var facets: Array = res.get("facets", [])
	var blocks: Array = res.get("blocks", [])
	var ceilings: Array = res.get("ceiling", [])
	if facets.is_empty():
		return {"members": members, "missing": missing}
	_build_gables(container, project, level_id, fy, res, blocks)
	for f in facets:
		_build_facet_shell(container, f, blocks)
	if preview:
		return {"members": members, "missing": missing}
	var groups: Dictionary = {}
	for fi in facets.size():
		var f: Dictionary = facets[fi]
		var gk: String = "%d:%d" % [int(f["block_index"]), int(f["plane_index"])]
		if not groups.has(gk):
			groups[gk] = {"key": gk, "block_index": int(f["block_index"]), "plane_index": int(f["plane_index"]), "u_min": INF, "u_max": -INF, "facets": []}
		var g: Dictionary = groups[gk]
		(g["facets"] as Array).append(fi)
		var fv: Dictionary = _facet_frame(f)
		g["u_min"] = minf(float(g["u_min"]), float(fv["u_min"]))
		g["u_max"] = maxf(float(g["u_max"]), float(fv["u_max"]))
	var batches: Dictionary = {}
	var seen_groups: Dictionary = {}
	var group_order: int = 0
	for fi in facets.size():
		var f2: Dictionary = facets[fi]
		var gk2: String = "%d:%d" % [int(f2["block_index"]), int(f2["plane_index"])]
		var g2: Dictionary = groups[gk2]
		if not seen_groups.has(gk2):
			seen_groups[gk2] = true
			_build_rafters(facets, f2, blocks, g2, batches, members, level_id, group_order)
			group_order += 1
		_build_seams(f2, blocks, batches)
	for c in ceilings:
		_build_ceiling(container, c, blocks)
	_build_ridge_and_hips(container, res, blocks, members, level_id)
	_build_eave_trims(container, res, blocks)
	_build_rake_boards(container, res, blocks)
	_build_dormer_walls(container, res, blocks)
	Batch.flush(container, batches, "RoofBatch")
	return {"members": members, "missing": missing}

# ---------------------------------------------------------------------------
# Mesh helpers
# ---------------------------------------------------------------------------

static func _add_tri(verts: PackedVector3Array, norms: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, target: Vector3) -> void:
	var geo: Vector3 = (b - a).cross(c - a)
	if geo.length() < 1e-12:
		return
	if geo.dot(target) >= 0.0:
		verts.append_array(PackedVector3Array([a, b, c]))
	else:
		verts.append_array(PackedVector3Array([a, c, b]))
	norms.append_array(PackedVector3Array([target, target, target]))

static func _box_tf(parent: Node3D, size: Vector3, basis: Basis, origin: Vector3, mat_id: String, layer: String, roof: bool, kind: String, id: String, pickable: bool, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = Mats.get_material(mat_id)
	mi.transform = Transform3D(basis, origin)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Kit.tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func _yaw_basis(dir: Vector2) -> Basis:
	return Basis.from_euler(Vector3(0.0, atan2(-dir.y, dir.x), 0.0))

static func _basis_from_zy(normal: Vector3, z_dir: Vector3) -> Basis:
	var y: Vector3 = normal.normalized()
	var z: Vector3 = z_dir - y * y.dot(z_dir)
	if z.length() < 1e-8:
		z = Vector3.FORWARD - y * y.dot(Vector3.FORWARD)
	z = z.normalized()
	var x: Vector3 = y.cross(z).normalized()
	return Basis(x, y, z)

static func _prism_tris(parent: Node3D, top: PackedVector3Array, normal: Vector3, thickness: float, mat_id: String, layer: String, roof: bool, kind: String, id: String, pickable: bool, cast_shadow: bool = true) -> MeshInstance3D:
	## Extrudes a convex planar polygon (top face) downward along -normal by thickness.
	var n: int = top.size()
	if n < 3:
		return null
	var down: Vector3 = -normal.normalized() * thickness
	var bottom := PackedVector3Array()
	for p in top:
		bottom.append(p + down)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in range(1, n - 1):
		_add_tri(verts, norms, top[0], top[i], top[i + 1], normal)
		_add_tri(verts, norms, bottom[0], bottom[i], bottom[i + 1], -normal)
	var c3 := Vector3.ZERO
	for p in top:
		c3 += p
	c3 = c3 / float(n) + down * 0.5
	for i in n:
		var j: int = (i + 1) % n
		var t0: Vector3 = top[i]
		var t1: Vector3 = top[j]
		var b0: Vector3 = bottom[i]
		var b1: Vector3 = bottom[j]
		var fn: Vector3 = (t1 - t0).cross(b0 - t0)
		if fn.length() < 1e-10:
			continue
		fn = fn.normalized()
		var midp: Vector3 = (t0 + t1 + b0 + b1) * 0.25
		if fn.dot(midp - c3) < 0.0:
			fn = -fn
		_add_tri(verts, norms, t0, t1, b1, fn)
		_add_tri(verts, norms, t0, b1, b0, fn)
	return Kit.tris_mesh(parent, verts, norms, mat_id, layer, roof, kind, id, pickable, cast_shadow)

static func _prism_frame(parent: Node3D, poly: PackedVector2Array, origin: Vector3, u_vec: Vector3, axis_vec: Vector3, thickness: float, mat_id: String, layer: String, roof: bool, kind: String, id: String, pickable: bool, cast_shadow: bool = true) -> MeshInstance3D:
	## Extrudes a 2D polygon (s, y) placed at origin + u_vec*s + (0, y, 0) along axis_vec.
	var tri: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	if tri.is_empty():
		return null
	var an: Vector3 = axis_vec.normalized()
	var half: Vector3 = an * thickness * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for side in [-1.0, 1.0]:
		var off: Vector3 = half * float(side)
		var ndir: Vector3 = an * float(side)
		for i in range(0, tri.size(), 3):
			var a2: Vector2 = poly[tri[i]]
			var b2: Vector2 = poly[tri[i + 1]]
			var c2: Vector2 = poly[tri[i + 2]]
			var p0: Vector3 = origin + u_vec * a2.x + Vector3(0.0, a2.y, 0.0) + off
			var p1: Vector3 = origin + u_vec * b2.x + Vector3(0.0, b2.y, 0.0) + off
			var p2: Vector3 = origin + u_vec * c2.x + Vector3(0.0, c2.y, 0.0) + off
			_add_tri(verts, norms, p0, p1, p2, ndir)
	var c3 := Vector3.ZERO
	for p2d in poly:
		c3 += origin + u_vec * p2d.x + Vector3(0.0, p2d.y, 0.0)
	c3 = c3 / float(maxi(1, poly.size()))
	var np: int = poly.size()
	for i in np:
		var a2: Vector2 = poly[i]
		var b2: Vector2 = poly[(i + 1) % np]
		if a2.distance_to(b2) < 1e-5:
			continue
		var t0: Vector3 = origin + u_vec * a2.x + Vector3(0.0, a2.y, 0.0)
		var t1: Vector3 = origin + u_vec * b2.x + Vector3(0.0, b2.y, 0.0)
		var s0: Vector3 = t0 + half
		var s1: Vector3 = t1 + half
		var q0: Vector3 = t0 - half
		var q1: Vector3 = t1 - half
		var fn: Vector3 = (t1 - t0).cross(half)
		if fn.length() < 1e-10:
			continue
		fn = fn.normalized()
		var midp: Vector3 = (t0 + t1 + s0 + s1) * 0.25
		if fn.dot(midp - c3) < 0.0:
			fn = -fn
		_add_tri(verts, norms, s0, s1, q1, fn)
		_add_tri(verts, norms, s0, q1, q0, fn)
	return Kit.tris_mesh(parent, verts, norms, mat_id, layer, roof, kind, id, pickable, cast_shadow)

# ---------------------------------------------------------------------------
# Facet frames
# ---------------------------------------------------------------------------

static func _facet_frame(f: Dictionary) -> Dictionary:
	var p: Array = f["plane"]
	var a: float = float(p[0])
	var b: float = float(p[1])
	var c: float = float(p[2])
	var sq: float = sqrt(1.0 + a * a + b * b)
	var grad := Vector2(a, b)
	var down := Vector2.ZERO
	if grad.length() > 1e-9:
		down = -grad.normalized()
	var ridge := Vector2(down.y, -down.x)
	var poly: PackedVector2Array = f["polygon"]
	var u_min: float = INF
	var u_max: float = -INF
	for pt in poly:
		var uu: float = pt.dot(ridge)
		u_min = minf(u_min, uu)
		u_max = maxf(u_max, uu)
	var down3 := Vector3(down.x, a * down.x + b * down.y, down.y)
	if down3.length() > 1e-9:
		down3 = down3.normalized()
	return {"a": a, "b": b, "c": c, "sq": sq, "normal": f["normal"], "ridge_dir": ridge, "down_plan": down, "down3": down3, "u_min": u_min, "u_max": u_max}

static func _plane_pt(fv: Dictionary, u: float, v: float) -> Vector3:
	var ridge: Vector2 = fv["ridge_dir"]
	var down: Vector2 = fv["down_plan"]
	var x: float = ridge.x * u + down.x * v
	var z: float = ridge.y * u + down.y * v
	return Vector3(x, float(fv["a"]) * x + float(fv["b"]) * z + float(fv["c"]), z)

static func _v_range(fv: Dictionary, poly: PackedVector2Array, u: float) -> Array:
	## Intersects the line ridge_dir*u + down_plan*v with a CCW convex polygon.
	var lo: float = -INF
	var hi: float = INF
	var ridge: Vector2 = fv["ridge_dir"]
	var down: Vector2 = fv["down_plan"]
	var n: int = poly.size()
	for i in n:
		var a2: Vector2 = poly[i]
		var b2: Vector2 = poly[(i + 1) % n]
		var e: Vector2 = b2 - a2
		# inside: cross(e, p - a2) >= 0
		var p0: Vector2 = ridge * u - a2
		var c0: float = e.x * p0.y - e.y * p0.x
		var cv: float = e.x * down.y - e.y * down.x
		if absf(cv) < 1e-10:
			if c0 < -1e-4:
				return []
			continue
		var bound: float = -c0 / cv
		if cv > 0.0:
			lo = maxf(lo, bound)
		else:
			hi = minf(hi, bound)
		if lo > hi + 1e-6:
			return []
	if hi - lo < 1e-4:
		return []
	return [lo, hi]

# ---------------------------------------------------------------------------
# Facet shells (panels, sheathing) and ceilings
# ---------------------------------------------------------------------------

static func _build_facet_shell(container: Node3D, f: Dictionary, blocks: Array) -> void:
	var blk: Dictionary = blocks[int(f["block_index"])]
	var nrm: Vector3 = f["normal"]
	var p3: PackedVector3Array = f["polygon_3d"]
	var rid: String = str(f["roof_id"])
	var thick: float = float(blk["thickness"])
	_prism_tris(container, p3, nrm, thick, str(blk["material"]), LYR_ENVELOPE, true, "roof", rid, true, true)
	var sheath_top := PackedVector3Array()
	for p in p3:
		sheath_top.append(p - nrm * (thick + 0.0025))
	_prism_tris(container, sheath_top, nrm, 0.045, "roof-sheathing", LYR_ENVELOPE, true, "roof", rid, true, true)

static func _build_ceiling(container: Node3D, c: Dictionary, blocks: Array) -> void:
	var blk: Dictionary = blocks[int(c["block_index"])]
	var nrm: Vector3 = c["normal"]
	var thick: float = float(blk["thickness"])
	var top := PackedVector3Array()
	for p in (c["polygon_3d"] as PackedVector3Array):
		top.append(p - nrm * (thick + 0.155))
	_prism_tris(container, top, nrm, 0.04, "oak-furniture", LYR_FINISHES, true, "roof", str(c["roof_id"]), false, true)

# ---------------------------------------------------------------------------
# Seams, rafters, caps and trims
# ---------------------------------------------------------------------------

static func _build_seams(f: Dictionary, blocks: Array, batches: Dictionary) -> void:
	var blk: Dictionary = blocks[int(f["block_index"])]
	var fv: Dictionary = _facet_frame(f)
	var poly: PackedVector2Array = f["polygon"]
	var nrm: Vector3 = fv["normal"]
	var mat_fascia: String = str(blk["fascia"])
	var basis: Basis = _basis_from_zy(nrm, fv["down3"])
	var u: float = float(fv["u_min"]) + 0.12
	var u_max: float = float(fv["u_max"])
	while u <= u_max - 0.06 + 1e-9:
		var vr: Array = _v_range(fv, poly, u)
		if vr.size() == 2:
			var p0: Vector3 = _plane_pt(fv, u, float(vr[0]))
			var p1: Vector3 = _plane_pt(fv, u, float(vr[1]))
			var len: float = p0.distance_to(p1) - 0.02
			if len > 0.1:
				var ctr: Vector3 = (p0 + p1) * 0.5 + nrm * 0.026
				Batch.add(batches, mat_fascia, LYR_ENVELOPE, true, false, Transform3D(basis * Basis.from_scale(Vector3(0.034, 0.045, len)), ctr))
		u += SEAM_SPACING

static func _rafter_tag(fv: Dictionary, group_order: int) -> String:
	var down_plan: Vector2 = fv["down_plan"]
	var ridge_dir: Vector2 = fv["ridge_dir"]
	if absf(ridge_dir.x) > 0.9:
		return "s" if down_plan.y > 0.0 else "n"
	if absf(ridge_dir.y) > 0.9:
		return "e" if down_plan.x > 0.0 else "w"
	return "f%d" % group_order

static func _build_rafters(facets: Array, first_f: Dictionary, blocks: Array, g: Dictionary, batches: Dictionary, members: Array, level_id: String, group_order: int) -> void:
	var blk: Dictionary = blocks[int(g["block_index"])]
	var thick: float = float(blk["thickness"])
	var facet_indices: Array = g["facets"]
	var fv0: Dictionary = _facet_frame(first_f)
	var tag: String = _rafter_tag(fv0, group_order)
	var u: float = float(g["u_min"]) + RAFTER_START
	var u_max: float = float(g["u_max"])
	var r_idx: int = 0
	while u <= u_max - RAFTER_END_MARGIN + 1e-9:
		for fi in facet_indices:
			var f: Dictionary = facets[fi]
			var fv: Dictionary = _facet_frame(f)
			var vr: Array = _v_range(fv, f["polygon"], u)
			if vr.size() != 2:
				continue
			var p0: Vector3 = _plane_pt(fv, u, float(vr[0]))
			var p1: Vector3 = _plane_pt(fv, u, float(vr[1]))
			var len3: float = p0.distance_to(p1) - 0.05
			if len3 < 0.25:
				continue
			var nrm: Vector3 = fv["normal"]
			var ctr: Vector3 = (p0 + p1) * 0.5 - nrm * (thick + 0.1)
			var basis: Basis = _basis_from_zy(nrm, fv["down3"])
			Batch.add(batches, "timber-frame", LYR_FRAMING, true, true, Transform3D(basis * Basis.from_scale(Vector3(0.055, 0.17, len3)), ctr))
			members.append(Log.lumber("rafter:%s:%s:%d" % [level_id, tag, r_idx], "rafter", "2x8", len3, level_id, "roof", LYR_FRAMING, true))
			r_idx += 1
		u += RAFTER_SPACING

static func _cap_basis(seg_dir: Vector3) -> Basis:
	var y: Vector3 = Vector3.UP - seg_dir * seg_dir.dot(Vector3.UP)
	if y.length() < 1e-5:
		y = Vector3.RIGHT
	y = y.normalized()
	return _basis_from_zy(y, seg_dir)

static func _build_ridge_and_hips(container: Node3D, res: Dictionary, blocks: Array, members: Array, level_id: String) -> void:
	var ridges: Array = res.get("ridges", [])
	for i in ridges.size():
		var s: Dictionary = ridges[i]
		var a3: Vector3 = s["a"]
		var b3: Vector3 = s["b"]
		var blk: Dictionary = blocks[int(s["block_index"])]
		var rid: String = str(s["roof_id"])
		var mat_fascia: String = str(blk["fascia"])
		var seg: Vector3 = b3 - a3
		var seglen: float = seg.length()
		if seglen < 0.05:
			continue
		var dir: Vector3 = seg / seglen
		var basis: Basis = _cap_basis(dir)
		var y_axis: Vector3 = basis.y
		var mid: Vector3 = (a3 + b3) * 0.5
		# Ridge board.
		var board_len: float = seglen - 0.24
		if board_len > 0.2:
			_box_tf(container, Vector3(0.07, 0.24, board_len), basis, mid - Vector3(0.0, 0.06, 0.0), "timber-frame", LYR_FRAMING, true, "none", "", false)
			members.append(Log.lumber("ridge:%s:%d" % [level_id, i], "ridge", "2x10", board_len, level_id, "roof", LYR_FRAMING, true))
		_box_tf(container, Vector3(0.28, 0.1, seglen + 0.05), basis, mid + y_axis * 0.035, mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
	for kind in ["hips", "valleys"]:
		var segs: Array = res.get(kind, [])
		var member_name: String = "hip" if kind == "hips" else "valley"
		for i in segs.size():
			var s2: Dictionary = segs[i]
			var a4: Vector3 = s2["a"]
			var b4: Vector3 = s2["b"]
			var blk2: Dictionary = blocks[int(s2["block_index"])]
			var rid2: String = str(s2["roof_id"])
			var mat_f2: String = str(blk2["fascia"])
			var seg2: Vector3 = b4 - a4
			var slen: float = seg2.length()
			if slen < 0.1:
				continue
			var dir2: Vector3 = seg2 / slen
			var b2: Basis = _cap_basis(dir2)
			var mid2: Vector3 = (a4 + b4) * 0.5
			_box_tf(container, Vector3(0.16, 0.06, slen), b2, mid2 + b2.y * 0.02, mat_f2, LYR_ENVELOPE, true, "roof", rid2, true)
			members.append(Log.lumber("%s:%s:%d" % [member_name, level_id, i], member_name, "2x8", slen, level_id, "roof", LYR_FRAMING, true))

static func _build_eave_trims(container: Node3D, res: Dictionary, blocks: Array) -> void:
	for e in res.get("eaves", []):
		if bool(e.get("is_dormer", false)):
			continue
		var blk: Dictionary = blocks[int(e["block_index"])]
		var a3: Vector3 = e["a"]
		var b3: Vector3 = e["b"]
		var rid: String = str(e["roof_id"])
		var mat_fascia: String = str(blk["fascia"])
		var mat_soffit: String = str(blk["soffit"])
		var overhang: float = float(blk["overhang"])
		var thick: float = float(blk["thickness"])
		var plane: Array = e["plane"]
		var e_plan := Vector2(b3.x - a3.x, b3.z - a3.z)
		var edge_len: float = e_plan.length()
		if edge_len < 0.3:
			continue
		var diru: Vector2 = e_plan / edge_len
		var outw: Vector2 = e["normal"]
		var out3 := Vector3(outw.x, 0.0, outw.y)
		var basis: Basis = _yaw_basis(diru)
		var mid: Vector3 = (a3 + b3) * 0.5
		# Fascia board.
		_box_tf(container, Vector3(edge_len + 0.06, 0.18, 0.06), basis, mid + out3 * 0.01 + Vector3(0.0, -0.035, 0.0), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
		# Gutter.
		if edge_len - 0.1 > 0.2:
			Kit.cyl(container, 0.06, 0.06, edge_len - 0.1, mid + out3 * 0.08 + Vector3(0.0, -0.13, 0.0), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(0.0, atan2(-diru.y, diru.x), PI * 0.5), 10, true, true, false)
		# Soffit under the overhang.
		var s_len: float = edge_len - 0.54
		if s_len > 0.2:
			var cplan: Vector2 = Vector2(mid.x, mid.z) - outw * (overhang * 0.5)
			var sy: float = float(plane[0]) * cplan.x + float(plane[1]) * cplan.y + float(plane[2]) - (thick + 0.075)
			_box_tf(container, Vector3(s_len, 0.035, overhang + 0.12), basis, Vector3(cplan.x, sy, cplan.y), mat_soffit, LYR_ENVELOPE, true, "roof", rid, true)

static func _build_rake_boards(container: Node3D, res: Dictionary, blocks: Array) -> void:
	for e in res.get("rakes", []):
		var blk: Dictionary = blocks[int(e["block_index"])]
		var a3: Vector3 = e["a"]
		var b3: Vector3 = e["b"]
		var seg: Vector3 = b3 - a3
		var slen: float = seg.length()
		if slen < 0.2:
			continue
		var dir: Vector3 = seg / slen
		var plane: Array = e["plane"]
		var pa: float = float(plane[0])
		var pb: float = float(plane[1])
		var pc: float = float(plane[2])
		var sq: float = sqrt(1.0 + pa * pa + pb * pb)
		var nrm := Vector3(-pa, 1.0, -pb) / sq
		var y_axis: Vector3 = nrm - dir * nrm.dot(dir)
		if y_axis.length() < 1e-6:
			y_axis = Vector3.UP
		y_axis = y_axis.normalized()
		var basis: Basis = _basis_from_zy(y_axis, dir)
		var mid: Vector3 = (a3 + b3) * 0.5
		var cp: Vector2 = e["centroid"]
		var inw := cp - Vector2(mid.x, mid.z)
		if inw.length() > 1e-6:
			inw = inw.normalized()
		else:
			inw = Vector2.ZERO
		var shifted: Vector2 = Vector2(mid.x, mid.z) + inw * 0.02
		var sy: float = pa * shifted.x + pb * shifted.y + pc
		var origin: Vector3 = Vector3(shifted.x, sy, shifted.y) - y_axis * (float(blk["thickness"]) + 0.06)
		_box_tf(container, Vector3(0.065, 0.2, slen + 0.04), basis, origin, str(blk["fascia"]), LYR_ENVELOPE, true, "roof", str(e["roof_id"]), true)

static func _build_dormer_walls(container: Node3D, res: Dictionary, blocks: Array) -> void:
	for d in res.get("dormers", []):
		var bi: int = int(d["block_index"])
		var fr: Dictionary = d["frame"]
		var p: Vector2 = fr["p"]
		var u: Vector2 = fr["u"]
		var v: Vector2 = fr["v"]
		var w: float = float(fr["width"])
		var depth: float = float(fr["depth"])
		var sd: float = float(d["slope"])
		var ridge_y: float = float(d["ridge_y"])
		var dtype: String = str(d["type"])
		var rid: String = str(d["roof_id"])
		var u_vec := Vector3(u.x, 0.0, u.y)
		var v_vec := Vector3(v.x, 0.0, v.y)
		# Front gable / shed wall.
		var front_sv: float = depth * 0.5 - 0.04
		var front_pt: Vector2 = p + v * front_sv
		var dh := func(su: float, sv: float) -> float:
			if dtype == "gable":
				return ridge_y - sd * absf(su)
			return ridge_y - sd * (sv + depth * 0.5)
		var mh := func(su: float, sv: float) -> float:
			var pt: Vector2 = p + u * su + v * sv
			var h: float = Solver.height_at(blocks, pt.x, pt.y, bi)
			if is_inf(h) or h < -1000.0:
				return float(d["base_y"])
			return h
		var ybot: float = minf(float(mh.call(-w * 0.5, front_sv)), minf(float(mh.call(0.0, front_sv)), float(mh.call(w * 0.5, front_sv)))) - 0.15
		var front_poly := PackedVector2Array()
		if dtype == "gable":
			front_poly = PackedVector2Array([
				Vector2(-w * 0.5, ybot), Vector2(w * 0.5, ybot),
				Vector2(w * 0.5, maxf(float(dh.call(w * 0.5, front_sv)), ybot + 0.02)),
				Vector2(0.0, maxf(ridge_y, ybot + 0.05)),
				Vector2(-w * 0.5, maxf(float(dh.call(-w * 0.5, front_sv)), ybot + 0.02)),
			])
		else:
			var top_y: float = maxf(float(dh.call(0.0, front_sv)), ybot + 0.05)
			front_poly = PackedVector2Array([Vector2(-w * 0.5, ybot), Vector2(w * 0.5, ybot), Vector2(w * 0.5, top_y), Vector2(-w * 0.5, top_y)])
		_prism_frame(container, front_poly, Vector3(front_pt.x, 0.0, front_pt.y), u_vec, v_vec, 0.08, "cedar", LYR_ENVELOPE, true, "wall", rid, false)
		# Cheek walls at u = +/- width/2.
		for side in [-1.0, 1.0]:
			var su: float = float(side) * w * 0.5
			var sv_front: float = depth * 0.5
			var sv_back: float = -depth * 0.5
			var bot_f: float = float(mh.call(su, sv_front)) - 0.12
			var bot_b: float = float(mh.call(su, sv_back)) - 0.12
			var top_f: float = maxf(float(dh.call(su, sv_front)), bot_f + 0.02)
			var top_b: float = maxf(float(dh.call(su, sv_back)), bot_b + 0.02)
			if top_f <= bot_f + 0.03 and top_b <= bot_b + 0.03:
				continue
			var side_pt: Vector2 = p + u * su
			var poly := PackedVector2Array([Vector2(sv_back, bot_b), Vector2(sv_front, bot_f), Vector2(sv_front, top_f), Vector2(sv_back, top_b)])
			_prism_frame(container, poly, Vector3(side_pt.x, 0.0, side_pt.y), v_vec, u_vec, 0.08, "cedar", LYR_ENVELOPE, true, "wall", rid, false)

# ---------------------------------------------------------------------------
# Gable-end walls (legacy gable-x end with glazing preserved)
# ---------------------------------------------------------------------------

static func _gable_wall_id(project: Dictionary, level_id: String, side: String) -> String:
	var want: String = "w-east" if side == "east" else ("w-west" if side == "west" else "")
	if want == "":
		return ""
	for w in project.get("walls", []):
		if str(w.get("id", "")) == want and Schema.entity_level_id(project, "walls", w) == level_id:
			return want
	return ""

static func _build_gables(container: Node3D, project: Dictionary, level_id: String, fy: float, res: Dictionary, blocks: Array) -> void:
	var gable_window: Dictionary = {}
	for o in project.get("openings", []):
		if bool(o.get("gable", false)) and Schema.entity_level_id(project, "openings", o) == level_id:
			gable_window = o
			break
	for gw in res.get("gable_walls", []):
		var axis: String = str(gw["axis"])
		var side: String = str(gw["side"])
		var at: float = float(gw["at"])
		var span: Array = gw["span"]
		var base_y: float = float(gw["base_y"])
		var apex_y: float = float(gw["apex_y"])
		var wid: String = _gable_wall_id(project, level_id, side)
		if axis == "x":
			var use_window: bool = side == "east" and not gable_window.is_empty() and bool(gw.get("is_main", false))
			_build_gable_x(container, gw, wid, gable_window, use_window)
		else:
			var poly := PackedVector2Array([Vector2(float(span[0]), base_y), Vector2(float(span[1]), base_y), Vector2(float(gw["center"]), apex_y)])
			var z_out: float = at - 0.022 if side == "south" else at + 0.022
			var z_in: float = at + 0.065 if side == "south" else at - 0.065
			_prism_frame(container, poly, Vector3(0.0, 0.0, z_out), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
			_prism_frame(container, poly, Vector3(0.0, 0.0, z_in), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)

static func _build_gable_x(container: Node3D, gw: Dictionary, wid: String, gable_window: Dictionary, use_window: bool) -> void:
	var side: String = str(gw["side"])
	var at: float = float(gw["at"])
	var span: Array = gw["span"]
	var ext_zmin: float = float(span[0])
	var ext_zmax: float = float(span[1])
	var zmin: float = ext_zmin - 0.11
	var zmax: float = ext_zmax + 0.11
	var zc: float = float(gw["center"])
	var top_y: float = float(gw["base_y"])
	var ridge_y: float = float(gw["apex_y"])
	var slope: float = float(gw["slope"])
	var x_wall: float = at
	var x_out: float = x_wall - 0.022 if side == "east" else x_wall + 0.022
	var x_in: float = x_wall - 0.065 if side == "east" else x_wall + 0.065
	if use_window:
		var gid := str(gable_window.get("id", ""))
		var z0: float = minf(ext_zmin + float(gable_window.get("offset", 4.8)) - float(gable_window.get("width", 4.4)) * 0.5 + 0.11, zmax - 0.2)
		var z1: float = maxf(ext_zmin + float(gable_window.get("offset", 4.8)) + float(gable_window.get("width", 4.4)) * 0.5 - 0.11, zmin + 0.2)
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
		if not left_poly.is_empty():
			Kit.prism_along_x(container, left_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
			Kit.prism_along_x(container, right_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
			Kit.prism_along_x(container, left_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
			Kit.prism_along_x(container, right_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
			Kit.prism_along_x(container, hole, x_wall - 0.08, 0.022, "glass", LYR_ENVELOPE, false, "opening", gid, true, false)
			var cols: int = 4
			for i in range(1, cols):
				var mz: float = lerpf(z0, z1, float(i) / float(cols))
				var top_m: float = float(gtop.call(mz))
				var mh: float = maxf(0.1, top_m - top_y + 0.02)
				Kit.box(container, Vector3(0.075, mh, 0.055), Vector3(x_wall - 0.08, top_y + mh * 0.5 - 0.01, mz), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
			Kit.box(container, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, top_y + 0.035, (z0 + z1) * 0.5), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
			Kit.box(container, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, float(gtop.call(z0)) + 0.06, (z0 + z1) * 0.5 - 0.3), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true, Vector3(0.0, 0.0, 0.0))
			var lfill_top: float = float(gtop.call(z0))
			var rfill_top: float = float(gtop.call(z1))
			if zc - z0 > 0.02:
				Kit.prism_along_x(container, PackedVector2Array([Vector2(z0, lfill_top), Vector2(z0, ridge_y - slope * absf(z0 - zc)), Vector2(z0 + 0.01, ridge_y - slope * absf(z0 + 0.01 - zc)), Vector2(z0 + 0.01, lfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
			if z1 - zc > 0.02:
				Kit.prism_along_x(container, PackedVector2Array([Vector2(z1 - 0.01, rfill_top), Vector2(z1 - 0.01, ridge_y - slope * absf(z1 - 0.01 - zc)), Vector2(z1, ridge_y - slope * absf(z1 - zc)), Vector2(z1, rfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
		return
	var full := PackedVector2Array([Vector2(zmin, top_y), Vector2(zmax, top_y), Vector2(zc, ridge_y)])
	Kit.prism_along_x(container, full, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
	Kit.prism_along_x(container, full, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)

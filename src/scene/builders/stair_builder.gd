extends RefCounted
class_name HWStairBuilder
## 3D geometry for the stairs of one level (Phase 3A). Works with HWStairSolver output:
## treads and landings are slabs, risers are vertical boards, stringers are sloped members
## along every flight, and handrails use the solved rail segments and post bases.
##
## Interface (same convention as the other structure builders):
##   static func build(container: Node3D, project: Dictionary, level_id: String,
##     level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}
## Every GeometryInstance3D is tagged hw_layer ("finishes" for treads/risers/handrails,
## "framing" for stringers), hw_roof = false, hw_kind = "stair", hw_id = stair id and
## hw_pickable = true so a click selects the stair. Preview builds skip stairs.
## Member metadata goes through HWMemberLog (tread, landing, riser_board, stringer,
## handrail, handrail_post; system and category "stairs").

const Schema = preload("res://src/core/schema.gd")
const Solver = preload("res://src/core/stair_solver.gd")
const Log = preload("res://src/scene/builders/member_log.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Mats = preload("res://src/scene/materials.gd")

const LYR_FINISHES := "finishes"
const LYR_FRAMING := "framing"
const KIND := "stair"
const MAT_TREAD := "oak-floor"
const MAT_RISER := "plaster"
const MAT_STRINGER := "timber-frame"
const MAT_RAIL := "charcoal-metal"
const TREAD_THICKNESS := 0.045
const LANDING_THICKNESS := 0.08
const RISER_THICKNESS := 0.02
const STRINGER_DEPTH := 0.24
const STRINGER_THICKNESS := 0.045
const RAIL_RADIUS := 0.022
const RAIL_HEIGHT := 0.9

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var fy: float = Schema.level_elevation_m(level)
	for raw in project.get("stairs", []):
		if not (raw is Dictionary):
			continue
		var stair: Dictionary = raw
		if Schema.entity_level_id(project, "stairs", stair) != level_id:
			continue
		var sid := str(stair.get("id", "stair"))
		var sol: Dictionary = Solver.solve(stair)
		if not bool(sol.get("ok", false)):
			missing.append("Stair %s: %s" % [sid, _join_errors(sol.get("errors", []))])
		var treads: Array = sol.get("treads", [])
		var landings: Array = sol.get("landings", [])
		if treads.is_empty() and landings.is_empty():
			if bool(sol.get("ok", true)):
				missing.append("Stair %s: no geometry could be built." % sid)
			continue
		var pos: Array = sol.get("position", [0.0, 0.0])
		var orig := Vector2(float(pos[0]), float(pos[1]))
		var node := Node3D.new()
		node.name = "stair_%s" % sid
		node.position = Vector3(orig.x, fy, orig.y)
		container.add_child(node)
		_build_stair(node, sol, sid, level_id, members, orig)
	return {"members": members, "missing": missing}


static func _join_errors(errors: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for e in errors:
		parts.append(str(e))
	return "; ".join(parts)


static func _local_pt(p: Vector3, orig: Vector2) -> Vector3:
	return Vector3(p.x - orig.x, p.y, p.z - orig.y)


static func _local_plan(corners: PackedVector3Array, orig: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in corners:
		out.append(Vector2(c.x - orig.x, c.z - orig.y))
	return out


static func _span(pts: PackedVector2Array) -> float:
	var longest := 0.0
	var n: int = pts.size()
	for i in n:
		for j in range(i + 1, n):
			longest = maxf(longest, pts[i].distance_to(pts[j]))
	return longest


static func _build_stair(node: Node3D, sol: Dictionary, sid: String, level_id: String, members: Array, orig: Vector2) -> void:
	# Treads.
	var t_idx: int = 0
	for t_v in sol.get("treads", []):
		var t: Dictionary = t_v
		var plan_t: PackedVector2Array = _local_plan(t["corners"], orig)
		var zt: float = float(t["z"])
		_slab(node, plan_t, zt, TREAD_THICKNESS, MAT_TREAD, LYR_FINISHES, sid)
		members.append(Log.lumber("tread:%s:%s:%d" % [level_id, sid, t_idx], "tread", "1x6", _span(plan_t), level_id, "stairs", LYR_FINISHES, false))
		t_idx += 1
	# Landings.
	var l_idx: int = 0
	for l_v in sol.get("landings", []):
		var l: Dictionary = l_v
		var plan_l: PackedVector2Array = _local_plan(l["corners"], orig)
		var zl: float = float(l["z"])
		_slab(node, plan_l, zl, LANDING_THICKNESS, MAT_TREAD, LYR_FINISHES, sid)
		members.append(Log.lumber("landing:%s:%s:%d" % [level_id, sid, l_idx], "landing", "1x6", _span(plan_l), level_id, "stairs", LYR_FINISHES, false))
		l_idx += 1
	# Risers: vertical boards along each step's leading edge.
	var r_idx: int = 0
	for r_v in sol.get("risers", []):
		var riser: Dictionary = r_v
		var ra: Vector3 = _local_pt(riser["a"], orig)
		var rb: Vector3 = _local_pt(riser["b"], orig)
		var h: float = maxf(float(riser["height"]), 0.02)
		var d2 := Vector2(rb.x - ra.x, rb.z - ra.z)
		var length_r: float = d2.length()
		if length_r < 0.02:
			continue
		var yaw: float = atan2(-d2.y, d2.x)
		var mid := Vector3((ra.x + rb.x) * 0.5, ra.y + h * 0.5, (ra.z + rb.z) * 0.5)
		Kit.box(node, Vector3(length_r, h, RISER_THICKNESS), mid, MAT_RISER, LYR_FINISHES, false, KIND, sid, true, Vector3(0.0, yaw, 0.0))
		members.append(Log.lumber("riser:%s:%s:%d" % [level_id, sid, r_idx], "riser_board", "1x6", length_r, level_id, "stairs", LYR_FINISHES, false))
		r_idx += 1
	# Stringers: sloped members along each flight side / centre.
	var s_idx: int = 0
	for line_v in sol.get("stringer_lines", []):
		var line: PackedVector3Array = line_v
		if line.size() < 2:
			continue
		var p0: Vector3 = _local_pt(line[0], orig)
		var p1: Vector3 = _local_pt(line[line.size() - 1], orig)
		var v: Vector3 = p1 - p0
		var length_s: float = v.length()
		if length_s < 0.05:
			continue
		var x_axis: Vector3 = v / length_s
		var hdir := Vector2(x_axis.x, x_axis.z)
		if hdir.length() < 0.0001:
			continue
		hdir = hdir.normalized()
		var z_axis := Vector3(-hdir.y, 0.0, hdir.x)
		var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
		var basis := Basis(x_axis, y_axis, z_axis)
		var mid_s: Vector3 = (p0 + p1) * 0.5 - y_axis * 0.06
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(length_s, STRINGER_DEPTH, STRINGER_THICKNESS)
		mi.mesh = bm
		mi.material_override = Mats.get_material(MAT_STRINGER)
		mi.transform = Transform3D(basis, mid_s)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		Kit.tag(mi, LYR_FRAMING, false, KIND, sid, true)
		node.add_child(mi)
		members.append(Log.lumber("stringer:%s:%s:%d" % [level_id, sid, s_idx], "stringer", "2x10", length_s, level_id, "stairs", LYR_FRAMING, false))
		s_idx += 1
	# Handrails and posts.
	var h_idx: int = 0
	for seg_v in sol.get("handrail_segments", []):
		var seg: Dictionary = seg_v
		var ha: Vector3 = _local_pt(seg["a"], orig)
		var hb: Vector3 = _local_pt(seg["b"], orig)
		var len_h: float = ha.distance_to(hb)
		if len_h < 0.05:
			continue
		Kit.beam_between(node, ha, hb, RAIL_RADIUS, MAT_RAIL, LYR_FINISHES, false, KIND, sid, true, 8)
		members.append(Log.lumber("handrail:%s:%s:%d" % [level_id, sid, h_idx], "handrail", "2x4", len_h, level_id, "stairs", LYR_FINISHES, false))
		h_idx += 1
	var p_idx: int = 0
	for post_v in sol.get("handrail_posts", []):
		var base: Vector3 = _local_pt(post_v, orig)
		Kit.beam_between(node, base, base + Vector3(0.0, RAIL_HEIGHT, 0.0), RAIL_RADIUS * 0.9, MAT_RAIL, LYR_FINISHES, false, KIND, sid, true, 8)
		members.append(Log.lumber("post:%s:%s:%d" % [level_id, sid, p_idx], "handrail_post", "2x4", RAIL_HEIGHT, level_id, "stairs", LYR_FINISHES, false))
		p_idx += 1


static func _cross_y(a: Vector2, b: Vector2, c: Vector2) -> float:
	# Y component of (b - a) x (c - a) for plan points (x, z); positive means CCW from above.
	return (b.y - a.y) * (c.x - a.x) - (b.x - a.x) * (c.y - a.y)


static func _slab(parent: Node3D, pts: PackedVector2Array, y_top: float, thickness: float, mat_id: String, layer: String, sid: String) -> MeshInstance3D:
	## Extrudes a plan polygon (local x/z) between y_top - thickness and y_top with top, bottom
	## and side faces. Used for rectangular and winder treads and for landings.
	if pts.size() < 3:
		return null
	var indices: PackedInt32Array = Geometry2D.triangulate_polygon(pts)
	if indices.is_empty():
		return null
	var y_bot: float = y_top - thickness
	var centroid := Vector2.ZERO
	for p in pts:
		centroid += p
	centroid /= float(pts.size())
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var n: int = pts.size()
	for i in range(0, indices.size(), 3):
		var a: Vector2 = pts[indices[i]]
		var b: Vector2 = pts[indices[i + 1]]
		var c: Vector2 = pts[indices[i + 2]]
		var ccw: bool = _cross_y(a, b, c) >= 0.0
		var ta := Vector3(a.x, y_top, a.y)
		var tb := Vector3(b.x, y_top, b.y)
		var tc := Vector3(c.x, y_top, c.y)
		if ccw:
			verts.append_array(PackedVector3Array([ta, tb, tc]))
		else:
			verts.append_array(PackedVector3Array([ta, tc, tb]))
		normals.append_array(PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP]))
		var ba := Vector3(a.x, y_bot, a.y)
		var bb := Vector3(b.x, y_bot, b.y)
		var bc := Vector3(c.x, y_bot, c.y)
		if ccw:
			verts.append_array(PackedVector3Array([ba, bc, bb]))
		else:
			verts.append_array(PackedVector3Array([ba, bb, bc]))
		normals.append_array(PackedVector3Array([Vector3.DOWN, Vector3.DOWN, Vector3.DOWN]))
	for i in n:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		var edge: Vector2 = p1 - p0
		if edge.length() < 0.0001:
			continue
		var nrm2 := Vector2(edge.y, -edge.x).normalized()
		if nrm2.dot((p0 + p1) * 0.5 - centroid) < 0.0:
			nrm2 = -nrm2
		var nrm := Vector3(nrm2.x, 0.0, nrm2.y)
		var q00 := Vector3(p0.x, y_bot, p0.y)
		var q10 := Vector3(p1.x, y_bot, p1.y)
		var q11 := Vector3(p1.x, y_top, p1.y)
		var q01 := Vector3(p0.x, y_top, p0.y)
		# Winding (q00, q10, q11) gives the normal (-edge.z, 0, edge.x).
		var tri_n := Vector3(-edge.y, 0.0, edge.x)
		if tri_n.dot(nrm) >= 0.0:
			verts.append_array(PackedVector3Array([q00, q10, q11, q00, q11, q01]))
		else:
			verts.append_array(PackedVector3Array([q00, q11, q10, q00, q01, q11]))
		normals.append_array(PackedVector3Array([nrm, nrm, nrm, nrm, nrm, nrm]))
	return Kit.tris_mesh(parent, verts, normals, mat_id, layer, false, KIND, sid, true)

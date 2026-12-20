extends RefCounted
class_name HWFramingBuilder
## Illustrative light-timber framing for one level: floor joists and rim boards, then wall studs,
## top and bottom plates, headers and sills. Every member is an instance in ONE MultiMesh batch
## for the level (shared "timber-frame" material, framing layer, no roof flag, shadows on) and is
## described by deterministic metadata in `members` (see member_log.gd).
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}
## Preview builds skip framing entirely, as in the v1 builder.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const StairSolver = preload("res://src/core/stair_solver.gd")
const Batch = preload("res://src/scene/builders/build_batch.gd")
const Log = preload("res://src/scene/builders/member_log.gd")

const LAYER := "framing"
const MAT := "timber-frame"
## Stairwell framing (Phase 3A): joists are cut clear of the opening plus this trimmer/header
## zone; doubled 2x8 trimmers flank each side along Z and doubled 2x8 header joists close both
## ends along X, overlapping the trimmers at the corners.
const STAIR_CUT_MARGIN := 0.12
const STAIR_MEMBER_SPACING := 0.06

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var fy: float = Schema.level_elevation_m(level)
	var batches: Dictionary = {}
	var ext: Rect2 = Geometry.exterior_bounds(project)

	# Floor joists spanning north-south, cut around stairwell openings on this floor.
	var joist_count: int = int(floor((ext.size.x - 0.4) / 0.6))
	var joist_len: float = ext.size.y - 0.24
	var holes: Array = _stairwell_rects(project, level_id)
	if holes.is_empty():
		# No stairwells: keep the v1 loop byte-identical.
		for i in joist_count + 1:
			var jx: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
			Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(
				Vector3(0.05, 0.19, joist_len), Vector3(jx, fy - 0.18, ext.get_center().y)))
			members.append(Log.lumber("joist:%s:%d" % [level_id, i], "joist", "2x8", joist_len, level_id, "framing", LAYER, false))
	else:
		var jz0: float = ext.position.y + 0.12
		var jz1: float = ext.end.y - 0.12
		for i in joist_count + 1:
			var jx2: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
			var segs: Array = _joist_segments(holes, jx2, jz0, jz1)
			for si in segs.size():
				var seg: Vector2 = segs[si]
				var seg_len: float = seg.y - seg.x
				if seg_len < 0.05:
					continue
				Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(
					Vector3(0.05, 0.19, seg_len), Vector3(jx2, fy - 0.18, (seg.x + seg.y) * 0.5)))
				members.append(Log.lumber("joist:%s:%d:%d" % [level_id, i, si], "joist", "2x8", seg_len, level_id, "framing", LAYER, false))
		_add_stairwell_framing(batches, members, holes, fy, level_id)
	var rim_idx: int = 0
	for side in [-1.0, 1.0]:
		var rpos := Vector3(ext.get_center().x, fy - 0.18, ext.get_center().y + float(side) * (ext.size.y * 0.5 - 0.05))
		Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(Vector3(ext.size.x, 0.2, 0.055), rpos))
		members.append(Log.lumber("rim:%s:%d" % [level_id, rim_idx], "rim", "2x8", ext.size.x, level_id, "framing", LAYER, false))
		rim_idx += 1

	# Wall studs, plates, headers and sills.
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) != level_id:
			continue
		if not Geometry.is_orthogonal(w):
			continue
		var wid := str(w.get("id", ""))
		var a: Vector2 = Geometry.wall_a(w)
		var dir: Vector2 = Geometry.wall_dir(w)
		var length: float = Geometry.wall_len(w)
		var t: float = float(w.get("thickness", 0.12))
		var wall_h: float = float(w.get("height", 3.0))
		var depth: float = t * 0.55
		var horizontal: bool = Geometry.is_horizontal(w)
		var ops: Array = _openings_on_wall(project, wid)
		var spans: Array = []
		for o in ops:
			var sp: Vector2 = Geometry.opening_span(o)
			spans.append(Vector2(sp.x, sp.y))
		var stud_len: float = wall_h - 0.08
		var stud_y: float = fy + 0.04 + stud_len * 0.5
		var s: float = 0.055
		var stud_idx: int = 0
		while s < length - 0.03:
			var blocked: bool = false
			for sp in spans:
				if s > sp.x - 0.045 and s < sp.y + 0.045:
					blocked = true
					break
			if not blocked:
				var p: Vector2 = a + dir * s
				var ssize := Vector3(0.045, stud_len, depth) if horizontal else Vector3(depth, stud_len, 0.045)
				Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(ssize, Vector3(p.x, stud_y, p.y)))
				members.append(Log.lumber("stud:%s:%s:%d" % [level_id, wid, stud_idx], "stud", "2x4", stud_len, level_id, "framing", LAYER, false))
				stud_idx += 1
			s += 0.6
		for sp in spans:
			for edge in [sp.x - 0.035, sp.y + 0.035]:
				if float(edge) > 0.03 and float(edge) < length - 0.03:
					var p2: Vector2 = a + dir * float(edge)
					var ssize2 := Vector3(0.045, stud_len, depth) if horizontal else Vector3(depth, stud_len, 0.045)
					Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(ssize2, Vector3(p2.x, stud_y, p2.y)))
					members.append(Log.lumber("stud:%s:%s:%d" % [level_id, wid, stud_idx], "stud", "2x4", stud_len, level_id, "framing", LAYER, false))
					stud_idx += 1
		# Top plate.
		var top_size := Vector3(length, 0.045, depth) if horizontal else Vector3(depth, 0.045, length)
		var top_pos := Vector3(a.x + dir.x * length * 0.5, fy + wall_h - 0.0225, a.y + dir.y * length * 0.5)
		Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(top_size, top_pos))
		members.append(Log.lumber("plate:%s:%s:top" % [level_id, wid], "plate", "2x4", length, level_id, "framing", LAYER, false))
		# Bottom plate segments around floor-level doors.
		var cursor: float = 0.0
		var bidx: int = 0
		for o in ops:
			if float(o.get("sill", 0.0)) > 0.12:
				continue
			var sp2: Vector2 = Geometry.opening_span(o)
			if sp2.x > cursor + 0.02:
				bidx = _add_plate(batches, members, a, dir, horizontal, cursor, sp2.x, depth, fy, level_id, wid, bidx)
			cursor = maxf(cursor, sp2.y)
		if cursor < length - 0.02:
			bidx = _add_plate(batches, members, a, dir, horizontal, cursor, length, depth, fy, level_id, wid, bidx)
		# Headers and sills over and under openings.
		var hidx: int = 0
		for o in ops:
			var sp3: Vector2 = Geometry.opening_span(o)
			var sill: float = float(o.get("sill", 0.0))
			var top: float = sill + float(o.get("height", 1.0))
			var hdr_len: float = sp3.y - sp3.x + 0.2
			var hs: float = float(o.get("offset", 0.0))
			var hp: Vector2 = a + dir * hs
			var hsize := Vector3(hdr_len, 0.16, depth + 0.015) if horizontal else Vector3(depth + 0.015, 0.16, hdr_len)
			Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(hsize, Vector3(hp.x, fy + top + 0.08, hp.y)))
			members.append(Log.lumber("header:%s:%s:%d" % [level_id, wid, hidx], "header", "2x6", hdr_len, level_id, "framing", LAYER, false))
			if sill > 0.12:
				var ssize3 := Vector3(hdr_len, 0.07, depth + 0.015) if horizontal else Vector3(depth + 0.015, 0.07, hdr_len)
				Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(ssize3, Vector3(hp.x, fy + sill - 0.035, hp.y)))
				members.append(Log.lumber("sill:%s:%s:%d" % [level_id, wid, hidx], "sill", "2x4", hdr_len, level_id, "framing", LAYER, false))
			hidx += 1

	Batch.flush(container, batches, "FramingBatch")
	return {"members": members, "missing": missing}

# ---------------------------------------------------------------------------
# Stairwell openings, trimmers and header joists
# ---------------------------------------------------------------------------

static func _stairwell_rects(project: Dictionary, level_id: String) -> Array:
	## Plan openings in THIS level's floor: stairwells of "up" stairs on the nearest lower level
	## (they cut through this floor) plus "down" stairs on this level (they open this floor).
	var out: Array = []
	var levels: Array = project.get("levels", [])
	var cur_elev: float = Geometry.level_elevation(project, level_id)
	var lower_id := ""
	var lower_elev := -INF
	for lv_v in levels:
		if not (lv_v is Dictionary):
			continue
		var lv: Dictionary = lv_v
		var lid := str(lv.get("id", ""))
		var el: float = Schema.level_elevation_m(lv)
		if lid != level_id and el < cur_elev - 0.05 and el > lower_elev:
			lower_elev = el
			lower_id = lid
	for s_v in project.get("stairs", []):
		if not (s_v is Dictionary):
			continue
		var s: Dictionary = s_v
		var s_lid: String = Schema.entity_level_id(project, "stairs", s)
		var direction := str(s.get("direction", "up"))
		var cuts_here: bool = (direction == "down" and s_lid == level_id) or (direction == "up" and lower_id != "" and s_lid == lower_id)
		if not cuts_here:
			continue
		var solved: Dictionary = StairSolver.solve(s)
		if not bool(solved.get("ok", false)):
			continue
		for r_v in solved.get("stairwell_rects", []):
			var r: Rect2 = r_v
			if r.size.x > 0.05 and r.size.y > 0.05:
				out.append(r)
	out.sort_custom(func(a, b): return (a as Rect2).position.y < (b as Rect2).position.y if absf(a.position.y - b.position.y) > 0.001 else a.position.x < b.position.x)
	return out

static func _joist_segments(holes: Array, jx: float, z0: float, z1: float) -> Array:
	## Remaining spans of one joist after cutting every stairwell opening it crosses.
	var cuts: Array = []
	for h_v in holes:
		var r: Rect2 = h_v
		if jx + 0.025 > r.position.x - STAIR_CUT_MARGIN and jx - 0.025 < r.end.x + STAIR_CUT_MARGIN:
			cuts.append(Vector2(maxf(z0, r.position.y - STAIR_CUT_MARGIN), minf(z1, r.end.y + STAIR_CUT_MARGIN)))
	if cuts.is_empty():
		return [Vector2(z0, z1)]
	cuts.sort_custom(func(a, b): return a.x < b.x)
	var out: Array = []
	var cur: float = z0
	for c_v in cuts:
		var c: Vector2 = c_v
		if c.x > cur + 0.03:
			out.append(Vector2(cur, c.x))
		cur = maxf(cur, c.y)
	if cur < z1 - 0.03:
		out.append(Vector2(cur, z1))
	return out

static func _add_stairwell_framing(batches: Dictionary, members: Array, holes: Array, fy: float, level_id: String) -> void:
	## Doubled trimmers along both Z sides of each opening and doubled header joists across both
	## ends, all 2x8 at the same depth/height as the floor joists.
	var h_idx: int = 0
	for h_v in holes:
		var r: Rect2 = h_v
		var trim_len: float = r.size.y + STAIR_CUT_MARGIN * 2.0
		var head_len: float = r.size.x + STAIR_CUT_MARGIN * 2.0
		var zc: float = r.get_center().y
		var xc: float = r.get_center().x
		for sgn in [-1.0, 1.0]:
			var x_edge: float = r.position.x if float(sgn) < 0.0 else r.end.x
			for k in 2:
				var tx: float = x_edge + float(sgn) * (0.03 + STAIR_MEMBER_SPACING * float(k))
				Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(
					Vector3(0.05, 0.19, trim_len), Vector3(tx, fy - 0.18, zc)))
				members.append(Log.lumber("trimmer:%s:%d:%s%d" % [level_id, h_idx, "w" if float(sgn) < 0.0 else "e", k], "trimmer", "2x8", trim_len, level_id, "framing", LAYER, false))
		for sgn2 in [-1.0, 1.0]:
			var z_edge: float = r.position.y if float(sgn2) < 0.0 else r.end.y
			for k2 in 2:
				var tz: float = z_edge + float(sgn2) * (0.03 + STAIR_MEMBER_SPACING * float(k2))
				Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(
					Vector3(head_len, 0.19, 0.05), Vector3(xc, fy - 0.18, tz)))
				members.append(Log.lumber("header_joist:%s:%d:%s%d" % [level_id, h_idx, "n" if float(sgn2) < 0.0 else "s", k2], "header_joist", "2x8", head_len, level_id, "framing", LAYER, false))
		h_idx += 1

static func _add_plate(batches: Dictionary, members: Array, a: Vector2, dir: Vector2, horizontal: bool, s0: float, s1: float, depth: float, fy: float, level_id: String, wid: String, idx: int) -> int:
	var p: Vector2 = a + dir * ((s0 + s1) * 0.5)
	var l: float = s1 - s0
	if l < 0.02:
		return idx
	var size := Vector3(l, 0.045, depth) if horizontal else Vector3(depth, 0.045, l)
	Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(size, Vector3(p.x, fy + 0.0225, p.y)))
	members.append(Log.lumber("plate:%s:%s:b%d" % [level_id, wid, idx], "plate", "2x4", l, level_id, "framing", LAYER, false))
	return idx + 1

static func _openings_on_wall(project: Dictionary, wall_id: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if str(o.get("wallId", "")) == wall_id:
			out.append(o)
	out.sort_custom(func(x, y): return float(x.get("offset", 0.0)) < float(y.get("offset", 0.0)))
	return out

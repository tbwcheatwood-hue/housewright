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
const Batch = preload("res://src/scene/builders/build_batch.gd")
const Log = preload("res://src/scene/builders/member_log.gd")

const LAYER := "framing"
const MAT := "timber-frame"

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var fy: float = Schema.level_elevation_m(level)
	var batches: Dictionary = {}
	var ext: Rect2 = Geometry.exterior_bounds(project)

	# Floor joists spanning north-south.
	var joist_count: int = int(floor((ext.size.x - 0.4) / 0.6))
	var joist_len: float = ext.size.y - 0.24
	for i in joist_count + 1:
		var jx: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
		Batch.add(batches, MAT, LAYER, false, true, Batch.box_transform(
			Vector3(0.05, 0.19, joist_len), Vector3(jx, fy - 0.18, ext.get_center().y)))
		members.append(Log.lumber("joist:%s:%d" % [level_id, i], "joist", "2x8", joist_len, level_id, "framing", LAYER, false))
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

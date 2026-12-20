extends RefCounted
class_name HWFoundationBuilder
## Foundation and deck-pier builder. Phase 1 keeps the v1 slab-on-grade footprint geometry and
## reports concrete volumes as `members`; Phase 3B extends this file with pier-and-beam,
## full-basement and daylight-walkout foundation types.
##
## Interface: static func build(container: Node3D, project: Dictionary, opts: Dictionary = {})
##   -> {members: Array, missing: Array}

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Log = preload("res://src/scene/builders/member_log.gd")

const LYR_FOUNDATION := "foundation"

static func build(container: Node3D, project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var level_id: String = Schema.first_level_id(project)
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cx: float = ext.get_center().x
	var cz: float = ext.get_center().y
	# Slab on grade.
	var slab_size := Vector3(ext.size.x + 0.28, 0.22, ext.size.y + 0.28)
	Kit.box(container, slab_size, Vector3(cx, 0.12, cz), "concrete", LYR_FOUNDATION, false, "none", "", false)
	members.append(Log.concrete("slab:%s" % level_id, "slab", slab_size.x * slab_size.y * slab_size.z, level_id))
	# Perimeter strip footings.
	var idx: int = 0
	for side in [-1.0, 1.0]:
		var f1 := Vector3(ext.size.x + 0.55, 0.18, 0.42)
		Kit.box(container, f1, Vector3(cx, 0.05, cz + float(side) * (ext.size.y * 0.5 + 0.06)), "concrete", LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("footing:%s:%d" % [level_id, idx], "footing", f1.x * f1.y * f1.z, level_id))
		idx += 1
		var f2 := Vector3(0.42, 0.18, ext.size.y + 0.55)
		Kit.box(container, f2, Vector3(cx + float(side) * (ext.size.x * 0.5 + 0.06), 0.05, cz), "concrete", LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("footing:%s:%d" % [level_id, idx], "footing", f2.x * f2.y * f2.z, level_id))
		idx += 1
	# Deck piers.
	var pidx: int = 0
	for d in project.get("decks", []):
		var b: Rect2 = poly_bounds(d.get("polygon", []))
		if b.size.x <= 0.0 or b.size.y <= 0.0:
			continue
		var xs_d: Array = [b.position.x + 0.34, b.get_center().x, b.end.x - 0.34]
		var zs_d: Array = [b.position.y + 0.38, b.end.y - 0.34]
		for px in xs_d:
			for pz in zs_d:
				var pier_size := Vector3(0.32, 0.22, 0.32)
				Kit.box(container, pier_size, Vector3(float(px), 0.09, float(pz)), "concrete", LYR_FOUNDATION, false, "none", "", false)
				members.append(Log.concrete("pier:%s:%d" % [level_id, pidx], "pier", pier_size.x * pier_size.y * pier_size.z, level_id))
				pidx += 1
	return {"members": members, "missing": missing}

static func poly_bounds(poly: Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var first := Vector2(float(poly[0][0]), float(poly[0][1]))
	var mn: Vector2 = first
	var mx: Vector2 = first
	for p in poly:
		var v := Vector2(float(p[0]), float(p[1]))
		mn = Vector2(minf(mn.x, v.x), minf(mn.y, v.y))
		mx = Vector2(maxf(mx.x, v.x), maxf(mx.y, v.y))
	return Rect2(mn, mx - mn)

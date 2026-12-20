extends RefCounted
class_name HWFoundationBuilder
## Foundation builder for the lowest level of a project (Phase 3B).
##
## The foundation level is the level with the lowest elevation_mm (ties go to the first level).
## Its `foundation_type` field (HWSchema.FOUNDATION_TYPES) selects the construction:
##   slab-on-grade     v1 behaviour: 0.22 m slab on grade + four perimeter strip footings
##   pier-and-beam     crawlspace: concrete piers on a ~2.4 m grid under 2x10 beams
##   full-basement     concrete perimeter walls, four strip footings, a basement slab one
##                     storey below the level floor and the same v1 deck piers
##   daylight-walkout  full basement with the +Z (south / deck) side open: three concrete
##                     walls, timber 6x6 posts and a 2x12 header along the open side, and a
##                     concrete walkout slab that steps 1.6 m out beyond that side
##
## Basement depth: the basement floor sits one storey below the level floor,
##   base_y = level_elevation_m(level) - ceiling_m(level) - floor_thickness_m(level)
## (for the default 300 / 2700 / 300 mm level: 0.30 - 2.70 - 0.30 = -2.70 m world Y).
## The foundation top (underside of the floor above) is level_elevation_m - 0.10 m and the
## basement slab is 0.12 m thick; perimeter walls are 0.25 m concrete on 0.60 x 0.25 m strip
## footings. All geometry is tagged layer "foundation", hw_roof = false, non-pickable (same as
## the v1 slab).
##
## Concrete members use HWMemberLog.concrete ("slab", "footing", "pier", "wall",
## "walkout_slab") and timber members use HWMemberLog.lumber ("beam", "post") with system and
## layer "foundation" so HWTakeoff picks them up. Deck piers keep the v1 ids and layout.
##
## Interface: static func build(container: Node3D, project: Dictionary, opts: Dictionary = {})
##   -> {members: Array, missing: Array}

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Log = preload("res://src/scene/builders/member_log.gd")

const LYR_FOUNDATION := "foundation"
const CONCRETE := "concrete"
const TIMBER := "timber-frame"
const WALL_T := 0.25
const FOOTING_H := 0.25
const FOOTING_W := 0.60
const SLAB_T := 0.12
const TOP_BELOW_FLOOR := 0.10
const PIER_SPACING := 2.4
const WALKOUT_DEPTH := 1.6
const WALKOUT_SIDE := "south"

static func build(container: Node3D, project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var level: Dictionary = foundation_level(project)
	var level_id: String = str(level.get("id", Schema.first_level_id(project)))
	var ftype: String = str(level.get("foundation_type", "slab-on-grade"))
	if not Schema.FOUNDATION_TYPES.has(ftype):
		missing.append("Foundation: unknown foundation type “%s” on %s; using slab-on-grade." % [ftype, level_id])
		ftype = "slab-on-grade"
	match ftype:
		"pier-and-beam":
			_build_pier_and_beam(container, project, level_id, members)
		"full-basement":
			_build_basement(container, project, level_id, members, false)
		"daylight-walkout":
			_build_basement(container, project, level_id, members, true)
		_:
			_build_slab_on_grade(container, project, level_id, members)
	_build_deck_piers(container, project, members)
	return {"members": members, "missing": missing}

static func foundation_level(project: Dictionary) -> Dictionary:
	## Lowest level by elevation_mm (ties: first level in the list).
	var best: Dictionary = {}
	var best_el: float = INF
	for l in project.get("levels", []):
		if l is Dictionary:
			var el: float = Schema.level_elevation_m(l)
			if el < best_el - 0.000001:
				best_el = el
				best = l
	if best.is_empty():
		best = Schema.level_by_id(project, Schema.first_level_id(project))
	if best.is_empty():
		best = Schema.default_level()
	return best

# ---------------------------------------------------------------------------
# Slab on grade (v1 behaviour, demo baseline)
# ---------------------------------------------------------------------------

static func _build_slab_on_grade(container: Node3D, project: Dictionary, level_id: String, members: Array) -> void:
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cx: float = ext.get_center().x
	var cz: float = ext.get_center().y
	# Slab on grade.
	var slab_size := Vector3(ext.size.x + 0.28, 0.22, ext.size.y + 0.28)
	Kit.box(container, slab_size, Vector3(cx, 0.12, cz), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
	members.append(Log.concrete("slab:%s" % level_id, "slab", slab_size.x * slab_size.y * slab_size.z, level_id))
	# Perimeter strip footings.
	var idx: int = 0
	for side in [-1.0, 1.0]:
		var f1 := Vector3(ext.size.x + 0.55, 0.18, 0.42)
		Kit.box(container, f1, Vector3(cx, 0.05, cz + float(side) * (ext.size.y * 0.5 + 0.06)), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("footing:%s:%d" % [level_id, idx], "footing", f1.x * f1.y * f1.z, level_id))
		idx += 1
		var f2 := Vector3(0.42, 0.18, ext.size.y + 0.55)
		Kit.box(container, f2, Vector3(cx + float(side) * (ext.size.x * 0.5 + 0.06), 0.05, cz), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("footing:%s:%d" % [level_id, idx], "footing", f2.x * f2.y * f2.z, level_id))
		idx += 1

# ---------------------------------------------------------------------------
# Pier and beam (crawlspace)
# ---------------------------------------------------------------------------

static func _build_pier_and_beam(container: Node3D, project: Dictionary, level_id: String, members: Array) -> void:
	## Crawlspace foundation: concrete piers on a grid of 2x10 beam lines under the floor.
	## Piers are 0.32 x 0.55 x 0.32 m and the beams sit directly under the floor underside
	## (top of beam = level floor - 0.10 m).
	var level: Dictionary = Schema.level_by_id(project, level_id)
	var fy: float = Schema.level_elevation_m(level)
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cx: float = ext.get_center().x
	var cz: float = ext.get_center().y
	var top_y: float = fy - TOP_BELOW_FLOOR
	var beam_h: float = 0.24
	var beam_w: float = 0.09
	var pier_h: float = 0.55
	var pier_w: float = 0.32
	var z_lines: Array = [ext.position.y + 0.45, ext.end.y - 0.45]
	if ext.size.y >= 4.2:
		z_lines = [ext.position.y + 0.45, cz, ext.end.y - 0.45]
	var xs: Array = []
	var spans: int = maxi(1, int(ceil((ext.size.x - 0.60) / PIER_SPACING)))
	for i in spans + 1:
		xs.append(ext.position.x + 0.30 + (ext.size.x - 0.60) * float(i) / float(spans))
	var beam_y: float = top_y - beam_h * 0.5
	var pier_top: float = top_y - beam_h
	var pier_y: float = pier_top - pier_h * 0.5
	var pidx: int = 0
	var bidx: int = 0
	for zv in z_lines:
		var z: float = float(zv)
		var beam_len: float = ext.size.x + 0.2
		Kit.box(container, Vector3(beam_len, beam_h, beam_w), Vector3(cx, beam_y, z), TIMBER, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.lumber("beam:%s:%d" % [level_id, bidx], "beam", "2x10", beam_len, level_id, "foundation", LYR_FOUNDATION, false))
		bidx += 1
		for xv in xs:
			Kit.box(container, Vector3(pier_w, pier_h, pier_w), Vector3(float(xv), pier_y, z), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
			members.append(Log.concrete("pier:%s:%d" % [level_id, pidx], "pier", pier_w * pier_h * pier_w, level_id))
			pidx += 1

# ---------------------------------------------------------------------------
# Full basement / daylight walkout basement
# ---------------------------------------------------------------------------

static func _build_basement(container: Node3D, project: Dictionary, level_id: String, members: Array, walkout: bool) -> void:
	## Basement storey below the level floor. `walkout` leaves the +Z (south / deck) side open
	## with timber posts, a header beam and a walkout slab stepping out at basement level.
	var level: Dictionary = Schema.level_by_id(project, level_id)
	var fy: float = Schema.level_elevation_m(level)
	var ceiling: float = Schema.level_ceiling_m(level)
	var floor_t: float = Schema.level_floor_thickness_m(level)
	var base_y: float = fy - ceiling - floor_t
	var top_y: float = fy - TOP_BELOW_FLOOR
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var cx: float = ext.get_center().x
	var cz: float = ext.get_center().y
	var wall_bottom: float = base_y - SLAB_T
	var wall_h: float = maxf(0.3, top_y - wall_bottom)
	var wall_cy: float = wall_bottom + wall_h * 0.5
	var foot_cy: float = wall_bottom - FOOTING_H * 0.5
	# Basement slab (top at base_y, one storey below the level floor).
	var slab_size := Vector3(ext.size.x + WALL_T, SLAB_T, ext.size.y + WALL_T)
	Kit.box(container, slab_size, Vector3(cx, base_y - SLAB_T * 0.5, cz), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
	members.append(Log.concrete("slab:%s" % level_id, "slab", slab_size.x * slab_size.y * slab_size.z, level_id))
	# Perimeter footings and walls. The walkout type omits the south (+Z) side.
	var sides: Array = ["north", "south", "west", "east"]
	if walkout:
		sides.erase(WALKOUT_SIDE)
	var fidx: int = 0
	var widx: int = 0
	for side in sides:
		var wall_size: Vector3
		var wall_pos: Vector3
		var foot_size: Vector3
		var foot_pos: Vector3
		if side == "north" or side == "south":
			var z: float = ext.position.y if side == "north" else ext.end.y
			wall_size = Vector3(ext.size.x + WALL_T, wall_h, WALL_T)
			wall_pos = Vector3(cx, wall_cy, z)
			foot_size = Vector3(ext.size.x + FOOTING_W + WALL_T * 0.5, FOOTING_H, FOOTING_W)
			foot_pos = Vector3(cx, foot_cy, z)
		else:
			var x: float = ext.position.x if side == "west" else ext.end.x
			wall_size = Vector3(WALL_T, wall_h, ext.size.y + WALL_T)
			wall_pos = Vector3(x, wall_cy, cz)
			foot_size = Vector3(FOOTING_W, FOOTING_H, ext.size.y + FOOTING_W + WALL_T * 0.5)
			foot_pos = Vector3(x, foot_cy, cz)
		Kit.box(container, foot_size, foot_pos, CONCRETE, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("footing:%s:%d" % [level_id, fidx], "footing", foot_size.x * foot_size.y * foot_size.z, level_id))
		fidx += 1
		Kit.box(container, wall_size, wall_pos, CONCRETE, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.concrete("wall:%s:%d" % [level_id, widx], "wall", wall_size.x * wall_size.y * wall_size.z, level_id))
		widx += 1
	if not walkout:
		return
	# Open walkout side: timber posts standing on the basement slab, header beam at the top.
	var z_open: float = ext.end.y
	var header_h: float = 0.28
	var post_h: float = maxf(0.3, top_y - base_y - header_h)
	var posts: int = maxi(2, int(ceil(ext.size.x / PIER_SPACING)) + 1)
	var pidx: int = 0
	for i in posts:
		var px: float = ext.position.x + ext.size.x * float(i) / float(posts - 1)
		Kit.box(container, Vector3(0.14, post_h, 0.14), Vector3(px, base_y + post_h * 0.5, z_open), TIMBER, LYR_FOUNDATION, false, "none", "", false)
		members.append(Log.lumber("post:%s:%d" % [level_id, pidx], "post", "6x6", post_h, level_id, "foundation", LYR_FOUNDATION, false))
		pidx += 1
	var header_len: float = ext.size.x + 0.3
	Kit.box(container, Vector3(header_len, header_h, 0.14), Vector3(cx, top_y - header_h * 0.5, z_open), TIMBER, LYR_FOUNDATION, false, "none", "", false)
	members.append(Log.lumber("beam:%s:0" % level_id, "beam", "2x12", header_len, level_id, "foundation", LYR_FOUNDATION, false))
	# Walkout slab stepping out from the open side at basement level.
	var out_z0: float = ext.end.y - WALL_T * 0.5
	var out_z1: float = ext.end.y + WALKOUT_DEPTH
	var out_size := Vector3(ext.size.x + WALL_T, SLAB_T, out_z1 - out_z0)
	Kit.box(container, out_size, Vector3(cx, base_y - SLAB_T * 0.5, (out_z0 + out_z1) * 0.5), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
	members.append(Log.concrete("walkout_slab:%s" % level_id, "walkout_slab", out_size.x * out_size.y * out_size.z, level_id))

# ---------------------------------------------------------------------------
# Deck piers (v1 behaviour for every foundation type)
# ---------------------------------------------------------------------------

static func _build_deck_piers(container: Node3D, project: Dictionary, members: Array) -> void:
	var level_id: String = Schema.first_level_id(project)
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
				Kit.box(container, pier_size, Vector3(float(px), 0.09, float(pz)), CONCRETE, LYR_FOUNDATION, false, "none", "", false)
				members.append(Log.concrete("pier:%s:%d" % [level_id, pidx], "pier", pier_size.x * pier_size.y * pier_size.z, level_id))
				pidx += 1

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

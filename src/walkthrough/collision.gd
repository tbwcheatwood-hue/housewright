extends RefCounted
class_name HWCollision
## First-person collision and floor heights derived from the same project as the plan and meshes.
## Doors and openings pass when they reach the floor; glass sliders and windows block.
## Deck railings block; the steps gap opens a way down to the path.
##
## Multi-level (Phase 3A):
##  - `build(project)` returns the legacy flat `rects` (all levels combined, exactly as v1) for
##    old callers, plus `levels` (one entry per level: {id, elevation, house_rect, rects}) and
##    `stairs` (one entry per solvable stair: {id, level_id, base_y, top_y, kind, direction,
##    rise, bounds, walk, flights, half_width, rail_rects}).
##  - `floor_height_at`, `resolve_move` and `spot_blocked` take an optional `reference_y`
##    (the walker's current foot height in world metres). With `NAN` (default) they behave
##    exactly as v1: the flat `rects` block, the exterior footprint is the finished floor and
##    the deck/steps ramp applies. With a numeric `reference_y`:
##      * if the point is on a stair corridor and that ramp height is within one step
##        (STAIR_STEP_MAX) of `reference_y`, the ramp height wins so the walker follows the
##        flight up or down (the floor under the flight never traps the walker);
##      * otherwise floor candidates are every level floor whose plan bounds contain the
##        point, the deck, the steps ramp and grade (0 m); the candidate nearest to
##        `reference_y` wins (so upper floors, stair tops and split-level wings resolve
##        correctly and a step between candidates is smooth);
##      * blocking rects on a followed stair are that stair's handrail edges; elsewhere they
##        are those of the level whose elevation is nearest to `reference_y`, plus a stair's
##        handrail edges while the walker is on that stair (more than 0.25 m above its base
##        for "up" stairs, or below its top for "down" stairs).
##  - Stairs: `HWStairSolver.walk_path` is projected onto the plan. Inside the footprint
##    (plus 0.12 m near the walk line + half width) the floor height is the interpolated ramp
##    height along the nearest walk segment, so climbing/descending is continuous; landings
##    and the top/bottom ends are flat plateaus that meet the adjacent floor.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const StairSolver = preload("res://src/core/stair_solver.gd")
const DEFAULT_RADIUS := 0.24
const WORLD_RADIUS := 26.0
const STAIR_RAIL_THICKNESS := 0.09
const STAIR_END_MARGIN := 0.15
const STAIR_SIDE_MARGIN := 0.12
const STAIR_RAIL_ENTER := 0.25
const STAIR_STEP_MAX := 0.45

static func build(project: Dictionary) -> Dictionary:
	var walls: Array = project.get("walls", [])
	var openings: Array = project.get("openings", [])
	var deck_info: Dictionary = _deck_data(project)
	# --- Legacy flat blocking list: every level's walls, furniture and railings, in the same
	# order as v1 (walls first, then furniture, then railings).
	var rects: Array = []
	rects.append_array(_wall_rects(project, walls, openings, ""))
	rects.append_array(_furniture_rects(project, ""))
	rects.append_array(deck_info["rail_rects"])

	# --- Per-level blocking lists and floor rectangles.
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var levels_raw: Array = project.get("levels", [])
	if levels_raw.is_empty():
		levels_raw = [Schema.default_level()]
	var levels: Array = []
	for lv_v in levels_raw:
		if not (lv_v is Dictionary):
			continue
		var lv: Dictionary = lv_v
		var lid := str(lv.get("id", ""))
		var lb: Rect2 = Geometry.level_bounds(project, lid)
		var house: Rect2 = ext
		if lb.size.x > 0.05 and lb.size.y > 0.05:
			house = lb
		var lrects: Array = []
		lrects.append_array(_wall_rects(project, walls, openings, lid))
		lrects.append_array(_furniture_rects(project, lid))
		lrects.append_array(_railing_rects_for_level(project, lid))
		levels.append({
			"id": lid,
			"elevation": Schema.level_elevation_m(lv),
			"house_rect": house,
			"rects": lrects,
		})

	# --- Stairs: walk line + handrail edges per solvable stair record.
	var stairs: Array = []
	for s_v in project.get("stairs", []):
		if not (s_v is Dictionary):
			continue
		var s: Dictionary = s_v
		var solved: Dictionary = StairSolver.solve(s)
		if not bool(solved.get("ok", false)):
			continue
		var lid_s: String = Schema.entity_level_id(project, "stairs", s)
		var lv_s: Dictionary = Schema.level_by_id(project, lid_s)
		var base_y: float = Schema.level_elevation_m(lv_s) if not lv_s.is_empty() else Schema.FLOOR_Y
		var width: float = float(solved.get("width", 1.0))
		var walk := PackedVector3Array()
		for pt_v in solved.get("walk_path", []):
			var pt: Vector3 = pt_v
			walk.append(Vector3(pt.x, pt.y + base_y, pt.z))
		if walk.size() < 2:
			continue
		var flights: Array = []
		var rail_rects: Array = []
		var half_w: float = width * 0.5
		for fl_v in solved.get("flights", []):
			var fl: Dictionary = fl_v
			var a0: Vector3 = fl["start"]
			var b0: Vector3 = fl["end"]
			var a := Vector3(a0.x, a0.y + base_y, a0.z)
			var b := Vector3(b0.x, b0.y + base_y, b0.z)
			flights.append({"a": a, "b": b})
			var d2 := Vector2(b.x - a.x, b.z - a.z)
			if d2.length_squared() < 0.000001:
				continue
			d2 = d2.normalized()
			var n2 := Vector2(-d2.y, d2.x) * half_w
			for sgn in [-1.0, 1.0]:
				var p0 := Vector2(a.x, a.z) + n2 * float(sgn)
				var p1 := Vector2(b.x, b.z) + n2 * float(sgn)
				rail_rects.append(_segment_rect(p0, p1, STAIR_RAIL_THICKNESS))
		var sb: Rect2 = solved.get("bounds", Rect2())
		var rise: float = float(solved.get("rise", 0.0))
		var direction := str(solved.get("direction", "up"))
		stairs.append({
			"id": str(solved.get("id", "")),
			"level_id": lid_s,
			"base_y": base_y,
			"top_y": base_y + (rise if direction == "up" else -rise),
			"kind": str(solved.get("kind", "straight")),
			"direction": direction,
			"rise": rise,
			"bounds": sb,
			"walk": walk,
			"flights": flights,
			"half_width": half_w,
			"rail_rects": rail_rects,
		})

	return {
		"project": project,
		"rects": rects,
		"deck_poly": deck_info["deck_poly"],
		"steps": deck_info["steps"],
		"house_rect": ext,
		"radius": DEFAULT_RADIUS,
		"world_radius": WORLD_RADIUS,
		"floor_y": Schema.FLOOR_Y,
		"deck_y": Schema.DECK_Y,
		"levels": levels,
		"stairs": stairs,
	}

# ---------------------------------------------------------------------------
# Blocking rectangles
# ---------------------------------------------------------------------------

static func _wall_rects(project: Dictionary, walls: Array, openings: Array, level_id: String) -> Array:
	## Walls with gaps for passable floor-level doors. `level_id == ""` keeps every wall.
	var rects: Array = []
	for w in walls:
		if not (w is Dictionary):
			continue
		if level_id != "" and Schema.entity_level_id(project, "walls", w) != level_id:
			continue
		var a := Geometry.wall_a(w)
		var b := Geometry.wall_b(w)
		if not Geometry.is_orthogonal(w):
			# Unsupported layouts stay conservatively blocking.
			rects.append(_segment_rect(a, b, float(w.get("thickness", 0.12)) + 0.06))
			continue
		var t: float = float(w.get("thickness", 0.12))
		var length := Geometry.wall_len(w)
		var dir := Geometry.wall_dir(w)
		var gaps: Array = []
		for o in openings:
			if str(o.get("wallId", "")) != str(w.get("id", "")):
				continue
			var kind := str(o.get("kind", "window"))
			var passable: bool = kind in ["door", "opening"] and float(o.get("sill", 0.0)) <= 0.18 and float(o.get("width", 0.0)) >= 0.65
			if not passable:
				continue
			var span := Geometry.opening_span(o)
			var g0: float = clampf(span.x + 0.045, 0.0, length)
			var g1: float = clampf(span.y - 0.045, 0.0, length)
			if g1 - g0 >= 0.5:
				gaps.append(Vector2(g0, g1))
		gaps.sort_custom(func(x, y): return x.x < y.x)
		var cursor := 0.0
		for g in gaps:
			if g.x > cursor + 0.01:
				_add_wall_rect(rects, a, dir, cursor, g.x, t)
			cursor = maxf(cursor, g.y)
		if cursor < length - 0.01:
			_add_wall_rect(rects, a, dir, cursor, length, t)
	return rects

static func _furniture_rects(project: Dictionary, level_id: String) -> Array:
	## Floor-standing solid furniture only (rugs and elevated items never block).
	var rects: Array = []
	for f in project.get("furniture", []):
		if not (f is Dictionary):
			continue
		if level_id != "" and Schema.entity_level_id(project, "furniture", f) != level_id:
			continue
		if not bool(f.get("collision", true)) or str(f.get("type", "")) == "rug" or float(f.get("elevation", 0.0)) >= 0.2:
			continue
		var poly := Geometry.furniture_footprint(f)
		if poly.size() < 4:
			continue
		var mn: Vector2 = poly[0]
		var mx: Vector2 = poly[0]
		for p in poly:
			mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
			mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
		rects.append(Rect2(mn, mx - mn))
	return rects

static func _railing_rects_for_level(project: Dictionary, level_id: String) -> Array:
	var rects: Array = []
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		if level_id != "" and Schema.entity_level_id(project, "decks", d) != level_id:
			continue
		for rail in d.get("railings", []):
			var ra := Vector2(float(rail["a"][0]), float(rail["a"][1]))
			var rb := Vector2(float(rail["b"][0]), float(rail["b"][1]))
			rects.append(_segment_rect(ra, rb, 0.16))
	return rects

static func _deck_data(project: Dictionary) -> Dictionary:
	var deck_poly := PackedVector2Array()
	var steps: Dictionary = {}
	var rail_rects: Array = []
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		var poly: Array = d.get("polygon", [])
		for p in poly:
			deck_poly.append(Vector2(float(p[0]), float(p[1])))
		if steps.is_empty() and d.has("steps"):
			steps = d.get("steps", {})
		for rail in d.get("railings", []):
			var ra := Vector2(float(rail["a"][0]), float(rail["a"][1]))
			var rb := Vector2(float(rail["b"][0]), float(rail["b"][1]))
			rail_rects.append(_segment_rect(ra, rb, 0.16))
	return {"deck_poly": deck_poly, "steps": steps, "rail_rects": rail_rects}

static func _add_wall_rect(rects: Array, a: Vector2, dir: Vector2, from_d: float, to_d: float, thickness: float) -> void:
	var p0 := a + dir * from_d
	var p1 := a + dir * to_d
	var half: float = thickness * 0.5
	if absf(dir.x) > 0.5: # horizontal wall, extends in X
		rects.append(Rect2(minf(p0.x, p1.x), p0.y - half, absf(p1.x - p0.x), thickness))
	else:
		rects.append(Rect2(p0.x - half, minf(p0.y, p1.y), thickness, absf(p1.y - p0.y)))

static func _segment_rect(a: Vector2, b: Vector2, thickness: float) -> Rect2:
	var half := thickness * 0.5
	var mn := Vector2(minf(a.x, b.x) - half, minf(a.y, b.y) - half)
	var mx := Vector2(maxf(a.x, b.x) + half, maxf(a.y, b.y) + half)
	return Rect2(mn, mx - mn)

static func _closest_on_rect(p: Vector2, r: Rect2) -> Vector2:
	return Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))

static func _push_out(p: Vector2, radius: float, rects: Array) -> Vector2:
	var pos := p
	for _pass in 2:
		for r in rects:
			var closest: Vector2 = _closest_on_rect(pos, r)
			var diff: Vector2 = pos - closest
			var d2: float = diff.length_squared()
			if d2 >= radius * radius:
				continue
			if d2 > 0.000001:
				var d: float = sqrt(d2)
				pos = closest + diff / d * radius
			else:
				# Centre is inside the rectangle: exit along the smallest penetration.
				var left: float = pos.x - r.position.x
				var right: float = r.end.x - pos.x
				var top: float = pos.y - r.position.y
				var bottom: float = r.end.y - pos.y
				var m: float = minf(minf(left, right), minf(top, bottom))
				if m == left:
					pos.x = r.position.x - radius
				elif m == right:
					pos.x = r.end.x + radius
				elif m == top:
					pos.y = r.position.y - radius
				else:
					pos.y = r.end.y + radius
	return pos

# ---------------------------------------------------------------------------
# Blocking queries
# ---------------------------------------------------------------------------

static func _active_level(world: Dictionary, reference_y: float) -> Dictionary:
	## Level whose finished floor is nearest to reference_y (empty when none).
	var best: Dictionary = {}
	var best_d := INF
	for lv_v in world.get("levels", []):
		var lv: Dictionary = lv_v
		var d: float = absf(float(lv.get("elevation", 0.0)) - reference_y)
		if d < best_d:
			best_d = d
			best = lv
	return best

static func _stair_follow(world: Dictionary, position: Vector2, reference_y: float) -> Dictionary:
	## The stair whose ramp the walker can follow: position on its corridor and the ramp
	## height within one step of the walker's foot. Empty when none.
	if not world.has("stairs"):
		return {}
	var best: Dictionary = {}
	var best_d: float = STAIR_STEP_MAX
	for st_v in world.get("stairs", []):
		var st: Dictionary = st_v
		var sh: float = _stair_height_at(st, position)
		if is_nan(sh):
			continue
		var d: float = absf(sh - reference_y)
		if d <= best_d:
			best_d = d
			best = st
	return best

static func _stair_rails_active(stair: Dictionary, reference_y: float) -> bool:
	var base_y: float = float(stair.get("base_y", 0.0))
	var rise: float = float(stair.get("rise", 0.0))
	if str(stair.get("direction", "up")) == "up":
		return reference_y > base_y + STAIR_RAIL_ENTER and reference_y <= base_y + rise + STAIR_END_MARGIN
	return reference_y < base_y - STAIR_RAIL_ENTER and reference_y >= base_y - rise - STAIR_END_MARGIN

static func _rects_for(world: Dictionary, level_id: String, reference_y: float) -> Array:
	## Blocking rectangles for one level plus active stair handrail edges.
	var lv: Dictionary = {}
	for lv_v in world.get("levels", []):
		if str((lv_v as Dictionary).get("id", "")) == level_id:
			lv = lv_v
			break
	var out: Array = []
	if lv.is_empty():
		out.append_array(world.get("rects", []))
	else:
		out.append_array(lv.get("rects", []))
	for st_v in world.get("stairs", []):
		var st: Dictionary = st_v
		if str(st.get("level_id", "")) != level_id and not lv.is_empty():
			continue
		if _stair_rails_active(st, reference_y):
			out.append_array(st.get("rail_rects", []))
	return out

static func spot_blocked(world: Dictionary, position: Vector2, radius: float = DEFAULT_RADIUS, reference_y: float = NAN) -> bool:
	var rects: Array = []
	if is_nan(reference_y) or not world.has("levels"):
		rects = world.get("rects", [])
	else:
		var fst: Dictionary = _stair_follow(world, position, reference_y)
		if not fst.is_empty():
			rects = fst.get("rail_rects", [])
		else:
			var lv: Dictionary = _active_level(world, reference_y)
			if lv.is_empty():
				rects = world.get("rects", [])
			else:
				rects = _rects_for(world, str(lv.get("id", "")), reference_y)
	for r in rects:
		var closest: Vector2 = _closest_on_rect(position, r)
		if position.distance_squared_to(closest) < radius * radius - 0.000001:
			return true
	return false

static func resolve_move(world: Dictionary, position: Vector2, delta: Vector2, radius: float = DEFAULT_RADIUS, reference_y: float = NAN) -> Vector2:
	if world.is_empty() or delta.length_squared() < 0.0000001:
		return position
	var rects: Array = []
	if is_nan(reference_y) or not world.has("levels"):
		rects = world.get("rects", [])
	else:
		var fst: Dictionary = _stair_follow(world, position, reference_y)
		if not fst.is_empty():
			rects = fst.get("rail_rects", [])
		else:
			var lv: Dictionary = _active_level(world, reference_y)
			if lv.is_empty():
				rects = world.get("rects", [])
			else:
				rects = _rects_for(world, str(lv.get("id", "")), reference_y)
	var pos := _push_out(position, radius, rects)
	var dist := delta.length()
	var steps: int = maxi(1, int(ceil(dist / 0.045)))
	var step := delta / float(steps)
	for _i in steps:
		# Axis-separated substeps give smooth sliding along walls and door jambs.
		var try_x := _push_out(Vector2(pos.x + step.x, pos.y), radius, rects)
		if absf(try_x.x - (pos.x + step.x)) < 0.002 and try_x.distance_to(Vector2(pos.x, pos.y)) > 0.0005:
			pos = try_x
		elif absf(step.x) > 0.0:
			# Try a reduced X slide; keeps motion smooth at a corner.
			var reduced := _push_out(Vector2(pos.x + step.x * 0.35, pos.y), radius, rects)
			if absf(reduced.x - (pos.x + step.x * 0.35)) < 0.002:
				pos = reduced
		var try_y := _push_out(Vector2(pos.x, pos.y + step.y), radius, rects)
		if absf(try_y.y - (pos.y + step.y)) < 0.002:
			pos = try_y
		else:
			var reduced_y := _push_out(Vector2(pos.x, pos.y + step.y * 0.35), radius, rects)
			if absf(reduced_y.y - (pos.y + step.y * 0.35)) < 0.002:
				pos = reduced_y
	# Soft circular site boundary.
	var limit: float = float(world.get("world_radius", WORLD_RADIUS))
	if pos.length() > limit:
		pos = pos.normalized() * limit
	return pos

static func point_in_polygon(p: Vector2, poly: PackedVector2Array) -> bool:
	var inside := false
	var n := poly.size()
	if n < 3:
		return false
	var j := n - 1
	for i in n:
		var pi := poly[i]
		var pj := poly[j]
		if ((pi.y > p.y) != (pj.y > p.y)) and (p.x < (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y + 0.00000001) + pi.x):
			inside = not inside
		j = i
	return inside

# ---------------------------------------------------------------------------
# Floor heights
# ---------------------------------------------------------------------------

static func _deck_or_steps_height(world: Dictionary, position: Vector2) -> float:
	## Deck surface, steps ramp or NAN when the point is not on either.
	var steps: Dictionary = world.get("steps", {})
	if not steps.is_empty():
		var sx: float = float(steps.get("x", 0.0))
		var sz: float = float(steps.get("z", 0.0))
		var half_w: float = float(steps.get("width", 1.8)) * 0.5
		var count: int = int(steps.get("count", 3))
		var depth: float = float(steps.get("depth", 0.32))
		if position.x >= sx - half_w - 0.02 and position.x <= sx + half_w + 0.02 and position.y >= sz - 0.02 and position.y <= sz + count * depth:
			var t := clampf((position.y - sz) / maxf(0.001, count * depth), 0.0, 1.0)
			return lerpf(float(world.get("deck_y", Schema.DECK_Y)), 0.0, t)
	var poly: PackedVector2Array = world.get("deck_poly", PackedVector2Array())
	if poly.size() >= 3 and point_in_polygon(position, poly):
		return float(world.get("deck_y", Schema.DECK_Y))
	return NAN

static func _stair_height_at(stair: Dictionary, position: Vector2) -> float:
	## Ramp/landing height of one stair at plan point `position` (world y), or NAN when off it.
	var bounds: Rect2 = stair.get("bounds", Rect2())
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return NAN
	if not bounds.grow(STAIR_END_MARGIN).has_point(position):
		return NAN
	var walk: PackedVector3Array = stair.get("walk", PackedVector3Array())
	if walk.size() < 2:
		return NAN
	var limit: float = float(stair.get("half_width", 0.5)) + STAIR_SIDE_MARGIN
	var best_d := INF
	var best_y := NAN
	for i in range(walk.size() - 1):
		var a: Vector3 = walk[i]
		var b: Vector3 = walk[i + 1]
		var a2 := Vector2(a.x, a.z)
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var l2 := ab.length_squared()
		if l2 < 0.000001:
			continue
		var t: float = clampf((position - a2).dot(ab) / l2, 0.0, 1.0)
		var q := a2 + ab * t
		var d := position.distance_to(q)
		if d <= limit and d < best_d:
			best_d = d
			best_y = lerpf(a.y, b.y, t)
	return best_y

static func floor_height_at(world: Dictionary, position: Vector2, reference_y: float = NAN) -> float:
	if world.is_empty():
		return 0.0
	if is_nan(reference_y) or not world.has("levels"):
		# Legacy behaviour (v1): exterior footprint -> finished floor, steps, deck, else grade.
		var ext: Rect2 = world.get("house_rect", Rect2(-6.6, -3.9, 13.2, 7.8))
		if ext.grow(0.02).has_point(position):
			return float(world.get("floor_y", Schema.FLOOR_Y))
		var special: float = _deck_or_steps_height(world, position)
		if not is_nan(special):
			return special
		return 0.0
	# On a stair corridor within one step of the walker: follow the ramp.
	var fst: Dictionary = _stair_follow(world, position, reference_y)
	if not fst.is_empty():
		return _stair_height_at(fst, position)
	# Multi-level: candidate heights, nearest to the walker's current foot height wins.
	var candidates: Array = [0.0]
	var deck_h: float = _deck_or_steps_height(world, position)
	if not is_nan(deck_h):
		candidates.append(deck_h)
	for lv_v in world.get("levels", []):
		var lv: Dictionary = lv_v
		var hr: Rect2 = lv.get("house_rect", Rect2())
		if hr.size.x > 0.0 and hr.size.y > 0.0 and hr.grow(0.02).has_point(position):
			candidates.append(float(lv.get("elevation", 0.0)))
	for st_v in world.get("stairs", []):
		var sh: float = _stair_height_at(st_v, position)
		if not is_nan(sh):
			candidates.append(sh)
	var best: float = 0.0
	var best_d := INF
	for c_v in candidates:
		var c: float = float(c_v)
		var d: float = absf(c - reference_y)
		if d < best_d - 0.000001:
			best_d = d
			best = c
	return best

extends RefCounted
class_name HWCollision
## First-person collision and floor heights derived from the same project as the plan and meshes.
## Doors and openings pass when they reach the floor; glass sliders and windows block.
## Deck railings block; the steps gap opens a way down to the path.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const DEFAULT_RADIUS := 0.24
const WORLD_RADIUS := 26.0

static func build(project: Dictionary) -> Dictionary:
	var rects: Array = []
	var walls: Array = project.get("walls", [])
	var openings: Array = project.get("openings", [])
	# --- Walls with gaps for passable floor-level doors.
	for w in walls:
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

	# --- Furniture (floor-standing solid items only).
	for f in project.get("furniture", []):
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

	# --- Deck railings.
	var deck_poly := PackedVector2Array()
	var steps: Dictionary = {}
	for d in project.get("decks", []):
		var poly: Array = d.get("polygon", [])
		for p in poly:
			deck_poly.append(Vector2(float(p[0]), float(p[1])))
		if steps.is_empty() and d.has("steps"):
			steps = d.get("steps", {})
		for rail in d.get("railings", []):
			var ra := Vector2(float(rail["a"][0]), float(rail["a"][1]))
			var rb := Vector2(float(rail["b"][0]), float(rail["b"][1]))
			rects.append(_segment_rect(ra, rb, 0.16))

	var ext := Geometry.exterior_bounds(project)
	return {
		"project": project,
		"rects": rects,
		"deck_poly": deck_poly,
		"steps": steps,
		"house_rect": ext,
		"radius": DEFAULT_RADIUS,
		"world_radius": WORLD_RADIUS,
		"floor_y": Schema.FLOOR_Y,
		"deck_y": Schema.DECK_Y,
	}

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

static func spot_blocked(world: Dictionary, position: Vector2, radius: float = DEFAULT_RADIUS) -> bool:
	var rects: Array = world.get("rects", [])
	for r in rects:
		var closest: Vector2 = _closest_on_rect(position, r)
		if position.distance_squared_to(closest) < radius * radius - 0.000001:
			return true
	return false

static func resolve_move(world: Dictionary, position: Vector2, delta: Vector2, radius: float = DEFAULT_RADIUS) -> Vector2:
	if world.is_empty() or delta.length_squared() < 0.0000001:
		return position
	var rects: Array = world.get("rects", [])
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

static func floor_height_at(world: Dictionary, position: Vector2) -> float:
	var ext: Rect2 = world.get("house_rect", Rect2(-6.6, -3.9, 13.2, 7.8))
	if ext.grow(0.02).has_point(position):
		return float(world.get("floor_y", Schema.FLOOR_Y))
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
	return 0.0

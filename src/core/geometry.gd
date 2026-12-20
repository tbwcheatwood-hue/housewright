extends RefCounted
class_name HWGeometry
## Pure plan geometry, edit helpers, room derivation and validation.
## Everything here works on plain project dictionaries (no scene nodes, no store).

const Schema = preload("res://src/core/schema.gd")

const EPS := 0.0001
const MIN_END_CLEARANCE := 0.12
const SQFT_PER_M2 := 10.7639104167
const FEET_PER_M := 3.280839895
const INCHES_PER_M := 39.37007874
const SQM_PER_SQFT := 0.09290304

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

static func wall_a(w: Dictionary) -> Vector2:
	return Vector2(float(w["a"][0]), float(w["a"][1]))

static func wall_b(w: Dictionary) -> Vector2:
	return Vector2(float(w["b"][0]), float(w["b"][1]))

static func wall_len(w: Dictionary) -> float:
	return wall_a(w).distance_to(wall_b(w))

static func wall_dir(w: Dictionary) -> Vector2:
	var d := wall_b(w) - wall_a(w)
	return d.normalized() if d.length() > EPS else Vector2.RIGHT

static func wall_left(w: Dictionary) -> Vector2:
	## Unit normal to the left of a->b in plan space (for an east wall: north).
	var d := wall_dir(w)
	return Vector2(d.y, -d.x)

static func is_horizontal(w: Dictionary) -> bool:
	return absf(float(w["a"][1]) - float(w["b"][1])) < 0.01

static func is_vertical(w: Dictionary) -> bool:
	return absf(float(w["a"][0]) - float(w["b"][0])) < 0.01

static func is_orthogonal(w: Dictionary) -> bool:
	return is_horizontal(w) or is_vertical(w)

static func wall_rect(w: Dictionary) -> Rect2:
	## Axis-aligned footprint for orthogonal walls. Non-orthogonal walls get a bounding box.
	var a := wall_a(w)
	var b := wall_b(w)
	var t := float(w.get("thickness", 0.12))
	if is_horizontal(w):
		return Rect2(minf(a.x, b.x), a.y - t * 0.5, absf(b.x - a.x), t)
	if is_vertical(w):
		return Rect2(a.x - t * 0.5, minf(a.y, b.y), t, absf(b.y - a.y))
	var mn := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(t, t) * 0.5
	var mx := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(t, t) * 0.5
	return Rect2(mn, mx - mn)

static func find_wall(project: Dictionary, id: String) -> Dictionary:
	for w in project.get("walls", []):
		if str(w.get("id", "")) == id:
			return w
	return {}

static func find_opening(project: Dictionary, id: String) -> Dictionary:
	for o in project.get("openings", []):
		if str(o.get("id", "")) == id:
			return o
	return {}

static func find_furniture(project: Dictionary, id: String) -> Dictionary:
	for f in project.get("furniture", []):
		if str(f.get("id", "")) == id:
			return f
	return {}

static func find_room(project: Dictionary, id: String) -> Dictionary:
	for r in project.get("rooms", []):
		if str(r.get("id", "")) == id:
			return r
	return {}

static func find_camera(project: Dictionary, id: String) -> Dictionary:
	for c in project.get("cameras", []):
		if str(c.get("id", "")) == id:
			return c
	return {}

static func opening_span(o: Dictionary) -> Vector2:
	var half := float(o.get("width", 0.9)) * 0.5
	var off := float(o.get("offset", 0.0))
	return Vector2(off - half, off + half)

static func opening_center(project: Dictionary, o: Dictionary) -> Vector2:
	var w := find_wall(project, str(o.get("wallId", "")))
	if w.is_empty():
		return Vector2.ZERO
	return wall_a(w) + wall_dir(w) * float(o.get("offset", 0.0))

static func opening_world_span(project: Dictionary, o: Dictionary) -> Array:
	## Returns [pointA, pointB] along the host wall for the opening's clear width.
	var w := find_wall(project, str(o.get("wallId", "")))
	if w.is_empty():
		return [Vector2.ZERO, Vector2.ZERO]
	var span := opening_span(o)
	var a := wall_a(w)
	var d := wall_dir(w)
	return [a + d * span.x, a + d * span.y]

static func project_orthogonal(project: Dictionary) -> bool:
	for w in project.get("walls", []):
		if not is_orthogonal(w):
			return false
	return true

static func exterior_bounds(project: Dictionary) -> Rect2:
	## Bounding box of exterior wall centre lines, used by the roof and site helpers.
	var has := false
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for w in project.get("walls", []):
		if str(w.get("kind", "exterior")) != "exterior":
			continue
		for p in [wall_a(w), wall_b(w)]:
			mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
			mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
			has = true
	if not has:
		for w in project.get("walls", []):
			for p in [wall_a(w), wall_b(w)]:
				mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
				mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	if not has and project.get("walls", []).is_empty():
		return Rect2(-6.6, -3.9, 13.2, 7.8)
	return Rect2(mn, mx - mn)

static func walls_for_level(project: Dictionary, level_id: String) -> Array:
	## Walls that belong to one level. An empty level id returns every wall.
	if level_id == "":
		return project.get("walls", [])
	var out: Array = []
	for w in project.get("walls", []):
		if w is Dictionary and Schema.entity_level_id(project, "walls", w) == level_id:
			out.append(w)
	return out

static func level_ids(project: Dictionary) -> Array:
	## Level ids in project order; falls back to the default level when a project has none.
	var ids: Array = []
	for l in project.get("levels", []):
		if l is Dictionary:
			var lid := str(l.get("id", ""))
			if lid != "" and not ids.has(lid):
				ids.append(lid)
	if ids.is_empty():
		ids.append(Schema.first_level_id(project))
	return ids

static func level_bounds(project: Dictionary, level_id: String) -> Rect2:
	## Bounding box of the wall centre lines on one level (empty Rect2 when the level has no walls).
	var has := false
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for w in walls_for_level(project, level_id):
		for p in [wall_a(w), wall_b(w)]:
			mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
			mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
			has = true
	return Rect2(mn, mx - mn) if has else Rect2()

static func level_elevation(project: Dictionary, level_id: String) -> float:
	## Finished floor height of a level in world metres; FLOOR_Y when the level is unknown.
	var level: Dictionary = Schema.level_by_id(project, level_id)
	if level.is_empty():
		return Schema.FLOOR_Y
	return Schema.level_elevation_m(level)

static func polygon_area(points: Array) -> float:
	var n := points.size()
	if n < 3:
		return 0.0
	var acc := 0.0
	for i in n:
		var p: Array = points[i]
		var q: Array = points[(i + 1) % n]
		acc += float(p[0]) * float(q[1]) - float(q[0]) * float(p[1])
	return absf(acc) * 0.5

static func polygon_centroid(points: Array) -> Vector2:
	var acc := Vector2.ZERO
	for p in points:
		acc += Vector2(float(p[0]), float(p[1]))
	return acc / maxf(1.0, float(points.size()))

# ---------------------------------------------------------------------------
# Room derivation: exact face-grid decomposition + flood fill (orthogonal plans)
# ---------------------------------------------------------------------------

static func _unique_sorted(values: Array, tolerance: float = 0.0006) -> Array:
	var arr := values.duplicate()
	arr.sort()
	var out: Array = []
	for v in arr:
		var fv := float(v)
		if out.is_empty() or absf(fv - float(out[out.size() - 1])) > tolerance:
			out.append(fv)
	return out

static func _interval_index(coords: Array, value: float) -> int:
	## Index of the interval [coords[i], coords[i+1]) that contains value, or -1.
	for i in range(coords.size() - 1):
		if value >= float(coords[i]) - EPS and value < float(coords[i + 1]) - EPS:
			return i
	return -1

static func _point_in_wall_rect(p: Vector2, rect: Rect2) -> bool:
	# Shrink very slightly so a point exactly on a face counts as outside the wall.
	return p.x > rect.position.x + 0.0002 and p.x < rect.end.x - 0.0002 and p.y > rect.position.y + 0.0002 and p.y < rect.end.y - 0.0002

static func compute_rooms(project: Dictionary, level_id: String = "") -> Dictionary:
	## Derives rooms by flood fill. An empty level_id uses every wall and room (legacy behaviour);
	## a level id uses only the walls, rooms and decks of that level.
	var walls: Array = walls_for_level(project, level_id)
	var rooms: Array = []
	for r in project.get("rooms", []):
		if r is Dictionary and (level_id == "" or Schema.entity_level_id(project, "rooms", r) == level_id):
			rooms.append(r)
	var result := {
		"ok": true,
		"orthogonal": true,
		"rooms": [],
		"totalAreaM2": 0.0,
		"totalAreaFt2": 0.0,
		"deckAreaM2": 0.0,
		"deckAreaFt2": 0.0,
		"issues": [],
	}
	for d in project.get("decks", []):
		if d is Dictionary and (level_id == "" or Schema.entity_level_id(project, "decks", d) == level_id):
			result["deckAreaM2"] += polygon_area(d.get("polygon", []))
	result["deckAreaFt2"] = result["deckAreaM2"] * SQFT_PER_M2

	if walls.is_empty():
		result["ok"] = false
		result["issues"].append({"code": "no_walls", "message": "Add walls to close a room.", "severity": "error", "objectIds": []})
		return result

	for w in walls:
		if not is_orthogonal(w):
			result["orthogonal"] = false
			result["ok"] = false
			result["issues"].append({
				"code": "wall_not_orthogonal",
				"message": "%s is angled. Room areas need straight, square walls." % str(w.get("name", w.get("id", "A wall"))),
				"severity": "error",
				"objectIds": [str(w.get("id", ""))],
			})
	if not result["orthogonal"]:
		return result

	var xs: Array = []
	var zs: Array = []
	for w in walls:
		var a := wall_a(w)
		var b := wall_b(w)
		var t := float(w.get("thickness", 0.12))
		xs.append(a.x)
		xs.append(b.x)
		zs.append(a.y)
		zs.append(b.y)
		if is_vertical(w):
			xs.append(a.x - t * 0.5)
			xs.append(a.x + t * 0.5)
		if is_horizontal(w):
			zs.append(a.y - t * 0.5)
			zs.append(a.y + t * 0.5)
	xs = _unique_sorted(xs)
	zs = _unique_sorted(zs)
	var nx: int = xs.size() - 1
	var nz: int = zs.size() - 1
	if nx <= 0 or nz <= 0:
		result["ok"] = false
		result["issues"].append({"code": "degenerate_grid", "message": "The plan has no measurable floor area.", "severity": "error", "objectIds": []})
		return result
	var rects: Array = []
	for w in walls:
		rects.append(wall_rect(w))

	var blocked: Array = []
	blocked.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			var cx: float = (float(xs[ix]) + float(xs[ix + 1])) * 0.5
			var cz: float = (float(zs[iz]) + float(zs[iz + 1])) * 0.5
			var p := Vector2(cx, cz)
			var is_blocked := false
			for r in rects:
				if _point_in_wall_rect(p, r):
					is_blocked = true
					break
			blocked[iz * nx + ix] = is_blocked

	var comp: Array = []
	comp.resize(nx * nz)
	comp.fill(-1)
	var comp_areas: Array = []
	var comp_cells: Array = []
	for iz in nz:
		for ix in nx:
			var idx := iz * nx + ix
			if blocked[idx] or comp[idx] != -1:
				continue
			var cid: int = comp_areas.size()
			comp_areas.append(0.0)
			comp_cells.append([])
			var queue: Array = [idx]
			comp[idx] = cid
			var head := 0
			while head < queue.size():
				var cur: int = queue[head]
				head += 1
				var cx_i: int = cur % nx
				var cz_i: int = cur / nx
				var cell := Rect2(float(xs[cx_i]), float(zs[cz_i]), float(xs[cx_i + 1]) - float(xs[cx_i]), float(zs[cz_i + 1]) - float(zs[cz_i]))
				comp_areas[cid] += cell.size.x * cell.size.y
				comp_cells[cid].append(cell)
				for nb in [[cx_i - 1, cz_i], [cx_i + 1, cz_i], [cx_i, cz_i - 1], [cx_i, cz_i + 1]]:
					var nxi: int = nb[0]
					var nzi: int = nb[1]
					if nxi < 0 or nzi < 0 or nxi >= nx or nzi >= nz:
						continue
					var nidx: int = nzi * nx + nxi
					if blocked[nidx] or comp[nidx] != -1:
						continue
					comp[nidx] = cid
					queue.append(nidx)

	var comp_room: Dictionary = {}
	for room in rooms:
		var rid := str(room.get("id", ""))
		var rname := str(room.get("name", "Room"))
		var seed: Array = room.get("seed", [0.0, 0.0])
		var sx: float = float(seed[0])
		var sz: float = float(seed[1])
		var ix := _interval_index(xs, sx)
		var iz := _interval_index(zs, sz)
		if ix < 0 or iz < 0 or blocked[iz * nx + ix]:
			result["ok"] = false
			result["issues"].append({
				"code": "room_seed_invalid",
				"message": "%s no longer has an enclosed floor area. Move the room label or restore its walls." % rname,
				"severity": "error",
				"objectIds": [rid],
			})
			continue
		var cid: int = comp[iz * nx + ix]
		if comp_room.has(cid):
			result["ok"] = false
			var other := str(comp_room[cid])
			result["issues"].append({
				"code": "rooms_merged",
				"message": "%s and %s now share one open space. Restore the wall or move a room label." % [other, rname],
				"severity": "error",
				"objectIds": [rid],
			})
			continue
		comp_room[cid] = rname
		var cells: Array = comp_cells[cid]
		var bounds: Rect2 = cells[0]
		for c in cells:
			bounds = bounds.merge(c)
		var area: float = comp_areas[cid]
		result["rooms"].append({
			"id": rid,
			"name": rname,
			"seed": Vector2(sx, sz),
			"floorMaterial": str(room.get("floorMaterial", "oak-floor")),
			"cells": cells,
			"bounds": bounds,
			"areaM2": area,
			"areaFt2": area * SQFT_PER_M2,
		})
		result["totalAreaM2"] += area
	result["totalAreaFt2"] = result["totalAreaM2"] * SQFT_PER_M2
	if result["rooms"].is_empty():
		result["ok"] = false
	return result

# ---------------------------------------------------------------------------
# Edit commands (pure: return a new duplicated project, never mutate the input)
# ---------------------------------------------------------------------------

static func _point_on_segment(p: Vector2, a: Vector2, b: Vector2, tol: float = 0.02) -> bool:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < EPS:
		return p.distance_to(a) <= tol
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_to(p) <= tol

static func apply_wall_move(project: Dictionary, wall_id: String, delta: Vector2) -> Dictionary:
	## Rigidly slides one wall. Any other wall endpoint that sits on the moved wall
	## follows it, so T-junctions stay joined. Openings keep their offset along the wall.
	if delta.length() < EPS:
		return project.duplicate(true)
	var next: Dictionary = project.duplicate(true)
	var target: Dictionary = {}
	for w in next.get("walls", []):
		if str(w.get("id", "")) == wall_id:
			target = w
			break
	if target.is_empty():
		return next
	var old_a := wall_a(target)
	var old_b := wall_b(target)
	var new_a := old_a + delta
	var new_b := old_b + delta
	var d_arr := [_r(delta.x), _r(delta.y)]
	for w in next.get("walls", []):
		if str(w.get("id", "")) == wall_id:
			w["a"] = [_r(new_a.x), _r(new_a.y)]
			w["b"] = [_r(new_b.x), _r(new_b.y)]
			continue
		for key in ["a", "b"]:
			var p := Vector2(float(w[key][0]), float(w[key][1]))
			if _point_on_segment(p, old_a, old_b, 0.015):
				w[key] = [_r(p.x + float(d_arr[0])), _r(p.y + float(d_arr[1]))]
	return next

static func apply_wall_endpoint(project: Dictionary, wall_id: String, which: String, new_pos: Vector2) -> Dictionary:
	## Moves one wall endpoint (used by future shape tools). Keeps the project valid only if joins stay intact.
	var next: Dictionary = project.duplicate(true)
	var target := find_wall(next, wall_id)
	if target.is_empty():
		return next
	var old_pos := Vector2(float(target[which][0]), float(target[which][1]))
	target[which] = [_r(new_pos.x), _r(new_pos.y)]
	# Carry any endpoints that coincided exactly with the old corner.
	for w in next.get("walls", []):
		if str(w.get("id", "")) == wall_id:
			continue
		for key in ["a", "b"]:
			var p := Vector2(float(w[key][0]), float(w[key][1]))
			if p.distance_to(old_pos) <= 0.02:
				w[key] = [_r(new_pos.x), _r(new_pos.y)]
	return next

static func apply_opening_edit(project: Dictionary, opening_id: String, changes: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	for o in next.get("openings", []):
		if str(o.get("id", "")) == opening_id:
			for k in changes:
				o[k] = changes[k]
			break
	return next

static func apply_furniture_move(project: Dictionary, furniture_id: String, pos: Vector2, rotation = null) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	for f in next.get("furniture", []):
		if str(f.get("id", "")) == furniture_id:
			f["position"] = [_r(pos.x), _r(pos.y)]
			if rotation != null:
				f["rotation"] = float(rotation)
			break
	return next

static func apply_furniture_edit(project: Dictionary, furniture_id: String, changes: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	for f in next.get("furniture", []):
		if str(f.get("id", "")) == furniture_id:
			for k in changes:
				f[k] = changes[k]
			break
	return next

static func remove_object(project: Dictionary, kind: String, id: String) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	match kind:
		"furniture":
			next["furniture"] = next.get("furniture", []).filter(func(f): return str(f.get("id", "")) != id)
		"opening":
			next["openings"] = next.get("openings", []).filter(func(o): return str(o.get("id", "")) != id)
	return next

static func add_furniture(project: Dictionary, item: Dictionary) -> Dictionary:
	var next: Dictionary = project.duplicate(true)
	next["furniture"] = next.get("furniture", []).duplicate(true)
	next["furniture"].append(item.duplicate(true))
	return next

static func _r(v: float) -> float:
	return snappedf(v, 0.0001)

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

static func _issue(code: String, message: String, severity: String, ids: Array = []) -> Dictionary:
	return {"code": code, "message": message, "severity": severity, "objectIds": ids}

static func _endpoint_connected(walls: Array, wall: Dictionary, point: Vector2, own_id: String) -> bool:
	for other in walls:
		if str(other.get("id", "")) == own_id:
			continue
		var a := wall_a(other)
		var b := wall_b(other)
		if point.distance_to(a) <= 0.02 or point.distance_to(b) <= 0.02:
			return true
		if _point_on_segment(point, a, b, 0.02):
			return true
	return false

static func _segments_cross_properly(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> bool:
	## True when two segments cross at an interior point of both (not at an endpoint/T-junction).
	var r := a2 - a1
	var s := b2 - b1
	var denom := r.x * s.y - r.y * s.x
	if absf(denom) < 1e-7:
		return false
	var t := ((b1.x - a1.x) * s.y - (b1.y - a1.y) * s.x) / denom
	var u := ((b1.x - a1.x) * r.y - (b1.y - a1.y) * r.x) / denom
	return t > 0.01 and t < 0.99 and u > 0.01 and u < 0.99

static func _collinear_overlap(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> bool:
	var ra := a2 - a1
	var rb := b2 - b1
	var la := ra.length()
	var lb := rb.length()
	if la < EPS or lb < EPS:
		return false
	var cross := absf(ra.normalized().x * rb.normalized().y - ra.normalized().y * rb.normalized().x)
	if cross > 0.01:
		return false
	var dist := absf((b1 - a1).cross(ra.normalized()))
	if dist > 0.08:
		return false
	var axis := ra.normalized()
	var a0 := 0.0
	var a1p := la
	var b0 := (b1 - a1).dot(axis)
	var b1p := (b2 - a1).dot(axis)
	var bmin := minf(b0, b1p)
	var bmax := maxf(b0, b1p)
	return minf(a1p, bmax) - maxf(a0, bmin) > 0.08

static func validate_opening(project: Dictionary, opening: Dictionary, walls: Array) -> Array:
	var issues: Array = []
	var oid := str(opening.get("id", "opening"))
	var label := str(opening.get("label", oid))
	var wall_id := str(opening.get("wallId", ""))
	var wall: Dictionary = {}
	for w in walls:
		if str(w.get("id", "")) == wall_id:
			wall = w
			break
	if wall.is_empty():
		issues.append(_issue("opening_host_missing", "%s is not attached to a wall." % label, "error", [oid]))
		return issues
	var length := wall_len(wall)
	var half := float(opening.get("width", 0.0)) * 0.5
	var off := float(opening.get("offset", 0.0))
	var kind := str(opening.get("kind", "window"))
	var min_width := 0.6 if kind == "door" else 0.3
	if float(opening.get("width", 0.0)) < min_width - EPS:
		issues.append(_issue("opening_too_narrow", "%s is too narrow. Make it at least %.2f m wide." % [label, min_width], "error", [oid]))
	if float(opening.get("height", 0.0)) < 0.25:
		issues.append(_issue("opening_too_short", "%s is too short to be an opening." % label, "error", [oid]))
	if float(opening.get("sill", 0.0)) + float(opening.get("height", 0.0)) > float(wall.get("height", 3.0)) + 0.02:
		issues.append(_issue("opening_too_tall", "%s is taller than its wall. Lower it or reduce its height." % label, "error", [oid]))
	var left_clear := off - half
	var right_clear := length - (off + half)
	if left_clear < MIN_END_CLEARANCE - EPS:
		issues.append(_issue("opening_near_join", "%s is too close to the wall join. Keep at least %.2f m from each end." % [label, MIN_END_CLEARANCE], "error", [oid]))
	if right_clear < MIN_END_CLEARANCE - EPS:
		issues.append(_issue("opening_near_join", "%s is too close to the wall join. Keep at least %.2f m from each end." % [label, MIN_END_CLEARANCE], "error", [oid]))
	return issues

static func _opening_rect_2d(project: Dictionary, o: Dictionary) -> Rect2:
	var span := opening_world_span(project, o)
	var a: Vector2 = span[0]
	var b: Vector2 = span[1]
	var pad := 0.0
	var rect := Rect2(minf(a.x, b.x) - pad, minf(a.y, b.y) - pad, absf(b.x - a.x) + pad * 2.0, absf(b.y - a.y) + pad * 2.0)
	if absf(b.x - a.x) < 0.01:
		rect.size.x = 0.12
		rect.position.x -= 0.06
	else:
		rect.size.y = 0.12
		rect.position.y -= 0.06
	return rect

static func _furniture_rect(f: Dictionary) -> Rect2:
	var centre := Vector2(float(f["position"][0]), float(f["position"][1]))
	var w := float(f.get("width", 1.0))
	var d := float(f.get("depth", 1.0))
	var rot := float(f.get("rotation", 0.0))
	var pts: Array = []
	for c in [Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5), Vector2(w * 0.5, d * 0.5), Vector2(-w * 0.5, d * 0.5)]:
		pts.append(centre + c.rotated(-rot))
	var mn: Vector2 = pts[0]
	var mx: Vector2 = pts[0]
	for p in pts:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	return Rect2(mn, mx - mn)

static func furniture_footprint(f: Dictionary) -> PackedVector2Array:
	## World-space footprint polygon, in plan coordinates.
	var centre := Vector2(float(f["position"][0]), float(f["position"][1]))
	var w := float(f.get("width", 1.0))
	var d := float(f.get("depth", 1.0))
	var rot := float(f.get("rotation", 0.0))
	var out := PackedVector2Array()
	for c in [Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5), Vector2(w * 0.5, d * 0.5), Vector2(-w * 0.5, d * 0.5)]:
		out.append(centre + c.rotated(-rot))
	return out

static func validate_project(project: Dictionary) -> Array:
	var issues: Array = []
	var walls: Array = project.get("walls", [])
	var openings: Array = project.get("openings", [])
	var furniture: Array = project.get("furniture", [])
	var rooms: Array = project.get("rooms", [])

	if int(project.get("schemaVersion", 0)) < 1:
		issues.append(_issue("schema_version", "This project has no schema version.", "error", []))

	# --- Walls. Joints and crossings are checked per level: walls on different levels may
	# share plan positions (stacked storeys, split levels) without conflicting.
	var walls_by_level: Dictionary = {}
	for w in walls:
		if w is Dictionary:
			var wl := Schema.entity_level_id(project, "walls", w)
			if not walls_by_level.has(wl):
				walls_by_level[wl] = []
			(walls_by_level[wl] as Array).append(w)
	var seen_wall_ids: Dictionary = {}
	for w in walls:
		var wid := str(w.get("id", ""))
		var wname := str(w.get("name", wid))
		if wid == "" or seen_wall_ids.has(wid):
			issues.append(_issue("wall_id", "Two walls share the same ID or a wall has no ID.", "error", [wid]))
		seen_wall_ids[wid] = true
		if wall_len(w) < 0.25:
			issues.append(_issue("wall_too_short", "%s is too short to keep a joint." % wname, "error", [wid]))
		if not is_orthogonal(w):
			issues.append(_issue("wall_angled", "%s is angled. This build supports straight, square walls." % wname, "error", [wid]))
		if float(w.get("thickness", 0.0)) < 0.04:
			issues.append(_issue("wall_thin", "%s has no usable thickness." % wname, "error", [wid]))
		var peers: Array = walls_by_level.get(Schema.entity_level_id(project, "walls", w), [])
		if wall_len(w) >= 0.25:
			if not _endpoint_connected(peers, w, wall_a(w), wid) or not _endpoint_connected(peers, w, wall_b(w), wid):
				issues.append(_issue("wall_joint_invalid", "%s no longer meets another wall at both ends. Restore the joint or move it back." % wname, "error", [wid]))

	for i in walls.size():
		for j in range(i + 1, walls.size()):
			var w1: Dictionary = walls[i]
			var w2: Dictionary = walls[j]
			if str(w1.get("id", "")) == str(w2.get("id", "")):
				continue
			if Schema.entity_level_id(project, "walls", w1) != Schema.entity_level_id(project, "walls", w2):
				continue
			var n1 := str(w1.get("name", w1.get("id", "A wall")))
			var n2 := str(w2.get("name", w2.get("id", "A wall")))
			if _segments_cross_properly(wall_a(w1), wall_b(w1), wall_a(w2), wall_b(w2)):
				issues.append(_issue("walls_cross", "%s and %s cross through each other." % [n1, n2], "error", [str(w1.get("id", "")), str(w2.get("id", ""))]))
			elif _collinear_overlap(wall_a(w1), wall_b(w1), wall_a(w2), wall_b(w2)):
				issues.append(_issue("walls_overlap", "%s and %s lie on top of each other." % [n1, n2], "error", [str(w1.get("id", "")), str(w2.get("id", ""))]))

	# --- Openings.
	var seen_opening_ids: Dictionary = {}
	var by_wall: Dictionary = {}
	for o in openings:
		var oid := str(o.get("id", ""))
		if oid == "" or seen_opening_ids.has(oid):
			issues.append(_issue("opening_id", "Two openings share the same ID or an opening has no ID.", "error", [oid]))
		seen_opening_ids[oid] = true
		issues.append_array(validate_opening(project, o, walls))
		var wid := str(o.get("wallId", ""))
		if not by_wall.has(wid):
			by_wall[wid] = []
		by_wall[wid].append(o)
	for wid in by_wall:
		var list: Array = by_wall[wid]
		list.sort_custom(func(a, b): return float(a.get("offset", 0.0)) < float(b.get("offset", 0.0)))
		for k in range(1, list.size()):
			var prev_o: Dictionary = list[k - 1]
			var cur_o: Dictionary = list[k]
			var prev_end := float(prev_o.get("offset", 0.0)) + float(prev_o.get("width", 0.0)) * 0.5
			var cur_start := float(cur_o.get("offset", 0.0)) - float(cur_o.get("width", 0.0)) * 0.5
			if cur_start < prev_end + 0.1 - EPS:
				issues.append(_issue(
					"openings_overlap",
					"%s and %s overlap. Leave at least 0.10 m between openings." % [str(prev_o.get("label", prev_o.get("id", "Opening"))), str(cur_o.get("label", cur_o.get("id", "Opening")))],
					"error", [str(prev_o.get("id", "")), str(cur_o.get("id", ""))]
				))

	# --- Rooms (areas are always derived, never trusted from a file). One derivation per level;
	# a level with no walls yet (for example a new upper storey) is skipped.
	if project.get("levels", []).is_empty():
		var computed := compute_rooms(project)
		issues.append_array(computed.get("issues", []))
	else:
		for lid in level_ids(project):
			if walls_for_level(project, str(lid)).is_empty():
				continue
			var computed_level := compute_rooms(project, str(lid))
			issues.append_array(computed_level.get("issues", []))

	# --- Furniture sanity and soft conflicts with walls.
	var seen_furn: Dictionary = {}
	for f in furniture:
		var fid := str(f.get("id", ""))
		if fid == "" or seen_furn.has(fid):
			issues.append(_issue("furniture_id", "Two furniture items share the same ID or an item has no ID.", "error", [fid]))
		seen_furn[fid] = true
		if float(f.get("width", 0.0)) <= 0.0 or float(f.get("depth", 0.0)) <= 0.0:
			issues.append(_issue("furniture_size", "%s has no usable footprint." % str(f.get("name", fid)), "error", [fid]))
		if str(f.get("type", "")) != "rug" and float(f.get("elevation", 0.0)) < 0.2:
			var fr := _furniture_rect(f).grow(-0.015)
			for w in walls_for_level(project, Schema.entity_level_id(project, "furniture", f)):
				if fr.intersects(wall_rect(w)):
					issues.append(_issue("furniture_hits_wall", "%s overlaps %s. Move the item clear of the wall." % [str(f.get("name", fid)), str(w.get("name", w.get("id", "a wall")))], "warning", [fid, str(w.get("id", ""))]))
					break

	if rooms.is_empty():
		issues.append(_issue("no_rooms", "No named rooms yet. Add a room label inside closed walls.", "warning", []))
	return issues

static func errors_only(issues: Array) -> Array:
	return issues.filter(func(i): return str(i.get("severity", "error")) == "error")

static func errors_text(issues: Array, limit: int = 3) -> String:
	var errs := errors_only(issues)
	if errs.is_empty():
		errs = issues
	var lines: Array = []
	for i in mini(limit, errs.size()):
		lines.append(str(errs[i].get("message", "")))
	return "\n".join(lines)

# ---------------------------------------------------------------------------
# Readable units. Geometry stays in metres; only display text is converted.
# ---------------------------------------------------------------------------

static func format_feet_inches(metres: float) -> String:
	if metres < -0.0005:
		return "-" + format_feet_inches(-metres)
	var total_in := absf(metres) * INCHES_PER_M
	var feet := int(floor(total_in / 12.0))
	var inches := total_in - feet * 12.0
	if inches >= 11.95:
		feet += 1
		inches = 0.0
	if inches < 0.05:
		return "%d'" % feet
	return "%d' %.0f\"" % [feet, round(inches)]

static func format_length(m: float, units: String, decimals: int = 2) -> String:
	if units == "imperial":
		return format_feet_inches(m)
	return ("%." + str(decimals) + "f m") % m

static func format_length_both(m: float) -> String:
	return "%s · %s" % [format_length(m, "imperial"), format_length(m, "metric")]

static func format_area(area_m2: float, units: String, compact: bool = false) -> String:
	if units == "imperial":
		var sqft := area_m2 * SQFT_PER_M2
		if compact or sqft >= 100.0:
			return "%s sq ft" % _thousands(int(round(sqft)))
		return "%.0f sq ft" % sqft
	if compact or area_m2 >= 10.0:
		return "%.1f m²" % area_m2
	return "%.2f m²" % area_m2

static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out

static func parse_length(text: String, units: String) -> float:
	## Parses "12' 6\"", "12 ft 6 in", "3.5 m", "350 cm", or a bare number in the current units.
	## Returns metres, or NAN when the text cannot be read.
	var s := text.strip_edges().to_lower().replace(",", ".").replace("−", "-").replace("’", "'").replace("′", "'").replace("”", "\"").replace("″", "\"")
	if s == "":
		return NAN
	if units == "imperial":
		var sign := 1.0
		if s.begins_with("-"):
			sign = -1.0
			s = s.substr(1).strip_edges()
		elif s.begins_with("+"):
			s = s.substr(1).strip_edges()
		var feet := 0.0
		var inches := 0.0
		var found := false
		var re_ft := RegEx.create_from_string("([0-9]+(?:\\.[0-9]+)?)\\s*(?:'|ft|feet|foot)")
		var re_in := RegEx.create_from_string("([0-9]+(?:\\.[0-9]+)?)\\s*(?:\"|in|inch|inches)")
		var m_ft := re_ft.search(s)
		if m_ft != null:
			feet = float(m_ft.get_string(1))
			found = true
			s = s.replace(m_ft.get_string(0), " ")
		var m_in := re_in.search(s)
		if m_in != null:
			inches = float(m_in.get_string(1))
			found = true
			s = s.replace(m_in.get_string(0), " ")
		if found:
			return sign * (feet + inches / 12.0) / FEET_PER_M
		var re_num := RegEx.create_from_string("^[0-9]+(?:\\.[0-9]+)?$")
		if re_num.search(s) != null:
			return sign * float(s) / FEET_PER_M
		return NAN
	else:
		var re_m := RegEx.create_from_string("(-?[0-9]+(?:\\.[0-9]+)?)\\s*(mm|cm|m|metres?|meters?)?$")
		var m := re_m.search(s)
		if m == null:
			return NAN
		var value := float(m.get_string(1))
		var unit := m.get_string(2)
		if unit == "mm":
			return value / 1000.0
		if unit == "cm":
			return value / 100.0
		return value

static func round_to(value: float, step: float) -> float:
	if step <= 0.0:
		return value
	return round(value / step) * step

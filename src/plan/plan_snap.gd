extends RefCounted
class_name HWPlanSnap
## Snapping helpers for the 2D plan: grid, wall endpoints (on any level, so a plan on the
## active level can line up with ghost outlines of adjacent levels), perpendicular feet,
## angle steps and axis locking.

const GRID_STEP := 0.05
const ENDPOINT_REACH := 0.16
const ANGLE_STEP_DEG := 15.0


static func snap_grid(p: Vector2, step: float = GRID_STEP) -> Vector2:
	return Vector2(snappedf(p.x, step), snappedf(p.y, step))


static func wall_endpoints(project: Dictionary, level_id: String = "", exclude_wall_id: String = "") -> PackedVector2Array:
	## Endpoints of walls. level_id "" means every level (used for alignment with ghost levels).
	var out := PackedVector2Array()
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		if str(w.get("id", "")) == exclude_wall_id and exclude_wall_id != "":
			continue
		if level_id != "" and str(w.get("levelId", "")) != level_id:
			continue
		for k in ["a", "b"]:
			var pt = w[k]
			if pt is Array and (pt as Array).size() >= 2:
				out.append(Vector2(float(pt[0]), float(pt[1])))
	return out


static func snap_with_endpoints_info(p: Vector2, project: Dictionary, reach: float = ENDPOINT_REACH) -> Dictionary:
	## Grid snap plus endpoint snap when the cursor is close to a wall endpoint on any level.
	## Returns {"point": Vector2, "endpoint": bool, "grid": Vector2}.
	var grid := snap_grid(p)
	var best := grid
	var best_dist := reach
	var hit_endpoint := false
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		for k in ["a", "b"]:
			var pt = w.get(k)
			if not (pt is Array) or (pt as Array).size() < 2:
				continue
			var e := Vector2(float(pt[0]), float(pt[1]))
			var d := e.distance_to(p)
			if d < best_dist:
				best_dist = d
				best = e
				hit_endpoint = true
	return {"point": best, "endpoint": hit_endpoint, "grid": grid}


static func snap_with_endpoints(p: Vector2, project: Dictionary, reach: float = ENDPOINT_REACH) -> Vector2:
	## Grid snap plus endpoint snap when the cursor is close to a wall endpoint.
	return snap_with_endpoints_info(p, project, reach)["point"]


static func snap_axis(origin: Vector2, p: Vector2) -> Vector2:
	## Locks a point to the dominant axis through origin (horizontal or vertical).
	var d := p - origin
	if absf(d.x) >= absf(d.y):
		return Vector2(p.x, origin.y)
	return Vector2(origin.x, p.y)


static func snap_angle(origin: Vector2, p: Vector2, step_deg: float = ANGLE_STEP_DEG) -> Vector2:
	## Snaps the direction from origin to p onto a multiple of step_deg, keeping the distance.
	var d := p - origin
	if d.length() < 1e-6:
		return origin
	var step := deg_to_rad(step_deg)
	var ang := roundf(atan2(d.y, d.x) / step) * step
	return origin + Vector2(cos(ang), sin(ang)) * d.length()


static func perpendicular_foot(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	## Closest point to p on segment a-b.
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-10:
		return a
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return a + ab * t


static func snap_perpendicular(p: Vector2, origin: Vector2, reference_dir: Vector2) -> Vector2:
	## Projects p onto the line through origin perpendicular to reference_dir.
	var n := Vector2(-reference_dir.y, reference_dir.x)
	if n.length() < 1e-6:
		return origin
	n = n.normalized()
	return origin + n * (p - origin).dot(n)


static func nearest_wall(project: Dictionary, world: Vector2, max_dist: float = 0.35, level_id: String = "") -> Dictionary:
	## Nearest wall centre line to world. Returns {} when nothing is within max_dist.
	## Result: {"wall": Dictionary, "point": Vector2, "distance": float, "t": float (0..1),
	##          "offset": float (metres from wall a), "length": float, "dir": Vector2}.
	var best: Dictionary = {}
	var best_dist := max_dist
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		if level_id != "" and str(w.get("levelId", "")) != level_id:
			continue
		var a := HWGeometry.wall_a(w)
		var b := HWGeometry.wall_b(w)
		var ab := b - a
		var l2 := ab.length_squared()
		if l2 < 1e-8:
			continue
		var t := clampf((world - a).dot(ab) / l2, 0.0, 1.0)
		var closest := a + ab * t
		var dist := closest.distance_to(world)
		if dist <= best_dist:
			best_dist = dist
			var length := sqrt(l2)
			best = {
				"wall": w,
				"point": closest,
				"distance": dist,
				"t": t,
				"offset": t * length,
				"length": length,
				"dir": ab / length,
			}
	return best


static func snap_to_line(p: Vector2, a: Vector2, b: Vector2, step: float = GRID_STEP) -> Vector2:
	## Foot of the perpendicular from p onto a-b, rounded along the line to the grid step.
	var ab := b - a
	var length := ab.length()
	if length < 1e-8:
		return snap_grid(a, step)
	var dir := ab / length
	var along := snappedf(clampf((p - a).dot(dir), 0.0, length), step)
	return a + dir * along


static func ghost_endpoints(project: Dictionary, active_level_id: String) -> PackedVector2Array:
	## Endpoints that belong to levels other than active_level_id. Useful for alignment hints.
	var out := PackedVector2Array()
	for w in project.get("walls", []):
		if not (w is Dictionary):
			continue
		if HWSchema.entity_level_id(project, "walls", w) == active_level_id:
			continue
		for k in ["a", "b"]:
			var pt = w.get(k)
			if pt is Array and (pt as Array).size() >= 2:
				out.append(Vector2(float(pt[0]), float(pt[1])))
	return out

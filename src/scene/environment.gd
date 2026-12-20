extends RefCounted
class_name HWEnvironment
## Woodland lot: gently rolling forest floor, a gravel path from the deck steps, instanced
## pines and broadleaf trees, boulders, ferns and undergrowth. Deterministic from site settings.
## Built once per site change; never rebuilt because a wall moved.

const Schema = preload("res://src/core/schema.gd")
const Kit = preload("res://src/art/mesh_kit.gd")

const LYR := "site"
const TERRAIN_SIZE := 104.0
const TERRAIN_GRID := 44

static func build_environment(parent: Node3D, project: Dictionary) -> Dictionary:
	for c in parent.get_children():
		parent.remove_child(c)
		c.free()
	var root := Node3D.new()
	root.name = "EnvironmentRoot"
	parent.add_child(root)
	var site: Dictionary = project.get("site", {})
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 11.6))
	var tree_total: int = int(site.get("treeCount", 132))
	var path_data: Dictionary = site.get("path", {"start": [0.4, 7.9], "end": [1.4, 24.0], "width": 1.75})
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts)
	_build_path(root, path_data, path_pts)
	var counts := _build_forest(root, radius, clearing, tree_total, int(site.get("seed", 23)), path_pts, path_data)
	_build_rocks_and_ferns(root, clearing, int(site.get("seed", 23)), path_pts)
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing}

# ---------------------------------------------------------------------------
# Terrain and path
# ---------------------------------------------------------------------------

static func _path_points(path_data: Dictionary) -> Array:
	var s: Array = path_data.get("start", [0.4, 7.9])
	var e: Array = path_data.get("end", [1.4, 24.0])
	var p0 := Vector2(float(s[0]), float(s[1]))
	var p1 := Vector2(float(e[0]), float(e[1]))
	var pts: Array = []
	for i in 17:
		var t: float = float(i) / 16.0
		var p := p0.lerp(p1, t)
		p.x += sin(t * PI * 1.35) * 1.15 - sin(t * PI) * 0.05
		pts.append(p)
	return pts

static func _dist_to_polyline(p: Vector2, pts: Array) -> float:
	var best := 9999.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(0.0001, ab.length_squared()), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

static func terrain_height(x: float, z: float, clearing: float = 11.6, path_pts: Array = []) -> float:
	var p := Vector2(x, z)
	var r := p.length()
	var rise := smoothstep(clearing + 2.0, clearing + 16.0, r)
	var n := 0.55 + 0.45 * sin(x * 0.11 + 1.3) * cos(z * 0.09 - 0.4) + 0.28 * sin(x * 0.31 + z * 0.23)
	var h := rise * n * 2.1
	# Hills rise more gently further out.
	h += smoothstep(clearing + 14.0, 50.0, r) * (1.2 + 0.8 * sin(x * 0.06 + z * 0.05))
	# Keep the path corridor almost level so the gravel ribbon sits naturally.
	if not path_pts.is_empty():
		var d := _dist_to_polyline(p, path_pts)
		h *= smoothstep(1.2, 5.5, d)
	return h

static func _build_terrain(root: Node3D, clearing: float, path_pts: Array) -> void:
	var n := TERRAIN_GRID
	var step := TERRAIN_SIZE / float(n)
	var origin := -TERRAIN_SIZE * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var heights: Array = []
	heights.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			var x := origin + float(i) * step
			var z := origin + float(j) * step
			heights[j * (n + 1) + i] = terrain_height(x, z, clearing, path_pts)
	for j in n:
		for i in n:
			var x0 := origin + float(i) * step
			var z0 := origin + float(j) * step
			var x1 := x0 + step
			var z1 := z0 + step
			var h00: float = heights[j * (n + 1) + i]
			var h10: float = heights[j * (n + 1) + i + 1]
			var h01: float = heights[(j + 1) * (n + 1) + i]
			var h11: float = heights[(j + 1) * (n + 1) + i + 1]
			var p00 := Vector3(x0, h00, z0)
			var p10 := Vector3(x1, h10, z0)
			var p01 := Vector3(x0, h01, z1)
			var p11 := Vector3(x1, h11, z1)
			var nrm := (p10 - p00).cross(p01 - p00).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			verts.append_array(PackedVector3Array([p00, p10, p01, p10, p11, p01]))
			norms.append_array(PackedVector3Array([nrm, nrm, nrm, nrm, nrm, nrm]))
	Kit.tris_mesh(root, verts, norms, "ground-forest", LYR, false, "site", "", false, false)

static func _build_path(root: Node3D, path_data: Dictionary, pts: Array) -> void:
	if pts.size() < 2:
		return
	var width: float = float(path_data.get("width", 1.75))
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	# Build the ribbon left and right of the centreline with a gently irregular edge.
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var d := (b - a).normalized()
		var left := Vector2(d.y, -d.x)
		var wa: float = width * 0.5 * (1.0 + 0.09 * sin(float(i) * 1.9))
		var wb: float = width * 0.5 * (1.0 + 0.09 * sin(float(i + 1) * 1.9))
		var la := a + left * wa
		var ra := a - left * wa
		var lb := b + left * wb
		var rb := b - left * wb
		var ya: float = 0.035 + terrain_height(a.x, a.y, 11.6, pts)
		var yb: float = 0.035 + terrain_height(b.x, b.y, 11.6, pts)
		var nrm := Vector3.UP
		verts.append_array(PackedVector3Array([Vector3(la.x, ya, la.y), Vector3(ra.x, ya, ra.y), Vector3(lb.x, yb, lb.y)]))
		verts.append_array(PackedVector3Array([Vector3(ra.x, ya, ra.y), Vector3(rb.x, yb, rb.y), Vector3(lb.x, yb, lb.y)]))
		for k in 6:
			norms.append(nrm)
	Kit.tris_mesh(root, verts, norms, "gravel", LYR, false, "site", "", false, false)
	# Short gravel apron from the deck steps to the start of the path.
	Kit.box(root, Vector3(2.1, 0.03, 1.1), Vector3(0.4, 0.025, 7.72), "gravel", LYR, false, "site", "", false, Vector3.ZERO, false)

# ---------------------------------------------------------------------------
# Instanced forest
# ---------------------------------------------------------------------------

static func _tree_allowed(p: Vector2, clearing: float, radius: float, path_pts: Array, path_data: Dictionary, approach_ok: bool = true) -> bool:
	if p.length() < clearing + 0.8:
		return false
	if p.length() > radius - 2.0:
		return false
	if _dist_to_polyline(p, path_pts) < 2.7:
		return false
	# Hero deck/cutaway corridor: keep the foreground open so the house reads clearly.
	if p.x > -8.2 and p.x < 8.2 and p.y > 7.0 and p.y < 15.2:
		return false
	if approach_ok and p.distance_to(Vector2(-11.8, 12.8)) < 4.6:
		return false
	# Clear the elevated Plan camera and its sightline down to the roof.
	var plan_cam := Vector2(-15.5, 16.5)
	if p.distance_to(plan_cam) < 7.0:
		return false
	var pc_tgt := Vector2(-0.5, 1.0)
	var pc_ab := pc_tgt - plan_cam
	var pc_t := clampf((p - plan_cam).dot(pc_ab) / pc_ab.length_squared(), 0.0, 1.0)
	if p.distance_to(plan_cam + pc_ab * pc_t) < 4.4:
		return false
	# Line of sight from the Approach camera to the front of the cabin.
	var cam := Vector2(-11.8, 12.8)
	var tgt := Vector2(-0.9, 4.6)
	var ab := tgt - cam
	var t := clampf((p - cam).dot(ab) / ab.length_squared(), 0.0, 1.0)
	if p.distance_to(cam + ab * t) < 3.4:
		return false
	return true

static func _build_forest(root: Node3D, radius: float, clearing: float, tree_total: int, seed_value: int, path_pts: Array, path_data: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var near_pines: Array = []
	var far_pines: Array = []
	var broadleaf: Array = []
	var placed: Array = []
	var tries := 0
	while placed.size() < tree_total and tries < tree_total * 40:
		tries += 1
		var ang: float = rng.randf() * TAU
		var rr: float = sqrt(rng.randf()) * (radius - 3.0)
		var base := Vector2(cos(ang) * rr, sin(ang) * rr)
		if not _tree_allowed(base, clearing, radius, path_pts, path_data):
			continue
		var too_close := false
		for q in placed:
			if base.distance_to(q) < 2.5:
				too_close = true
				break
		if too_close:
			continue
		placed.append(base)
		var s: float = rng.randf_range(0.82, 1.32)
		var rot_y: float = rng.randf() * TAU
		var kind_roll: float = rng.randf()
		var d0: float = base.length()
		var y: float = terrain_height(base.x, base.y, clearing, path_pts) - 0.06
		var rec := {"pos": base, "scale": s, "rot": rot_y, "y": y, "variant": rng.randf()}
		if kind_roll < 0.76:
			if d0 < 27.0:
				near_pines.append(rec)
			else:
				far_pines.append(rec)
		else:
			broadleaf.append(rec)

	var near_count := near_pines.size()
	# --- Near pines: trunk + three layered canopy tiers, cast shadows.
	_add_trunks(root, near_pines, true)
	_add_cones(root, near_pines, 5.4, 3.9, 2.55, "pine", true, 0.88)
	_add_cones(root, near_pines, 7.6, 3.5, 2.05, "pine", true, 0.96)
	_add_cones(root, near_pines, 9.6, 3.1, 1.5, "pine", true, 1.04)
	# --- Far pines: trunk + two simpler tiers, no shadows beyond the near zone.
	_add_trunks(root, far_pines, false)
	_add_cones(root, far_pines, 5.8, 4.6, 2.7, "pine", false, 0.9)
	_add_cones(root, far_pines, 8.7, 4.0, 1.9, "pine", false, 1.0)
	# --- Broadleaf trees: trunk + soft clustered canopies.
	_add_trunks(root, broadleaf, true, 0.82, 5.2)
	_add_clusters(root, broadleaf, Vector3(0.0, 5.6, 0.0), 2.15, 1.3, true)
	_add_clusters(root, broadleaf, Vector3(1.25, 6.7, 0.65), 1.8, 1.15, true)
	_add_clusters(root, broadleaf, Vector3(-1.15, 6.4, -0.55), 1.7, 1.05, true)
	_add_clusters(root, broadleaf, Vector3(0.2, 7.9, 0.1), 1.5, 1.1, true)
	return {"total": placed.size(), "near": near_count + broadleaf.size()}

static func _add_trunks(root: Node3D, recs: Array, shadow: bool, thick: float = 1.0, trunk_h: float = 8.4) -> void:
	if recs.is_empty():
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.085 * thick
	mesh.bottom_radius = 0.24 * thick
	mesh.height = trunk_h
	mesh.radial_segments = 7
	mesh.rings = 2
	var transforms: Array = []
	for rec in recs:
		var s: float = float(rec["scale"])
		var p: Vector2 = rec["pos"]
		var basis := Basis(Vector3.UP, float(rec["rot"])) * Basis.from_scale(Vector3(s * thick, s, s * thick))
		transforms.append(Transform3D(basis, Vector3(p.x, float(rec["y"]) + (trunk_h * 0.5) * s, p.y)))
	Kit.multimesh(root, mesh, transforms, "bark", LYR, false, "site", "", false, shadow)

static func _add_cones(root: Node3D, recs: Array, tier_y: float, height: float, rad: float, mat: String, shadow: bool, width_scale: float) -> void:
	if recs.is_empty():
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = rad
	mesh.height = height
	mesh.radial_segments = 9
	mesh.rings = 1
	var transforms: Array = []
	for rec in recs:
		var s: float = float(rec["scale"])
		var p: Vector2 = rec["pos"]
		var jitter: float = 0.9 + 0.2 * float(rec["variant"])
		var basis := Basis(Vector3.UP, float(rec["rot"])) * Basis.from_scale(Vector3(s * width_scale * jitter, s, s * width_scale * jitter))
		transforms.append(Transform3D(basis, Vector3(p.x, float(rec["y"]) + tier_y * s, p.y)))
	Kit.multimesh(root, mesh, transforms, mat, LYR, false, "site", "", false, shadow)

static func _add_clusters(root: Node3D, recs: Array, local_offset: Vector3, rad: float, rad_scale: float, shadow: bool) -> void:
	if recs.is_empty():
		return
	var mesh := SphereMesh.new()
	mesh.radius = rad
	mesh.height = rad * 2.0 * 0.86
	mesh.radial_segments = 10
	mesh.rings = 5
	var transforms: Array = []
	for rec in recs:
		var s: float = float(rec["scale"])
		var p: Vector2 = rec["pos"]
		var basis := Basis(Vector3.UP, float(rec["rot"])) * Basis.from_scale(Vector3(s * rad_scale, s * 0.95, s * rad_scale))
		transforms.append(Transform3D(basis, Vector3(p.x + local_offset.x * s, float(rec["y"]) + local_offset.y * s, p.y + local_offset.z * s)))
	Kit.multimesh(root, mesh, transforms, "leaf", LYR, false, "site", "", false, shadow)

# ---------------------------------------------------------------------------
# Boulders, ferns and undergrowth
# ---------------------------------------------------------------------------

static func _build_rocks_and_ferns(root: Node3D, clearing: float, seed_value: int, path_pts: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 3
	# Boulders placed to frame the clearing rather than block the path or hero view.
	var rock_spots: Array = [
		Vector2(6.9, 4.2), Vector2(-7.3, 5.1), Vector2(7.8, 8.8), Vector2(-8.9, 9.6),
		Vector2(5.6, 12.2), Vector2(-4.4, 11.3), Vector2(8.8, 0.4), Vector2(-8.8, 0.2),
		Vector2(9.1, -2.6), Vector2(3.8, 10.6), Vector2(-7.6, 13.4), Vector2(11.2, 6.0),
	]
	for i in rock_spots.size():
		var p: Vector2 = rock_spots[i]
		if _dist_to_polyline(p, path_pts) < 1.4:
			continue
		var s: float = rng.randf_range(0.42, 0.9)
		var gy: float = terrain_height(p.x, p.y, clearing, path_pts)
		var mi := Kit.sphere(root, 1.0, Vector3(p.x, gy + s * 0.28, p.y), Vector3(s * 1.25, s * 0.7, s), "rock", LYR, false, "site", "", false, 9, Vector3(0.1 * float(i), float(i) * 0.7, 0.0), i < 6)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if i < 6 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Fern clumps around the clearing edge.
	var fern_mesh := SphereMesh.new()
	fern_mesh.radius = 0.55
	fern_mesh.height = 0.62
	fern_mesh.radial_segments = 8
	fern_mesh.rings = 4
	var fern_t: Array = []
	for i in 150:
		var ang: float = rng.randf() * TAU
		var rr: float = rng.randf_range(clearing * 0.62, clearing + 8.0)
		var p := Vector2(cos(ang) * rr, sin(ang) * rr)
		if _dist_to_polyline(p, path_pts) < 1.15:
			continue
		# Keep a clean sightline from the deck camera and the steps.
		if p.x > -4.2 and p.x < 4.2 and p.y > 7.3 and p.y < 12.3:
			continue
		# Do not grow ferns inside the house/deck footprint.
		if absf(p.x) < 6.4 and p.y > -4.4 and p.y < 7.5:
			continue
		var s: float = rng.randf_range(0.55, 1.25)
		var y: float = terrain_height(p.x, p.y, clearing, path_pts)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s * 1.25, s * 0.72, s * 1.25))
		fern_t.append(Transform3D(basis, Vector3(p.x, y + 0.18 * s, p.y)))
	Kit.multimesh(root, fern_mesh, fern_t, "fern", LYR, false, "site", "", false, false)
	# Low woodland shrubs further back.
	var shrub_mesh := SphereMesh.new()
	shrub_mesh.radius = 0.75
	shrub_mesh.height = 1.15
	shrub_mesh.radial_segments = 9
	shrub_mesh.rings = 4
	var shrub_t: Array = []
	for i in 46:
		var ang: float = rng.randf() * TAU
		var rr: float = rng.randf_range(clearing + 1.0, clearing + 13.0)
		var p := Vector2(cos(ang) * rr, sin(ang) * rr)
		if _dist_to_polyline(p, path_pts) < 2.2:
			continue
		if p.x > -7.5 and p.x < 7.5 and p.y > 7.0 and p.y < 14.0:
			continue
		var s: float = rng.randf_range(0.55, 1.1)
		var y: float = terrain_height(p.x, p.y, clearing, path_pts)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s * 1.2, s * 0.8, s * 1.1))
		shrub_t.append(Transform3D(basis, Vector3(p.x, y + 0.45 * s, p.y)))
	Kit.multimesh(root, shrub_mesh, shrub_t, "leaf", LYR, false, "site", "", false, true)

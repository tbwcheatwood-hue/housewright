extends RefCounted
class_name HWEnvironment
## Woodland lot: gently rolling forest floor, a gravel path from the deck steps, instanced
## pines and broadleaf trees, boulders, ferns and undergrowth. Deterministic from site settings.
## Built once per site change; never rebuilt because a wall moved.
##
## Lighting study (Phase 4A) lives at the bottom of this file as pure static helpers:
##  - GI modes: "ambient" (preset ambient + SSAO, default), "sdfgi" (Environment SDFGI),
##    "voxel" (a real runtime VoxelGI.bake() of the house volume, cached per project hash).
##  - Astronomical sun: latitude, longitude, date, local time and north-arrow offset drive
##    the DirectionalLight3D direction, colour and energy (plus sky/ambient/fog tint).
##
## INTEGRATION (one call at the end of HWSceneView._apply_view_settings()):
##   EnvironmentArt.apply_view_extras(env, sun, world_root, sky_mat, view, workspace, quality,
##       house_result.get("bounds", AABB()), project)
## With no call, the default "ambient" GI and preset sun are used unchanged.

const Schema = preload("res://src/core/schema.gd")
const Kit = preload("res://src/art/mesh_kit.gd")

const LYR := "site"
const TERRAIN_SIZE := 104.0
const TERRAIN_GRID := 44
# Site presets selectable with the project top-level key `environmentPreset`.
const PRESET_IDS := ["woodland", "suburban_lawn", "alpine_ridge", "desert_mesa", "coastal_meadow", "urban_lot"]
const DEFAULT_PATH := {"start": [0.4, 7.9], "end": [1.4, 24.0], "width": 1.75}
# Street/sidewalk frontage shared by the urban_lot preset.
const URBAN_SIDEWALK_Z := 15.8
const URBAN_SIDEWALK_DEPTH := 1.6
const URBAN_STREET_Z := 20.45
const URBAN_STREET_DEPTH := 7.7

static func preset_ids() -> Array:
	return PRESET_IDS.duplicate()

static func has_preset(id: String) -> bool:
	return PRESET_IDS.has(id)

static func preset_of(project: Dictionary) -> String:
	## Site preset for a project; missing or unknown values fall back to woodland.
	var id := str(project.get("environmentPreset", "woodland"))
	return id if PRESET_IDS.has(id) else "woodland"

static func build_environment(parent: Node3D, project: Dictionary) -> Dictionary:
	for c in parent.get_children():
		parent.remove_child(c)
		c.free()
	var root := Node3D.new()
	root.name = "EnvironmentRoot"
	parent.add_child(root)
	var preset := preset_of(project)
	var site: Dictionary = project.get("site", {}) if project.get("site", {}) is Dictionary else {}
	match preset:
		"suburban_lawn":
			return _build_suburban_lawn(root, site)
		"alpine_ridge":
			return _build_alpine_ridge(root, site)
		"desert_mesa":
			return _build_desert_mesa(root, site)
		"coastal_meadow":
			return _build_coastal_meadow(root, site)
		"urban_lot":
			return _build_urban_lot(root, site)
	return _build_woodland_lot(root, site)

static func _build_woodland_lot(root: Node3D, site: Dictionary) -> Dictionary:
	## Original forest clearing. Kept bit-for-bit in behaviour so the demo is unchanged.
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 11.6))
	var tree_total: int = int(site.get("treeCount", 132))
	var path_data: Dictionary = site.get("path", DEFAULT_PATH)
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts)
	_build_path(root, path_data, path_pts)
	var counts := _build_forest(root, radius, clearing, tree_total, int(site.get("seed", 23)), path_pts, path_data)
	_build_rocks_and_ferns(root, clearing, int(site.get("seed", 23)), path_pts)
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing, "preset": "woodland"}

static func _build_suburban_lawn(root: Node3D, site: Dictionary) -> Dictionary:
	## Graded lawn lot with a paved driveway apron/path and a ring of perimeter trees.
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 14.0))
	var seed_value: int = int(site.get("seed", 23))
	var path_data: Dictionary = site.get("path", {"start": [0.6, 8.6], "end": [0.8, 27.0], "width": 3.0})
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts, "ground-grass", 0.22)
	_build_straight_path(root, path_data, "paving", 0.03, 0.05)
	var tree_total: int = int(site.get("treeCount", 34))
	var counts := _build_forest(root, radius, clearing, tree_total, seed_value, path_pts, path_data, {"relief": 0.22, "pine_ratio": 0.5})
	_build_rocks_and_ferns(root, clearing, seed_value, path_pts, {"rock_count": 4, "fern_count": 40, "shrub_count": 18})
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing, "preset": "suburban_lawn"}

static func _build_alpine_ridge(root: Node3D, site: Dictionary) -> Dictionary:
	## Rocky slope with evergreens, a trail and many boulders.
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 15.0))
	var seed_value: int = int(site.get("seed", 23))
	var path_data: Dictionary = site.get("path", {"start": [-1.0, 8.4], "end": [-2.6, 26.0], "width": 1.4})
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts, "ground-alpine", 1.75)
	_build_path(root, path_data, path_pts, clearing, 1.75, "gravel", false)
	var tree_total: int = int(site.get("treeCount", 60))
	var counts := _build_forest(root, radius, clearing, tree_total, seed_value, path_pts, path_data, {"relief": 1.75, "pine_ratio": 0.94, "pine_mat": "evergreen"})
	_build_rocks_and_ferns(root, clearing, seed_value, path_pts, {"rock_count": 12, "fern_count": 30, "shrub_count": 24})
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing, "preset": "alpine_ridge"}

static func _build_desert_mesa(root: Node3D, site: Dictionary) -> Dictionary:
	## Arid sandy ground with scrub, warm boulders and sparse low vegetation.
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 15.0))
	var seed_value: int = int(site.get("seed", 23))
	var path_data: Dictionary = site.get("path", {"start": [0.4, 8.2], "end": [1.8, 25.0], "width": 1.1})
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts, "ground-sand", 0.45)
	_build_path(root, path_data, path_pts, clearing, 0.45, "ground-dry", false)
	var tree_total: int = int(site.get("treeCount", 18))
	var counts := _build_forest(root, radius, clearing, tree_total, seed_value, path_pts, path_data, {"relief": 0.45, "pine_ratio": 0.25, "pine_mat": "scrub", "broad_mat": "scrub"})
	_build_rocks_and_ferns(root, clearing, seed_value, path_pts, {"rock_mat": "boulder-warm", "rock_count": 12, "fern_mat": "scrub", "fern_count": 70, "shrub_mat": "scrub", "shrub_count": 60})
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing, "preset": "desert_mesa"}

static func _build_coastal_meadow(root: Node3D, site: Dictionary) -> Dictionary:
	## Open grassy bluff with scattered trees, gentle terrain and a gravel walk.
	var radius: float = float(site.get("radius", 46.0))
	var clearing: float = float(site.get("clearingRadius", 15.0))
	var seed_value: int = int(site.get("seed", 23))
	var path_data: Dictionary = site.get("path", {"start": [0.4, 8.2], "end": [1.4, 26.0], "width": 1.5})
	var path_pts := _path_points(path_data)
	_build_terrain(root, clearing, path_pts, "ground-dry", 0.3)
	_build_path(root, path_data, path_pts, clearing, 0.3, "gravel", false)
	var tree_total: int = int(site.get("treeCount", 24))
	var counts := _build_forest(root, radius, clearing, tree_total, seed_value, path_pts, path_data, {"relief": 0.3, "pine_ratio": 0.4})
	_build_rocks_and_ferns(root, clearing, seed_value, path_pts, {"rock_count": 3, "fern_count": 70, "fern_mat": "leaf", "shrub_count": 24})
	return {"root": root, "tree_count": counts["total"], "near_tree_count": counts["near"], "clearingRadius": clearing, "preset": "coastal_meadow"}

static func _build_urban_lot(root: Node3D, site: Dictionary) -> Dictionary:
	## Flat city lot: paved frontage with sidewalk and street, two street trees and simple
	## building-mass cues on the neighbouring lots. All of it stays in the site layer.
	var clearing: float = float(site.get("clearingRadius", 14.0))
	var path_data: Dictionary = site.get("path", {"start": [0.6, 8.4], "end": [0.8, 15.0], "width": 1.5})
	_build_terrain(root, clearing, [], "ground-grass", 0.0)
	_build_straight_path(root, path_data, "paving", 0.03, 0.05)
	# Sidewalk, curb and street along the south (front) edge.
	Kit.box(root, Vector3(96.0, 0.06, URBAN_SIDEWALK_DEPTH), Vector3(0.0, 0.03, URBAN_SIDEWALK_Z), "paving", LYR, false, "site", "", false, Vector3.ZERO, false)
	Kit.box(root, Vector3(96.0, 0.14, 0.22), Vector3(0.0, 0.07, URBAN_SIDEWALK_Z + URBAN_SIDEWALK_DEPTH * 0.5 + 0.11), "concrete", LYR, false, "site", "", false, Vector3.ZERO, false)
	Kit.box(root, Vector3(96.0, 0.05, URBAN_STREET_DEPTH), Vector3(0.0, 0.02, URBAN_STREET_Z), "asphalt", LYR, false, "site", "", false, Vector3.ZERO, false)
	# Adjacent lot massing cues (neutral blocks, kept clear of the building pad).
	_build_massing(root, Vector3(8.0, 6.2, 12.0), Vector3(-17.5, 0.0, 1.0), "plaster")
	_build_massing(root, Vector3(8.0, 7.4, 13.0), Vector3(17.5, 0.0, 2.0), "plaster")
	_build_massing(root, Vector3(10.0, 5.6, 9.0), Vector3(4.0, 0.0, 30.5), "concrete")
	# Two street trees between the pad and the sidewalk.
	var trees: Array = [
		{"pos": Vector2(-9.4, 13.6), "scale": 0.72, "rot": 0.6, "y": 0.0, "variant": 0.4},
		{"pos": Vector2(10.2, 13.4), "scale": 0.66, "rot": 2.2, "y": 0.0, "variant": 0.7},
	]
	_add_trunks(root, trees, true, 0.82, 5.2)
	_add_clusters(root, trees, Vector3(0.0, 5.6, 0.0), 2.15, 1.3, true)
	_add_clusters(root, trees, Vector3(1.25, 6.7, 0.65), 1.8, 1.15, true)
	_add_clusters(root, trees, Vector3(-1.15, 6.4, -0.55), 1.7, 1.05, true)
	_add_clusters(root, trees, Vector3(0.2, 7.9, 0.1), 1.5, 1.1, true)
	return {"root": root, "tree_count": trees.size(), "near_tree_count": trees.size(), "clearingRadius": clearing, "preset": "urban_lot"}

static func _build_massing(root: Node3D, size: Vector3, base_center: Vector3, mat_id: String) -> void:
	## Simple neighbouring building block with a dark cap, tagged as site geometry.
	Kit.box(root, size, base_center + Vector3(0.0, size.y * 0.5, 0.0), mat_id, LYR, false, "site", "", false, Vector3.ZERO, false)
	Kit.box(root, Vector3(size.x + 0.25, 0.22, size.z + 0.25), base_center + Vector3(0.0, size.y + 0.11, 0.0), "charcoal-metal", LYR, false, "site", "", false, Vector3.ZERO, false)

static func _build_straight_path(root: Node3D, path_data: Dictionary, material: String, y: float, thickness: float) -> void:
	## Straight paved strip between the path start and end points (driveway, walkway).
	var s: Array = path_data.get("start", [0.0, 8.0])
	var e: Array = path_data.get("end", [0.0, 20.0])
	var a := Vector2(float(s[0]), float(s[1]))
	var b := Vector2(float(e[0]), float(e[1]))
	var length: float = a.distance_to(b)
	if length < 0.5:
		return
	var width: float = float(path_data.get("width", 1.5))
	var center := a.lerp(b, 0.5)
	var angle: float = atan2(b.x - a.x, b.y - a.y)
	Kit.box(root, Vector3(width, thickness, length), Vector3(center.x, y, center.y), material, LYR, false, "site", "", false, Vector3(0.0, angle, 0.0), false)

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

static func terrain_height(x: float, z: float, clearing: float = 11.6, path_pts: Array = [], relief: float = 1.0) -> float:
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
	return h * relief

static func _build_terrain(root: Node3D, clearing: float, path_pts: Array, material: String = "ground-forest", relief: float = 1.0) -> void:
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
			heights[j * (n + 1) + i] = terrain_height(x, z, clearing, path_pts, relief)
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
	Kit.tris_mesh(root, verts, norms, material, LYR, false, "site", "", false, false)

static func _build_path(root: Node3D, path_data: Dictionary, pts: Array, clearing: float = 11.6, relief: float = 1.0, material: String = "gravel", apron: bool = true) -> void:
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
		var ya: float = 0.035 + terrain_height(a.x, a.y, clearing, pts, relief)
		var yb: float = 0.035 + terrain_height(b.x, b.y, clearing, pts, relief)
		var nrm := Vector3.UP
		verts.append_array(PackedVector3Array([Vector3(la.x, ya, la.y), Vector3(ra.x, ya, ra.y), Vector3(lb.x, yb, lb.y)]))
		verts.append_array(PackedVector3Array([Vector3(ra.x, ya, ra.y), Vector3(rb.x, yb, rb.y), Vector3(lb.x, yb, lb.y)]))
		for k in 6:
			norms.append(nrm)
	Kit.tris_mesh(root, verts, norms, material, LYR, false, "site", "", false, false)
	if apron:
		# Short gravel apron from the deck steps to the start of the path.
		Kit.box(root, Vector3(2.1, 0.03, 1.1), Vector3(0.4, 0.025, 7.72), material, LYR, false, "site", "", false, Vector3.ZERO, false)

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

static func _build_forest(root: Node3D, radius: float, clearing: float, tree_total: int, seed_value: int, path_pts: Array, path_data: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## opts (all optional, defaults = woodland): pine_ratio, pine_mat, broad_mat, relief.
	var relief: float = float(opts.get("relief", 1.0))
	var pine_ratio: float = float(opts.get("pine_ratio", 0.76))
	var pine_mat: String = str(opts.get("pine_mat", "pine"))
	var broad_mat: String = str(opts.get("broad_mat", "leaf"))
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
		var y: float = terrain_height(base.x, base.y, clearing, path_pts, relief) - 0.06
		var rec := {"pos": base, "scale": s, "rot": rot_y, "y": y, "variant": rng.randf()}
		if kind_roll < pine_ratio:
			if d0 < 27.0:
				near_pines.append(rec)
			else:
				far_pines.append(rec)
		else:
			broadleaf.append(rec)

	var near_count := near_pines.size()
	# --- Near pines: trunk + three layered canopy tiers, cast shadows.
	_add_trunks(root, near_pines, true)
	_add_cones(root, near_pines, 5.4, 3.9, 2.55, pine_mat, true, 0.88)
	_add_cones(root, near_pines, 7.6, 3.5, 2.05, pine_mat, true, 0.96)
	_add_cones(root, near_pines, 9.6, 3.1, 1.5, pine_mat, true, 1.04)
	# --- Far pines: trunk + two simpler tiers, no shadows beyond the near zone.
	_add_trunks(root, far_pines, false)
	_add_cones(root, far_pines, 5.8, 4.6, 2.7, pine_mat, false, 0.9)
	_add_cones(root, far_pines, 8.7, 4.0, 1.9, pine_mat, false, 1.0)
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

static func _build_rocks_and_ferns(root: Node3D, clearing: float, seed_value: int, path_pts: Array, opts: Dictionary = {}) -> void:
	## opts (all optional, defaults = woodland): rock_mat, rock_count, fern_mat, fern_count,
	## shrub_mat, shrub_count, relief.
	var rock_mat: String = str(opts.get("rock_mat", "rock"))
	var fern_mat: String = str(opts.get("fern_mat", "fern"))
	var shrub_mat: String = str(opts.get("shrub_mat", "leaf"))
	var relief: float = float(opts.get("relief", 1.0))
	var fern_count: int = maxi(0, int(opts.get("fern_count", 150)))
	var shrub_count: int = maxi(0, int(opts.get("shrub_count", 46)))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 3
	# Boulders placed to frame the clearing rather than block the path or hero view.
	var rock_spots: Array = [
		Vector2(6.9, 4.2), Vector2(-7.3, 5.1), Vector2(7.8, 8.8), Vector2(-8.9, 9.6),
		Vector2(5.6, 12.2), Vector2(-4.4, 11.3), Vector2(8.8, 0.4), Vector2(-8.8, 0.2),
		Vector2(9.1, -2.6), Vector2(3.8, 10.6), Vector2(-7.6, 13.4), Vector2(11.2, 6.0),
	]
	var rock_count: int = clampi(int(opts.get("rock_count", rock_spots.size())), 0, rock_spots.size())
	for i in rock_count:
		var p: Vector2 = rock_spots[i]
		if _dist_to_polyline(p, path_pts) < 1.4:
			continue
		var s: float = rng.randf_range(0.42, 0.9)
		var gy: float = terrain_height(p.x, p.y, clearing, path_pts, relief)
		var mi := Kit.sphere(root, 1.0, Vector3(p.x, gy + s * 0.28, p.y), Vector3(s * 1.25, s * 0.7, s), rock_mat, LYR, false, "site", "", false, 9, Vector3(0.1 * float(i), float(i) * 0.7, 0.0), i < 6)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if i < 6 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Fern clumps around the clearing edge.
	var fern_mesh := SphereMesh.new()
	fern_mesh.radius = 0.55
	fern_mesh.height = 0.62
	fern_mesh.radial_segments = 8
	fern_mesh.rings = 4
	var fern_t: Array = []
	for i in fern_count:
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
		var y: float = terrain_height(p.x, p.y, clearing, path_pts, relief)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s * 1.25, s * 0.72, s * 1.25))
		fern_t.append(Transform3D(basis, Vector3(p.x, y + 0.18 * s, p.y)))
	Kit.multimesh(root, fern_mesh, fern_t, fern_mat, LYR, false, "site", "", false, false)
	# Low woodland shrubs further back.
	var shrub_mesh := SphereMesh.new()
	shrub_mesh.radius = 0.75
	shrub_mesh.height = 1.15
	shrub_mesh.radial_segments = 9
	shrub_mesh.rings = 4
	var shrub_t: Array = []
	for i in shrub_count:
		var ang: float = rng.randf() * TAU
		var rr: float = rng.randf_range(clearing + 1.0, clearing + 13.0)
		var p := Vector2(cos(ang) * rr, sin(ang) * rr)
		if _dist_to_polyline(p, path_pts) < 2.2:
			continue
		if p.x > -7.5 and p.x < 7.5 and p.y > 7.0 and p.y < 14.0:
			continue
		var s: float = rng.randf_range(0.55, 1.1)
		var y: float = terrain_height(p.x, p.y, clearing, path_pts, relief)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s * 1.2, s * 0.8, s * 1.1))
		shrub_t.append(Transform3D(basis, Vector3(p.x, y + 0.45 * s, p.y)))
	Kit.multimesh(root, shrub_mesh, shrub_t, shrub_mat, LYR, false, "site", "", false, true)

# ===========================================================================
# Lighting study: runtime GI modes and astronomical solar position (Phase 4A)
# ===========================================================================
# Scene axes: +X = east, -Z = north (compass 0 degrees), +Z = south (deck side).
# Azimuth is measured clockwise from north; north_deg rotates the building's north arrow
# away from world -Z (positive = clockwise seen from above).
# Local clock time is converted to solar time with the local standard meridian
# (round(longitude / 15) * 15 deg) plus the equation of time.

const GI_MODES := ["ambient", "sdfgi", "voxel"]
const GI_LABELS := {"ambient": "Ambient + SSAO", "sdfgi": "SDFGI", "voxel": "VoxelGI"}
const DEFAULT_SOLAR := {
	"enabled": false,
	"latitude_deg": 44.0,
	"longitude_deg": -71.5,
	"date": "2026-06-21",
	"time_h": 10.0,
	"north_deg": 0.0,
}
const VOXEL_NODE_NAME := "VoxelGI"
const VOXEL_META_DATA := "hw_voxel_data"
const VOXEL_META_SIG := "hw_voxel_sig"
const VOXEL_META_BAKED_SIG := "hw_voxel_baked_sig"

# ---------------------------------------------------------------------------
# Solar math
# ---------------------------------------------------------------------------

static func default_solar() -> Dictionary:
	return DEFAULT_SOLAR.duplicate(true)

static func is_valid_date(date_text: String) -> bool:
	## Strict YYYY-MM-DD check with month lengths (leap years included).
	var parts := date_text.strip_edges().split("-")
	if parts.size() != 3:
		return false
	for part in parts:
		if part.length() == 0:
			return false
		for ch in part:
			if ch < "0" or ch > "9":
				return false
	if parts[0].length() != 4 or parts[1].length() > 2 or parts[2].length() > 2:
		return false
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if year < 1900 or year > 2200 or month < 1 or month > 12:
		return false
	return day >= 1 and day <= days_in_month(year, month)

static func days_in_month(year: int, month: int) -> int:
	match month:
		2:
			return 29 if (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)) else 28
		4, 6, 9, 11:
			return 30
		_:
			return 31

static func date_to_day_of_year(date_text: String) -> int:
	## 1..366; returns the summer solstice (172) for an invalid date.
	if not is_valid_date(date_text):
		return 172
	var parts := date_text.strip_edges().split("-")
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	var total := day
	for m in range(1, month):
		total += days_in_month(year, m)
	return clampi(total, 1, 366)

static func day_of_year_to_date(day_of_year: int, year: int = 2026) -> String:
	var doy: int = clampi(day_of_year, 1, 366)
	var month := 1
	while month < 12 and doy > days_in_month(year, month):
		doy -= days_in_month(year, month)
		month += 1
	return "%04d-%02d-%02d" % [year, month, clampi(doy, 1, days_in_month(year, month))]

static func format_time(time_h: float) -> String:
	## Local clock label for the scrubber, e.g. "09:30".
	var t: float = wrapf(time_h, 0.0, 24.0)
	var minutes: int = int(round(t * 60.0)) % (24 * 60)
	return "%02d:%02d" % [minutes / 60, minutes % 60]

static func normalize_solar(settings: Dictionary) -> Dictionary:
	## Sanitised copies of the solar settings with defaults for missing or bad values.
	var out: Dictionary = DEFAULT_SOLAR.duplicate(true)
	if settings.is_empty():
		return out
	out["enabled"] = bool(settings.get("enabled", false))
	for key in ["latitude_deg", "longitude_deg", "time_h", "north_deg"]:
		if settings.has(key) and (settings[key] is float or settings[key] is int):
			out[key] = float(settings[key])
	out["latitude_deg"] = clampf(float(out["latitude_deg"]), -89.9, 89.9)
	out["longitude_deg"] = clampf(float(out["longitude_deg"]), -180.0, 180.0)
	out["time_h"] = wrapf(float(out["time_h"]), 0.0, 24.0)
	out["north_deg"] = clampf(float(out["north_deg"]), -180.0, 180.0)
	var date_text := str(settings.get("date", out["date"]))
	if is_valid_date(date_text):
		out["date"] = date_text.strip_edges()
	return out

static func solar_position(latitude_deg: float, longitude_deg: float, day_of_year: int, local_hour: float, north_offset_deg: float = 0.0) -> Dictionary:
	## Astronomical sun position for a local clock hour. Returns altitude above the horizon and
	## compass azimuth (clockwise from the building's north arrow), both in degrees.
	var lat: float = deg_to_rad(clampf(latitude_deg, -89.9, 89.9))
	var n: float = float(clampi(day_of_year, 1, 366))
	# Solar declination (Cooper) and equation of time (minutes).
	var dec: float = deg_to_rad(23.44 * sin(TAU * (284.0 + n) / 365.0))
	var b: float = TAU * (n - 81.0) / 364.0
	var eot_min: float = 9.87 * sin(2.0 * b) - 7.53 * cos(b) - 1.5 * sin(b)
	var meridian: float = roundf(longitude_deg / 15.0) * 15.0
	var solar_time: float = local_hour + (longitude_deg - meridian) / 15.0 + eot_min / 60.0
	var hour_angle: float = deg_to_rad(15.0 * (solar_time - 12.0))
	var sin_alt: float = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hour_angle)
	var alt_rad: float = asin(clampf(sin_alt, -1.0, 1.0))
	# Azimuth from south, then to compass azimuth from north.
	var az_from_south: float = atan2(sin(hour_angle), cos(hour_angle) * sin(lat) - tan(dec) * cos(lat))
	var az_deg: float = fposmod(rad_to_deg(az_from_south) + 180.0 + north_offset_deg, 360.0)
	return {"altitude_deg": rad_to_deg(alt_rad), "azimuth_deg": az_deg}

static func solar_direction(altitude_deg: float, azimuth_deg: float) -> Vector3:
	## Direction the sunlight travels (the DirectionalLight3D -Z axis).
	## Sun at altitude a, compass azimuth az: toward the sun = (cos a sin az, sin a, -cos a cos az).
	var alt: float = deg_to_rad(altitude_deg)
	var az: float = deg_to_rad(azimuth_deg)
	var toward := Vector3(cos(alt) * sin(az), sin(alt), -cos(alt) * cos(az))
	return (-toward).normalized()

static func solar_lighting(altitude_deg: float, azimuth_deg: float) -> Dictionary:
	## Sun (or night fill) colour, energy and direction from altitude.
	if altitude_deg <= -6.0:
		return {"direction": Vector3(0.36, -0.55, -0.6).normalized(), "color": Color(0.5, 0.64, 0.95), "energy": 0.6, "is_night": true, "day": 0.0}
	if altitude_deg <= 0.0:
		var tt: float = clampf((altitude_deg + 6.0) / 6.0, 0.0, 1.0)
		return {"direction": solar_direction(altitude_deg, azimuth_deg), "color": Color(0.5, 0.64, 0.95).lerp(Color(1.0, 0.55, 0.36), tt), "energy": lerpf(0.6, 1.1, tt), "is_night": false, "day": 0.0}
	if altitude_deg <= 12.0:
		var t1: float = altitude_deg / 12.0
		return {"direction": solar_direction(altitude_deg, azimuth_deg), "color": Color(1.0, 0.55, 0.34).lerp(Color(1.0, 0.72, 0.48), t1), "energy": lerpf(1.1, 2.6, t1), "is_night": false, "day": t1 * 0.3}
	if altitude_deg <= 30.0:
		var t2: float = (altitude_deg - 12.0) / 18.0
		return {"direction": solar_direction(altitude_deg, azimuth_deg), "color": Color(1.0, 0.72, 0.48).lerp(Color(1.0, 0.9, 0.78), t2), "energy": lerpf(2.6, 2.9, t2), "is_night": false, "day": 0.3 + t2 * 0.4}
	var t3: float = clampf((altitude_deg - 30.0) / 30.0, 0.0, 1.0)
	return {"direction": solar_direction(altitude_deg, azimuth_deg), "color": Color(1.0, 0.9, 0.78).lerp(Color(1.0, 0.95, 0.86), t3), "energy": lerpf(2.9, 3.0, t3), "is_night": false, "day": 0.7 + t3 * 0.3}

static func solar_state(settings: Dictionary) -> Dictionary:
	## Full solar snapshot for the UI and the renderer.
	var s: Dictionary = normalize_solar(settings)
	var doy: int = date_to_day_of_year(str(s["date"]))
	var pos: Dictionary = solar_position(float(s["latitude_deg"]), float(s["longitude_deg"]), doy, float(s["time_h"]), float(s["north_deg"]))
	var light: Dictionary = solar_lighting(float(pos["altitude_deg"]), float(pos["azimuth_deg"]))
	return {
		"settings": s,
		"day_of_year": doy,
		"altitude_deg": float(pos["altitude_deg"]),
		"azimuth_deg": float(pos["azimuth_deg"]),
		"direction": light["direction"],
		"color": light["color"],
		"energy": float(light["energy"]),
		"is_night": bool(light["is_night"]),
		"day": float(light["day"]),
	}

# ---------------------------------------------------------------------------
# Apply solar override to the 3D scene
# ---------------------------------------------------------------------------

static func apply_solar(env: Environment, sun: DirectionalLight3D, sky_mat: ProceduralSkyMaterial, view: Dictionary) -> Dictionary:
	## Overrides sun direction/colour/energy and the sky/ambient/fog tint when solar mode is on.
	## Returns {"applied": false} and changes nothing when solar mode is off.
	var st: Dictionary = solar_state(view.get("solar", {}) if view.get("solar", {}) is Dictionary else {})
	if not bool(st["settings"]["enabled"]) or sun == null:
		return {"applied": false}
	var dir: Vector3 = st["direction"]
	var up_ref := Vector3.UP if absf(dir.y) < 0.999 else Vector3(0.0, 0.0, 1.0)
	sun.look_at_from_position(Vector3.ZERO, dir, up_ref)
	sun.light_color = st["color"]
	sun.light_energy = float(st["energy"])
	if env != null:
		var alt: float = float(st["altitude_deg"])
		if bool(st["is_night"]):
			env.ambient_light_color = Color(0.24, 0.32, 0.55)
			env.ambient_light_energy = 0.36
			env.fog_light_color = Color(0.08, 0.12, 0.2)
			if sky_mat != null:
				sky_mat.sky_top_color = Color(0.018, 0.032, 0.08)
				sky_mat.sky_horizon_color = Color(0.10, 0.14, 0.24)
				sky_mat.ground_bottom_color = Color(0.02, 0.03, 0.04)
				sky_mat.ground_horizon_color = Color(0.07, 0.10, 0.16)
		else:
			var day_t: float = clampf(alt / 30.0, 0.0, 1.0)
			var dusk_t: float = clampf((alt + 6.0) / 6.0, 0.0, 1.0) if alt < 0.0 else 1.0
			var amb_col: Color = Color(0.72, 0.64, 0.58).lerp(Color(0.7, 0.78, 0.86), day_t)
			env.ambient_light_color = Color(0.24, 0.32, 0.55).lerp(amb_col, dusk_t)
			env.ambient_light_energy = lerpf(0.36, lerpf(0.68, 0.85, day_t), dusk_t)
			env.fog_light_color = Color(0.08, 0.12, 0.2).lerp(Color(0.86, 0.58, 0.35).lerp(Color(0.66, 0.74, 0.78), day_t), dusk_t)
			if sky_mat != null:
				sky_mat.sky_top_color = Color(0.2, 0.31, 0.46).lerp(Color(0.2, 0.4, 0.66), day_t)
				sky_mat.sky_horizon_color = Color(0.98, 0.62, 0.36).lerp(Color(0.72, 0.82, 0.88), day_t)
				sky_mat.ground_bottom_color = Color(0.07, 0.09, 0.065)
				sky_mat.ground_horizon_color = Color(0.62, 0.42, 0.26).lerp(Color(0.58, 0.62, 0.52), day_t)
	return {"applied": true, "solar": st}

# ---------------------------------------------------------------------------
# GI modes: ambient fallback, SDFGI, runtime-baked VoxelGI
# ---------------------------------------------------------------------------

static func gi_mode_of(view: Dictionary) -> String:
	var mode := str(view.get("giMode", "ambient"))
	return mode if GI_MODES.has(mode) else "ambient"

static func _voxel_bounds(bounds: AABB) -> AABB:
	var box := bounds
	if box.size.x < 1.0 or box.size.y < 1.0 or box.size.z < 1.0:
		box = AABB(Vector3(-8.5, -0.6, -5.0), Vector3(17.0, 7.5, 14.5))
	var center: Vector3 = box.get_center() + Vector3(0.0, 0.6, 0.0)
	var size: Vector3 = Vector3(maxf(10.0, box.size.x + 2.5), maxf(7.0, box.size.y + 2.5), maxf(10.0, box.size.z + 2.5))
	return AABB(center - size * 0.5, size)

static func _remove_voxel(world_root: Node3D) -> void:
	if world_root == null:
		return
	var existing: Node = world_root.get_node_or_null(VOXEL_NODE_NAME)
	if existing != null:
		world_root.remove_child(existing)
		existing.free()

static func apply_gi(world_root: Node3D, env: Environment, view: Dictionary, workspace: String, quality: String, bounds: AABB = AABB(), project: Dictionary = {}) -> Dictionary:
	## Applies the selected GI mode. "ambient" leaves the preset ambient + SSAO untouched.
	## "sdfgi" switches on Environment SDFGI. "voxel" creates a VoxelGI node covering the house
	## and bakes it at runtime with VoxelGI.bake(); the baked VoxelGIData is cached on
	## world_root by project hash so show/hide or quality changes do not re-bake unchanged geometry.
	## GI is skipped in Plan workspace and in the lightweight "edit" quality (drag preview).
	if env == null:
		return {"mode": gi_mode_of(view), "active": false, "error": "no environment"}
	var mode: String = gi_mode_of(view)
	var active: bool = mode != "ambient" and quality != "edit" and workspace != "plan"
	if not active:
		env.sdfgi_enabled = false
		_remove_voxel(world_root)
		return {"mode": mode, "active": false}
	if mode == "sdfgi":
		_remove_voxel(world_root)
		env.sdfgi_enabled = true
		env.sdfgi_use_occlusion = true
		env.sdfgi_read_sky_light = true
		env.sdfgi_cascades = 4 if quality == "capture" else 3
		env.sdfgi_min_cell_size = 0.2
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		env.sdfgi_energy = 1.0
		env.sdfgi_bounce_feedback = 0.5
		env.sdfgi_cascade0_distance = 12.8
		env.sdfgi_max_distance = 60.0
		env.sdfgi_normal_bias = 1.1
		env.sdfgi_probe_bias = 1.1
		return {"mode": "sdfgi", "active": true}
	# --- VoxelGI.
	env.sdfgi_enabled = false
	if world_root == null:
		return {"mode": "voxel", "active": false, "error": "no world root"}
	var box: AABB = _voxel_bounds(bounds)
	var subdiv: int = VoxelGI.SUBDIV_128 if quality == "capture" else VoxelGI.SUBDIV_64
	var sig: String = str(hash(var_to_bytes([project, box.position, box.size, subdiv])))
	var node := world_root.get_node_or_null(VOXEL_NODE_NAME) as VoxelGI
	if node == null:
		node = VoxelGI.new()
		node.name = VOXEL_NODE_NAME
		world_root.add_child(node)
	node.position = box.get_center()
	node.size = box.size
	node.subdiv = subdiv
	node.visible = true
	var baked_sig: String = str(world_root.get_meta(VOXEL_META_BAKED_SIG)) if world_root.has_meta(VOXEL_META_BAKED_SIG) else ""
	var cached_data = world_root.get_meta(VOXEL_META_DATA) if world_root.has_meta(VOXEL_META_DATA) else null
	if baked_sig != sig or cached_data == null or not (cached_data is VoxelGIData):
		var data := VoxelGIData.new()
		node.data = data
		var t0: int = Time.get_ticks_msec()
		node.bake()
		var bake_ms: int = Time.get_ticks_msec() - t0
		world_root.set_meta(VOXEL_META_DATA, node.data)
		world_root.set_meta(VOXEL_META_BAKED_SIG, sig)
		return {"mode": "voxel", "active": true, "baked": true, "bake_ms": bake_ms, "size": box.size, "subdiv": subdiv}
	node.data = cached_data
	return {"mode": "voxel", "active": true, "baked": false, "bake_ms": 0, "size": box.size, "subdiv": subdiv}

static func _apply_preset_atmosphere(env: Environment, sky_mat: ProceduralSkyMaterial, preset: String) -> void:
	## Subtle per-site haze and sky tint. Runs after preset/solar lighting only when solar did
	## not override the sky, and never touches the woodland default. All changes are small lerps
	## so night lighting stays dark.
	if preset == "woodland" or preset == "":
		return
	match preset:
		"desert_mesa":
			if sky_mat != null:
				sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.9, 0.76, 0.56), 0.5)
				sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(Color(0.46, 0.58, 0.72), 0.25)
			if env != null:
				env.fog_light_color = env.fog_light_color.lerp(Color(0.9, 0.74, 0.54), 0.4)
		"coastal_meadow":
			if sky_mat != null:
				sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.86, 0.92, 0.94), 0.3)
			if env != null:
				env.fog_light_color = env.fog_light_color.lerp(Color(0.82, 0.88, 0.9), 0.25)
		"alpine_ridge":
			if sky_mat != null:
				sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(Color(0.16, 0.34, 0.62), 0.3)
				sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.7, 0.82, 0.92), 0.25)
			if env != null:
				env.fog_light_color = env.fog_light_color.lerp(Color(0.62, 0.74, 0.86), 0.2)

static func apply_view_extras(env: Environment, sun: DirectionalLight3D, world_root: Node3D, sky_mat: ProceduralSkyMaterial, view: Dictionary, workspace: String, quality: String, bounds: AABB = AABB(), project: Dictionary = {}) -> Dictionary:
	## Single entry point for HWSceneView._apply_view_settings(): applies the selected GI mode
	## and the solar override. Ambient fallback and preset lighting are left untouched when
	## giMode is "ambient" and solar.enabled is false.
	var gi: Dictionary = apply_gi(world_root, env, view, workspace, quality, bounds, project)
	# The Plan workspace never shows the sun; leave its preset lighting untouched.
	var solar: Dictionary = {"applied": false} if workspace == "plan" else apply_solar(env, sun, sky_mat, view)
	if workspace != "plan" and not bool(solar.get("applied", false)):
		_apply_preset_atmosphere(env, sky_mat, preset_of(project))
	return {"gi": gi, "solar": solar}

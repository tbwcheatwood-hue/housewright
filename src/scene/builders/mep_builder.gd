extends RefCounted
class_name HWMEPBuilder
## Services layer for the Woodland Cabin. Phase 1 keeps the v1 illustrative service routes
## (cold/hot water, electrical trunk, distribution board) for the first level; Phase 3C extends
## this builder with project mepNodes/mepRuns (Electrical, Plumbing, HVAC).
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}
## Preview builds skip services entirely, as in the v1 builder.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")

const LYR_SERVICES := "services"

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	# The illustrative routes are drawn for the main level only (model-space coordinates).
	if level_id != Schema.first_level_id(project):
		return {"members": members, "missing": missing}
	var fy: float = Schema.level_elevation_m(level)
	var fz: float = 0.0
	var has_feature: bool = false
	for w in project.get("walls", []):
		if str(w.get("id", "")) == "w-feature":
			fz = (float(w["a"][1]) + float(w["b"][1])) * 0.5
			has_feature = true
			break
	if not has_feature:
		for w in project.get("walls", []):
			if str(w.get("kind", "")) == "interior" and Geometry.is_horizontal(w):
				fz = (float(w["a"][1]) + float(w["b"][1])) * 0.5
				break
	var zf: float = fz + 0.095
	# Cold water (blue): bath side -> along the partition -> up to the kitchen sink run.
	_polyline_tube(container, [
		Vector3(-2.35, fy + 0.1, zf), Vector3(-2.35, fy + 0.3, zf), Vector3(-6.0, fy + 0.3, zf),
		Vector3(-6.0, fy + 0.62, zf), Vector3(-6.0, fy + 0.62, 0.72), Vector3(-6.0, fy + 0.84, 0.72),
	], 0.022, "blue-service")
	# Hot water (copper): parallel run slightly higher, with a branch into the bath.
	_polyline_tube(container, [
		Vector3(-2.08, fy + 0.1, zf + 0.028), Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-5.86, fy + 0.37, zf + 0.028),
		Vector3(-5.86, fy + 0.56, zf + 0.028), Vector3(-5.86, fy + 0.56, 0.9), Vector3(-5.86, fy + 0.84, 0.9),
	], 0.02, "copper")
	_polyline_tube(container, [
		Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-2.08, fy + 0.4, zf - 0.03), Vector3(-2.08, fy + 0.4, -2.7),
		Vector3(-2.08, fy + 0.95, -2.7), Vector3(-2.5, fy + 0.95, -2.7),
	], 0.018, "copper")
	_polyline_tube(container, [
		Vector3(-2.35, fy + 0.3, zf), Vector3(-2.35, fy + 0.3, -2.82), Vector3(-2.35, fy + 0.9, -2.82),
	], 0.02, "blue-service")
	# Electrical (yellow): upper trunk along the partition, branches and a small board.
	_polyline_tube(container, [
		Vector3(-6.15, fy + 2.55, zf + 0.01), Vector3(6.05, fy + 2.55, zf + 0.01),
	], 0.021, "yellow-service")
	for bx in [-6.05, -4.85, -2.0, 0.35, 0.85, 3.4, 5.75]:
		_polyline_tube(container, [
			Vector3(bx, fy + 2.55, zf + 0.01), Vector3(bx, fy + 1.25, zf + 0.01),
		], 0.015, "yellow-service")
	# Ceiling / attic distribution from the board toward the east rooms.
	_polyline_tube(container, [
		Vector3(6.02, fy + 2.55, zf + 0.01), Vector3(6.02, fy + 2.6, fz - 0.35), Vector3(6.02, fy + 2.6, -2.4),
		Vector3(3.2, fy + 2.6, -2.4), Vector3(3.2, fy + 1.3, -2.4),
	], 0.016, "yellow-service")
	_polyline_tube(container, [
		Vector3(6.02, fy + 2.6, -0.4), Vector3(4.4, fy + 2.6, -0.4), Vector3(4.4, fy + 2.15, fz + 0.12),
	], 0.016, "yellow-service")
	# Small distribution board.
	Kit.box(container, Vector3(0.3, 0.4, 0.085), Vector3(6.02, fy + 1.62, fz + 0.08), "smoked-metal", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)
	Kit.box(container, Vector3(0.22, 0.08, 0.02), Vector3(6.02, fy + 1.73, fz + 0.13), "brass", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)
	return {"members": members, "missing": missing}

static func _polyline_tube(container: Node3D, pts: Array, radius: float, mat_id: String) -> void:
	for i in range(pts.size() - 1):
		Kit.beam_between(container, pts[i], pts[i + 1], radius, mat_id, LYR_SERVICES, false, "none", "", false, 8, false)
	# Small spheres at elbows so bends read as continuous.
	for i in range(1, pts.size() - 1):
		Kit.sphere(container, radius * 1.15, pts[i], Vector3.ONE, mat_id, LYR_SERVICES, false, "none", "", false, 8, Vector3.ZERO, false)

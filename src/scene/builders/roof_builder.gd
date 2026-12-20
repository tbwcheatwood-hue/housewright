extends RefCounted
class_name HWRoofBuilder
## Gable roof, gable-end walls, rafters and roof trims for one level. Phase 1 keeps the v1
## single gable geometry; Phase 3B replaces this file with the hip/valley/dormer roof solver.
##
## Repeated non-pickable overlays (standing seams, rafters) are batched through HWBuildBatch.
## Pickable roof parts (panels, sheathing, ridge cap, eave fascia, gutter, soffit, barge boards)
## stay individual MeshInstance3D nodes with the roof id.
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Batch = preload("res://src/scene/builders/build_batch.gd")
const Log = preload("res://src/scene/builders/member_log.gd")

const LYR_ENVELOPE := "envelope"
const LYR_FINISHES := "finishes"
const LYR_FRAMING := "framing"

static func first_gable_roof(project: Dictionary) -> Dictionary:
	## First supported gable roof (ridge along X) in the project, or {} when there is none.
	for r in project.get("roofs", []):
		if r is Dictionary and str(r.get("type", "")) == "gable" and str(r.get("ridgeAxis", "x")) == "x":
			return r
	return {}

static func roof_metrics(project: Dictionary, roof: Dictionary) -> Dictionary:
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var zmin: float = ext.position.y
	var zmax: float = ext.end.y
	var zc: float = (zmin + zmax) * 0.5
	var half_depth: float = (zmax - zmin) * 0.5
	var base_y: float = float(roof.get("baseHeight", 3.30))
	var ridge_y: float = float(roof.get("ridgeHeight", 5.15))
	var slope: float = (ridge_y - base_y) / maxf(0.01, half_depth)
	return {"ext": ext, "zmin": zmin, "zmax": zmax, "zc": zc, "halfDepth": half_depth, "slope": slope, "baseY": base_y, "ridgeY": ridge_y}

static func ceiling_y(project: Dictionary, x: float, z: float) -> float:
	var roof: Dictionary = first_gable_roof(project)
	if roof.is_empty():
		return Schema.FLOOR_Y + 2.9
	var m: Dictionary = roof_metrics(project, roof)
	return float(m["ridgeY"]) - float(m["slope"]) * absf(z - float(m["zc"])) - 0.24

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	var preview: bool = bool(opts.get("preview", false))
	var fy: float = Schema.level_elevation_m(level)
	var roof: Dictionary = {}
	for r in project.get("roofs", []):
		if r is Dictionary and Schema.entity_level_id(project, "roofs", r) == level_id:
			if str(r.get("type", "")) == "gable" and str(r.get("ridgeAxis", "x")) == "x":
				roof = r
				break
	if roof.is_empty():
		return {"members": members, "missing": missing}
	_build_gables(container, project, roof, level_id, fy)
	_build_roof(container, project, roof, level_id, preview, members)
	return {"members": members, "missing": missing}

# ---------------------------------------------------------------------------
# Gable ends (with the triangular gable glazing on the east end)
# ---------------------------------------------------------------------------

static func _build_gables(container: Node3D, project: Dictionary, roof: Dictionary, level_id: String, fy: float) -> void:
	var m: Dictionary = roof_metrics(project, roof)
	var ext: Rect2 = m["ext"]
	var zmin: float = float(m["zmin"]) - 0.11
	var zmax: float = float(m["zmax"]) + 0.11
	var zc: float = float(m["zc"])
	var top_y: float = fy + 3.0
	var ridge_y: float = float(m["ridgeY"])
	var slope: float = float(m["slope"])
	var gable_window: Dictionary = {}
	for o in project.get("openings", []):
		if bool(o.get("gable", false)) and Schema.entity_level_id(project, "openings", o) == level_id:
			gable_window = o
			break
	for end in ["east", "west"]:
		var x_wall: float = ext.end.x if end == "east" else ext.position.x
		var x_out: float = x_wall - 0.022 if end == "east" else x_wall + 0.022
		var x_in: float = x_wall - 0.065 if end == "east" else x_wall + 0.065
		var wid: String = ""
		var w_here: Dictionary = {}
		for w in project.get("walls", []):
			if Schema.entity_level_id(project, "walls", w) != level_id:
				continue
			if end == "east" and str(w.get("id", "")) == "w-east":
				w_here = w
			elif end == "west" and str(w.get("id", "")) == "w-west":
				w_here = w
		if not w_here.is_empty():
			wid = str(w_here.get("id", ""))
		if end == "east" and not gable_window.is_empty():
			var gid := str(gable_window.get("id", ""))
			var z0: float = minf(float(ext.position.y) + float(gable_window.get("offset", 4.8)) - float(gable_window.get("width", 4.4)) * 0.5 + 0.11, zmax - 0.2)
			var z1: float = maxf(float(ext.position.y) + float(gable_window.get("offset", 4.8)) + float(gable_window.get("width", 4.4)) * 0.5 - 0.11, zmin + 0.2)
			z0 = clampf(z0, zmin + 0.1, zmax - 0.3)
			z1 = clampf(z1, z0 + 0.5, zmax - 0.1)
			var gtop := func(z: float) -> float:
				return ridge_y - slope * absf(z - zc) - 0.15
			var apex_exists: bool = zc > z0 and zc < z1
			var left_poly := PackedVector2Array()
			var right_poly := PackedVector2Array()
			var hole := PackedVector2Array()
			if apex_exists:
				var left_top: float = float(gtop.call(z0))
				var right_top: float = float(gtop.call(z1))
				var apex_top: float = float(gtop.call(zc)) + 0.08
				left_poly = PackedVector2Array([Vector2(zmin, top_y), Vector2(z0, top_y), Vector2(z0, left_top), Vector2(zc, apex_top)])
				right_poly = PackedVector2Array([Vector2(z1, top_y), Vector2(zmax, top_y), Vector2(zc, apex_top), Vector2(z1, right_top)])
				hole = PackedVector2Array([Vector2(z0, top_y), Vector2(z1, top_y), Vector2(z1, right_top), Vector2(zc, float(gtop.call(zc))), Vector2(z0, left_top)])
			if not left_poly.is_empty():
				Kit.prism_along_x(container, left_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
				Kit.prism_along_x(container, right_poly, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
				Kit.prism_along_x(container, left_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
				Kit.prism_along_x(container, right_poly, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)
				Kit.prism_along_x(container, hole, x_wall - 0.08, 0.022, "glass", LYR_ENVELOPE, false, "opening", gid, true, false)
				# Gable screen mullions and a transom railing line.
				var cols: int = 4
				for i in range(1, cols):
					var mz: float = lerpf(z0, z1, float(i) / float(cols))
					var top_m: float = float(gtop.call(mz))
					var mh: float = maxf(0.1, top_m - top_y + 0.02)
					Kit.box(container, Vector3(0.075, mh, 0.055), Vector3(x_wall - 0.08, top_y + mh * 0.5 - 0.01, mz), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
				Kit.box(container, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, top_y + 0.035, (z0 + z1) * 0.5), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true)
				Kit.box(container, Vector3(0.09, 0.06, z1 - z0), Vector3(x_wall - 0.08, float(gtop.call(z0)) + 0.06, (z0 + z1) * 0.5 - 0.3), "charcoal-metal", LYR_ENVELOPE, false, "opening", gid, true, Vector3(0.0, 0.0, 0.0))
				# Side infill next to the irregular hole top along the roof slopes.
				var lfill_top: float = float(gtop.call(z0))
				var rfill_top: float = float(gtop.call(z1))
				if zc - z0 > 0.02:
					Kit.prism_along_x(container, PackedVector2Array([Vector2(z0, lfill_top), Vector2(z0, ridge_y - slope * absf(z0 - zc)), Vector2(z0 + 0.01, ridge_y - slope * absf(z0 + 0.01 - zc)), Vector2(z0 + 0.01, lfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
				if z1 - zc > 0.02:
					Kit.prism_along_x(container, PackedVector2Array([Vector2(z1 - 0.01, rfill_top), Vector2(z1 - 0.01, ridge_y - slope * absf(z1 - 0.01 - zc)), Vector2(z1, ridge_y - slope * absf(z1 - zc)), Vector2(z1, rfill_top)]), x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, false)
				continue
		var full := PackedVector2Array([Vector2(zmin, top_y), Vector2(zmax, top_y), Vector2(zc, ridge_y)])
		Kit.prism_along_x(container, full, x_out, 0.04, "cedar", LYR_ENVELOPE, false, "wall", wid, true)
		Kit.prism_along_x(container, full, x_in, 0.03, "plaster", LYR_FINISHES, false, "wall", wid, true)

# ---------------------------------------------------------------------------
# Roof panels, standing seams, trims and rafters
# ---------------------------------------------------------------------------

static func _build_roof(container: Node3D, project: Dictionary, roof: Dictionary, level_id: String, preview: bool, members: Array) -> void:
	var rid := str(roof.get("id", "roof-main"))
	var m: Dictionary = roof_metrics(project, roof)
	var ext: Rect2 = m["ext"]
	var zc: float = float(m["zc"])
	var half: float = float(m["halfDepth"])
	var slope: float = float(m["slope"])
	var ridge_y: float = float(m["ridgeY"])
	var overhang: float = float(roof.get("overhang", 0.62))
	var gable_overhang: float = float(roof.get("gableOverhang", 0.46))
	var thick: float = float(roof.get("thickness", 0.16))
	var angle: float = atan(slope)
	var run: float = half + overhang
	var eave_y: float = ridge_y - slope * run
	var slope_len: float = sqrt(run * run + (ridge_y - eave_y) * (ridge_y - eave_y))
	var xmid: float = ext.position.x + ext.size.x * 0.5
	var roof_len_x: float = ext.size.x + gable_overhang * 2.0
	var x_start: float = ext.position.x - gable_overhang
	var x_end: float = ext.end.x + gable_overhang
	var mat_roof := str(roof.get("material", "standing-seam"))
	var mat_fascia := str(roof.get("fasciaMaterial", "charcoal-metal"))
	var mat_soffit := str(roof.get("soffitMaterial", "cedar"))
	var inside_len: float = ext.size.x - 0.26
	var inside_run: float = half
	var inside_len_slope: float = sqrt(inside_run * inside_run + (slope * inside_run) * (slope * inside_run))
	var batches: Dictionary = {}

	for side in [1.0, -1.0]:
		var sgn: float = float(side)
		var rot_x: float = angle * sgn
		var sdir := Vector3(0.0, -sin(angle), sgn * cos(angle))
		var nrm := Vector3(0.0, cos(angle), sgn * sin(angle))
		var ridge_pt := Vector3(xmid, ridge_y, zc)
		var top_center: Vector3 = ridge_pt + sdir * (slope_len * 0.5)
		var panel_center: Vector3 = top_center - nrm * (thick * 0.5)
		Kit.box(container, Vector3(roof_len_x, thick, slope_len + 0.02), panel_center, mat_roof, LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
		# Sheathing sheet just below the metal.
		Kit.box(container, Vector3(roof_len_x - 0.04, 0.045, slope_len - 0.04), top_center - nrm * (thick + 0.025), "roof-sheathing", LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
		if preview:
			continue
		# Standing seams (batched non-pickable overlays).
		var spacing: float = 0.46
		var rib_count: int = int(floor((roof_len_x - 0.2) / spacing))
		for i in rib_count + 1:
			var rx: float = x_start + 0.12 + float(i) * spacing
			if rx > x_end - 0.06:
				break
			var rp: Vector3 = top_center + Vector3(rx - xmid, 0.0, 0.0) + nrm * 0.026
			Batch.add(batches, mat_fascia, LYR_ENVELOPE, true, false, Batch.box_transform(Vector3(0.034, 0.045, slope_len - 0.02), rp, Vector3(rot_x, 0.0, 0.0)))
		# Ridge cap and eave fascia / gutter.
		Kit.box(container, Vector3(roof_len_x + 0.05, 0.1, 0.28), Vector3(xmid, ridge_y + 0.035, zc), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
		var eave_z: float = zc + sgn * run
		Kit.box(container, Vector3(roof_len_x + 0.06, 0.18, 0.06), Vector3(xmid, eave_y - 0.035, eave_z + sgn * 0.01), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true)
		Kit.cyl(container, 0.06, 0.06, roof_len_x - 0.1, Vector3(xmid, eave_y - 0.13, eave_z + sgn * 0.08), mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(0.0, 0.0, PI * 0.5), 10, true, true, false)
		# Soffit under the overhang.
		var soffit_z: float = zc + sgn * (half + overhang * 0.5)
		var soffit_y: float = eave_y + slope * (overhang * 0.5) - thick - 0.075
		Kit.box(container, Vector3(inside_len + gable_overhang * 1.4, 0.035, overhang + 0.12), Vector3(xmid, soffit_y, soffit_z), mat_soffit, LYR_ENVELOPE, true, "roof", rid, true)
		# Warm timber ceiling below the rafters.
		var ceil_center: Vector3 = ridge_pt + sdir * (inside_len_slope * 0.5) - nrm * (thick + 0.175)
		Kit.box(container, Vector3(inside_len, 0.04, inside_len_slope + 0.04), ceil_center, "oak-furniture", LYR_FINISHES, true, "roof", rid, false, Vector3(rot_x, 0.0, 0.0))
		# Rafters in the framing layer (batched, with member metadata).
		var rafter_spacing: float = 0.62
		var rafter_count: int = int(floor((roof_len_x - 0.4) / rafter_spacing))
		var rafter_len: float = slope_len - 0.05
		var r_idx: int = 0
		var side_tag: String = "s" if sgn > 0.0 else "n"
		for i in rafter_count + 1:
			var x: float = x_start + 0.3 + float(i) * rafter_spacing
			if x > x_end - 0.2:
				break
			var rc: Vector3 = ridge_pt + Vector3(x - xmid, 0.0, 0.0) + sdir * (slope_len * 0.5) - nrm * (thick + 0.1)
			Batch.add(batches, "timber-frame", LYR_FRAMING, true, true, Batch.box_transform(Vector3(0.055, 0.17, rafter_len), rc, Vector3(rot_x, 0.0, 0.0)))
			members.append(Log.lumber("rafter:%s:%s:%d" % [level_id, side_tag, r_idx], "rafter", "2x8", rafter_len, level_id, "roof", LYR_FRAMING, true))
			r_idx += 1
		# Gable end barge boards.
		for gx in [x_start + 0.02, x_end - 0.02]:
			var bc: Vector3 = ridge_pt + Vector3(gx - xmid, 0.0, 0.0) + sdir * (slope_len * 0.5) - nrm * (thick + 0.06)
			Kit.box(container, Vector3(0.065, 0.2, slope_len + 0.04), bc, mat_fascia, LYR_ENVELOPE, true, "roof", rid, true, Vector3(rot_x, 0.0, 0.0))
	if not preview:
		# Ridge board.
		Kit.box(container, Vector3(roof_len_x - 0.24, 0.24, 0.07), Vector3(xmid, ridge_y - 0.06, zc), "timber-frame", LYR_FRAMING, true, "none", "", false)
		members.append(Log.lumber("ridge:%s:0" % level_id, "ridge", "2x10", roof_len_x - 0.24, level_id, "roof", LYR_FRAMING, true))
	Batch.flush(container, batches, "RoofBatch")

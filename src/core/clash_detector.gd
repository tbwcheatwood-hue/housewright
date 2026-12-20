extends RefCounted
class_name HWClashDetector
## Automated spatial clash detection between project MEP entities and the structural frame.
## Pure, deterministic, headless-safe; never edits the project.
##
## Structural obstacles are derived from the project with the same layout rules the builders
## use (plan metres, world Y):
##  - floor joists: framing_builder.gd grid (0.6 m module, 0.05 x 0.19 m, centred 0.18 m below
##    the level floor; stairwell cut-outs are ignored here)
##  - beams: pier-and-beam foundation beam lines (0.09 x 0.24 m, top 0.10 m below the floor)
##  - wall plates and headers: 0.06 m top plate on every wall; 0.19 m header over every
##    opening that has room below the wall top
##  - ceiling joists: horizontal ceiling members at the ceiling height on a 0.62 m module
##    (the roof builder's rafter spacing). Rafters are sloped, so this is a plan-position
##    check against the ceiling line.
##  - pocket-door cavities: the wall pocket beside a door whose kind is "door" and whose
##    style/type/swing/label/name/notes mention "pocket" (the project schema has no dedicated
##    pocket field). The cavity spans one door width beside the opening, into the wall.
## MEP shapes use HWMEPBuilder.node_size() / run cross-sections; an elevation of 0 means the
## default height for that kind. Only project mepNodes / mepRuns are checked: the
## illustrative demo service routes are not project entities and never clash.
##
## Rules: clash.drain_stack_beam (error), clash.recessed_fixture_ceiling_joist (warning),
## clash.duct_header (error), clash.electrical_pocket_door (warning).
## Diagnostics: {id, severity, rule, title, message, entity_id, entity_kind ("mepNode"|
## "mepRun"), level_id, system, world_point: Vector3, world_rect: Rect2 (plan x/z),
## suggested_fix, obstacle_kind, obstacle_id}.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")
const Foundation = preload("res://src/scene/builders/foundation_builder.gd")

const RULE_DRAIN_BEAM := "clash.drain_stack_beam"
const RULE_FIXTURE_CEILING := "clash.recessed_fixture_ceiling_joist"
const RULE_DUCT_HEADER := "clash.duct_header"
const RULE_POCKET_DOOR := "clash.electrical_pocket_door"
const CEILING_MODULE := 0.62

static func rule_catalog() -> Array:
	return [
		{"rule": RULE_DRAIN_BEAM, "severity": "error", "title": "Drain stack hits a beam", "description": "A plumbing stack or drain run overlaps a structural beam or floor joist."},
		{"rule": RULE_FIXTURE_CEILING, "severity": "warning", "title": "Recessed fixture hits a ceiling joist", "description": "An electrical ceiling fixture overlaps a ceiling joist or rafter line."},
		{"rule": RULE_DUCT_HEADER, "severity": "error", "title": "Duct clips a header", "description": "An HVAC duct run overlaps a header over an opening or a wall top plate."},
		{"rule": RULE_POCKET_DOOR, "severity": "warning", "title": "Electrical box inside a pocket-door cavity", "description": "An electrical box or panel sits in the wall pocket a sliding door needs."},
	]

static func summary(clashes: Array) -> Dictionary:
	var errors := 0
	var warnings := 0
	var infos := 0
	var by_rule: Dictionary = {}
	for c_v in clashes:
		if not (c_v is Dictionary):
			continue
		var c: Dictionary = c_v
		match str(c.get("severity", "info")):
			"error": errors += 1
			"warning": warnings += 1
			_: infos += 1
		var r := str(c.get("rule", ""))
		by_rule[r] = int(by_rule.get(r, 0)) + 1
	return {"errors": errors, "warnings": warnings, "infos": infos, "total": clashes.size(), "by_rule": by_rule}

static func detect(project: Dictionary, opts: Dictionary = {}) -> Array:
	var out: Array = []
	if project.is_empty():
		return out
	if (project.get("mepNodes", []) as Array).is_empty() and (project.get("mepRuns", []) as Array).is_empty():
		return out
	var only_level := str(opts.get("level_id", ""))
	var levels: Array = []
	for lv_v in project.get("levels", []):
		if lv_v is Dictionary:
			levels.append(lv_v)
	if levels.is_empty():
		levels = [Schema.default_level()]
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var seq: int = 0
	for lv_v in levels:
		var level: Dictionary = lv_v
		var lid := str(level.get("id", ""))
		if only_level != "" and lid != only_level:
			continue
		var lname := str(level.get("name", lid))
		var fy: float = Schema.level_elevation_m(level)
		var ceiling_m: float = Schema.level_ceiling_m(level)
		var struct: Array = _structural_obstacles(project, level, lid, fy, ext)
		var nodes: Array = []
		var runs: Array = []
		_mep_shapes(project, lid, fy, ceiling_m, nodes, runs)
		if nodes.is_empty() and runs.is_empty():
			continue
		# 1. Drain stacks and drain runs hitting beams or floor joists.
		for n_v in nodes:
			var n: Dictionary = n_v
			if str(n["system"]) != "plumbing" or not ["stack", "drain"].has(str(n["kind"])):
				continue
			for ob_v in struct:
				var ob: Dictionary = ob_v
				if not ["beam", "joist"].has(str(ob["kind"])):
					continue
				if not (n["aabb"] as AABB).intersects(ob["aabb"]):
					continue
				var hit: AABB = (n["aabb"] as AABB).intersection(ob["aabb"])
				var what := "beam" if str(ob["kind"]) == "beam" else "floor joist"
				out.append(_diag(RULE_DRAIN_BEAM, "error", "Drain stack hits a %s" % what,
					"Plumbing %s “%s” passes through a %s (%s) on level “%s”." % [str(n["kind"]), str(n["name"]), what, str(ob["label"]), lname],
					str(n["id"]), "mepNode", lid, "plumbing", hit.get_center(),
					"Move the stack clear of the member, or frame an opening with doubled trimmers and a header.",
					str(ob["kind"]), str(ob["id"]), seq))
				seq += 1
		for r_v in runs:
			var r: Dictionary = r_v
			if str(r["system"]) != "plumbing" or str(r["kind"]) != "drain":
				continue
			for seg_v in r["segments"]:
				var seg: AABB = seg_v
				for ob_v in struct:
					var ob: Dictionary = ob_v
					if not ["beam", "joist"].has(str(ob["kind"])):
						continue
					if not seg.intersects(ob["aabb"]):
						continue
					var hit2: AABB = seg.intersection(ob["aabb"])
					var what2 := "beam" if str(ob["kind"]) == "beam" else "floor joist"
					out.append(_diag(RULE_DRAIN_BEAM, "error", "Drain run hits a %s" % what2,
						"Drain run “%s” crosses a %s (%s) on level “%s”." % [str(r["name"]), what2, str(ob["label"]), lname],
						str(r["id"]), "mepRun", lid, "plumbing", hit2.get_center(),
						"Reroute the drain below or between the members, keeping the required slope.",
						str(ob["kind"]), str(ob["id"]), seq))
					seq += 1
		# 2. Recessed ceiling fixtures hitting ceiling joists.
		for n_v in nodes:
			var n: Dictionary = n_v
			if str(n["system"]) != "electrical" or str(n["kind"]) != "fixture":
				continue
			for ob_v in struct:
				var ob: Dictionary = ob_v
				if str(ob["kind"]) != "ceiling_joist":
					continue
				if not (n["aabb"] as AABB).intersects(ob["aabb"]):
					continue
				var hit3: AABB = (n["aabb"] as AABB).intersection(ob["aabb"])
				out.append(_diag(RULE_FIXTURE_CEILING, "warning", "Recessed fixture hits a ceiling joist",
					"Ceiling fixture “%s” overlaps a %s on level “%s”." % [str(n["name"]), str(ob["label"]), lname],
					str(n["id"]), "mepNode", lid, "electrical", hit3.get_center(),
					"Shift the fixture at least 200 mm off the member, or add blocking between the joists.",
					str(ob["kind"]), str(ob["id"]), seq))
				seq += 1
		# 3. HVAC ducts clipping headers or wall plates.
		for r_v in runs:
			var r: Dictionary = r_v
			if str(r["system"]) != "hvac":
				continue
			for seg_v in r["segments"]:
				var seg: AABB = seg_v
				for ob_v in struct:
					var ob: Dictionary = ob_v
					if not ["header", "plate"].has(str(ob["kind"])):
						continue
					if not seg.intersects(ob["aabb"]):
						continue
					var hit4: AABB = seg.intersection(ob["aabb"])
					var what3 := "header" if str(ob["kind"]) == "header" else "wall top plate"
					out.append(_diag(RULE_DUCT_HEADER, "error", "Duct clips a %s" % what3,
						"HVAC run “%s” clips the %s (%s) on level “%s”." % [str(r["name"]), what3, str(ob["label"]), lname],
						str(r["id"]), "mepRun", lid, "hvac", hit4.get_center(),
						"Drop the duct below the member, or resize it to pass through the framed opening.",
						str(ob["kind"]), str(ob["id"]), seq))
					seq += 1
		# 4. Electrical boxes inside pocket-door cavities.
		for n_v in nodes:
			var n: Dictionary = n_v
			if str(n["system"]) != "electrical" or not ["outlet", "switch", "panel"].has(str(n["kind"])):
				continue
			for ob_v in struct:
				var ob: Dictionary = ob_v
				if str(ob["kind"]) != "pocket_cavity":
					continue
				if not (n["aabb"] as AABB).intersects(ob["aabb"]):
					continue
				var hit5: AABB = (n["aabb"] as AABB).intersection(ob["aabb"])
				out.append(_diag(RULE_POCKET_DOOR, "warning", "Electrical box inside a pocket-door cavity",
					"Electrical %s “%s” sits in the %s on level “%s”." % [str(n["kind"]), str(n["name"]), str(ob["label"]), lname],
					str(n["id"]), "mepNode", lid, "electrical", hit5.get_center(),
					"Move the box at least 150 mm beyond the pocket so the door can slide past it.",
					str(ob["kind"]), str(ob["id"]), seq))
				seq += 1
	return out

# ---------------------------------------------------------------------------
# Obstacles and shapes
# ---------------------------------------------------------------------------

static func _is_pocket_door(o: Dictionary) -> bool:
	if str(o.get("kind", "")) != "door":
		return false
	for key in ["style", "type", "swing", "doorType", "label", "name", "notes"]:
		if str(o.get(key, "")).to_lower().contains("pocket"):
			return true
	return false

static func _wall_box(a: Vector2, dir: Vector2, from_d: float, to_d: float, thickness: float, y0: float, y1: float) -> AABB:
	## Axis-aligned box for a segment of an orthogonal wall (dir is along X or Z).
	var p0 := a + dir * from_d
	var p1 := a + dir * to_d
	var half: float = maxf(thickness, 0.02) * 0.5
	var ymin: float = minf(y0, y1)
	var ymax: float = maxf(y0, y1)
	if absf(dir.x) > 0.5:
		return AABB(Vector3(minf(p0.x, p1.x), ymin, p0.y - half), Vector3(absf(p1.x - p0.x), ymax - ymin, half * 2.0))
	return AABB(Vector3(p0.x - half, ymin, minf(p0.y, p1.y)), Vector3(half * 2.0, ymax - ymin, absf(p1.y - p0.y)))

static func _structural_obstacles(project: Dictionary, level: Dictionary, lid: String, fy: float, ext: Rect2) -> Array:
	var out: Array = []
	# Floor joists: framing_builder.gd grid.
	var joist_count: int = int(floor((ext.size.x - 0.4) / 0.6))
	var joist_len: float = ext.size.y - 0.24
	for i in joist_count + 1:
		var jx: float = ext.position.x + 0.24 + float(i) * ((ext.size.x - 0.48) / float(maxi(1, joist_count)))
		out.append({"kind": "joist", "id": "joist-%d" % i, "label": "floor joist %d" % (i + 1),
			"aabb": AABB(Vector3(jx - 0.025, fy - 0.18 - 0.095, ext.position.y + 0.12), Vector3(0.05, 0.19, joist_len))})
	# Beams: pier-and-beam crawlspace lines (foundation_builder.gd).
	if str(level.get("foundation_type", "")) == "pier-and-beam":
		var z_lines: Array = [ext.position.y + 0.45, ext.end.y - 0.45]
		if ext.size.y >= 4.2:
			z_lines = [ext.position.y + 0.45, ext.get_center().y, ext.end.y - 0.45]
		var bidx := 0
		for zv in z_lines:
			var bz: float = float(zv)
			var top_below: float = float(Foundation.TOP_BELOW_FLOOR)
			out.append({"kind": "beam", "id": "beam-%d" % bidx, "label": "foundation beam %d" % (bidx + 1),
				"aabb": AABB(Vector3(ext.position.x - 0.1, fy - top_below - 0.24, bz - 0.045), Vector3(ext.size.x + 0.2, 0.24, 0.09))})
			bidx += 1
	# Wall plates, headers and pocket-door cavities.
	for w_v in project.get("walls", []):
		if not (w_v is Dictionary):
			continue
		var w: Dictionary = w_v
		if Schema.entity_level_id(project, "walls", w) != lid:
			continue
		if not Geometry.is_orthogonal(w):
			continue
		var a: Vector2 = Geometry.wall_a(w)
		var dir: Vector2 = Geometry.wall_dir(w)
		var length: float = Geometry.wall_len(w)
		var t: float = float(w.get("thickness", 0.12))
		var wall_h: float = float(w.get("height", 3.0))
		var wid := str(w.get("id", ""))
		out.append({"kind": "plate", "id": "plate:%s" % wid, "label": "top plate of %s" % str(w.get("name", "wall")),
			"aabb": _wall_box(a, dir, 0.0, length, t * 0.9, fy + wall_h - 0.06, fy + wall_h)})
		for o_v in project.get("openings", []):
			if not (o_v is Dictionary):
				continue
			var o: Dictionary = o_v
			if str(o.get("wallId", "")) != wid:
				continue
			var oid := str(o.get("id", ""))
			var span: Vector2 = Geometry.opening_span(o)
			var sill: float = float(o.get("sill", 0.0))
			var oh: float = float(o.get("height", 2.1))
			var top: float = sill + oh
			if top + 0.19 <= wall_h + 0.06:
				out.append({"kind": "header", "id": "header:%s" % oid, "label": "header over %s" % str(o.get("label", oid)),
					"aabb": _wall_box(a, dir, span.x - 0.15, span.y + 0.15, t * 0.9, fy + top, fy + top + 0.19)})
			if _is_pocket_door(o):
				var door_w: float = float(o.get("width", 0.9))
				var pocket_a: float = maxf(0.0, span.x - door_w)
				var pocket_b: float = span.x
				if str(o.get("hinge", "start")) == "end":
					pocket_a = span.y
					pocket_b = minf(length, span.y + door_w)
				out.append({"kind": "pocket_cavity", "id": "pocket:%s" % oid, "label": "pocket cavity of %s" % str(o.get("label", oid)),
					"aabb": _wall_box(a, dir, pocket_a, pocket_b, t, fy, fy + oh)})
	# Ceiling joists / rafters on the roof builder's rafter module (only where a roof covers the level).
	var has_roof := false
	for r_v in project.get("roofs", []):
		if r_v is Dictionary and Schema.entity_level_id(project, "roofs", r_v) == lid:
			has_roof = true
			break
	if has_roof:
		var cz: float = ext.get_center().y
		var cx: float = ext.position.x + 0.3
		var cidx := 0
		while cx <= ext.end.x - 0.25 and cidx < 80:
			var cy: float = RoofBuilder.ceiling_y(project, cx, cz)
			if cy > fy + 0.5:
				out.append({"kind": "ceiling_joist", "id": "ceiling-%d" % cidx,
					"label": "ceiling joist / rafter near x = %.2f m" % cx,
					"aabb": AABB(Vector3(cx - 0.0275, cy - 0.17, ext.position.y + 0.1), Vector3(0.055, 0.17, maxf(0.1, ext.size.y - 0.2)))})
			cx += CEILING_MODULE
			cidx += 1
	return out

static func _mep_shapes(project: Dictionary, lid: String, fy: float, ceiling_m: float, nodes: Array, runs: Array) -> void:
	for n_v in project.get("mepNodes", []):
		if not (n_v is Dictionary):
			continue
		var n: Dictionary = n_v
		if Schema.entity_level_id(project, "mepNodes", n) != lid:
			continue
		var system := str(n.get("system", ""))
		if not Schema.MEP_SYSTEMS.has(system):
			continue
		var kind := str(n.get("kind", ""))
		var pos: Array = n.get("position", [0.0, 0.0])
		var px: float = float(pos[0])
		var pz: float = float(pos[1])
		var elev_raw: float = float(n.get("elevation", 0.0))
		var elev: float = elev_raw if elev_raw > 0.0 else MEPBuilder.node_default_elevation(kind, system, ceiling_m)
		var size: Vector3 = MEPBuilder.node_size(system, kind)
		var aabb: AABB
		if system == "plumbing" and kind == "stack":
			var h: float = maxf(elev, ceiling_m) + 0.30
			aabb = AABB(Vector3(px - 0.055, fy - 0.30, pz - 0.055), Vector3(0.11, h, 0.11))
		elif system == "electrical" and kind == "fixture":
			aabb = AABB(Vector3(px - 0.13, fy + elev - 0.035, pz - 0.13), Vector3(0.26, 0.07, 0.26))
		else:
			aabb = AABB(Vector3(px - size.x * 0.5, fy + elev - size.y * 0.5, pz - size.z * 0.5), size)
		var nid := str(n.get("id", ""))
		nodes.append({"id": nid, "system": system, "kind": kind, "aabb": aabb, "elevation": elev, "name": str(n.get("name", nid))})
	for r_v in project.get("mepRuns", []):
		if not (r_v is Dictionary):
			continue
		var r: Dictionary = r_v
		if Schema.entity_level_id(project, "mepRuns", r) != lid:
			continue
		var system2 := str(r.get("system", ""))
		if not Schema.MEP_SYSTEMS.has(system2):
			continue
		var kind2 := str(r.get("kind", ""))
		var pts_raw: Array = r.get("points", [])
		if pts_raw.size() < 2:
			continue
		var elev_r: float = float(r.get("elevation", 0.0))
		var e2: float = elev_r if elev_r > 0.0 else MEPBuilder.run_default_elevation(kind2, system2, ceiling_m)
		var slope: float = float(r.get("slope", 0.0))
		var rad: float = MEPBuilder.run_radius(kind2, system2, float(r.get("diameter_mm", 0.0)))
		var segs: Array = []
		var cum := 0.0
		var prev := Vector3.ZERO
		for i in pts_raw.size():
			var p = pts_raw[i]
			if not (p is Array) or (p as Array).size() < 2:
				continue
			var cur := Vector3(float(p[0]), fy + e2 - slope * cum, float(p[1]))
			if i > 0:
				var mn := Vector3(minf(prev.x, cur.x) - rad, minf(prev.y, cur.y) - rad, minf(prev.z, cur.z) - rad)
				var mx := Vector3(maxf(prev.x, cur.x) + rad, maxf(prev.y, cur.y) + rad, maxf(prev.z, cur.z) + rad)
				segs.append(AABB(mn, mx - mn))
				cum += Vector2(cur.x - prev.x, cur.z - prev.z).length()
			prev = cur
		var rid := str(r.get("id", ""))
		runs.append({"id": rid, "system": system2, "kind": kind2, "segments": segs, "name": str(r.get("name", rid))})

static func _diag(rule: String, severity: String, title: String, message: String, entity_id: String, entity_kind: String, level_id: String, system: String, point: Vector3, fix: String, obstacle_kind: String, obstacle_id: String, seq: int) -> Dictionary:
	var rule_short: String = rule.get_slice(".", 1)
	return {
		"id": "clash:%s:%s:%d" % [rule_short, entity_id, seq],
		"severity": severity,
		"rule": rule,
		"title": title,
		"message": message,
		"entity_id": entity_id,
		"entity_kind": entity_kind,
		"level_id": level_id,
		"system": system,
		"world_point": point,
		"world_rect": Rect2(point.x - 0.15, point.z - 0.15, 0.3, 0.3),
		"suggested_fix": fix,
		"obstacle_kind": obstacle_kind,
		"obstacle_id": obstacle_id,
	}

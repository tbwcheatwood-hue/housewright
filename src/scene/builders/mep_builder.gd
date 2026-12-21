extends RefCounted
class_name HWMEPBuilder
## Services layer for one level. Phase 3C: builds project MEP entities (Electrical, Plumbing,
## HVAC) and keeps the v1 illustrative service routes on the first level for the demo.
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}
## Preview builds skip services entirely, as in the v1 builder.
##
## Tagging: every mesh has hw_layer="services", hw_roof=false; project entities carry
## hw_kind="mep", hw_id = node/run id and hw_pickable=true; the illustrative demo routes keep
## v1 tags (kind "none", id "", not pickable). Every services mesh also carries meta
## "hw_system" ("electrical" | "plumbing" | "hvac") so Build View can toggle the MEP
## sub-layers, plus "hw_mep_kind" for project entities.
##
## Geometry conventions: node/run "elevation" is metres above the level's finished floor.
## An elevation of 0 (the schema default) uses the default height for that kind, see
## node_default_elevation() / run_default_elevation(). A drain run descends from its start
## elevation by slope x plan distance (slope is a ratio: 0.0208 = 2.08 %, about 1/4 in per ft).
## All fixtures and routes are design-study estimates, not trade instructions.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")

const LYR_SERVICES := "services"
const WIRE_CONDUCTORS := 3.0
const DEFAULT_VOLTAGE := 120.0
const DEFAULT_AMPS := 15
const DRAIN_SLOPE := 0.0208
const ELECTRICAL_LOAD_DEFAULTS := {"outlet": 180.0, "switch": 0.0, "fixture": 60.0, "panel": 0.0}
const NODE_SIZES := {
	"electrical": {
		"panel": Vector3(0.36, 0.6, 0.1), "outlet": Vector3(0.08, 0.12, 0.025),
		"switch": Vector3(0.08, 0.12, 0.02), "fixture": Vector3(0.26, 0.07, 0.26),
	},
	"plumbing": {
		"fixture": Vector3(0.45, 0.25, 0.35), "supply": Vector3(0.1, 0.1, 0.1),
		"drain": Vector3(0.12, 0.12, 0.12), "stack": Vector3(0.11, 1.0, 0.11),
		"cleanout": Vector3(0.16, 0.16, 0.05),
	},
	"hvac": {
		"equipment": Vector3(0.8, 0.6, 0.45), "supply-register": Vector3(0.35, 0.05, 0.16),
		"return-register": Vector3(0.45, 0.05, 0.2), "thermostat": Vector3(0.12, 0.1, 0.025),
	},
}
const NODE_MATERIALS := {
	"panel": "smoked-metal", "outlet": "brass", "switch": "brass",
	"supply": "blue-service", "drain": "charcoal-metal", "stack": "charcoal-metal",
	"cleanout": "brass", "equipment": "smoked-metal", "supply-register": "charcoal-metal",
	"return-register": "charcoal-metal", "thermostat": "plaster",
}

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	if bool(opts.get("preview", false)):
		return {"members": members, "missing": missing}
	var fy: float = Schema.level_elevation_m(level)
	var ceiling_m: float = Schema.level_ceiling_m(level)
	# The v1 illustrative service routes belong to the bundled woodland demo only; other
	# templates draw just their explicit MEP nodes and runs.
	if str(project.get("id", "")) == "woodland-cabin" and level_id == Schema.first_level_id(project):
		_build_illustrative(container, project, fy)
	for n_v in project.get("mepNodes", []):
		if not (n_v is Dictionary):
			continue
		var n: Dictionary = n_v
		if Schema.entity_level_id(project, "mepNodes", n) != level_id:
			continue
		_build_node(container, n, fy, ceiling_m, missing)
	for r_v in project.get("mepRuns", []):
		if not (r_v is Dictionary):
			continue
		var r: Dictionary = r_v
		if Schema.entity_level_id(project, "mepRuns", r) != level_id:
			continue
		_build_run(container, r, fy, ceiling_m, missing)
	return {"members": members, "missing": missing}

# ---------------------------------------------------------------------------
# Defaults shared with mep_tool.gd and clash_detector.gd
# ---------------------------------------------------------------------------

static func node_default_elevation(kind: String, system: String, ceiling_m: float) -> float:
	## Default height of a node above the level floor (metres), used when elevation is 0.
	match system:
		"electrical":
			match kind:
				"panel": return 1.5
				"outlet": return 0.3
				"switch": return 1.1
				"fixture": return maxf(1.0, ceiling_m - 0.05)
		"plumbing":
			match kind:
				"fixture": return 0.75
				"supply": return 0.45
				"drain": return 0.25
				"stack": return ceiling_m
				"cleanout": return 0.35
		"hvac":
			match kind:
				"equipment": return 0.3
				"supply-register": return maxf(1.0, ceiling_m - 0.04)
				"return-register": return 0.35
				"thermostat": return 1.5
	return 0.3

static func node_size(system: String, kind: String) -> Vector3:
	var table: Dictionary = NODE_SIZES.get(system, {})
	var v = table.get(kind, Vector3(0.15, 0.15, 0.15))
	return v

static func node_material(system: String, kind: String) -> String:
	if kind == "fixture":
		return "ceramic" if system == "plumbing" else "yellow-service"
	return str(NODE_MATERIALS.get(kind, "smoked-metal"))

static func run_default_diameter(kind: String, system: String) -> float:
	match system:
		"electrical":
			return 12.0
		"plumbing":
			match kind:
				"supply-cold", "supply-hot": return 15.0
				"drain": return 75.0
				"vent": return 50.0
		"hvac":
			return 250.0 if kind == "return-duct" else 200.0
	return 15.0

static func run_default_elevation(kind: String, system: String, ceiling_m: float) -> float:
	match system:
		"electrical":
			return maxf(1.0, ceiling_m - 0.15)
		"plumbing":
			match kind:
				"supply-cold": return 0.45
				"supply-hot": return 0.52
				"drain": return 0.25
				"vent": return maxf(1.0, ceiling_m - 0.5)
		"hvac":
			return maxf(1.0, ceiling_m - (0.35 if kind == "return-duct" else 0.3))
	return maxf(1.0, ceiling_m - 0.2)

static func run_default_slope(kind: String, system: String) -> float:
	return DRAIN_SLOPE if (system == "plumbing" and kind == "drain") else 0.0

static func run_radius(kind: String, system: String, diameter_mm: float = 0.0) -> float:
	var d: float = diameter_mm if diameter_mm > 0.0 else run_default_diameter(kind, system)
	return maxf(0.006, d / 2000.0)

static func run_material(kind: String, system: String) -> String:
	match system:
		"electrical":
			return "yellow-service"
		"plumbing":
			match kind:
				"supply-cold": return "blue-service"
				"supply-hot": return "copper"
				"drain": return "charcoal-metal"
				"vent": return "smoked-metal"
		"hvac":
			return "smoked-metal"
	return "smoked-metal"

# ---------------------------------------------------------------------------
# Project MEP entities
# ---------------------------------------------------------------------------

static func _apply_system(node: GeometryInstance3D, system: String, mkind: String) -> void:
	if node == null:
		return
	node.set_meta("hw_system", system)
	node.set_meta("hw_mep_kind", mkind)

static func _build_node(container: Node3D, node: Dictionary, fy: float, ceiling_m: float, missing: Array) -> void:
	var nid := str(node.get("id", ""))
	var system := str(node.get("system", ""))
	var kind := str(node.get("kind", ""))
	if not Schema.MEP_SYSTEMS.has(system):
		missing.append("MEP node %s: unknown system “%s”." % [nid, system])
		return
	var allowed: Array = Schema.MEP_NODE_KINDS.get(system, [])
	if not allowed.has(kind):
		missing.append("MEP node %s: kind “%s” is not valid for %s." % [nid, kind, system])
		return
	var pos: Array = node.get("position", [0.0, 0.0])
	var px: float = float(pos[0])
	var pz: float = float(pos[1])
	var elev_raw: float = float(node.get("elevation", 0.0))
	var elev: float = elev_raw if elev_raw > 0.0 else node_default_elevation(kind, system, ceiling_m)
	var rot := Vector3(0.0, float(node.get("rotation", 0.0)), 0.0)
	var root := Node3D.new()
	root.name = "mep_node_%s" % nid
	container.add_child(root)
	var mat: String = node_material(system, kind)
	if system == "plumbing" and kind == "stack":
		# A stack runs from 0.30 m below the floor (through the floor frame) to the ceiling.
		var top: float = fy + maxf(elev, ceiling_m)
		var bottom: float = fy - 0.30
		var h: float = maxf(0.3, top - bottom)
		var stack_node: GeometryInstance3D = Kit.cyl(root, 0.055, 0.055, h, Vector3(px, bottom + h * 0.5, pz), mat, LYR_SERVICES, false, "mep", nid, true, Vector3.ZERO, 12, true, true, false)
		_apply_system(stack_node, system, kind)
		return
	if system == "electrical" and kind == "fixture":
		var fx: GeometryInstance3D = Kit.cyl(root, 0.13, 0.13, 0.07, Vector3(px, fy + elev, pz), mat, LYR_SERVICES, false, "mep", nid, true, Vector3.ZERO, 16, true, true, false)
		_apply_system(fx, system, kind)
		return
	var size: Vector3 = node_size(system, kind)
	var box: GeometryInstance3D = Kit.box(root, size, Vector3(px, fy + elev, pz), mat, LYR_SERVICES, false, "mep", nid, true, rot, false)
	_apply_system(box, system, kind)

static func _build_run(container: Node3D, run: Dictionary, fy: float, ceiling_m: float, missing: Array) -> void:
	var rid := str(run.get("id", ""))
	var system := str(run.get("system", ""))
	var kind := str(run.get("kind", ""))
	if not Schema.MEP_SYSTEMS.has(system):
		missing.append("MEP run %s: unknown system “%s”." % [rid, system])
		return
	var allowed: Array = Schema.MEP_RUN_KINDS.get(system, [])
	if not allowed.has(kind):
		missing.append("MEP run %s: kind “%s” is not valid for %s." % [rid, kind, system])
		return
	var pts_raw: Array = run.get("points", [])
	if pts_raw.size() < 2:
		missing.append("MEP run %s: at least two plan points are needed." % rid)
		return
	var radius: float = run_radius(kind, system, float(run.get("diameter_mm", 0.0)))
	var elev_raw: float = float(run.get("elevation", 0.0))
	var elev: float = elev_raw if elev_raw > 0.0 else run_default_elevation(kind, system, ceiling_m)
	var slope: float = float(run.get("slope", 0.0))
	var mat: String = run_material(kind, system)
	var root := Node3D.new()
	root.name = "mep_run_%s" % rid
	container.add_child(root)
	var cum := 0.0
	var prev := Vector3.ZERO
	for i in pts_raw.size():
		var p = pts_raw[i]
		if not (p is Array) or (p as Array).size() < 2:
			continue
		var cur := Vector3(float(p[0]), fy + elev - slope * cum, float(p[1]))
		if i > 0:
			if cur.x != prev.x or cur.y != prev.y or cur.z != prev.z:
				var tube: GeometryInstance3D = Kit.beam_between(root, prev, cur, radius, mat, LYR_SERVICES, false, "mep", rid, true, 8, false)
				_apply_system(tube, system, kind)
			cum += Vector2(cur.x - prev.x, cur.z - prev.z).length()
		prev = cur

# ---------------------------------------------------------------------------
# Electrical summary: circuits, 15A / 20A load tally, wire-run estimate
# ---------------------------------------------------------------------------

static func _plan_length(points: Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		var a = points[i - 1]
		var b = points[i]
		if a is Array and b is Array and (a as Array).size() >= 2 and (b as Array).size() >= 2:
			total += Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).length()
	return total

static func _circuit_amps(cid: String, kind: String) -> int:
	## Reads the amperage from a circuit label such as "15A-1" or "20A-kitchen". Unknown
	## labels use 15 A (20 A for anything whose label starts with "20").
	var digits := ""
	for i in cid.length():
		var ch := cid[i]
		if ch >= "0" and ch <= "9":
			digits += ch
		elif (ch == "A" or ch == "a") and digits != "":
			break
		elif digits != "":
			digits = ""
	var amps: int = int(digits) if digits != "" else 0
	if amps == 15 or amps == 20:
		return amps
	if kind == "panel":
		return 15
	return DEFAULT_AMPS

static func electrical_summary(project: Dictionary, level_id: String = "") -> Dictionary:
	## Circuit load tally and wire estimate from project mepNodes / mepRuns.
	## Circuits come from node/run `circuit` labels ("15A-1", "20A-2"; empty = "unassigned").
	## Amperage is parsed from the label (15 or 20; otherwise 15 A). Capacity = amps x 120 V.
	## Load = node load_w, or a per-kind allowance when load_w is 0 (see
	## ELECTRICAL_LOAD_DEFAULTS: outlet 180 W, fixture 60 W, switch/panel 0 W).
	## Wire length = plan length of electrical runs x 3 conductors (line, neutral, ground).
	var circuits: Dictionary = {}
	var node_count := 0
	var run_count := 0
	for n_v in project.get("mepNodes", []):
		if not (n_v is Dictionary):
			continue
		var n: Dictionary = n_v
		if str(n.get("system", "")) != "electrical":
			continue
		if level_id != "" and Schema.entity_level_id(project, "mepNodes", n) != level_id:
			continue
		node_count += 1
		var kind := str(n.get("kind", ""))
		var cid := str(n.get("circuit", "")).strip_edges()
		if cid == "":
			cid = "unassigned"
		if not circuits.has(cid):
			var amps := _circuit_amps(cid, kind)
			circuits[cid] = {"circuit": cid, "amperage": amps, "voltage": DEFAULT_VOLTAGE, "capacity_w": float(amps) * DEFAULT_VOLTAGE, "load_w": 0.0, "wire_m": 0.0, "nodes": []}
		var c: Dictionary = circuits[cid]
		var load: float = float(n.get("load_w", 0.0))
		if load <= 0.0:
			load = float(ELECTRICAL_LOAD_DEFAULTS.get(kind, 0.0))
		c["load_w"] = float(c["load_w"]) + load
		(c["nodes"] as Array).append(str(n.get("id", "")))
	for r_v in project.get("mepRuns", []):
		if not (r_v is Dictionary):
			continue
		var r: Dictionary = r_v
		if str(r.get("system", "")) != "electrical":
			continue
		if level_id != "" and Schema.entity_level_id(project, "mepRuns", r) != level_id:
			continue
		run_count += 1
		var cid2 := str(r.get("circuit", "")).strip_edges()
		if cid2 == "":
			cid2 = "unassigned"
		if not circuits.has(cid2):
			var amps2 := _circuit_amps(cid2, "wire-run")
			circuits[cid2] = {"circuit": cid2, "amperage": amps2, "voltage": DEFAULT_VOLTAGE, "capacity_w": float(amps2) * DEFAULT_VOLTAGE, "load_w": 0.0, "wire_m": 0.0, "nodes": []}
		var wire_len: float = _plan_length(r.get("points", [])) * WIRE_CONDUCTORS
		circuits[cid2]["wire_m"] = float(circuits[cid2]["wire_m"]) + wire_len
	var keys: Array = circuits.keys()
	keys.sort()
	var out: Array = []
	var total_load := 0.0
	var total_wire := 0.0
	var overloaded: Array = []
	for k in keys:
		var c2: Dictionary = circuits[k]
		c2["load_w"] = snappedf(float(c2["load_w"]), 0.1)
		c2["wire_m"] = snappedf(float(c2["wire_m"]), 0.01)
		c2["over_capacity"] = float(c2["load_w"]) > float(c2["capacity_w"])
		total_load += float(c2["load_w"])
		total_wire += float(c2["wire_m"])
		if bool(c2["over_capacity"]):
			overloaded.append(str(k))
		out.append(c2)
	return {"circuits": out, "total_load_w": snappedf(total_load, 0.1), "total_wire_m": snappedf(total_wire, 0.01), "node_count": node_count, "run_count": run_count, "overloaded": overloaded}

# ---------------------------------------------------------------------------
# v1 illustrative service routes (first level only; kept for the demo)
# ---------------------------------------------------------------------------

static func _build_illustrative(container: Node3D, project: Dictionary, fy: float) -> void:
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
	], 0.022, "blue-service", "plumbing")
	# Hot water (copper): parallel run slightly higher, with a branch into the bath.
	_polyline_tube(container, [
		Vector3(-2.08, fy + 0.1, zf + 0.028), Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-5.86, fy + 0.37, zf + 0.028),
		Vector3(-5.86, fy + 0.56, zf + 0.028), Vector3(-5.86, fy + 0.56, 0.9), Vector3(-5.86, fy + 0.84, 0.9),
	], 0.02, "copper", "plumbing")
	_polyline_tube(container, [
		Vector3(-2.08, fy + 0.37, zf + 0.028), Vector3(-2.08, fy + 0.4, zf - 0.03), Vector3(-2.08, fy + 0.4, -2.7),
		Vector3(-2.08, fy + 0.95, -2.7), Vector3(-2.5, fy + 0.95, -2.7),
	], 0.018, "copper", "plumbing")
	_polyline_tube(container, [
		Vector3(-2.35, fy + 0.3, zf), Vector3(-2.35, fy + 0.3, -2.82), Vector3(-2.35, fy + 0.9, -2.82),
	], 0.02, "blue-service", "plumbing")
	# Electrical (yellow): upper trunk along the partition, branches and a small board.
	_polyline_tube(container, [
		Vector3(-6.15, fy + 2.55, zf + 0.01), Vector3(6.05, fy + 2.55, zf + 0.01),
	], 0.021, "yellow-service", "electrical")
	for bx in [-6.05, -4.85, -2.0, 0.35, 0.85, 3.4, 5.75]:
		_polyline_tube(container, [
			Vector3(bx, fy + 2.55, zf + 0.01), Vector3(bx, fy + 1.25, zf + 0.01),
		], 0.015, "yellow-service", "electrical")
	# Ceiling / attic distribution from the board toward the east rooms.
	_polyline_tube(container, [
		Vector3(6.02, fy + 2.55, zf + 0.01), Vector3(6.02, fy + 2.6, fz - 0.35), Vector3(6.02, fy + 2.6, -2.4),
		Vector3(3.2, fy + 2.6, -2.4), Vector3(3.2, fy + 1.3, -2.4),
	], 0.016, "yellow-service", "electrical")
	_polyline_tube(container, [
		Vector3(6.02, fy + 2.6, -0.4), Vector3(4.4, fy + 2.6, -0.4), Vector3(4.4, fy + 2.15, fz + 0.12),
	], 0.016, "yellow-service", "electrical")
	# Small distribution board.
	var board: GeometryInstance3D = Kit.box(container, Vector3(0.3, 0.4, 0.085), Vector3(6.02, fy + 1.62, fz + 0.08), "smoked-metal", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)
	_apply_system(board, "electrical", "illustrative")
	var trim: GeometryInstance3D = Kit.box(container, Vector3(0.22, 0.08, 0.02), Vector3(6.02, fy + 1.73, fz + 0.13), "brass", LYR_SERVICES, false, "none", "", false, Vector3.ZERO, false)
	_apply_system(trim, "electrical", "illustrative")

static func _polyline_tube(container: Node3D, pts: Array, radius: float, mat_id: String, system: String) -> void:
	for i in range(pts.size() - 1):
		var seg: GeometryInstance3D = Kit.beam_between(container, pts[i], pts[i + 1], radius, mat_id, LYR_SERVICES, false, "none", "", false, 8, false)
		_apply_system(seg, system, "illustrative")
	# Small spheres at elbows so bends read as continuous.
	for i in range(1, pts.size() - 1):
		var elbow: GeometryInstance3D = Kit.sphere(container, radius * 1.15, pts[i], Vector3.ONE, mat_id, LYR_SERVICES, false, "none", "", false, 8, Vector3.ZERO, false)
		_apply_system(elbow, system, "illustrative")

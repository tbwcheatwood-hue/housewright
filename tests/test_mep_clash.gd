extends RefCounted
## MEP tests: sub-layer visibility, MEP geometry tags, electrical summary, clash detector and
## MEP takeoff lines.

const Cabin = preload("res://src/core/cabin.gd")
const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Layers = preload("res://src/core/layers.gd")
const Clash = preload("res://src/core/clash_detector.gd")
const Takeoff = preload("res://src/core/takeoff.gd")
const SB = preload("res://src/scene/structure_builder.gd")
const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")

const ALL_RULES: Array = ["clash.drain_stack_beam", "clash.recessed_fixture_ceiling_joist", "clash.duct_header", "clash.electrical_pocket_door"]

func _mep_project(base: Dictionary) -> Dictionary:
	var p: Dictionary = base.duplicate(true)
	p["levels"][0]["foundation_type"] = "pier-and-beam"
	var ext: Rect2 = Geometry.exterior_bounds(base)
	# Pocket door on the bedroom partition so the electrical box cavity check can fire.
	for o in p["openings"]:
		if o is Dictionary and str((o as Dictionary).get("id", "")) == "o-bed1-door":
			o["style"] = "pocket"
	var cx: float = ext.position.x + 0.3 + 0.62 * 3.0
	p["mepNodes"] = [
		{"id": "p-stack", "name": "Main stack", "levelId": "main", "system": "plumbing", "kind": "stack", "position": [ext.position.x + 2.0, ext.get_center().y], "elevation": 2.7, "entityType": "MEPNode"},
		{"id": "e-recessed", "name": "Recessed light", "levelId": "main", "system": "electrical", "kind": "fixture", "position": [cx, ext.end.y - 0.4], "elevation": 2.9, "circuit": "15A-1", "load_w": 60.0, "entityType": "MEPNode"},
		{"id": "e-outlet", "name": "Bedroom outlet", "levelId": "main", "system": "electrical", "kind": "outlet", "position": [ext.position.x + 0.8, -0.75], "elevation": 0.3, "circuit": "15A-1", "load_w": 180.0, "entityType": "MEPNode"},
	]
	p["mepRuns"] = [
		{"id": "r-wire", "name": "Lighting home run", "levelId": "main", "system": "electrical", "kind": "wire-run", "points": [[-5.0, 1.0], [-3.0, 1.0]], "elevation": 2.55, "circuit": "15A-1", "entityType": "MEPRun"},
		{"id": "r-drain", "name": "Bath drain", "levelId": "main", "system": "plumbing", "kind": "drain", "points": [[-2.0, 2.0], [-1.0, 2.0]], "elevation": 0.25, "slope": 0.02, "entityType": "MEPRun"},
		{"id": "r-duct", "name": "Supply trunk", "levelId": "main", "system": "hvac", "kind": "supply-duct", "points": [[-5.9, -0.75], [-4.0, -0.75]], "elevation": 2.2, "entityType": "MEPRun"},
	]
	# Place the recessed fixture at the roof ceiling (where the ceiling joists sit) at that point.
	var ceiling_world: float = RoofBuilder.ceiling_y(p, cx, ext.get_center().y)
	var floor_world: float = Schema.level_elevation_m(Schema.level_by_id(p, "main"))
	p["mepNodes"][1]["elevation"] = snappedf(ceiling_world - floor_world - 0.05, 0.0001)
	return p

func _clash_rules(clashes: Array) -> Dictionary:
	var out: Dictionary = {}
	for c in clashes:
		if c is Dictionary:
			var r := str((c as Dictionary).get("rule", ""))
			out[r] = int(out.get(r, 0)) + 1
	return out

func run(report: Callable) -> void:
	var base: Dictionary = Cabin.build()
	var snapshot: String = JSON.stringify(base)

	# --- Layers: MEP sub-systems.
	report.call("MEP sub-layers are electrical, plumbing and HVAC", Layers.MEP_LAYERS == ["electrical", "plumbing", "hvac"])
	var def_mep: Dictionary = Layers.default_mep_state()
	report.call("MEP sub-layers default to show", def_mep.size() == 3 and def_mep.values().all(func(v): return str(v) == "show"))
	var b0: Dictionary = Schema.default_build()
	report.call("a build with no MEP state reports all systems visible", Layers.mep_visible(b0, "electrical") and Layers.mep_visible(b0, "plumbing") and Layers.mep_visible(b0, "hvac"))
	var b1: Dictionary = Layers.set_mep_visible(b0, "electrical", false)
	report.call("set_mep_visible hides only that system and keeps the source pure", not Layers.mep_visible(b1, "electrical") and Layers.mep_visible(b1, "plumbing") and Layers.mep_visible(b1, "hvac") and Layers.mep_visible(b0, "electrical"), str(b1.get("mep", {})))
	var b2: Dictionary = Layers.set_mep_visible(b1, "hvac", false)
	report.call("MEP visibility patches accumulate independently", (Layers.mep_patch("electrical", false).get("mep", {}) as Dictionary).get("electrical", "") == "hide" and not Layers.mep_visible(b2, "hvac") and Layers.mep_visible(b2, "plumbing"))
	report.call("MEP state does not touch the seven base layers", Layers.effective_layers(b2).size() == 7)

	# --- Demo build: illustrative services are tagged with a system.
	var par := Node3D.new()
	var res: Dictionary = SB.full_build(par, base)
	var services: Array = []
	for m in res.get("all_meshes", []):
		if m is GeometryInstance3D and str(m.get_meta("hw_layer", "")) == "services":
			services.append(m)
	var systems: Dictionary = {}
	var tagged := true
	for m in services:
		if not m.has_meta("hw_system"):
			tagged = false
		else:
			systems[str(m.get_meta("hw_system", ""))] = true
	report.call("demo has services meshes tagged with hw_system (electrical/plumbing)", services.size() > 0 and tagged and systems.has("electrical") and systems.has("plumbing"), "services=%d systems=%s" % [services.size(), str(systems.keys())])
	report.call("demo build is unchanged at 248 members and no missing parts", (res.get("members", []) as Array).size() == 248 and (res.get("missing_parts", []) as Array).is_empty())
	par.free()
	var pprev := Node3D.new()
	var rprev: Dictionary = SB.full_build(pprev, base, {"preview": true})
	var prev_services := 0
	for m in rprev.get("all_meshes", []):
		if m is GeometryInstance3D and str(m.get_meta("hw_layer", "")) == "services":
			prev_services += 1
	report.call("preview build skips the services layer", prev_services == 0 and (rprev.get("all_meshes", []) as Array).size() > 20, str(prev_services))
	pprev.free()

	# --- Clash detector.
	report.call("demo project has no clashes (illustrative routes are not entities)", Clash.detect(base).is_empty() and Clash.detect(base) is Array)
	var p_mep: Dictionary = _mep_project(base)
	var clashes: Array = Clash.detect(p_mep)
	var clashes2: Array = Clash.detect(p_mep)
	report.call("clash detection is deterministic", JSON.stringify(clashes) == JSON.stringify(clashes2))
	var rules: Dictionary = _clash_rules(clashes)
	var all_fired := true
	for rule_name in ALL_RULES:
		if int(rules.get(rule_name, 0)) < 1:
			all_fired = false
	report.call("crafted MEP project triggers all four clash rules", all_fired, str(rules))
	var diag_ok := true
	var ids: Dictionary = {}
	for c in clashes:
		if not (c is Dictionary):
			diag_ok = false
			continue
		var cd: Dictionary = c
		for key in ["id", "severity", "rule", "title", "message", "entity_id", "entity_kind", "level_id", "system", "world_point", "world_rect", "suggested_fix"]:
			if not cd.has(key):
				diag_ok = false
		if not (cd.get("world_rect", null) is Rect2) or str(cd.get("suggested_fix", "")) == "" or str(cd.get("message", "")) == "":
			diag_ok = false
		if ids.has(str(cd.get("id", ""))):
			diag_ok = false
		ids[str(cd.get("id", ""))] = true
	report.call("every clash has id, severity, rule, entity, level, point, rect and suggested fix", diag_ok)
	var summary: Dictionary = Clash.summary(clashes)
	var sev_sum := int(summary.get("errors", 0)) + int(summary.get("warnings", 0)) + int(summary.get("infos", 0))
	report.call("clash summary totals match the list and rules", int(summary.get("total", -1)) == clashes.size() and sev_sum == clashes.size() and int(summary.get("errors", 0)) >= 2 and int(summary.get("warnings", 0)) >= 2, str(summary))
	report.call("clash rule catalog lists the four rules with severities", Clash.rule_catalog().size() == 4 and Clash.rule_catalog().all(func(r): return str((r as Dictionary).get("severity", "")) in ["error", "warning"]))
	var only_demo_level: Array = Clash.detect(p_mep, {"level_id": "main"})
	report.call("level filter keeps the clashes on that level", only_demo_level.size() == clashes.size())
	report.call("clash detector never edits the project", JSON.stringify(base) == snapshot)

	# --- Electrical summary.
	var es: Dictionary = MEPBuilder.electrical_summary(p_mep)
	var circuits: Array = es.get("circuits", [])
	report.call("electrical summary tallies circuits, load and wire", circuits.size() >= 1 and float(es.get("total_load_w", 0.0)) > 0.0 and absf(float(es.get("total_wire_m", 0.0)) - 6.0) < 0.01, str(es))
	var c0: Dictionary = circuits[0] if circuits.size() > 0 else {}
	report.call("15A circuit capacity is 1800 W and the run length uses 3 conductors", str(c0.get("circuit", "")) == "15A-1" and absf(float(c0.get("capacity_w", 0.0)) - 1800.0) < 0.01 and absf(float(c0.get("wire_m", 0.0)) - 6.0) < 0.01 and not bool(c0.get("over_capacity", true)), str(c0))
	var es_demo: Dictionary = MEPBuilder.electrical_summary(base)
	report.call("demo electrical summary has no project circuits", (es_demo.get("circuits", []) as Array).is_empty() and absf(float(es_demo.get("total_wire_m", 0.0))) < 0.001, str(es_demo))

	# --- Crafted MEP project builds real services meshes with system tags.
	var par2 := Node3D.new()
	var r_mep: Dictionary = SB.full_build(par2, p_mep)
	var mep_services: Array = []
	var bad_tags := 0
	var pickable_project := 0
	for m in r_mep.get("all_meshes", []):
		if not (m is GeometryInstance3D) or not m.has_meta("hw_layer"):
			if m is GeometryInstance3D:
				bad_tags += 1
			continue
		if str(m.get_meta("hw_layer", "")) == "services":
			mep_services.append(m)
			if not m.has_meta("hw_system") or not ["electrical", "plumbing", "hvac"].has(str(m.get_meta("hw_system", ""))):
				bad_tags += 1
			if bool(m.get_meta("hw_pickable", false)) and str(m.get_meta("hw_kind", "")) == "mep":
				pickable_project += 1
	report.call("crafted MEP project builds more services meshes with valid hw_system tags", mep_services.size() > services.size() and bad_tags == 0, "services=%d bad_tags=%d" % [mep_services.size(), bad_tags])
	report.call("project MEP nodes and runs are pickable with hw_kind mep", pickable_project >= 4, str(pickable_project))
	report.call("crafted MEP project builds with no missing parts", (r_mep.get("missing_parts", []) as Array).is_empty(), str(r_mep.get("missing_parts", [])))
	var mep_systems: Dictionary = {}
	for m in mep_services:
		mep_systems[str(m.get_meta("hw_system", ""))] = int(mep_systems.get(str(m.get_meta("hw_system", "")), 0)) + 1
	report.call("all three MEP systems have geometry", int(mep_systems.get("electrical", 0)) > 0 and int(mep_systems.get("plumbing", 0)) > 0 and int(mep_systems.get("hvac", 0)) > 0, str(mep_systems))

	# --- Takeoff MEP lines from the runs (reuse the built members to stay fast).
	var tk_mep: Dictionary = Takeoff.compute(p_mep, {"members": r_mep.get("members", []), "use_user_prices": false})
	var mep_qty: Dictionary = {}
	for s in tk_mep.get("sections", []):
		if s is Dictionary and str((s as Dictionary).get("key", "")).begins_with("mep."):
			mep_qty[str((s as Dictionary).get("key", ""))] = float((s as Dictionary).get("qty", 0.0))
	report.call("takeoff MEP sections include wire, pipe and duct lengths", mep_qty.has("mep.wire") and mep_qty.has("mep.pipe") and mep_qty.has("mep.duct") and float(mep_qty.get("mep.wire", 0.0)) > 0.0 and float(mep_qty.get("mep.pipe", 0.0)) > 0.0 and float(mep_qty.get("mep.duct", 0.0)) > 0.0, str(mep_qty))
	report.call("MEP group cost is positive", float(tk_mep.get("totals", {}).get("by_group", {}).get("mep", 0.0)) > 0.0)
	par2.free()

	# --- Invalid MEP records are reported, not crashed on.
	var p_bad: Dictionary = base.duplicate(true)
	p_bad["mepNodes"] = [{"id": "bad-node", "name": "Bad node", "levelId": "main", "system": "electrical", "kind": "teleporter", "position": [1.0, 1.0], "elevation": 0.3}]
	var bad_par := Node3D.new()
	var bad_res: Dictionary = MEPBuilder.build(bad_par, p_bad, "main", Schema.level_by_id(p_bad, "main"))
	var bad_missing: Array = bad_res.get("missing", [])
	var msg := ""
	for m in bad_missing:
		if str(m).contains("bad-node"):
			msg = str(m)
	report.call("invalid MEP node kind is reported in missing with the node id", msg != "", str(bad_missing))
	bad_par.free()
	var demo_par := Node3D.new()
	report.call("valid demo MEP builder returns no missing items", (MEPBuilder.build(demo_par, base, "main", Schema.level_by_id(base, "main")).get("missing", []) as Array).is_empty())
	demo_par.free()
	report.call("demo project is still unchanged after MEP tests", JSON.stringify(base) == snapshot)

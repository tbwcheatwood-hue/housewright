extends RefCounted
## IRC validator tests: demo baseline, diagnostic shape, and each rule fired on crafted layouts.

const Cabin = preload("res://src/core/cabin.gd")
const IRC = preload("res://src/core/irc_validator.gd")

func _openings_by_id(p: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for o in p.get("openings", []):
		if o is Dictionary:
			out[str((o as Dictionary).get("id", ""))] = o
	return out

func _rules(diags: Array, rule: String) -> Array:
	var out: Array = []
	for d in diags:
		if d is Dictionary and str((d as Dictionary).get("rule", "")) == rule:
			out.append(d)
	return out

func _stair(id: String, extra: Dictionary = {}) -> Dictionary:
	var s: Dictionary = {
		"id": id, "name": "Test stair %s" % id, "levelId": "main", "kind": "straight",
		"position": [0.0, 0.0], "rotation": 0.0, "width": 1.0, "run": 3.9, "rise": 3.0,
		"risers": 16, "treads": 15, "direction": "up", "handrails": true, "entityType": "Stair",
	}
	for k in extra:
		s[k] = extra[k]
	return s

func _add_upper(p: Dictionary) -> Dictionary:
	p["levels"].append({"id": "upper", "name": "Upper floor", "elevation_mm": 3300, "ceiling_height_mm": 2600, "floor_thickness_mm": 300, "foundation_type": "slab-on-grade"})
	return p

func run(report: Callable) -> void:
	var base: Dictionary = Cabin.build()
	var snapshot: String = JSON.stringify(base)
	var diags: Array = IRC.validate(base)
	var diags2: Array = IRC.validate(base)
	report.call("demo validation is deterministic", JSON.stringify(diags) == JSON.stringify(diags2))
	report.call("demo validation does not mutate the project", JSON.stringify(base) == snapshot)
	report.call("demo layout gives 4 warnings and 0 errors", diags.size() == 4 and IRC.summary(diags).get("warnings", -1) == 4 and IRC.summary(diags).get("errors", -1) == 0, str(IRC.summary(diags)))
	var sum: Dictionary = IRC.summary(diags)
	report.call("summary total matches the diagnostics", int(sum.get("total", -1)) == diags.size() and int(sum.get("errors", -1)) + int(sum.get("warnings", -1)) + int(sum.get("infos", -1)) == diags.size())
	var by_rule: Dictionary = sum.get("by_rule", {})
	report.call("demo warnings cover interior door, door swing, kitchen triangle and tub clearance", int(by_rule.get("interior_door", 0)) == 1 and int(by_rule.get("door_swing", 0)) == 1 and int(by_rule.get("kitchen_triangle", 0)) == 1 and int(by_rule.get("bath_tub_clearance", 0)) == 1, str(by_rule))
	var catalog: Array = IRC.rule_catalog()
	var catalog_rules: Dictionary = {}
	for r in catalog:
		if r is Dictionary:
			catalog_rules[str((r as Dictionary).get("rule", ""))] = true
	var shape_ok := true
	var ids: Dictionary = {}
	var catalog_ok := true
	for d in diags:
		if not (d is Dictionary):
			shape_ok = false
			continue
		var dd: Dictionary = d
		for key in ["id", "severity", "code_ref", "title", "message", "entity_id", "entity_kind", "level_id", "world_rect", "suggested_fix"]:
			if not dd.has(key):
				shape_ok = false
		if not (dd.get("world_rect", null) is Rect2):
			shape_ok = false
		if str(dd.get("suggested_fix", "")) == "" or str(dd.get("message", "")) == "":
			shape_ok = false
		if ids.has(str(dd.get("id", ""))):
			shape_ok = false
		ids[str(dd.get("id", ""))] = true
		if not catalog_rules.has(str(dd.get("rule", ""))):
			catalog_ok = false
	report.call("every diagnostic has id, severity, code_ref, entity, level, world_rect and suggested_fix", shape_ok)
	report.call("diagnostic ids are unique and rules are in the catalog", ids.size() == diags.size() and catalog_ok)
	report.call("rule catalog has 15 rules with code references and titles", catalog.size() == 15 and catalog.all(func(r): return str((r as Dictionary).get("rule", "")) != "" and str((r as Dictionary).get("code_ref", "")) != "" and str((r as Dictionary).get("title", "")) != ""))
	var egress_demo: Array = _rules(diags, "bedroom_egress")
	report.call("the demo bedrooms pass egress checks", egress_demo.is_empty())

	# --- R310.1 bedroom egress: missing, too small, sill too high.
	var no_egress: Dictionary = base.duplicate(true)
	no_egress["openings"] = (no_egress["openings"] as Array).filter(func(o): return not ["o-bed1-north", "o-bed1-west"].has(str((o as Dictionary).get("id", ""))))
	var d_none: Array = IRC.validate(no_egress)
	var r_none: Array = _rules(d_none, "bedroom_egress")
	report.call("bedroom with no exterior opening fails R310.1", r_none.size() == 1 and str(r_none[0].get("severity", "")) == "error" and str(r_none[0].get("code_ref", "")) == "R310.1" and str(r_none[0].get("message", "")).contains("Bedroom 1") and str(r_none[0].get("suggested_fix", "")).to_lower().contains("window"), str(r_none))
	var small: Dictionary = base.duplicate(true)
	var so: Dictionary = _openings_by_id(small)
	for wid in ["o-bed1-north", "o-bed1-west"]:
		so[wid]["width"] = 0.5
		so[wid]["height"] = 0.5
	var r_small: Array = _rules(IRC.validate(small), "bedroom_egress")
	report.call("small bedroom window fails R310.1 with the measured size", r_small.size() == 1 and str(r_small[0].get("severity", "")) == "error" and str(r_small[0].get("message", "")).contains("below"), str(r_small))
	var high_sill: Dictionary = base.duplicate(true)
	var ho: Dictionary = _openings_by_id(high_sill)
	for wid in ["o-bed1-north", "o-bed1-west"]:
		ho[wid]["width"] = 1.4
		ho[wid]["height"] = 1.35
		ho[wid]["sill"] = 1.5
	var r_sill: Array = _rules(IRC.validate(high_sill), "bedroom_egress")
	report.call("bedroom window sill above 44 in fails R310.1", r_sill.size() == 1 and str(r_sill[0].get("message", "")).to_lower().contains("sill"), str(r_sill))

	# --- R311.6 hallway width: rename Bedroom 1 to a narrow Hallway.
	var hall: Dictionary = base.duplicate(true)
	for r in hall.get("rooms", []):
		if r is Dictionary and str((r as Dictionary).get("name", "")) == "Bedroom 1":
			r["name"] = "Hallway"
			r["seed"] = [-6.15, -2.3]
	for w in hall.get("walls", []):
		if w is Dictionary and str((w as Dictionary).get("id", "")) == "w-bed1-bath":
			w["a"] = [-5.75, -3.9]
			w["b"] = [-5.75, -0.75]
	var r_hall: Array = _rules(IRC.validate(hall), "hallway_width")
	report.call("hallway narrower than 36 in fails R311.6", r_hall.size() == 1 and str(r_hall[0].get("severity", "")) == "error" and str(r_hall[0].get("code_ref", "")) == "R311.6" and str(r_hall[0].get("message", "")).contains("Hallway"), str(r_hall))
	report.call("hallway world_rect matches the narrow room", r_hall.size() == 1 and float((r_hall[0].get("world_rect", Rect2()) as Rect2).size.x) < 0.92 and float((r_hall[0].get("world_rect", Rect2()) as Rect2).size.x) > 0.6, str(r_hall[0].get("world_rect", Rect2()) if r_hall.size() == 1 else ""))

	# --- Doors.
	var ext_door: Dictionary = base.duplicate(true)
	_openings_by_id(ext_door)["o-deck-door"]["width"] = 0.7
	var r_ext: Array = _rules(IRC.validate(ext_door), "exterior_door")
	report.call("narrow exterior door fails R311.2", r_ext.size() == 1 and str(r_ext[0].get("severity", "")) == "error" and str(r_ext[0].get("code_ref", "")) == "R311.2" and str(r_ext[0].get("entity_id", "")) == "o-deck-door", str(r_ext))
	var int_door: Dictionary = base.duplicate(true)
	_openings_by_id(int_door)["o-bed1-door"]["width"] = 0.7
	var r_int: Array = _rules(IRC.validate(int_door), "interior_door")
	var int_bed1: Array = r_int.filter(func(d): return str((d as Dictionary).get("entity_id", "")) == "o-bed1-door")
	report.call("narrow interior door (0.7 m) warns below 30 in clear", int_bed1.size() == 1 and str(int_bed1[0].get("severity", "")) == "warning" and r_int.all(func(d): return str((d as Dictionary).get("severity", "")) == "warning"), str(r_int))
	var bath_door: Dictionary = base.duplicate(true)
	_openings_by_id(bath_door)["o-bath-door"]["width"] = 0.62
	var r_bath: Array = _rules(IRC.validate(bath_door), "bath_door")
	report.call("narrow bathroom door (0.62 m) warns below 24 in clear", r_bath.size() == 1 and str(r_bath[0].get("severity", "")) == "warning" and str(r_bath[0].get("entity_id", "")) == "o-bath-door", str(r_bath))
	var r_swing: Array = _rules(diags, "door_swing")
	report.call("demo bedroom door swing is blocked by the bed", r_swing.size() == 1 and str(r_swing[0].get("severity", "")) == "warning" and str(r_swing[0].get("message", "")).contains("Walnut bed"), str(r_swing))

	# --- R311.7 stairs.
	var steep: Dictionary = base.duplicate(true)
	steep["stairs"] = [_stair("s-riser", {"rise": 3.2, "risers": 14, "treads": 14, "run": 3.9})]
	var r_riser: Array = _rules(IRC.validate(steep), "stair_riser")
	report.call("riser above 7.75 in fails R311.7.5.1", r_riser.size() == 1 and str(r_riser[0].get("severity", "")) == "error" and str(r_riser[0].get("code_ref", "")) == "R311.7.5.1", str(r_riser))
	var shallow: Dictionary = base.duplicate(true)
	shallow["stairs"] = [_stair("s-tread", {"rise": 2.7, "risers": 15, "treads": 14, "run": 2.4})]
	var r_tread: Array = _rules(IRC.validate(shallow), "stair_tread")
	report.call("tread below 10 in fails R311.7.5.2", r_tread.size() == 1 and str(r_tread[0].get("severity", "")) == "error" and str(r_tread[0].get("code_ref", "")) == "R311.7.5.2" and str(r_tread[0].get("message", "")).contains("0.17"), str(r_tread))
	var narrow: Dictionary = base.duplicate(true)
	narrow["stairs"] = [_stair("s-width", {"width": 0.8})]
	var r_width: Array = _rules(IRC.validate(narrow), "stair_width")
	report.call("stair narrower than 36 in fails R311.7.5.1", r_width.size() == 1 and str(r_width[0].get("severity", "")) == "error" and str(r_width[0].get("entity_id", "")) == "s-width", str(r_width))
	var low_head: Dictionary = base.duplicate(true)
	low_head["stairs"] = [_stair("s-head", {"rise": 2.7, "risers": 15, "treads": 14, "run": 3.6})]
	var r_head: Array = _rules(IRC.validate(low_head), "stair_headroom")
	report.call("stair with too little headroom fails R311.7.5.1", r_head.size() == 1 and str(r_head[0].get("severity", "")) == "error" and str(r_head[0].get("message", "")).to_lower().contains("headroom"), str(r_head))
	var ok_stairs: Dictionary = _add_upper(base.duplicate(true))
	ok_stairs["stairs"] = [_stair("s-ok", {"rise": 3.0, "risers": 16, "treads": 15, "run": 3.9, "width": 1.0})]
	var diags_ok: Array = IRC.validate(ok_stairs)
	var stair_rules_ok := true
	for rule_name in ["stair_riser", "stair_tread", "stair_width", "stair_headroom"]:
		if not _rules(diags_ok, rule_name).is_empty():
			stair_rules_ok = false
	report.call("a compliant stair to an upper floor passes every stair rule", stair_rules_ok and _rules(diags_ok, "stair_riser").is_empty(), str(_rules(diags_ok, "stair_headroom")))

	# --- Kitchen: triangle (demo) and aisle.
	var tight_aisle: Dictionary = base.duplicate(true)
	for f in tight_aisle.get("furniture", []):
		if f is Dictionary and str((f as Dictionary).get("id", "")) == "kitchen-island":
			f["position"] = [-5.0, 1.55]
	var r_aisle: Array = _rules(IRC.validate(tight_aisle), "kitchen_aisle")
	report.call("kitchen aisle below 36 in warns", r_aisle.size() >= 1 and r_aisle.all(func(d): return str((d as Dictionary).get("severity", "")) == "warning") and r_aisle.any(func(d): return str((d as Dictionary).get("message", "")).to_lower().contains("aisle") and str((d as Dictionary).get("message", "")).contains("Kitchen island")), str(r_aisle))
	var r_tri: Array = _rules(diags, "kitchen_triangle")
	report.call("demo kitchen work triangle reports legs below 4 ft", r_tri.size() == 1 and str(r_tri[0].get("message", "")).contains("1.00 m"), str(r_tri))

	# --- Bathroom fixture clearances.
	var tight_toilet: Dictionary = base.duplicate(true)
	for f in tight_toilet.get("furniture", []):
		if f is Dictionary and str((f as Dictionary).get("id", "")) == "toilet":
			f["position"] = [-0.78, -1.72]
	var r_toilet: Array = _rules(IRC.validate(tight_toilet), "bath_toilet_clearance")
	report.call("toilet too close to the wall warns R307.1", r_toilet.size() >= 1 and r_toilet.all(func(d): return str((d as Dictionary).get("severity", "")) == "warning" and str((d as Dictionary).get("code_ref", "")) == "R307.1" and str((d as Dictionary).get("entity_id", "")) == "toilet"), str(r_toilet))
	var blocked_lav: Dictionary = base.duplicate(true)
	blocked_lav["furniture"].append({"id": "test-cabinet", "type": "cabinet", "name": "Test cabinet", "position": [-1.55, -2.1], "rotation": 0.0, "width": 0.3, "depth": 0.5, "height": 0.85, "material": "oak-furniture", "elevation": 0.0, "levelId": "main", "entityType": "Furniture"})
	var r_lav: Array = _rules(IRC.validate(blocked_lav), "bath_lavatory_clearance")
	report.call("blocked lavatory front warns R307.1", r_lav.size() == 1 and str(r_lav[0].get("severity", "")) == "warning" and str(r_lav[0].get("code_ref", "")) == "R307.1", str(r_lav))
	var r_tub: Array = _rules(diags, "bath_tub_clearance")
	report.call("demo tub front clearance warns", r_tub.size() == 1 and str(r_tub[0].get("severity", "")) == "warning" and str(r_tub[0].get("message", "")).contains("0.40 m"), str(r_tub))

	# --- Robustness.
	var empty: Array = IRC.validate({})
	report.call("empty project validates to an empty list without crashing", empty.is_empty())
	var legacy: Array = IRC.validate({"schemaVersion": 1, "walls": [{"id": "w1", "a": [0, 0], "b": [4, 0], "kind": "exterior"}]})
	report.call("legacy partial project does not crash the validator", legacy is Array)
	var level_only: Array = IRC.validate(base, {"level_id": "main"})
	report.call("level filter keeps the same demo results", level_only.size() == diags.size())
	var missing_level: Array = IRC.validate(base, {"level_id": "nope"})
	report.call("unknown level filter returns no diagnostics", missing_level.is_empty())
	report.call("validator still does not mutate the project after variants", JSON.stringify(base) == snapshot)

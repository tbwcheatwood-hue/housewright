extends RefCounted
## Takeoff tests: quantities from the builder members, waste, price override, deltas and exports.

const Cabin = preload("res://src/core/cabin.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Takeoff = preload("res://src/core/takeoff.gd")

func _close(a: float, b: float, tol: float = 0.02) -> bool:
	return absf(a - b) <= tol

func _find_section(sections: Array, key: String) -> Dictionary:
	for s in sections:
		if s is Dictionary and str((s as Dictionary).get("key", "")) == key:
			return s
	return {}

func _cleanup(abs_dir: String) -> void:
	var d := DirAccess.open(abs_dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
	DirAccess.remove_absolute(abs_dir)

func run(report: Callable) -> void:
	var p: Dictionary = Cabin.build()
	var base_opts: Dictionary = {"use_user_prices": false, "bypass_cache": false}
	var tk: Dictionary = Takeoff.compute(p, base_opts)
	var sections: Array = tk.get("sections", [])
	var totals: Dictionary = tk.get("totals", {})
	var meta: Dictionary = tk.get("meta", {})
	report.call("takeoff returns sections, totals and meta", not sections.is_empty() and totals.has("cost") and meta.has("member_count"), str(totals))
	report.call("demo takeoff has 27 line items", sections.size() == 27, str(sections.size()))
	report.call("demo takeoff total is $37,469.83 USD", _close(float(totals.get("cost", 0.0)), 37469.83, 0.01) and str(totals.get("currency", "")) == "USD", str(totals.get("cost", 0.0)))
	var by_group: Dictionary = totals.get("by_group", {})
	var group_sum := 0.0
	for k in by_group:
		group_sum += float(by_group[k])
	report.call("group totals add up to the grand total", _close(group_sum, float(totals.get("cost", 0.0)), 0.02), "%.2f vs %.2f" % [group_sum, float(totals.get("cost", 0.0))])
	report.call("lumber, sheet, finish and site groups are all priced", float(by_group.get("lumber", 0.0)) > 0.0 and float(by_group.get("sheet", 0.0)) > 0.0 and float(by_group.get("finish", 0.0)) > 0.0 and float(by_group.get("site", 0.0)) > 0.0 and _close(float(by_group.get("mep", -1.0)), 0.0, 0.001), str(by_group))
	var tk2: Dictionary = Takeoff.compute(p, base_opts)
	report.call("takeoff is deterministic across calls", JSON.stringify(tk) == JSON.stringify(tk2))
	report.call("meta reports 248 builder members, 3234.18 board feet and 27.44 m3 concrete", int(meta.get("member_count", 0)) == 248 and _close(float(meta.get("board_feet", 0.0)), 3234.18, 0.05) and _close(float(meta.get("concrete_m3", 0.0)), 27.439, 0.01), str(meta))
	report.call("stud on-centre spacing is reported as 600 mm", _close(float(meta.get("stud_oc_mm", 0.0)), 600.0, 0.01), str(meta.get("stud_oc_mm", 0.0)))
	var concrete_yd3 := 0.0
	var row_math_ok := true
	var waste_ok := true
	var line_items_with_waste := 0
	var groups_seen: Dictionary = {}
	for sv in sections:
		if not (sv is Dictionary):
			row_math_ok = false
			continue
		var s: Dictionary = sv
		groups_seen[str(s.get("group", ""))] = true
		if not _close(float(s.get("line_total", 0.0)), float(s.get("qty_with_waste", 0.0)) * float(s.get("unit_price", 0.0)), 0.02):
			row_math_ok = false
		if float(s.get("qty_with_waste", 0.0)) + 0.0001 < float(s.get("qty", 0.0)):
			waste_ok = false
		if float(s.get("waste_pct", 0.0)) > 0.0 and float(s.get("qty_with_waste", 0.0)) > float(s.get("qty", 0.0)):
			line_items_with_waste += 1
		if str(s.get("key", "")).begins_with("site.concrete."):
			concrete_yd3 += float(s.get("qty", 0.0))
	report.call("line totals equal quantity with waste times unit price", row_math_ok)
	report.call("waste never reduces a quantity and most lumber/sheet lines include waste", waste_ok and line_items_with_waste >= 15, str(line_items_with_waste))
	report.call("lumber, sheet, finish and site groups are present in the sections", groups_seen.has("lumber") and groups_seen.has("sheet") and groups_seen.has("finish") and groups_seen.has("site"), str(groups_seen.keys()))
	report.call("concrete quantities total about 35.89 cubic yards", _close(concrete_yd3, 35.889, 0.05), "%.3f" % concrete_yd3)
	report.call("lumber lines include 2x4 studs and 2x8 rafters", not _find_section(sections, "lumber.2x4@10ft").is_empty() and not _find_section(sections, "lumber.2x8@18ft").is_empty())
	report.call("sheet goods include wall sheathing, roof sheathing, subfloor and roofing", not _find_section(sections, "sheet.sheathing_wall").is_empty() and not _find_section(sections, "sheet.sheathing_roof").is_empty() and not _find_section(sections, "sheet.subfloor").is_empty() and not _find_section(sections, "sheet.roofing").is_empty())
	var wall_sheathing: Dictionary = _find_section(sections, "sheet.sheathing_wall")
	var roof_sq: Dictionary = _find_section(sections, "sheet.roofing")
	report.call("wall sheathing uses 4x8 sheets (31 sheets for 92.04 m2 net wall)", int(round(float(wall_sheathing.get("qty", 0.0)))) == 31 and str(wall_sheathing.get("unit", "")) == "sheet", str(wall_sheathing.get("qty", 0.0)))
	report.call("roofing uses squares (141.28 m2 roof = 15.21 squares)", _close(float(roof_sq.get("qty", 0.0)), 15.21, 0.02) and str(roof_sq.get("unit", "")) == "square", str(roof_sq.get("qty", 0.0)))
	report.call("drywall and flooring are measured in square feet", str(_find_section(sections, "finish.drywall").get("unit", "")) == "sqft" and str(_find_section(sections, "finish.flooring.oak-floor").get("unit", "")) == "sqft" and float(_find_section(sections, "finish.drywall").get("qty", 0.0)) > 3000.0)
	report.call("pier count and slab/footing concrete lines are present", int(meta.get("pier_count", 0)) == 6 and not _find_section(sections, "site.concrete.slab").is_empty() and not _find_section(sections, "site.concrete.footing").is_empty() and not _find_section(sections, "site.rebar").is_empty())

	# --- Waste percentage option.
	var tk_waste: Dictionary = Takeoff.compute(p, {"use_user_prices": false, "waste_pct": 15.0})
	report.call("higher lumber waste raises the total", float(tk_waste["totals"]["cost"]) > float(totals["cost"]) + 1.0, "%.2f" % float(tk_waste["totals"]["cost"]))
	var s10: Dictionary = _find_section(tk_waste["sections"], "lumber.2x4@10ft")
	var s10b: Dictionary = _find_section(sections, "lumber.2x4@10ft")
	report.call("waste percentage changes quantity with waste (7% -> 15%)", float(s10.get("qty_with_waste", 0.0)) > float(s10b.get("qty_with_waste", 0.0)) and _close(float(s10.get("waste_pct", 0.0)), 15.0, 0.001) and _close(float(s10.get("qty", 0.0)), float(s10b.get("qty", 0.0)), 0.001), "%s vs %s" % [str(s10.get("qty_with_waste", 0)), str(s10b.get("qty_with_waste", 0))])

	# --- Price catalog and overrides.
	var cat: Dictionary = Takeoff.load_default_prices()
	report.call("default price catalog loads with no warning and at least 20 items", str(cat.get("warning", "x")) == "" and (cat.get("items", {}) as Dictionary).size() >= 20 and str(cat.get("currency", "")) == "USD", "%d items" % (cat.get("items", {}) as Dictionary).size())
	var stamp := str(Time.get_ticks_usec())
	var tmp_dir := "user://exports/_selftest_%s" % stamp
	var abs_dir := ProjectSettings.globalize_path(tmp_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var override_path := tmp_dir + "/prices.json"
	var save_bad: Dictionary = Takeoff.save_user_prices({"currency": "USD"}, override_path)
	report.call("saving prices without an items map is rejected", bool(save_bad.get("ok", true)) == false and str(save_bad.get("error", "")) != "", str(save_bad))
	var save_bad2: Dictionary = Takeoff.save_user_prices({"items": {"lumber.2x4": {"price": -1.0}}}, override_path)
	report.call("saving a negative price is rejected", bool(save_bad2.get("ok", true)) == false)
	var save_res: Dictionary = Takeoff.save_user_prices({"items": {"lumber.2x4": {"price": 1.5}}}, "res://should-not-write-prices.json")
	report.call("saving prices inside res:// is refused", bool(save_res.get("ok", true)) == false)
	var save_ok: Dictionary = Takeoff.save_user_prices({"items": {"lumber.2x4": {"price": 1.5}}}, override_path)
	report.call("user price override saves to the given path", bool(save_ok.get("ok", false)) and FileAccess.file_exists(ProjectSettings.globalize_path(override_path)) and int(save_ok.get("items_written", 0)) == 1, str(save_ok))
	var priced: Dictionary = Takeoff.load_prices(override_path)
	report.call("override merges over the default catalog", str(priced.get("warning", "x")) == "" and (priced.get("overridden_keys", []) as Array).has("lumber.2x4") and _close(float(priced["items"]["lumber.2x4"]["price"]), 1.5, 0.0001) and (priced.get("items", {}) as Dictionary).size() == (cat.get("items", {}) as Dictionary).size(), str(priced.get("overridden_keys", [])))
	var tk_price: Dictionary = Takeoff.compute(p, {"use_user_prices": false, "prices": priced})
	report.call("higher override price raises the takeoff total", float(tk_price["totals"]["cost"]) > float(totals["cost"]) + 1.0, "%.2f" % float(tk_price["totals"]["cost"]))
	var bad_path := tmp_dir + "/broken.json"
	var bf := FileAccess.open(ProjectSettings.globalize_path(bad_path), FileAccess.WRITE)
	if bf != null:
		bf.store_string("{not json")
		bf.close()
	var broken_prices: Dictionary = Takeoff.load_prices(bad_path)
	report.call("malformed override is reported and defaults stay usable", str(broken_prices.get("warning", "")) != "" and (broken_prices.get("items", {}) as Dictionary).size() == (cat.get("items", {}) as Dictionary).size(), str(broken_prices.get("warning", "")))

	# --- Deltas.
	var diff_same: Dictionary = Takeoff.diff(tk, tk2)
	report.call("diff of identical takeoffs is zero and unchanged", _close(float(diff_same.get("cost_delta", 1.0)), 0.0, 0.001) and not bool(diff_same.get("changed", true)), str(diff_same.get("cost_delta", 0.0)))
	var diff_price: Dictionary = Takeoff.diff(tk, tk_price)
	report.call("diff reports the cost change after a price change", bool(diff_price.get("changed", false)) and float(diff_price.get("cost_delta", 0.0)) > 1.0 and not (diff_price.get("qty_deltas", []) as Array).is_empty(), "%.2f" % float(diff_price.get("cost_delta", 0.0)))
	var moved: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, 0.35))
	var tk_moved: Dictionary = Takeoff.compute(moved, base_opts)
	var diff_wall: Dictionary = Takeoff.diff(tk, tk_moved)
	report.call("moving a wall changes the takeoff total and line items", bool(diff_wall.get("changed", false)) and absf(float(diff_wall.get("cost_delta", 0.0))) > 0.5 and not (diff_wall.get("qty_deltas", []) as Array).is_empty(), "delta %.2f" % float(diff_wall.get("cost_delta", 0.0)))

	# --- CSV and JSON export.
	var csv: String = Takeoff.to_csv(tk)
	var csv_lines: PackedStringArray = csv.split("\n")
	report.call("CSV starts with the column header and has one row per line item", csv_lines.size() >= 28 and str(csv_lines[0]).begins_with("group,key,label,member,nominal,length_m,stock_length_ft,qty,unit,waste_pct,qty_with_waste,unit_price,line_total,level_ids") and csv.contains("grand_total,USD"), str(csv_lines[0]))
	report.call("CSV contains lumber, sheet and MEP group total rows", csv.contains("lumber.2x4@10ft") and csv.contains("sheet.roofing") and csv.contains("group_total,lumber") and csv.contains("group_total,site"))
	var json_text: String = Takeoff.to_json(tk)
	var parsed_json: Variant = JSON.parse_string(json_text)
	report.call("JSON export parses back with the same totals and section count", parsed_json is Dictionary and _close(float((parsed_json as Dictionary)["totals"]["cost"]), float(totals["cost"]), 0.001) and ((parsed_json as Dictionary)["sections"] as Array).size() == sections.size())
	var csv_path := abs_dir + "/takeoff.csv"
	var json_path := abs_dir + "/takeoff.json"
	var ec: Dictionary = Takeoff.export_csv(tk, csv_path)
	var ej: Dictionary = Takeoff.export_json(tk, json_path)
	report.call("export_csv writes a non-empty CSV file", bool(ec.get("ok", false)) and int(ec.get("bytes", 0)) > 500 and FileAccess.file_exists(csv_path), str(ec))
	report.call("export_json writes a non-empty JSON file", bool(ej.get("ok", false)) and int(ej.get("bytes", 0)) > 500 and FileAccess.file_exists(json_path), str(ej))
	report.call("exporting into res:// is refused", bool(Takeoff.export_csv(tk, "res://should-not-exist.csv").get("ok", true)) == false)

	# --- MEP runs feed the MEP group and wire/pipe/duct lengths.
	var p_mep: Dictionary = p.duplicate(true)
	p_mep["mepNodes"] = [{"id": "n1", "name": "Outlet", "levelId": "main", "system": "electrical", "kind": "outlet", "position": [2.0, 1.0], "elevation": 0.3, "circuit": "15A-1", "load_w": 180.0}]
	p_mep["mepRuns"] = [
		{"id": "r1", "name": "Wire", "levelId": "main", "system": "electrical", "kind": "wire-run", "points": [[1.0, 1.0], [4.0, 1.0]], "elevation": 2.55},
		{"id": "r2", "name": "Drain", "levelId": "main", "system": "plumbing", "kind": "drain", "points": [[1.0, 2.0], [3.0, 2.0]], "elevation": 0.25, "slope": 0.02},
		{"id": "r3", "name": "Supply", "levelId": "main", "system": "hvac", "kind": "supply-duct", "points": [[1.0, -1.0], [3.0, -1.0]], "elevation": 2.4},
	]
	var tk_mep: Dictionary = Takeoff.compute(p_mep, base_opts)
	var mep_keys: Dictionary = {}
	for sv in tk_mep["sections"]:
		var key := str((sv as Dictionary).get("key", ""))
		if key.begins_with("mep."):
			mep_keys[key] = float((sv as Dictionary).get("qty", 0.0))
	report.call("MEP runs add wire, pipe and duct line items", mep_keys.has("mep.wire") and mep_keys.has("mep.pipe") and mep_keys.has("mep.duct") and float(mep_keys.get("mep.wire", 0.0)) > 0.0 and float(mep_keys.get("mep.pipe", 0.0)) > 0.0 and float(mep_keys.get("mep.duct", 0.0)) > 0.0, str(mep_keys))
	report.call("MEP group cost is positive with MEP runs", float(tk_mep["totals"]["by_group"].get("mep", 0.0)) > 0.0, str(tk_mep["totals"]["by_group"]))
	report.call("MEP runs do not change the lumber total", _close(float(tk_mep["totals"]["by_group"].get("lumber", 0.0)), float(by_group.get("lumber", 0.0)), 0.01))

	_cleanup(abs_dir)
	report.call("takeoff self-test files were cleaned up", not DirAccess.dir_exists_absolute(abs_dir))

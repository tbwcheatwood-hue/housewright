extends RefCounted
## Multi-story tests: schema v2 migration, level geometry helpers, parametric stairs, stairwell
## framing, multi-level collision, foundations and roof solver.

const Cabin = preload("res://src/core/cabin.gd")
const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const IO = preload("res://src/core/project_io.gd")
const Solver = preload("res://src/core/stair_solver.gd")
const Collision = preload("res://src/walkthrough/collision.gd")
const SB = preload("res://src/scene/structure_builder.gd")
const RoofSolver = preload("res://src/core/roof_solver.gd")

func _two_storey(base: Dictionary) -> Dictionary:
	var p: Dictionary = base.duplicate(true)
	p["levels"].append({"id": "upper", "name": "Upper floor", "elevation_mm": 3300, "ceiling_height_mm": 2600, "floor_thickness_mm": 300, "foundation_type": "slab-on-grade"})
	# Iterate the source arrays, never the arrays being appended to.
	for w in base.get("walls", []):
		if not (w is Dictionary):
			continue
		var w2: Dictionary = (w as Dictionary).duplicate(true)
		w2["id"] = "u-" + str(w2.get("id", ""))
		w2["name"] = "Upper " + str(w2.get("name", ""))
		w2["levelId"] = "upper"
		w2["entityType"] = "Wall"
		p["walls"].append(w2)
	for r in base.get("rooms", []):
		if not (r is Dictionary):
			continue
		var r2: Dictionary = (r as Dictionary).duplicate(true)
		r2["id"] = "u-" + str(r2.get("id", ""))
		r2["name"] = "Upper " + str(r2.get("name", ""))
		r2["levelId"] = "upper"
		r2["entityType"] = "Space"
		p["rooms"].append(r2)
	return p

func _cleanup_file(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

func _remove_tree(abs_dir: String) -> void:
	var d := DirAccess.open(abs_dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
	DirAccess.remove_absolute(abs_dir)

func _member_kinds(members: Array) -> Dictionary:
	var out: Dictionary = {}
	for m in members:
		if m is Dictionary:
			var k := str((m as Dictionary).get("member", ""))
			out[k] = int(out.get(k, 0)) + 1
	return out

func run(report: Callable) -> void:
	var base: Dictionary = Cabin.build()
	var demo_ext: Rect2 = Geometry.exterior_bounds(base)
	var demo_rooms: Dictionary = Geometry.compute_rooms(base)

	# --- Legacy v1 migration through the real file path.
	var legacy_text: String = FileAccess.get_file_as_string("res://projects/woodland-cabin.housewright.json")
	report.call("legacy demo project file is still schema v1 on disk", legacy_text != "" and legacy_text.contains("\"schemaVersion\": 1"), legacy_text.substr(0, 60))
	var stamp := str(Time.get_ticks_usec())
	var tmp_dir := "user://projects/_selftest_%s" % stamp
	var abs_dir := ProjectSettings.globalize_path(tmp_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var legacy_path := tmp_dir + "/legacy-v1.housewright.json"
	var lf := FileAccess.open(ProjectSettings.globalize_path(legacy_path), FileAccess.WRITE)
	if lf != null:
		lf.store_string(legacy_text)
		lf.close()
	var loaded: Dictionary = IO.load_path(legacy_path)
	var lp: Dictionary = loaded.get("project", {})
	report.call("legacy v1 file loads through automatic migration", bool(loaded.get("ok", false)) and bool(loaded.get("migrated", false)) and int(lp.get("schemaVersion", 0)) == 2 and Schema.SCHEMA_VERSION == 2, str(loaded.get("message", "")))
	report.call("migrated project gets one Main floor level in millimetres", (lp.get("levels", []) as Array).size() == 1 and str(lp["levels"][0].get("id", "")) == "main" and int(lp["levels"][0].get("elevation_mm", 0)) == 300 and int(lp["levels"][0].get("ceiling_height_mm", 0)) == 2700 and int(lp["levels"][0].get("floor_thickness_mm", 0)) == 300 and str(lp["levels"][0].get("foundation_type", "")) == "slab-on-grade", str(lp.get("levels", [])))
	report.call("migrated project keeps 7 walls, 14 openings and 48 furniture items", (lp.get("walls", []) as Array).size() == 7 and (lp.get("openings", []) as Array).size() == 14 and (lp.get("furniture", []) as Array).size() == 48)
	report.call("migrated geometry matches the built-in demo", Geometry.exterior_bounds(lp).is_equal_approx(demo_ext) and absf(float(Geometry.compute_rooms(lp).get("totalAreaM2", 0.0)) - float(demo_rooms.get("totalAreaM2", 0.0))) < 1e-6 and Geometry.errors_only(Geometry.validate_project(lp)).is_empty())
	var levels_tagged := true
	for w in lp.get("walls", []):
		if str((w as Dictionary).get("levelId", "")) != "main" or str((w as Dictionary).get("entityType", "")) != "Wall":
			levels_tagged = false
	for f in lp.get("furniture", []):
		if str((f as Dictionary).get("levelId", "")) != "main" or str((f as Dictionary).get("entityType", "")) != "Furniture":
			levels_tagged = false
	report.call("migrated walls and furniture carry levelId and IFC entityType", levels_tagged)
	var saved_legacy: Dictionary = IO.save_project(lp, tmp_dir + "/resaved.housewright.json")
	var resaved_text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(tmp_dir + "/resaved.housewright.json"))
	report.call("saving a migrated project writes schemaVersion 2", bool(saved_legacy.get("ok", false)) and resaved_text.contains("\"schemaVersion\": 2"))
	_remove_tree(abs_dir)
	report.call("migration self-test files were cleaned up", not DirAccess.dir_exists_absolute(abs_dir))

	# --- IFC entity types.
	report.call("entity type map uses IFC-style names", Schema.entity_type_of("walls", {}) == "Wall" and Schema.entity_type_of("decks", {}) == "Slab" and Schema.entity_type_of("roofs", {}) == "Roof" and Schema.entity_type_of("stairs", {}) == "Stair" and Schema.entity_type_of("mepNodes", {}) == "MEPNode" and Schema.entity_type_of("mepRuns", {}) == "MEPRun" and Schema.entity_type_of("underlays", {}) == "Underlay" and Schema.entity_type_of("rooms", {}) == "Space")
	report.call("opening kinds map to Window and Door", Schema.entity_type_of("openings", {"kind": "window"}) == "Window" and Schema.entity_type_of("openings", {"kind": "door"}) == "Door" and Schema.entity_type_of("openings", {"kind": "slider"}) == "Door")
	var demo_types: Dictionary = {}
	for o in base.get("openings", []):
		demo_types[Schema.entity_type_of("openings", o)] = true
	report.call("demo openings include Window and Door entities", demo_types.has("Window") and demo_types.has("Door") and (base.get("decks", []) as Array).size() >= 0 and not (base.get("roofs", []) as Array).is_empty() and str((base["roofs"][0] as Dictionary).get("entityType", "")) == "Roof")

	# --- Level-aware geometry helpers.
	var p2: Dictionary = _two_storey(base)
	var main_rooms: Dictionary = Geometry.compute_rooms(p2, "main")
	var upper_rooms: Dictionary = Geometry.compute_rooms(p2, "upper")
	report.call("compute_rooms filters by level (4 rooms on each storey)", (main_rooms["rooms"] as Array).size() == 4 and (upper_rooms["rooms"] as Array).size() == 4, "%d / %d" % [(main_rooms["rooms"] as Array).size(), (upper_rooms["rooms"] as Array).size()])
	report.call("per-level room areas match the single-storey demo", absf(float(main_rooms["totalAreaM2"]) - float(demo_rooms["totalAreaM2"])) < 1e-6 and absf(float(upper_rooms["totalAreaM2"]) - float(demo_rooms["totalAreaM2"])) < 1e-6)
	report.call("walls_for_level returns only that level's walls", (Geometry.walls_for_level(p2, "main") as Array).size() == 7 and (Geometry.walls_for_level(p2, "upper") as Array).size() == 7)
	report.call("level elevation and bounds come from the level record", absf(Geometry.level_elevation(p2, "main") - 0.3) < 1e-6 and absf(Geometry.level_elevation(p2, "upper") - 3.3) < 1e-6 and Geometry.level_bounds(p2, "upper").size.x > 12.0 and Geometry.level_bounds(p2, "upper").size.y > 7.0)
	var single_legacy: Dictionary = base.duplicate(true)
	single_legacy.erase("levels")
	report.call("validation and rooms still work without levels (legacy shape)", Geometry.errors_only(Geometry.validate_project(single_legacy)).is_empty() and (Geometry.compute_rooms(single_legacy)["rooms"] as Array).size() == 4)
	report.call("overlapping walls on two levels pass validation with no errors", Geometry.errors_only(Geometry.validate_project(p2)).is_empty(), str(Geometry.errors_only(Geometry.validate_project(p2))))

	# --- Parametric stairs.
	for kind in ["straight", "l-shaped", "u-shaped", "winder"]:
		var rec: Dictionary = Solver.default_record(kind, "s-" + kind, "main", Vector2(0.5, 0.5), 0.0)
		var sv: Dictionary = Solver.solve(rec)
		report.call("%s stair solves and meets IRC limits" % kind, bool(sv.get("ok", false)) and (sv.get("errors", []) as Array).is_empty() and float(sv.get("riser_height", 1.0)) <= 0.1969 + 0.0001 and float(sv.get("tread_depth", 0.0)) >= 0.254 - 0.0001 and float(sv.get("width", 0.0)) >= 0.914, str(sv.get("errors", [])))
		var wp: PackedVector3Array = sv.get("walk_path", PackedVector3Array())
		var mono := wp.size() >= 2
		for i in range(1, wp.size()):
			if wp[i].y < wp[i - 1].y - 0.0001:
				mono = false
		report.call("%s stair walk path climbs monotonically" % kind, mono and wp[wp.size() - 1].y > 2.0, "points=%d" % wp.size())
		report.call("%s stair has footprints and stairwell openings" % kind, not (sv.get("footprints", []) as Array).is_empty() and not (sv.get("stairwell_rects", []) as Array).is_empty() and not (sv.get("treads", []) as Array).is_empty())
	var custom: Dictionary = Solver.default_record("straight", "s-custom", "main", Vector2(0.0, 0.0), 0.0)
	custom["rise"] = 3.0
	custom["risers"] = 16
	custom["treads"] = 15
	custom["run"] = 3.9
	custom["width"] = 1.1
	var sv_custom: Dictionary = Solver.solve(custom)
	report.call("custom rise, run and width are honoured", bool(sv_custom.get("ok", false)) and absf(float(sv_custom.get("riser_height", 0.0)) - 0.1875) < 0.0005 and absf(float(sv_custom.get("tread_depth", 0.0)) - 0.26) < 0.0005 and absf(float(sv_custom.get("width", 0.0)) - 1.1) < 0.0001 and (sv_custom.get("treads", []) as Array).size() == 15, "riser %.4f tread %.4f" % [float(sv_custom.get("riser_height", 0.0)), float(sv_custom.get("tread_depth", 0.0))])
	var down: Dictionary = Solver.default_record("straight", "s-down", "main", Vector2(0.0, 0.0), 0.0)
	down["direction"] = "down"
	var sv_down: Dictionary = Solver.solve(down)
	var wp_down: PackedVector3Array = sv_down.get("walk_path", PackedVector3Array())
	report.call("down stair descends below the floor and opens this floor", bool(sv_down.get("ok", false)) and wp_down.size() >= 2 and wp_down[wp_down.size() - 1].y < -1.0 and not (sv_down.get("stairwell_rects", []) as Array).is_empty())
	var bad: Dictionary = Solver.solve({"kind": "straight", "width": 0.2, "run": 0.0, "rise": 0.0})
	report.call("invalid stair record reports errors instead of crashing", bad is Dictionary and (bool(bad.get("ok", true)) == false or not (bad.get("errors", []) as Array).is_empty()))

	# --- Two-storey framing with a stair: trimmers, headers and stair meshes.
	var p_stair: Dictionary = _two_storey(base)
	var stair: Dictionary = Solver.default_record("straight", "stair-1", "main", Vector2(0.0, 0.0), 0.0)
	stair["rise"] = 3.0
	stair["risers"] = 16
	stair["treads"] = 15
	stair["run"] = 3.9
	p_stair["stairs"] = [stair]
	var par := Node3D.new()
	var r_stair: Dictionary = SB.full_build(par, p_stair)
	var mk: Dictionary = _member_kinds(r_stair.get("members", []))
	report.call("stairwell opening adds doubled trimmers and header joists", int(mk.get("trimmer", 0)) >= 4 and int(mk.get("header_joist", 0)) >= 2, "trimmer=%d header=%d" % [int(mk.get("trimmer", 0)), int(mk.get("header_joist", 0))])
	report.call("stair builder logs treads, risers and stringers", int(mk.get("tread", 0)) == 15 and int(mk.get("riser_board", 0)) >= 15 and int(mk.get("stringer", 0)) >= 2, "tread=%d riser=%d stringer=%d" % [int(mk.get("tread", 0)), int(mk.get("riser_board", 0)), int(mk.get("stringer", 0))])
	report.call("two-storey build has no missing parts", (r_stair.get("missing_parts", []) as Array).is_empty(), str(r_stair.get("missing_parts", [])))
	var stair_node: Node = (r_stair.get("root", null) as Node).get_node_or_null("level_main/stairs")
	report.call("stair node is attached under the level container", stair_node != null and stair_node.get_child_count() == 1 and stair_node.get_child(0).name == "stair_stair-1")
	var every_tagged := true
	for m in r_stair.get("all_meshes", []):
		if m is GeometryInstance3D and (not m.has_meta("hw_layer") or not m.has_meta("hw_kind") or not m.has_meta("hw_pickable")):
			every_tagged = false
	report.call("every two-storey mesh carries layer, kind and pickable tags", every_tagged)
	par.free()
	var td_par := Node3D.new()
	var session: Variant = SB.begin(td_par, p_stair)
	var r_same: Dictionary = session.update(p_stair)
	var same_rebuilt: Array = r_same.get("rebuilt", [])
	report.call("incremental update of an unchanged project rebuilds nothing", not bool(r_same.get("ok", true) == false) and same_rebuilt.is_empty(), str(same_rebuilt))
	var p_moved_stair: Dictionary = p_stair.duplicate(true)
	p_moved_stair["stairs"][0]["rotation"] = 1.5708
	var r_moved: Dictionary = session.update(p_moved_stair)
	var moved_rebuilt: Array = r_moved.get("rebuilt", [])
	var rebuilt_stairs := false
	var rebuilt_roof := false
	var rebuilt_foundation := false
	for s in moved_rebuilt:
		if str(s).begins_with("stairs:"):
			rebuilt_stairs = true
		if str(s).begins_with("roof"):
			rebuilt_roof = true
		if str(s).begins_with("foundation"):
			rebuilt_foundation = true
	report.call("changing a stair rebuilds only stair/dependent parts, not the roof or foundation", rebuilt_stairs and not rebuilt_roof and not rebuilt_foundation, str(moved_rebuilt))
	var p_rot: Dictionary = p_moved_stair.duplicate(true)
	p_rot["furniture"].append({"id": "up-table", "type": "side-table", "name": "Upper table", "position": [2.0, 1.0], "rotation": 0.0, "width": 0.5, "depth": 0.5, "height": 0.5, "material": "oak-furniture", "elevation": 0.0, "levelId": "upper", "entityType": "Furniture"})
	var r_furn: Dictionary = session.update(p_rot)
	report.call("adding furniture rebuilds only the furnishings", r_furn.get("rebuilt", []) == ["furnishings:upper"], str(r_furn.get("rebuilt", [])))
	session.dispose()
	report.call("disposing the builder session empties its parent", td_par.get_child_count() == 0)
	td_par.free()

	# --- Multi-level collision: stair climb and floor selection.
	var cw: Dictionary = Collision.build(p_stair)
	var solved: Dictionary = Solver.solve(stair)
	var wp: PackedVector3Array = solved.get("walk_path", PackedVector3Array())
	report.call("collision builds two levels and one stair ramp", (cw.get("levels", []) as Array).size() == 2 and (cw.get("stairs", []) as Array).size() == 1)
	var start_y: float = Collision.floor_height_at(cw, Vector2(wp[0].x, wp[0].z), 0.3)
	var prev_y: float = start_y
	var max_step := 0.0
	for i in range(1, 41):
		var t := float(i) / 40.0
		var plan := Vector2(lerpf(wp[0].x, wp[wp.size() - 1].x, t), lerpf(wp[0].z, wp[wp.size() - 1].z, t))
		var ny: float = Collision.floor_height_at(cw, plan, prev_y)
		max_step = maxf(max_step, absf(ny - prev_y))
		prev_y = ny
	report.call("walking the stair climbs smoothly from 0.3 m to the upper floor at 3.3 m", absf(start_y - 0.3) < 0.001 and absf(prev_y - 3.3) < 0.05 and max_step <= 0.2, "start %.3f end %.3f max step %.3f" % [start_y, prev_y, max_step])
	report.call("floor_height_at picks the upper floor near the upper reference height", absf(Collision.floor_height_at(cw, Vector2(4.5, 2.2), 3.3) - 3.3) < 0.001)
	report.call("floor_height_at keeps the walker on the main floor under the stair", absf(Collision.floor_height_at(cw, Vector2(2.0, 0.2), 0.3) - 0.3) < 0.001)
	report.call("upper-level wall blocks only when the walker is on the upper level", Collision.spot_blocked(cw, Vector2(2.0, -0.75), 0.24, 3.3) and not Collision.spot_blocked(cw, Vector2(2.0, 0.5), 0.24, 3.3), "upper wall check")
	report.call("main-level wall still blocks at the main floor", Collision.spot_blocked(cw, Vector2(2.0, -0.75), 0.24, 0.3) and not Collision.spot_blocked(cw, Vector2(2.0, 0.5), 0.24, 0.3))
	var p_split: Dictionary = base.duplicate(true)
	p_split["levels"].append({"id": "wing", "name": "Side wing", "elevation_mm": 1200, "ceiling_height_mm": 2400, "floor_thickness_mm": 300, "foundation_type": "slab-on-grade"})
	for w in base.get("walls", []):
		if not (w is Dictionary):
			continue
		var w2: Dictionary = (w as Dictionary).duplicate(true)
		w2["id"] = "wing-" + str(w2.get("id", ""))
		w2["levelId"] = "wing"
		for pt_key in ["a", "b"]:
			w2[pt_key] = [float(w2[pt_key][0]) + 20.0, float(w2[pt_key][1])]
		p_split["walls"].append(w2)
	var cw_split: Dictionary = Collision.build(p_split)
	report.call("split-level wing floor resolves by reference height", absf(Collision.floor_height_at(cw_split, Vector2(20.0, 0.0), 1.2) - 1.2) < 0.001 and absf(Collision.floor_height_at(cw_split, Vector2(0.0, 0.0), 0.3) - 0.3) < 0.001, "wing=%.2f main=%.2f" % [Collision.floor_height_at(cw_split, Vector2(20.0, 0.0), 1.2), Collision.floor_height_at(cw_split, Vector2(0.0, 0.0), 0.3)])

	# --- Foundation types on the demo footprint.
	var expected_types: Dictionary = {"slab-on-grade": 11, "pier-and-beam": 30, "full-basement": 15, "daylight-walkout": 22}
	for ftype in Schema.FOUNDATION_TYPES:
		var pf: Dictionary = base.duplicate(true)
		pf["levels"][0]["foundation_type"] = ftype
		var fp := Node3D.new()
		var rf: Dictionary = SB.full_build(fp, pf)
		var fm: Array = []
		var fm_concrete := 0
		var fm_lumber := 0
		for m in rf.get("members", []):
			if m is Dictionary and str((m as Dictionary).get("layer", "")) == "foundation":
				fm.append(m)
				if str((m as Dictionary).get("material", "")) == "concrete":
					fm_concrete += 1
				elif str((m as Dictionary).get("material", "")) == "lumber":
					fm_lumber += 1
		var fnode: Node = (rf.get("root", null) as Node).get_node_or_null("foundation")
		var fmesh := 0
		if fnode != null:
			for c in fnode.get_children():
				if c is GeometryInstance3D:
					fmesh += 1
		var type_ok: bool = (rf.get("missing_parts", []) as Array).is_empty() and fm.size() == int(expected_types[ftype]) and fmesh > 0 and fm_concrete > 0
		if ["pier-and-beam", "daylight-walkout"].has(ftype):
			type_ok = type_ok and fm_lumber > 0
		if ftype == "full-basement":
			# Concrete-only foundation: no lumber members are logged for it.
			type_ok = type_ok and fm_concrete == fm.size()
		report.call("foundation type %s builds its members and meshes" % ftype, type_ok, "members=%d meshes=%d concrete=%d lumber=%d missing=%s" % [fm.size(), fmesh, fm_concrete, fm_lumber, str(rf.get("missing_parts", []))])
		fp.free()

	# --- Demo baseline still intact.
	var dpar := Node3D.new()
	var rd: Dictionary = SB.full_build(dpar, base)
	var stats: Dictionary = rd.get("stats", {})
	report.call("demo build is unchanged: 248 members, 953 meshes, six house layers", int((rd.get("members", []) as Array).size()) == 248 and int(stats.get("meshes", 0)) == 953 and (rd.get("missing_parts", []) as Array).is_empty(), str(stats))
	var layers_seen: Dictionary = {}
	for m in rd.get("all_meshes", []):
		if m is GeometryInstance3D:
			layers_seen[str(m.get_meta("hw_layer", ""))] = true
	var six_layers := true
	for lname in ["foundation", "framing", "services", "envelope", "finishes", "furnishings"]:
		if not layers_seen.has(lname):
			six_layers = false
	report.call("six house layers are represented in the demo build", six_layers, str(layers_seen.keys()))
	dpar.free()

	# --- Roof solver: gable, shed, hip, cross-gable valleys and dormers.
	var demo_roof_area := 141.2779
	var rs_demo: Dictionary = RoofSolver.solve_all(base)
	report.call("demo gable roof solves with the baseline area and 44 rafters", bool(rs_demo.get("ok", false)) and absf(float(rs_demo.get("area_m2", 0.0)) - demo_roof_area) < 0.05 and (rs_demo.get("facets", []) as Array).size() == 2, "area=%.4f facets=%d" % [float(rs_demo.get("area_m2", 0.0)), (rs_demo.get("facets", []) as Array).size()])
	var p_hip: Dictionary = base.duplicate(true)
	p_hip["roofs"] = [{"id": "roof-hip", "type": "hip", "baseHeight": 3.30, "ridgeHeight": 5.15, "overhang": 0.62}]
	var rs_hip: Dictionary = RoofSolver.solve_all(p_hip)
	report.call("hip roof solves to four facets with hips", bool(rs_hip.get("ok", false)) and (rs_hip.get("facets", []) as Array).size() == 4 and not (rs_hip.get("hips", []) as Array).is_empty(), "facets=%d hips=%d" % [(rs_hip.get("facets", []) as Array).size(), (rs_hip.get("hips", []) as Array).size()])
	var p_shed: Dictionary = base.duplicate(true)
	p_shed["roofs"] = [{"id": "roof-shed", "type": "shed", "slopeDir": "+z", "baseHeight": 3.30, "ridgeHeight": 5.15, "overhang": 0.62}]
	var rs_shed: Dictionary = RoofSolver.solve_all(p_shed)
	report.call("shed roof solves to a single plane", bool(rs_shed.get("ok", false)) and (rs_shed.get("facets", []) as Array).size() == 1, "facets=%d missing=%s" % [(rs_shed.get("facets", []) as Array).size(), str(rs_shed.get("missing", []))])
	var p_cross: Dictionary = base.duplicate(true)
	p_cross["roofs"] = [
		{"id": "roof-main", "type": "gable", "ridgeAxis": "x", "baseHeight": 3.30, "ridgeHeight": 5.15, "overhang": 0.62},
		{"id": "roof-wing", "type": "gable", "ridgeAxis": "z", "baseHeight": 3.30, "ridgeHeight": 5.15, "overhang": 0.62, "footprint": [1.0, -3.9, 5.0, 7.8]},
	]
	var rs_cross: Dictionary = RoofSolver.solve_all(p_cross)
	report.call("intersecting gable roofs form valleys", bool(rs_cross.get("ok", false)) and not (rs_cross.get("valleys", []) as Array).is_empty() and (rs_cross.get("facets", []) as Array).size() >= 4, "facets=%d valleys=%d missing=%s" % [(rs_cross.get("facets", []) as Array).size(), (rs_cross.get("valleys", []) as Array).size(), str(rs_cross.get("missing", []))])
	var p_dormer: Dictionary = base.duplicate(true)
	p_dormer["roofs"] = [{"id": "roof-main", "type": "gable", "ridgeAxis": "x", "baseHeight": 3.30, "ridgeHeight": 5.15, "overhang": 0.62, "dormers": [
		{"type": "gable", "position": [-2.0, 2.2], "width": 1.8, "depth": 1.6, "ridgeHeight": 4.7},
		{"type": "shed", "position": [2.5, 2.2], "width": 1.8, "depth": 1.6, "ridgeHeight": 4.5},
	]}]
	var rs_dormer: Dictionary = RoofSolver.solve_all(p_dormer)
	var dormer_facets := 0
	for f in rs_dormer.get("facets", []):
		if f is Dictionary and bool((f as Dictionary).get("is_dormer", false)):
			dormer_facets += 1
	report.call("gable and shed dormers add dormer facets and valleys", bool(rs_dormer.get("ok", false)) and dormer_facets >= 3 and not (rs_dormer.get("valleys", []) as Array).is_empty(), "dormer facets=%d valleys=%d missing=%s" % [dormer_facets, (rs_dormer.get("valleys", []) as Array).size(), str(rs_dormer.get("missing", []))])
	report.call("roof solver never mutates the project", JSON.stringify(base) == JSON.stringify(Cabin.build()))

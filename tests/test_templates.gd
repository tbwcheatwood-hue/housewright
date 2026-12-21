extends RefCounted
## Template library QA: bundled catalog, all 13 house templates (load, geometry, furniture, builder,
## collision, walkthrough spawns, takeoff, IRC, clashes, catalog metadata), template loading via
## AppState and the presence of the gallery UI contract.

const IO = preload("res://src/core/project_io.gd")
const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Catalog = preload("res://src/core/project_catalog.gd")
const Assets = preload("res://src/core/assets.gd")
const Furniture = preload("res://src/art/furniture.gd")
const Builder = preload("res://src/scene/cabin_builder.gd")
const Mats = preload("res://src/scene/materials.gd")
const Env = preload("res://src/scene/environment.gd")
const Takeoff = preload("res://src/core/takeoff.gd")
const Irc = preload("res://src/core/irc_validator.gd")
const Clash = preload("res://src/core/clash_detector.gd")
const Collision = preload("res://src/walkthrough/collision.gd")

const EXPECTED_IDS: Array = [
	"woodland-cabin", "craftsman-bungalow", "modern-farmhouse", "backyard-adu-casita",
	"desert-courtyard-ranch", "split-level-garage", "barndominium-shop-house",
	"traditional-family-colonial", "narrow-urban-townhouse", "mid-century-pavilion",
	"alpine-aframe-retreat", "coastal-l-glass-house", "blank-custom-lot",
]
const FILTER_TOKENS: Array = ["Single-Story", "Multi-Level", "Modern", "Traditional", "Compact / ADU", "Shop & Garage", "Custom / Blank"]
const REQUIRED_CAMERA_IDS: Array = ["cam-plan", "cam-approach", "cam-kitchen", "cam-living", "cam-deck", "cam-cutaway", "cam-build"]


func _app() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AppState")


func _abs(res_path: String) -> String:
	return ProjectSettings.globalize_path(res_path)


func _raw_json(res_path: String) -> Dictionary:
	var f := FileAccess.open(_abs(res_path), FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}


func _camera_ids(project: Dictionary) -> Array:
	var out: Array = []
	for c in project.get("cameras", []):
		if c is Dictionary:
			out.append(str(c.get("id", "")))
	return out


func run(report: Callable) -> void:
	# ------------------------------------------------------------------ Catalog
	var entries: Array = Catalog.load_catalog()
	report.call("catalog has 13 template entries", entries.size() == 13, "found %d" % entries.size())
	var by_id: Dictionary = {}
	for e in entries:
		if e is Dictionary:
			by_id[str(e.get("id", ""))] = e
	var all_expected := true
	for id in EXPECTED_IDS:
		if not by_id.has(str(id)):
			all_expected = false
	report.call("catalog lists every expected template id", all_expected)
	var required_keys: Array = ["id", "name", "style", "tagline", "file", "thumbnail", "area_sqft", "bedrooms", "bathrooms", "stories", "footprint_label", "environment_preset", "material_theme", "featured_cameras", "tags"]
	var keys_ok := true
	var bad_keys := ""
	for id in by_id:
		var e: Dictionary = by_id[id]
		for k in required_keys:
			if not e.has(k) or e[k] == null:
				keys_ok = false
				bad_keys = "%s missing %s" % [str(id), str(k)]
		if str(e.get("name", "")) == "" or str(e.get("style", "")) == "" or str(e.get("tagline", "")) == "":
			keys_ok = false
		if not (e.get("tags", []) is Array) or (e.get("tags", []) as Array).is_empty():
			keys_ok = false
		if not (e.get("tags", []) as Array).any(func(t): return FILTER_TOKENS.has(str(t))):
			keys_ok = false
			bad_keys = "%s has no gallery filter tag" % str(id)
	report.call("every catalog entry has the required keys, text and a gallery filter tag", keys_ok, bad_keys)
	var unique_ok := by_id.size() == entries.size()
	report.call("catalog ids are unique", unique_ok)

	# ------------------------------------------------------------------ Per template
	for id_v in EXPECTED_IDS:
		var id := str(id_v)
		var entry: Dictionary = by_id.get(id, {})
		if entry.is_empty():
			report.call("%s: catalog entry exists" % id, false)
			continue
		var path := str(entry.get("file", ""))
		var file_ok := path == "res://projects/%s.housewright.json" % id and FileAccess.file_exists(_abs(path))
		report.call("%s: catalog file path exists" % id, file_ok, path)
		var thumb_path := str(entry.get("thumbnail", ""))
		report.call("%s: thumbnail exists in assets/thumbnails" % id, thumb_path == "res://assets/thumbnails/%s.png" % id and FileAccess.file_exists(_abs(thumb_path)), thumb_path)

		var raw := _raw_json(path)
		var expected_schema := 1 if id == "woodland-cabin" else Schema.SCHEMA_VERSION
		report.call("%s: stored schema version is as expected (%d)" % [id, expected_schema], int(raw.get("schemaVersion", 0)) == expected_schema)
		var loaded: Dictionary = IO.load_path(path)
		report.call("%s: loads through HWProjectIO" % id, bool(loaded.get("ok", false)), str(loaded.get("message", "")))
		if not bool(loaded.get("ok", false)):
			continue
		var project: Dictionary = loaded.get("project", {})
		var cams := _camera_ids(project)

		# Catalog cross-checks.
		var meta_ok := true
		var meta_why := ""
		var theme := str(project.get("materialTheme", ""))
		var env_preset := str(project.get("environmentPreset", ""))
		if not Mats.has_theme(theme) or str(entry.get("material_theme", "")) != theme:
			meta_ok = false
			meta_why = "theme %s / %s" % [theme, str(entry.get("material_theme", ""))]
		if not Env.has_preset(env_preset) or str(entry.get("environment_preset", "")) != env_preset:
			meta_ok = false
			meta_why = "env %s / %s" % [env_preset, str(entry.get("environment_preset", ""))]
		var featured: Array = entry.get("featured_cameras", [])
		if featured.is_empty():
			meta_ok = false
			meta_why = "no featured cameras"
		for fc in featured:
			if not cams.has(str(fc)):
				meta_ok = false
				meta_why = "missing camera %s" % str(fc)
		if cams.is_empty() or not cams.has(str(project.get("planCameraId", ""))) or not cams.has(str(project.get("defaultCameraId", ""))):
			meta_ok = false
			meta_why = "plan/default camera missing"
		var is_blank := id == "blank-custom-lot"
		if not is_blank:
			for req in REQUIRED_CAMERA_IDS:
				if not cams.has(req):
					meta_ok = false
					meta_why = "missing standard camera %s" % req
		report.call("%s: theme, environment preset and cameras match catalog" % id, meta_ok, meta_why)

		# Geometry and assets.
		var issues: Array = Geometry.validate_project(project)
		var geom_errors := 0
		for it in issues:
			if it is Dictionary and str(it.get("severity", "")) == "error":
				geom_errors += 1
		report.call("%s: geometry validation has zero errors" % id, geom_errors == 0, "%d errors" % geom_errors)
		var missing: Array = IO.find_missing_assets(project)
		report.call("%s: no missing materials or asset files" % id, missing.is_empty(), str(missing).substr(0, 120))
		var bad_types := 0
		var bad_mats := 0
		for f in project.get("furniture", []):
			if not (f is Dictionary):
				continue
			if not Furniture.has_type(str(f.get("type", ""))):
				bad_types += 1
			var fm := str(f.get("material", ""))
			if fm != "" and not Assets.has_material(fm):
				bad_mats += 1
		report.call("%s: every furniture type and material id is registered" % id, bad_types == 0 and bad_mats == 0, "%d types, %d materials" % [bad_types, bad_mats])

		# Area and rooms vs catalog.
		var area_ft2 := 0.0
		var room_total := 0
		for lv in project.get("levels", []):
			if lv is Dictionary:
				var comp: Dictionary = Geometry.compute_rooms(project, str(lv.get("id", "")))
				area_ft2 += float(comp.get("totalAreaFt2", 0.0))
				room_total += (comp.get("rooms", []) as Array).size()
		var cat_area := float(entry.get("area_sqft", 0.0))
		if is_blank:
			report.call("%s: blank lot has an empty plan and 0 sq ft" % id, (project.get("walls", []) as Array).is_empty() and (project.get("rooms", []) as Array).is_empty() and int(round(cat_area)) == 0)
			var lot_v: Variant = project.get("site", {}).get("lot", null)
			report.call("%s: blank lot carries site.lot setback metadata" % id, lot_v is Dictionary and float((lot_v as Dictionary).get("width_ft", 0.0)) > 0.0 and float((lot_v as Dictionary).get("depth_ft", 0.0)) > 0.0)
		else:
			var tol := maxf(20.0, area_ft2 * 0.04)
			report.call("%s: rooms computed and catalog area_sqft matches" % id, room_total > 0 and area_ft2 > 100.0 and absf(cat_area - area_ft2) <= tol, "computed %.0f vs catalog %.0f" % [area_ft2, cat_area])
			report.call("%s: bedrooms/bathrooms/stories metadata is plausible" % id, int(entry.get("bedrooms", 0)) >= 1 and float(entry.get("bathrooms", 0.0)) >= 1.0 and int(entry.get("stories", 0)) >= 1)

		# Builder.
		var tree := Engine.get_main_loop() as SceneTree
		var holder := Node3D.new()
		holder.name = "TemplateTestHolder"
		tree.root.add_child(holder)
		var built: Dictionary = Builder.build_house(holder, project)
		var parts: Array = built.get("missing_parts", [])
		var parts_real: Array = []
		for mp in parts:
			if is_blank and (str(mp).begins_with("Roof:") or str(mp).begins_with("Floor:")):
				continue
			parts_real.append(mp)
		var meshes: Array = built.get("all_meshes", [])
		var members: Array = built.get("members", [])
		holder.free()
		if is_blank:
			report.call("%s: builder runs without unexpected missing parts" % id, parts_real.is_empty(), str(parts_real).substr(0, 120))
		else:
			report.call("%s: builder builds the house with no missing parts" % id, parts_real.is_empty() and meshes.size() > 0 and members.size() > 0, "%d parts, %d meshes, %d members" % [parts_real.size(), meshes.size(), members.size()])

		# Collision and walkthrough spawns.
		var walk_ok := true
		var walk_why := ""
		var walk_cameras := 0
		var world: Dictionary = Collision.build(project)
		for c in project.get("cameras", []):
			if not (c is Dictionary) or str(c.get("mode", "orbit")) != "walk":
				continue
			walk_cameras += 1
			var pos: Array = c.get("position", [])
			if pos.size() < 3:
				walk_ok = false
				walk_why = "bad camera position"
				break
			var foot := float(pos[1]) - Schema.EYE_HEIGHT
			var p2 := Vector2(float(pos[0]), float(pos[2]))
			var fh: float = Collision.floor_height_at(world, p2, foot)
			if absf(fh - foot) > 0.25:
				walk_ok = false
				walk_why = "%s foot %.2f floor %.2f" % [str(c.get("id", "")), foot, fh]
				break
			if Collision.spot_blocked(world, p2, 0.24, foot):
				walk_ok = false
				walk_why = "%s spawn blocked" % str(c.get("id", ""))
				break
		if is_blank:
			report.call("%s: empty lot builds a collision world" % id, world.has("levels") and walk_cameras == 0)
		else:
			report.call("%s: walkthrough spawns sit on a floor and are unblocked" % id, walk_ok and walk_cameras >= 1, walk_why)

		if is_blank:
			report.call("%s: blank lot has no clashes or stairs" % id, (project.get("stairs", []) as Array).is_empty() and Clash.detect(project, {}).is_empty())
		else:
			var takeoff: Dictionary = Takeoff.compute(project, {})
			var cost := float((takeoff.get("totals", {}) as Dictionary).get("cost", 0.0))
			var sections: Array = takeoff.get("sections", [])
			var irc_sum: Dictionary = Irc.summary(Irc.validate(project))
			var clashes: Array = Clash.detect(project, {})
			report.call("%s: takeoff produces a priced material list" % id, cost > 1000.0 and sections.size() >= 4, "cost %.2f sections %d" % [cost, sections.size()])
			report.call("%s: IRC validator reports no errors and clash detection is clean" % id, int(irc_sum.get("errors", 0)) == 0 and clashes.is_empty(), "irc errors %d, clashes %d" % [int(irc_sum.get("errors", 0)), clashes.size()])

	# ------------------------------------------------------------------ AppState / gallery contract
	var app: Node = _app()
	report.call("AppState autoload is available", app != null)
	if app != null:
		var r1: Dictionary = app.call("open_template", "craftsman-bungalow")
		var p1: Dictionary = app.get("project")
		var fp1 := str(app.get("file_path"))
		report.call("open_template loads a bundled house", bool(r1.get("ok", false)) and str(p1.get("id", "")) == "craftsman-bungalow", str(r1.get("message", "")))
		report.call("bundled template opens as a dirty editable copy in user storage", bool(app.get("dirty")) and fp1.begins_with("user://projects/") and not fp1.begins_with("res://") and fp1.ends_with(".housewright.json"), fp1)
		var r2: Dictionary = app.call("open_template", "coastal-l-glass-house", {"preview_walkthrough": true})
		report.call("preview_walkthrough opens the walkthrough workspace", bool(r2.get("ok", false)) and str(app.get("workspace")) == "walkthrough" and bool(app.get("dirty")), str(r2.get("message", "")))
		var r3: Dictionary = app.call("open_template", "blank-custom-lot")
		report.call("blank lot template opens cleanly", bool(r3.get("ok", false)) and str((app.get("project") as Dictionary).get("id", "")) == "blank-custom-lot" and str(app.get("workspace")) == "plan")
		# Switching back to the demo restores the shared state the other test files expect.
		app.call("reset_to_demo", false)
		report.call("demo state is restored after template switching", str((app.get("project") as Dictionary).get("id", "")) == "woodland-cabin" and str(app.get("workspace")) == "plan")

	var gallery_script: Variant = load("res://src/ui/template_gallery.gd")
	var gallery_ok := gallery_script != null
	var method_names: Array = []
	if gallery_script != null:
		for m in gallery_script.get_script_method_list():
			method_names.append(str(m.get("name", "")))
	for need in ["open_gallery", "close_gallery", "refresh", "is_open", "_on_open_pressed"]:
		if not method_names.has(need):
			gallery_ok = false
	report.call("template gallery script loads with its public API", gallery_ok)
	var topbar_script: Variant = load("res://src/ui/topbar.gd")
	var has_library_signal := false
	if topbar_script != null:
		for s in topbar_script.get_script_signal_list():
			if str(s.get("name", "")) == "library_requested":
				has_library_signal = true
	report.call("top bar exposes the library_requested signal", has_library_signal)
	var main_text := FileAccess.get_file_as_string(_abs("res://src/ui/main.gd"))
	report.call("main wires the library shortcut and startup gallery", main_text.contains("KEY_O") and main_text.contains("open_gallery()") and main_text.contains("template_gallery"))
	var catalog_ok := true
	for e in entries:
		if not (e is Dictionary):
			catalog_ok = false
			continue
		var path := str(e.get("file", ""))
		if not FileAccess.file_exists(_abs(path)):
			catalog_ok = false
	report.call("every catalog entry points at an existing project file", catalog_ok)

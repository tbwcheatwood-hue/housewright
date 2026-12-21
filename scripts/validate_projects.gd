extends SceneTree
## Validation harness for bundled Housewright templates.
##
## Usage (headless):
##   /snap/bin/godot-4 --headless --path . -s res://scripts/validate_projects.gd
##   /snap/bin/godot-4 --headless --path . -s res://scripts/validate_projects.gd -- --only=craftsman-bungalow
##   /snap/bin/godot-4 --headless --path . -s res://scripts/validate_projects.gd -- --file=res://projects/x.housewright.json
##
## Checks per project: schema v2 on disk, load + geometry validation, no missing assets/materials,
## watertight exterior wall loops, opening fit/overlap, furniture types/rooms/wall-overlap/furniture
## overlap, camera ids and walkable spawns, roof/builder with no missing parts, takeoff, IRC errors,
## zero MEP clashes, theme/environment ids, and catalog consistency when the project is listed.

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

const WALK_RADIUS := 0.24
const WALL_OVERLAP_TOL := 0.03
const FURNITURE_OVERLAP_TOL := 0.08
const REQUIRED_CAMERA_IDS := ["cam-plan", "cam-approach", "cam-kitchen", "cam-living", "cam-deck", "cam-cutaway", "cam-build"]
const TUCK_SEATS := ["dining-chair", "deck-chair", "stool", "barstool", "dining-bench"]
const TUCK_TABLES := ["dining-table", "deck-table", "patio-dining", "kitchen-island", "kitchen-run", "workbench", "vanity", "double-vanity"]

var _errors: Array = []
var _warnings: Array = []
var _metrics: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var only_ids: Array = []
	var files: Array = []
	for raw in OS.get_cmdline_user_args():
		var a := str(raw)
		if a.begins_with("--only="):
			for part in a.trim_prefix("--only=").split(",", false):
				if part.strip_edges() != "":
					only_ids.append(part.strip_edges())
		elif a.begins_with("--file="):
			files.append(a.trim_prefix("--file="))
	var targets: Array = []
	if not files.is_empty():
		for f in files:
			targets.append({"id": "", "path": str(f)})
	elif not only_ids.is_empty():
		for id in only_ids:
			var e: Dictionary = Catalog.find(str(id))
			if e.is_empty():
				printerr("validate_projects: no catalog entry for '%s'" % str(id))
				quit(1)
				return
			targets.append({"id": str(id), "path": str(e.get("file", ""))})
	else:
		for e in Catalog.load_catalog():
			if e is Dictionary:
				targets.append({"id": str(e.get("id", "")), "path": str(e.get("file", ""))})
	if targets.is_empty():
		printerr("validate_projects: no targets (catalog is empty?)")
		quit(1)
		return
	var failed := 0
	for t in targets:
		if not _validate_target(str(t["id"]), str(t["path"])):
			failed += 1
	print("== validated %d project(s), %d failed ==" % [targets.size(), failed])
	quit(1 if failed > 0 else 0)


func _reset() -> void:
	_errors = []
	_warnings = []
	_metrics = {}


func _err(text: String) -> void:
	_errors.append(text)


func _warn(text: String) -> void:
	_warnings.append(text)


func _validate_target(template_id: String, path: String) -> bool:
	_reset()
	var entry: Dictionary = Catalog.find_by_file(path)
	var label := template_id if template_id != "" else path.get_file().replace(".housewright.json", "")
	if entry.is_empty():
		entry = Catalog.find(label)
	var is_blank := label == "blank-custom-lot"
	# --- File and raw schema version.
	var abs_path := IO.resolve_path(path)
	if not FileAccess.file_exists(abs_path):
		_err("file not found: %s" % path)
		return _finish(label, path)
	var raw_text := FileAccess.get_file_as_string(abs_path)
	var raw_json := JSON.new()
	if raw_json.parse(raw_text) != OK or not (raw_json.data is Dictionary):
		_err("file is not a valid JSON object")
		return _finish(label, path)
	var raw: Dictionary = raw_json.data
	if label == "woodland-cabin":
		if int(raw.get("schemaVersion", 0)) != Schema.SCHEMA_VERSION:
			_warn("legacy schema v1 file on disk; loading migrates it to v2 (kept for migration coverage)")
	else:
		if int(raw.get("schemaVersion", 0)) != Schema.SCHEMA_VERSION:
			_err("file must be stored as schemaVersion %d (found %s)" % [Schema.SCHEMA_VERSION, str(raw.get("schemaVersion", "none"))])
	if str(raw.get("materialTheme", "")) == "":
		if label == "woodland-cabin":
			_warn("no top-level materialTheme (catalog fills it on load)")
		else:
			_err("missing top-level materialTheme")
	if str(raw.get("environmentPreset", "")) == "":
		if label == "woodland-cabin":
			_warn("no top-level environmentPreset (catalog fills it on load)")
		else:
			_err("missing top-level environmentPreset")
	# --- Load through the app loader.
	var loaded: Dictionary = IO.load_path(path)
	if not bool(loaded.get("ok", false)):
		_err("load_path failed: %s" % str(loaded.get("message", "")))
		return _finish(label, path)
	if bool(loaded.get("migrated", false)):
		if label == "woodland-cabin":
			_warn("loads as schema v1 and migrates (kept for migration coverage)")
		else:
			_err("bundled template had to be migrated; store it as schema v2")
	var project: Dictionary = loaded.get("project", {})
	if project.is_empty():
		_err("loaded project is empty")
		return _finish(label, path)
	_metrics["name"] = str(project.get("name", ""))
	_metrics["levels"] = (project.get("levels", []) as Array).size()
	_metrics["walls"] = (project.get("walls", []) as Array).size()
	_metrics["openings"] = (project.get("openings", []) as Array).size()
	_metrics["rooms"] = (project.get("rooms", []) as Array).size()
	_metrics["furniture"] = (project.get("furniture", []) as Array).size()
	_metrics["cameras"] = (project.get("cameras", []) as Array).size()
	_metrics["decks"] = (project.get("decks", []) as Array).size()
	_metrics["roofs"] = (project.get("roofs", []) as Array).size()
	_metrics["stairs"] = (project.get("stairs", []) as Array).size()
	_metrics["mep"] = (project.get("mepNodes", []) as Array).size() + (project.get("mepRuns", []) as Array).size()
	# --- Metadata ids.
	var theme := str(project.get("materialTheme", "woodland_timber"))
	var env_preset := str(project.get("environmentPreset", "woodland"))
	if not Mats.has_theme(theme):
		_err("unknown materialTheme '%s' (allowed: %s)" % [theme, ", ".join(Mats.theme_ids())])
	if not Env.has_preset(env_preset):
		_err("unknown environmentPreset '%s' (allowed: %s)" % [env_preset, ", ".join(Env.preset_ids())])
	# --- Geometry validation.
	var issues: Array = Geometry.validate_project(project)
	var geom_errors := 0
	for it in issues:
		if it is Dictionary and str(it.get("severity", "")) == "error":
			geom_errors += 1
			if _errors.size() < 24:
				_err("geometry: %s" % str(it.get("message", "")))
	if geom_errors > 4:
		_err("geometry: %d errors total" % geom_errors)
	# --- Missing assets/materials.
	for m in IO.find_missing_assets(project):
		if m is Dictionary:
			_err("missing asset: %s" % str(m.get("label", m.get("id", ""))))
	# --- Unique ids across collections.
	for coll in ["walls", "openings", "rooms", "furniture", "decks", "roofs", "cameras", "stairs", "mepNodes", "mepRuns"]:
		var seen: Dictionary = {}
		for e in project.get(coll, []):
			if not (e is Dictionary):
				_err("%s: entry is not an object" % coll)
				continue
			var eid := str(e.get("id", ""))
			if eid == "":
				_err("%s: entry without id" % coll)
			elif seen.has(eid):
				_err("%s: duplicate id '%s'" % [coll, eid])
			seen[eid] = true
	# --- Levels.
	var levels: Array = project.get("levels", [])
	if levels.is_empty():
		_err("levels[] is empty")
	_metrics["levels"] = levels.size()
	var level_ids: Dictionary = {}
	for lv in levels:
		if lv is Dictionary:
			var lid := str(lv.get("id", ""))
			if lid != "":
				level_ids[lid] = lv
	# --- Watertight exterior loops per level.
	var ext_by_level: Dictionary = {}
	for w in project.get("walls", []):
		if w is Dictionary and str(w.get("kind", "exterior")) == "exterior":
			var wl := Schema.entity_level_id(project, "walls", w)
			if not ext_by_level.has(wl):
				ext_by_level[wl] = []
			(ext_by_level[wl] as Array).append(w)
	for lv in levels:
		if not (lv is Dictionary):
			continue
		var lid := str(lv.get("id", ""))
		var ext_walls: Array = ext_by_level.get(lid, [])
		if ext_walls.is_empty():
			if not is_blank:
				_err("level '%s' has no exterior walls" % lid)
			continue
		var degrees: Dictionary = {}
		for w in ext_walls:
			for key in ["a", "b"]:
				var p: Array = w.get(key, [])
				if p.size() < 2:
					continue
				var k := "%0.2f,%0.2f" % [snappedf(float(p[0]), 0.01), snappedf(float(p[1]), 0.01)]
				degrees[k] = int(degrees.get(k, 0)) + 1
		for k in degrees:
			if int(degrees[k]) != 2:
				_err("exterior walls on level '%s' are not a closed loop at point (%s): %d walls meet there" % [lid, str(k), int(degrees[k])])
				if _errors.size() > 24:
					break
	# --- Openings: fit and overlap per wall.
	var wall_by_id: Dictionary = {}
	for w in project.get("walls", []):
		if w is Dictionary:
			wall_by_id[str(w.get("id", ""))] = w
	var openings_by_wall: Dictionary = {}
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		var wid := str(o.get("wallId", ""))
		var w: Dictionary = wall_by_id.get(wid, {})
		if w.is_empty():
			_err("opening '%s' refers to missing wall '%s'" % [str(o.get("id", "")), wid])
			continue
		var wlen := Geometry.wall_len(w)
		var width := float(o.get("width", 0.0))
		var height := float(o.get("height", 0.0))
		var offset := float(o.get("offset", 0.0))
		var sill := float(o.get("sill", 0.0))
		if width <= 0.1 or height <= 0.1:
			_err("opening '%s' has no size" % str(o.get("id", "")))
		if offset - width * 0.5 < -0.005 or offset + width * 0.5 > wlen + 0.005:
			_err("opening '%s' at offset %.2f width %.2f leaves wall '%s' (length %.2f)" % [str(o.get("id", "")), offset, width, wid, wlen])
		if sill < -0.01:
			_err("opening '%s' has a negative sill" % str(o.get("id", "")))
		var wall_h := float(w.get("height", 3.0))
		if sill + height > wall_h + 0.08:
			_err("opening '%s' top %.2f is above wall '%s' height %.2f" % [str(o.get("id", "")), sill + height, wid, wall_h])
		if not openings_by_wall.has(wid):
			openings_by_wall[wid] = []
		(openings_by_wall[wid] as Array).append(o)
	for wid in openings_by_wall:
		var list: Array = openings_by_wall[wid]
		list.sort_custom(func(x, y): return float(x.get("offset", 0.0)) < float(y.get("offset", 0.0)))
		for i in range(list.size() - 1):
			var a: Dictionary = list[i]
			var b: Dictionary = list[i + 1]
			var a_end := float(a.get("offset", 0.0)) + float(a.get("width", 0.0)) * 0.5
			var b_start := float(b.get("offset", 0.0)) - float(b.get("width", 0.0)) * 0.5
			if b_start < a_end - 0.02:
				_err("openings '%s' and '%s' overlap on wall '%s'" % [str(a.get("id", "")), str(b.get("id", "")), wid])
	# --- Rooms per level.
	var rooms_by_level: Dictionary = {}
	var total_area_ft2 := 0.0
	for lid in level_ids:
		var comp: Dictionary = Geometry.compute_rooms(project, str(lid))
		if not bool(comp.get("ok", false)) and not is_blank:
			_err("room computation failed on level '%s'" % str(lid))
		var cells: Array = []
		for r in comp.get("rooms", []):
			if r is Dictionary:
				for c in r.get("cells", []):
					if c is Rect2:
						cells.append(c)
		rooms_by_level[lid] = cells
		total_area_ft2 += float(comp.get("totalAreaFt2", 0.0))
	_metrics["area_sqft"] = snappedf(total_area_ft2, 1.0)
	if not is_blank:
		if (project.get("rooms", []) as Array).is_empty():
			_err("rooms[] is empty")
		if total_area_ft2 < 100.0:
			_err("computed interior area is too small (%.1f sq ft)" % total_area_ft2)
	# --- Decks (polygon, material).
	var decks_by_level: Dictionary = {}
	for d in project.get("decks", []):
		if not (d is Dictionary):
			continue
		var dl := Schema.entity_level_id(project, "decks", d)
		var poly: Array = d.get("polygon", [])
		if poly.size() < 3:
			_err("deck '%s' has fewer than 3 polygon points" % str(d.get("id", "")))
		if not decks_by_level.has(dl):
			decks_by_level[dl] = []
		(decks_by_level[dl] as Array).append(d)
	# --- Furniture.
	var furn_by_level: Dictionary = {}
	var furn_checks: Array = []
	for f in project.get("furniture", []):
		if not (f is Dictionary):
			continue
		var fid := str(f.get("id", ""))
		var ftype := str(f.get("type", ""))
		if not Furniture.has_type(ftype):
			_err("furniture '%s' has unknown type '%s'" % [fid, ftype])
		var fmat := str(f.get("material", ""))
		if fmat != "" and not Assets.has_material(fmat):
			_err("furniture '%s' uses unknown material '%s'" % [fid, fmat])
		var fpos: Array = f.get("position", [])
		if fpos.size() < 2:
			_err("furniture '%s' has no position" % fid)
			continue
		var fw := float(f.get("width", 0.0))
		var fd := float(f.get("depth", 0.0))
		var fh := float(f.get("height", 0.0))
		if fw <= 0.02 or fd <= 0.02 or fh <= 0.0:
			_err("furniture '%s' has a non-positive size (%.2f x %.2f x %.2f)" % [fid, fw, fd, fh])
		var center := Vector2(float(fpos[0]), float(fpos[1]))
		var rot := float(f.get("rotation", 0.0))
		var elev := float(f.get("elevation", 0.0))
		var fl := Schema.entity_level_id(project, "furniture", f)
		var in_room := _point_in_cells(center, rooms_by_level.get(fl, []))
		var in_deck := false
		for d in decks_by_level.get(fl, []):
			if _point_in_poly(center, _deck_poly(d)):
				in_deck = true
				break
		if ftype != "garage-door" and not in_room and not in_deck:
			_err("furniture '%s' (%s) at [%.2f, %.2f] is outside every room and deck on level '%s'" % [fid, ftype, center.x, center.y, fl])
		var corners: Array = _corners(center.x, center.y, fw, fd, rot)
		# Wall overlap.
		if ftype != "garage-door" and elev < 1.5:
			for w in project.get("walls", []):
				if not (w is Dictionary):
					continue
				if Schema.entity_level_id(project, "walls", w) != fl:
					continue
				var wr: Rect2 = Geometry.wall_rect(w)
				var wcorners: Array = [wr.position, Vector2(wr.end.x, wr.position.y), wr.end, Vector2(wr.position.x, wr.end.y)]
				var depth := _sat_depth(corners, wcorners)
				if depth > WALL_OVERLAP_TOL:
					_err("furniture '%s' (%s) overlaps wall '%s' by %.2f m" % [fid, ftype, str(w.get("id", "")), depth])
					break
		# Furniture list per level for pairwise checks.
		var collides := bool(f.get("collision", true))
		if collides and elev < 0.5 and ftype != "rug" and ftype != "pendant":
			if not furn_by_level.has(fl):
				furn_by_level[fl] = []
			(furn_by_level[fl] as Array).append({"id": fid, "type": ftype, "corners": corners})
		furn_checks.append(fid)
	_metrics["furniture_checked"] = furn_checks.size()
	# Pairwise furniture overlap.
	for fl in furn_by_level:
		var items: Array = furn_by_level[fl]
		var flagged := 0
		for i in items.size():
			for j in range(i + 1, items.size()):
				var ia: Dictionary = items[i]
				var ib: Dictionary = items[j]
				if _tuck_pair(str(ia["type"]), str(ib["type"])):
					continue
				var depth2 := _sat_depth(ia["corners"], ib["corners"])
				if depth2 > FURNITURE_OVERLAP_TOL:
					_err("furniture '%s' (%s) and '%s' (%s) overlap by %.2f m on level '%s'" % [str(ia["id"]), str(ia["type"]), str(ib["id"]), str(ib["type"]), depth2, str(fl)])
					flagged += 1
					if flagged >= 4:
						break
			if flagged >= 4:
				break
	# --- Cameras.
	var camera_ids: Dictionary = {}
	for c in project.get("cameras", []):
		if c is Dictionary:
			camera_ids[str(c.get("id", ""))] = c
	if camera_ids.is_empty():
		_err("cameras[] is empty")
	var plan_cam := str(project.get("planCameraId", ""))
	var def_cam := str(project.get("defaultCameraId", ""))
	if not camera_ids.has(plan_cam):
		_err("planCameraId '%s' is not a camera in the project" % plan_cam)
	if not camera_ids.has(def_cam):
		_err("defaultCameraId '%s' is not a camera in the project" % def_cam)
	if not is_blank:
		for req in REQUIRED_CAMERA_IDS:
			if not camera_ids.has(req):
				_err("missing standard camera id '%s' (UI bookmarks and cutaway use these ids)" % req)
	var world: Dictionary = Collision.build(project)
	var walk_cameras := 0
	var walkthrough_tagged := 0
	for cid in camera_ids:
		var c: Dictionary = camera_ids[cid]
		var pos: Array = c.get("position", [])
		var target: Array = c.get("target", [])
		if pos.size() < 3 or target.size() < 3:
			_err("camera '%s' needs position[3] and target[3]" % str(cid))
			continue
		if float(c.get("fov", 0.0)) <= 1.0:
			_err("camera '%s' has no fov" % str(cid))
		var tags: Array = c.get("tags", [])
		if tags.has("walkthrough"):
			walkthrough_tagged += 1
		if str(c.get("mode", "orbit")) == "walk":
			walk_cameras += 1
			var cp := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
			var foot := cp.y - Schema.EYE_HEIGHT
			var p2 := Vector2(cp.x, cp.z)
			var fh: float = Collision.floor_height_at(world, p2, foot)
			if absf(fh - foot) > 0.25:
				_err("walk camera '%s' is not above a floor (foot y %.2f, floor %.2f at [%.2f, %.2f])" % [str(cid), foot, fh, p2.x, p2.y])
			elif Collision.spot_blocked(world, p2, WALK_RADIUS, foot):
				_err("walk camera '%s' spawn is blocked at [%.2f, %.2f]" % [str(cid), p2.x, p2.y])
	_metrics["walk_cameras"] = walk_cameras
	if not is_blank:
		if walk_cameras < 1:
			_err("no camera with mode 'walk' (needs at least one valid first-person spawn)")
		if walkthrough_tagged < 2:
			_err("fewer than 2 cameras tagged 'walkthrough'")
	# --- Builder.
	var holder := Node3D.new()
	holder.name = "ValidateHolder"
	root.add_child(holder)
	var built: Dictionary = Builder.build_house(holder, project)
	var missing_parts: Array = built.get("missing_parts", [])
	if not missing_parts.is_empty():
		var shown := 0
		for mp in missing_parts:
			if shown >= 4:
				break
			# An empty blank lot has no roof or room floors by design.
			if is_blank and (str(mp).begins_with("Roof:") or str(mp).begins_with("Floor:")):
				continue
			_err("builder missing part: %s" % str(mp))
			shown += 1
	var meshes: Array = built.get("all_meshes", [])
	var members: Array = built.get("members", [])
	_metrics["meshes"] = meshes.size()
	_metrics["members"] = members.size()
	if not is_blank and meshes.is_empty():
		_err("builder produced no meshes")
	holder.free()
	# --- Roofs.
	if not is_blank:
		if (project.get("roofs", []) as Array).is_empty():
			_err("roofs[] is empty (the builder should cover the footprint with a roof)")
		for r in project.get("roofs", []):
			if r is Dictionary:
				var rl := Schema.entity_level_id(project, "roofs", r)
				if not level_ids.has(rl):
					_err("roof '%s' refers to unknown level '%s'" % [str(r.get("id", "")), rl])
	# --- Takeoff, IRC, clashes.
	if not is_blank:
		var takeoff: Dictionary = Takeoff.compute(project, {})
		var totals: Dictionary = takeoff.get("totals", {})
		var sections: Array = takeoff.get("sections", [])
		_metrics["takeoff_cost"] = float(totals.get("cost", 0.0))
		_metrics["takeoff_sections"] = sections.size()
		if sections.size() < 4:
			_err("takeoff returned fewer than 4 sections")
		if float(totals.get("cost", 0.0)) <= 50.0:
			_err("takeoff total cost is implausibly low (%.2f)" % float(totals.get("cost", 0.0)))
		var diags: Array = Irc.validate(project)
		var irc_sum: Dictionary = Irc.summary(diags)
		_metrics["irc_warnings"] = int(irc_sum.get("warnings", 0))
		_metrics["irc_errors"] = int(irc_sum.get("errors", 0))
		if int(irc_sum.get("errors", 0)) > 0:
			var shown_irc := 0
			for d in diags:
				if d is Dictionary and str(d.get("severity", "")) == "error" and shown_irc < 4:
					_err("IRC error: %s" % str(d.get("message", d.get("title", ""))))
					shown_irc += 1
	var clashes: Array = Clash.detect(project, {})
	_metrics["clashes"] = clashes.size()
	if not clashes.is_empty():
		var shown_c := 0
		for c in clashes:
			if c is Dictionary and shown_c < 3:
				_err("clash: %s" % str(c.get("message", c.get("rule", ""))))
				shown_c += 1
	# --- Catalog entry consistency.
	if entry.is_empty():
		_warn("no catalog entry for this file yet")
	else:
		if str(entry.get("file", "")) != path:
			_err("catalog file '%s' does not match project path '%s'" % [str(entry.get("file", "")), path])
		if str(entry.get("material_theme", "")) != theme:
			_err("catalog material_theme '%s' != project '%s'" % [str(entry.get("material_theme", "")), theme])
		if str(entry.get("environment_preset", "")) != env_preset:
			_err("catalog environment_preset '%s' != project '%s'" % [str(entry.get("environment_preset", "")), env_preset])
		for fc in entry.get("featured_cameras", []):
			if not camera_ids.has(str(fc)):
				_err("catalog featured camera '%s' is not in the project" % str(fc))
		if str(entry.get("name", "")) == "" or str(entry.get("style", "")) == "" or str(entry.get("tagline", "")) == "":
			_err("catalog entry needs name, style and tagline")
		if not (entry.get("tags", []) is Array) or (entry.get("tags", []) as Array).is_empty():
			_err("catalog entry needs tags[]")
		if not (entry.get("thumbnail", "") as String).begins_with("res://") and not is_blank:
			_err("catalog thumbnail must be a res:// path")
		if not is_blank:
			var cat_area := float(entry.get("area_sqft", 0.0))
			var tol := maxf(20.0, total_area_ft2 * 0.04)
			if absf(cat_area - total_area_ft2) > tol:
				_err("catalog area_sqft %.0f differs from computed %.0f by more than tolerance" % [cat_area, total_area_ft2])
		if int(entry.get("stories", 0)) < 1:
			_err("catalog stories must be >= 1")
	return _finish(label, path)


func _finish(label: String, path: String) -> bool:
	var ok := _errors.is_empty()
	print("== %s: %s ==" % [label, "PASS" if ok else "FAIL"])
	for w in _warnings:
		print("  WARN  ", str(w))
	for e in _errors:
		print("  FAIL  ", str(e))
	if not ok:
		return false
	if not _metrics.is_empty():
		var parts: Array = []
		for k in ["area_sqft", "walls", "openings", "rooms", "furniture", "decks", "roofs", "levels", "stairs", "mep", "meshes", "members", "takeoff_cost", "irc_warnings", "clashes", "walk_cameras"]:
			if _metrics.has(k):
				parts.append("%s=%s" % [str(k), str(_metrics[k])])
		print("  METRICS %s  %s" % [label, "  ".join(parts)])
	return true


func _tuck_pair(a: String, b: String) -> bool:
	## Chairs, benches and stools may tuck under tables, islands and counters.
	if TUCK_SEATS.has(a) and TUCK_TABLES.has(b):
		return true
	if TUCK_SEATS.has(b) and TUCK_TABLES.has(a):
		return true
	return false


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

func _point_in_cells(p: Vector2, cells: Array) -> bool:
	for c in cells:
		if c is Rect2 and (c as Rect2).has_point(p):
			return true
	return false


func _deck_poly(d: Dictionary) -> Array:
	var out: Array = []
	for pv in d.get("polygon", []):
		if pv is Array and (pv as Array).size() >= 2:
			out.append(Vector2(float(pv[0]), float(pv[1])))
	return out


func _point_in_poly(p: Vector2, poly: Array) -> bool:
	var n := poly.size()
	if n < 3:
		return false
	var inside := false
	var j := n - 1
	for i in n:
		var pi: Vector2 = poly[i]
		var pj: Vector2 = poly[j]
		if ((pi.y > p.y) != (pj.y > p.y)) and (p.x < (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y) + pi.x):
			inside = not inside
		j = i
	return inside


func _corners(px: float, pz: float, w: float, d: float, rot: float) -> Array:
	var c := cos(rot)
	var s := sin(rot)
	var out: Array = []
	for l in [Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5), Vector2(w * 0.5, d * 0.5), Vector2(-w * 0.5, d * 0.5)]:
		out.append(Vector2(px + l.x * c + l.y * s, pz - l.x * s + l.y * c))
	return out


func _sat_depth(a: Array, b: Array) -> float:
	## Minimum penetration depth between two convex polygons (0 when they do not overlap).
	if a.size() < 3 or b.size() < 3:
		return 0.0
	var min_overlap := INF
	for poly_v in [a, b]:
		var poly: Array = poly_v
		var n: int = poly.size()
		for i in n:
			var p1: Vector2 = poly[i]
			var p2: Vector2 = poly[(i + 1) % n]
			var axis := Vector2(p2.y - p1.y, p1.x - p2.x)
			if axis.length_squared() < 1e-9:
				continue
			axis = axis.normalized()
			var amin := INF
			var amax := -INF
			for pt in a:
				var v: float = (pt as Vector2).dot(axis)
				amin = minf(amin, v)
				amax = maxf(amax, v)
			var bmin := INF
			var bmax := -INF
			for pt in b:
				var v: float = (pt as Vector2).dot(axis)
				bmin = minf(bmin, v)
				bmax = maxf(bmax, v)
			var overlap := minf(amax, bmax) - maxf(amin, bmin)
			if overlap <= 0.0:
				return 0.0
			min_overlap = minf(min_overlap, overlap)
	if min_overlap == INF:
		return 0.0
	return min_overlap

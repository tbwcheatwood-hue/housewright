extends RefCounted
class_name HWProjectCatalog
## Library of bundled house templates and user-saved custom templates.
##
## Bundled metadata lives in res://projects/catalog.json. Bundled project files are read-only
## templates: the store opens them as editable working copies saved under user://projects.
## Custom templates are plain project files in user://templates/.
##
## Catalog entry shape: {id, name, style, tagline, file, thumbnail, area_sqft, bedrooms,
## bathrooms, stories, footprint_label, environment_preset, material_theme, featured_cameras,
## tags, source}. `source` is "bundled" or "user" and is added on load.

const CATALOG_PATH := "res://projects/catalog.json"
const USER_TEMPLATES_DIR := "user://templates"
const USER_TEMPLATE_SUFFIX := ".housewright.json"
const DEFAULT_TEMPLATE_ID := "woodland-cabin"

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")

# ---------------------------------------------------------------------------
# Bundled catalog
# ---------------------------------------------------------------------------

static func catalog_path() -> String:
	return CATALOG_PATH

static func load_catalog() -> Array:
	## Parses and validates the bundled catalog. Returns an empty array if the file is missing
	## or malformed; never crashes.
	var entries: Array = []
	var text := ""
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f != null:
		text = f.get_as_text()
		f.close()
	if text.strip_edges() == "":
		return entries
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return entries
	var data: Dictionary = json.data
	var raw = data.get("templates", [])
	if not (raw is Array):
		return entries
	for item in raw:
		if not (item is Dictionary):
			continue
		var entry: Dictionary = _normalise_entry(item as Dictionary, false)
		if str(entry.get("id", "")) != "" and str(entry.get("file", "")) != "":
			entries.append(entry)
	return entries

static func entries() -> Array:
	return load_catalog()

static func find(id: String) -> Dictionary:
	## Finds a bundled catalog entry by template id. Returns {} when not found.
	var key := id.strip_edges()
	if key == "":
		return {}
	for e in load_catalog():
		if str(e.get("id", "")) == key:
			return e
	return {}

static func find_by_file(path: String) -> Dictionary:
	## Finds a catalog entry (bundled first, then user templates) by its project file path.
	var key := path.strip_edges()
	if key == "":
		return {}
	for e in load_catalog():
		if str(e.get("file", "")) == key:
			return e
	for e in list_user_templates():
		if str(e.get("file", "")) == key:
			return e
	return {}

static func default_id() -> String:
	## Id of the first bundled template, used for the built-in demo fallback.
	var list := load_catalog()
	if not list.is_empty():
		var first: Dictionary = list[0]
		var fid := str(first.get("id", ""))
		if fid != "":
			return fid
	return DEFAULT_TEMPLATE_ID

static func is_bundled_path(path: String) -> bool:
	## True when the path is a bundled template file that must never be written back to.
	var p := path.strip_edges()
	if p == "":
		return false
	if p.begins_with("res://projects/") and p.ends_with(USER_TEMPLATE_SUFFIX) and not p.ends_with("/" + CATALOG_PATH.get_file()):
		return true
	for e in load_catalog():
		if str(e.get("file", "")) == p:
			return true
	return false

# ---------------------------------------------------------------------------
# User templates (user://templates)
# ---------------------------------------------------------------------------

static func user_templates_dir() -> String:
	var abs_dir := ProjectSettings.globalize_path(USER_TEMPLATES_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	return USER_TEMPLATES_DIR

static func list_user_templates() -> Array:
	## Catalog-shaped entries for each readable project in user://templates. Broken files are
	## skipped. Sorted by name.
	var out: Array = []
	var dir := DirAccess.open(USER_TEMPLATES_DIR)
	if dir == null:
		user_templates_dir()
		dir = DirAccess.open(USER_TEMPLATES_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if not f.ends_with(USER_TEMPLATE_SUFFIX):
			continue
		var path := "%s/%s" % [USER_TEMPLATES_DIR, f]
		var data: Dictionary = _read_project_json(path)
		if data.is_empty():
			continue
		var entry: Dictionary = template_meta_from_project(data, path)
		entry["id"] = "user-" + f.trim_suffix(USER_TEMPLATE_SUFFIX)
		entry["source"] = "user"
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var an := str(a.get("name", "")).to_lower()
		var bn := str(b.get("name", "")).to_lower()
		if an == bn:
			return str(a.get("id", "")) < str(b.get("id", ""))
		return an < bn
	)
	return out

# ---------------------------------------------------------------------------
# Metadata helpers
# ---------------------------------------------------------------------------

static func template_meta_from_project(project: Dictionary, path: String) -> Dictionary:
	## Builds a catalog-shaped entry for an in-memory project (Save Current Project as Custom
	## Template, or listing files in user://templates). Never mutates the input.
	var p: Dictionary = Schema.normalise_v2(project.duplicate(true))
	var nm := str(p.get("templateName", "")).strip_edges()
	if nm == "":
		nm = str(p.get("name", "")).strip_edges()
	if nm == "":
		nm = "Custom Template"
	var cams: Array = []
	for cam in p.get("cameras", []):
		if cam is Dictionary:
			var cid := str((cam as Dictionary).get("id", ""))
			if cid != "" and not cams.has(cid):
				cams.append(cid)
	var levels: Array = p.get("levels", [])
	var stories := maxi(1, levels.size())
	var entry: Dictionary = {
		"id": "user-" + slug(nm),
		"name": nm,
		"style": str(p.get("style", "Custom")),
		"tagline": str(p.get("description", "")),
		"file": path,
		"thumbnail": "",
		"area_sqft": int(round(_area_ft2(p))),
		"bedrooms": _count_rooms_matching(p, ["bed", "bunk"]),
		"bathrooms": float(_count_rooms_matching(p, ["bath", "powder", "ensuite", "wc"])),
		"stories": stories,
		"footprint_label": str(p.get("footprintLabel", "")),
		"environment_preset": str(p.get("environmentPreset", "woodland")),
		"material_theme": str(p.get("materialTheme", "woodland_timber")),
		"featured_cameras": cams,
		"tags": ["Custom"],
		"source": "user",
	}
	return entry

static func slug(text: String) -> String:
	## Lower-case [a-z0-9-] slug used for user template ids and file names.
	var src := text.strip_edges().to_lower()
	var out := ""
	var last_dash := false
	for i in src.length():
		var ch := src.unicode_at(i)
		var ok := (ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57)
		if ok:
			out += src[i]
			last_dash = false
		elif not last_dash and out != "":
			out += "-"
			last_dash = true
	while out.ends_with("-"):
		out = out.substr(0, out.length() - 1)
	if out == "":
		out = "custom-template"
	return out

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

static func _normalise_entry(src: Dictionary, is_user: bool) -> Dictionary:
	var entry: Dictionary = src.duplicate(true)
	entry["id"] = str(entry.get("id", "")).strip_edges()
	entry["name"] = str(entry.get("name", entry["id"]))
	entry["style"] = str(entry.get("style", "Custom" if is_user else ""))
	entry["tagline"] = str(entry.get("tagline", ""))
	entry["file"] = str(entry.get("file", ""))
	entry["thumbnail"] = str(entry.get("thumbnail", ""))
	entry["area_sqft"] = int(round(float(entry.get("area_sqft", 0))))
	entry["bedrooms"] = int(entry.get("bedrooms", 0))
	entry["bathrooms"] = float(entry.get("bathrooms", 0))
	entry["stories"] = maxi(1, int(entry.get("stories", 1)))
	entry["footprint_label"] = str(entry.get("footprint_label", ""))
	entry["environment_preset"] = str(entry.get("environment_preset", "woodland"))
	entry["material_theme"] = str(entry.get("material_theme", "woodland_timber"))
	var cams = entry.get("featured_cameras", [])
	entry["featured_cameras"] = cams.duplicate() if cams is Array else []
	var tags = entry.get("tags", [])
	entry["tags"] = tags.duplicate() if tags is Array else []
	entry["source"] = "user" if is_user else "bundled"
	return entry

static func _read_project_json(path: String) -> Dictionary:
	## Reads a project JSON file without migrating or validating it. {} on any failure.
	var full := path
	if path.begins_with("user://") or path.begins_with("res://"):
		full = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(full):
		return {}
	var f := FileAccess.open(full, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	if text.strip_edges() == "":
		return {}
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	return json.data as Dictionary

static func _area_ft2(project: Dictionary) -> float:
	## Total labelled room area across all levels (in square feet). Decks are excluded.
	var total := 0.0
	var levels: Array = project.get("levels", [])
	if not levels.is_empty():
		for l in levels:
			if not (l is Dictionary):
				continue
			var lid := str((l as Dictionary).get("id", ""))
			if lid == "":
				continue
			var res: Dictionary = Geometry.compute_rooms(project, lid)
			if bool(res.get("ok", false)):
				total += float(res.get("totalAreaFt2", 0.0))
	else:
		var res_flat: Dictionary = Geometry.compute_rooms(project, "")
		if bool(res_flat.get("ok", false)):
			total = float(res_flat.get("totalAreaFt2", 0.0))
	return total

static func _count_rooms_matching(project: Dictionary, needles: Array) -> int:
	var count := 0
	for r in project.get("rooms", []):
		if not (r is Dictionary):
			continue
		var low := str((r as Dictionary).get("name", "")).to_lower()
		for n in needles:
			if low.contains(str(n)):
				count += 1
				break
	return count

extends RefCounted
class_name HWProjectIO
## Local project files: atomic save, backup before migration, graceful recovery.
## Files stay on this computer under user://projects unless the user picks another path.

const Schema = preload("res://src/core/schema.gd")
const Assets = preload("res://src/core/assets.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Catalog = preload("res://src/core/project_catalog.gd")

static func default_dir() -> String:
	var dir := ProjectSettings.globalize_path("user://projects")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir

static func default_save_path(project: Dictionary) -> String:
	default_dir()
	var id := str(project.get("id", "project")).to_lower().replace(" ", "-")
	if id == "":
		id = "project"
	return "user://projects/%s.housewright.json" % id

static func default_photo_dir() -> String:
	var dir := ProjectSettings.globalize_path("user://exports")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir

static func resolve_path(path: String) -> String:
	if path.begins_with("user://") or path.begins_with("res://"):
		return ProjectSettings.globalize_path(path)
	if path.is_absolute_path():
		return path
	return ProjectSettings.globalize_path("user://" + path)

static func atomic_write_json(path: String, data: Dictionary) -> bool:
	var full := resolve_path(path)
	var base := full.get_base_dir()
	var mk := DirAccess.make_dir_recursive_absolute(base)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		return false
	var tmp := full + ".tmp-%d" % Time.get_ticks_usec()
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.flush()
	f.close()
	if FileAccess.get_open_error() != OK:
		DirAccess.remove_absolute(tmp)
		return false
	var err := DirAccess.rename_absolute(tmp, full)
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true

static func backup_path(path: String) -> String:
	## Bundled templates under res:// are read-only for the app: no backup is ever written there.
	if path.begins_with("res://"):
		return ""
	var full := resolve_path(path)
	if full.begins_with(ProjectSettings.globalize_path("res://")):
		return ""
	if not FileAccess.file_exists(full):
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var backup := "%s.backup-%s.json" % [full.trim_suffix(".json"), stamp]
	var err := DirAccess.copy_absolute(full, backup)
	return backup if err == OK else ""

static func find_missing_assets(project: Dictionary) -> Array:
	var out: Array = []
	for m in Assets.missing_materials(project):
		out.append({"kind": "material", "id": str(m), "label": "Material “%s”" % str(m)})
	for f in Assets.missing_asset_files(project):
		out.append({"kind": "file", "id": str(f), "label": "Asset file “%s”" % str(f).get_file()})
	return out

static func schema_version_of(project: Dictionary) -> int:
	return int(project.get("schemaVersion", 0))

static func migrate(data) -> Dictionary:
	## Deterministic migration chain. Legacy files upgrade in memory one version at a time:
	##   v0/v1 -> v1 (missing collections, site, displayUnits, name, id)
	##   v1    -> v2 (levels[], levelId, entityType, stairs/mepNodes/mepRuns/underlays)
	## migrate() never touches the file on disk; load_path() backs the file up when migrated.
	if not (data is Dictionary):
		return {"ok": false, "message": "That file is not a Housewright project."}
	var p: Dictionary = data
	var version := int(p.get("schemaVersion", 0))
	if version > Schema.SCHEMA_VERSION:
		return {"ok": false, "message": "This project was made with a newer version of Housewright (schema %d)." % version}
	if version < 0:
		version = 0
	var out: Dictionary = p.duplicate(true)
	var migrated := false
	if version < 1:
		out = _migrate_to_v1(out)
		version = 1
		migrated = true
	if version < 2:
		out = _migrate_to_v2(out)
		version = 2
		migrated = true
	if int(out.get("schemaVersion", 0)) != Schema.SCHEMA_VERSION:
		out["schemaVersion"] = Schema.SCHEMA_VERSION
	return {"ok": true, "project": out, "migrated": migrated, "message": "", "fromVersion": int(p.get("schemaVersion", 0)), "toVersion": Schema.SCHEMA_VERSION}

static func _migrate_to_v1(p: Dictionary) -> Dictionary:
	for key in ["walls", "openings", "rooms", "furniture", "decks", "roofs", "cameras"]:
		if not p.has(key) or not (p[key] is Array):
			p[key] = []
	if not p.has("site") or not (p["site"] is Dictionary):
		p["site"] = {"radius": 46.0, "treeCount": 120, "seed": 23, "clearingRadius": 11.6}
	if not p.has("displayUnits"):
		p["displayUnits"] = "imperial"
	if not p.has("name"):
		p["name"] = "Imported project"
	if not p.has("id"):
		p["id"] = "imported-project"
	p["schemaVersion"] = 1
	return p

static func _migrate_to_v2(p: Dictionary) -> Dictionary:
	## Adds levels[], levelId on every levelled entity, IFC entityType and the new
	## stairs / mepNodes / mepRuns / underlays collections.
	var out: Dictionary = Schema.normalise_v2(p)
	out["schemaVersion"] = 2
	return out

static func load_path(path: String) -> Dictionary:
	var full := resolve_path(path)
	if not FileAccess.file_exists(full):
		return {"ok": false, "message": "Project file not found: %s" % path.get_file()}
	var f := FileAccess.open(full, FileAccess.READ)
	if f == null:
		return {"ok": false, "message": "Could not open %s." % path.get_file()}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "message": "That file is not valid JSON. The current project was left untouched."}
	var mig := migrate(json.data)
	if not bool(mig.get("ok", false)):
		return {"ok": false, "message": str(mig.get("message", "Could not read the project."))}
	var project: Dictionary = mig["project"]
	_apply_template_metadata(project, path)
	var issues: Array = Geometry.validate_project(project)
	var errs: Array = Geometry.errors_only(issues)
	if not errs.is_empty():
		return {"ok": false, "message": "The project has an invalid layout: %s" % Geometry.errors_text(errs, 1), "issues": issues}
	var backup := ""
	if bool(mig.get("migrated", false)):
		backup = backup_path(full)
	var missing := find_missing_assets(project)
	return {
		"ok": true, "project": project, "path": path, "message": "",
		"migrated": bool(mig.get("migrated", false)), "backup": backup, "missing": missing,
	}

static func user_template_path(template_name: String) -> String:
	## user:// path for a custom template named `template_name` (slugified, .housewright.json).
	return "user://templates/%s.housewright.json" % _template_slug(template_name)

static func save_user_template(project: Dictionary, template_name: String) -> Dictionary:
	## Saves a copy of the project as a custom template under user://templates. Never writes to
	## res:// and never changes the source project. Returns {ok, path, message}.
	var nm := template_name.strip_edges()
	if nm == "":
		return {"ok": false, "path": "", "message": "Give the custom template a name."}
	var doc: Dictionary = versioned_document(project).duplicate(true)
	doc["name"] = nm
	doc["templateName"] = nm
	doc["builtIn"] = false
	doc["id"] = "user-%s" % _template_slug(nm)
	if str(doc.get("style", "")).strip_edges() == "":
		doc["style"] = "Custom"
	var errs: Array = Geometry.errors_only(Geometry.validate_project(doc))
	if not errs.is_empty():
		return {"ok": false, "path": "", "message": "The project has an invalid layout: %s" % Geometry.errors_text(errs, 1)}
	var path := user_template_path(nm)
	if not atomic_write_json(path, doc):
		return {"ok": false, "path": "", "message": "Could not write %s. Check that the folder is writable." % path.get_file()}
	return {"ok": true, "path": path, "message": "Saved custom template “%s”" % nm}

static func _template_slug(text: String) -> String:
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

static func _apply_template_metadata(project: Dictionary, path: String) -> void:
	## Older bundled projects (and hand-written files) may omit the theme / site metadata that
	## the catalog records for them. Fill missing values from the catalog entry; never overwrite
	## values that the project file already carries.
	if str(project.get("materialTheme", "")) != "" and str(project.get("environmentPreset", "")) != "":
		return
	var entry: Dictionary = Catalog.find_by_file(path)
	if entry.is_empty() and path.begins_with("res://projects/"):
		entry = Catalog.find(path.get_file().trim_suffix(".housewright.json"))
	if entry.is_empty():
		return
	if str(project.get("materialTheme", "")) == "":
		project["materialTheme"] = str(entry.get("material_theme", "woodland_timber"))
	if str(project.get("environmentPreset", "")) == "":
		project["environmentPreset"] = str(entry.get("environment_preset", "woodland"))

static func versioned_document(project: Dictionary) -> Dictionary:
	## Returns the project as it should be written to disk: always at the current schema version.
	if int(project.get("schemaVersion", 0)) == Schema.SCHEMA_VERSION:
		return project
	var doc: Dictionary = Schema.normalise_v2(project.duplicate(true))
	doc["schemaVersion"] = Schema.SCHEMA_VERSION
	return doc

static func save_project(project: Dictionary, path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "No save path was given."}
	var target := resolve_path(path)
	if target.begins_with(ProjectSettings.globalize_path("res://")):
		return {"ok": false, "message": "That folder is read-only for the app. Save under Documents or the Housewright projects folder."}
	var errs: Array = Geometry.errors_only(Geometry.validate_project(project))
	if not errs.is_empty():
		return {"ok": false, "message": "The project has an invalid layout: %s" % Geometry.errors_text(errs, 1)}
	var doc: Dictionary = versioned_document(project)
	var ok := atomic_write_json(path, doc)
	if not ok:
		return {"ok": false, "message": "Could not write %s. Check that the folder is writable." % path.get_file()}
	return {"ok": true, "path": path, "message": "Saved %s" % path.get_file(), "schemaVersion": int(doc.get("schemaVersion", 0))}

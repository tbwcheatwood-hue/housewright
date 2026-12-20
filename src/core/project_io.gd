extends RefCounted
class_name HWProjectIO
## Local project files: atomic save, backup before migration, graceful recovery.
## Files stay on this computer under user://projects unless the user picks another path.

const Schema = preload("res://src/core/schema.gd")
const Assets = preload("res://src/core/assets.gd")
const Geometry = preload("res://src/core/geometry.gd")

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
	var full := resolve_path(path)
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

static func migrate(data) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "message": "That file is not a Housewright project."}
	var p: Dictionary = data
	var version := int(p.get("schemaVersion", 0))
	if version > Schema.SCHEMA_VERSION:
		return {"ok": false, "message": "This project was made with a newer version of Housewright (schema %d)." % version}
	var migrated := false
	var out: Dictionary = p.duplicate(true)
	if version < Schema.SCHEMA_VERSION:
		for key in ["walls", "openings", "rooms", "furniture", "decks", "roofs", "cameras"]:
			if not out.has(key) or not (out[key] is Array):
				out[key] = []
		if not out.has("site") or not (out["site"] is Dictionary):
			out["site"] = {"radius": 46.0, "treeCount": 120, "seed": 23, "clearingRadius": 11.6}
		if not out.has("displayUnits"):
			out["displayUnits"] = "imperial"
		if not out.has("name"):
			out["name"] = "Imported project"
		if not out.has("id"):
			out["id"] = "imported-project"
		out["schemaVersion"] = Schema.SCHEMA_VERSION
		migrated = true
	return {"ok": true, "project": out, "migrated": migrated, "message": ""}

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

static func save_project(project: Dictionary, path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "No save path was given."}
	var target := resolve_path(path)
	if target.begins_with(ProjectSettings.globalize_path("res://")):
		return {"ok": false, "message": "That folder is read-only for the app. Save under Documents or the Housewright projects folder."}
	var errs: Array = Geometry.errors_only(Geometry.validate_project(project))
	if not errs.is_empty():
		return {"ok": false, "message": "The project has an invalid layout: %s" % Geometry.errors_text(errs, 1)}
	var ok := atomic_write_json(path, project)
	if not ok:
		return {"ok": false, "message": "Could not write %s. Check that the folder is writable." % path.get_file()}
	return {"ok": true, "path": path, "message": "Saved %s" % path.get_file()}

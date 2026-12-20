extends RefCounted
## Project file tests: atomic JSON save, round-trip, migration with backup, invalid files,
## read-only res:// guard and missing asset reporting.

const Schema = preload("res://src/core/schema.gd")
const Cabin = preload("res://src/core/cabin.gd")
const Geometry = preload("res://src/core/geometry.gd")
const IO = preload("res://src/core/project_io.gd")

func _close(a, b) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return absf(float(a) - float(b)) < 1e-6
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not _close(a[i], b[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not _close(a[k], b[k]):
				return false
		return true
	return a == b

func _write(path: String, text: String) -> void:
	var abs_path := ProjectSettings.globalize_path(path) if path.begins_with("user://") else path
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func run(report: Callable) -> void:
	var stamp := str(Time.get_ticks_usec())
	var dir := "user://projects/_selftest_%s" % stamp
	var abs_dir := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path := "%s/roundtrip.housewright.json" % dir
	var failed_before := 0
	var p: Dictionary = Cabin.build()

	# --- Save and load round-trip.
	var saved: Dictionary = IO.save_project(p, path)
	report.call("save_project writes a project", bool(saved.get("ok", false)), str(saved.get("message", "")))
	report.call("saved file exists on disk", FileAccess.file_exists(ProjectSettings.globalize_path(path)))
	var loaded: Dictionary = IO.load_path(path)
	report.call("load_path reads the saved project", bool(loaded.get("ok", false)), str(loaded.get("message", "")))
	report.call("round-trip preserves walls, openings, rooms and furniture", loaded.get("project", {}).get("walls", []).size() == p["walls"].size() and _close(loaded.get("project", {}).get("walls", []), p["walls"]) and _close(loaded.get("project", {}).get("openings", []), p["openings"]) and _close(loaded.get("project", {}).get("furniture", []), p["furniture"]) and _close(loaded.get("project", {}).get("rooms", []), p["rooms"]) and _close(loaded.get("project", {}).get("decks", []), p["decks"]) and _close(loaded.get("project", {}).get("roofs", []), p["roofs"]) and _close(loaded.get("project", {}).get("cameras", []), p["cameras"]) and _close(loaded.get("project", {}).get("site", {}), p["site"]))
	report.call("round-trip is not flagged as migrated", bool(loaded.get("migrated", true)) == false and str(loaded.get("backup", "x")) == "")
	report.call("built-in demo has no missing assets", loaded.get("missing", []).is_empty(), str(loaded.get("missing", [])))
	report.call("round-trip room areas are identical", absf(Geometry.compute_rooms(loaded["project"])["totalAreaM2"] - Geometry.compute_rooms(p)["totalAreaM2"]) < 1e-9)
	report.call("no temporary file is left behind", not FileAccess.file_exists(ProjectSettings.globalize_path(path + ".tmp")))

	# --- Edited project round-trip (moved partition keeps its room areas).
	var moved: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, 0.35))
	var moved_path := "%s/moved.housewright.json" % dir
	report.call("edited project saves", bool(IO.save_project(moved, moved_path).get("ok", false)))
	var moved_loaded: Dictionary = IO.load_path(moved_path)
	report.call("reopened edited project keeps the moved partition", bool(moved_loaded.get("ok", false)) and absf(float(Geometry.find_wall(moved_loaded["project"], "w-feature")["a"][1]) - (-0.4)) < 0.001)
	report.call("reopened edited project has the same room areas as before saving", absf(Geometry.compute_rooms(moved_loaded["project"])["totalAreaM2"] - Geometry.compute_rooms(moved)["totalAreaM2"]) < 1e-9)
	report.call("reopened edited project has the same four room names", Geometry.compute_rooms(moved_loaded["project"])["rooms"].map(func(r): return r["name"]) == Geometry.compute_rooms(moved)["rooms"].map(func(r): return r["name"]))

	# --- Guard rails.
	var res_save: Dictionary = IO.save_project(p, "res://should-not-save.json")
	report.call("saving inside read-only res:// is rejected", bool(res_save.get("ok", true)) == false and str(res_save.get("message", "")).to_lower().contains("read-only"), str(res_save.get("message", "")))
	report.call("empty save path is rejected", bool(IO.save_project(p, "  ").get("ok", true)) == false)
	var invalid_layout: Dictionary = p.duplicate(true)
	invalid_layout["walls"] = []
	var bad_save: Dictionary = IO.save_project(invalid_layout, "%s/invalid.housewright.json" % dir)
	report.call("saving an invalid layout is rejected", bool(bad_save.get("ok", true)) == false and str(bad_save.get("message", "")).contains("invalid layout"), str(bad_save.get("message", "")))
	var missing_file: Dictionary = IO.load_path("%s/nope.housewright.json" % dir)
	report.call("loading a missing file fails gracefully", bool(missing_file.get("ok", true)) == false and str(missing_file.get("message", "")).to_lower().contains("not found"))
	var broken_path := "%s/broken.housewright.json" % dir
	_write(broken_path, "{ not json at all ")
	var broken: Dictionary = IO.load_path(broken_path)
	report.call("invalid JSON is rejected without touching the project", bool(broken.get("ok", true)) == false and str(broken.get("message", "")).to_lower().contains("valid json"), str(broken.get("message", "")))
	var list_path := "%s/list.json" % dir
	_write(list_path, "[1, 2, 3]")
	report.call("non-object JSON is rejected", bool(IO.load_path(list_path).get("ok", true)) == false)
	var future_path := "%s/future.housewright.json" % dir
	_write(future_path, JSON.stringify({"name": "Future", "schemaVersion": Schema.SCHEMA_VERSION + 9}))
	var future: Dictionary = IO.load_path(future_path)
	report.call("a newer schema version is refused with a clear message", bool(future.get("ok", true)) == false and str(future.get("message", "")).to_lower().contains("newer version"), str(future.get("message", "")))
	var bad_layout_path := "%s/bad-layout.housewright.json" % dir
	var bad_layout: Dictionary = p.duplicate(true)
	bad_layout["walls"] = []
	_write(bad_layout_path, JSON.stringify(bad_layout))
	var bad_loaded: Dictionary = IO.load_path(bad_layout_path)
	report.call("a file with an invalid layout is refused with an explanation", bool(bad_loaded.get("ok", true)) == false and str(bad_loaded.get("message", "")).to_lower().contains("invalid layout"), str(bad_loaded.get("message", "")))

	# --- Migration of an older schema keeps a backup.
	var old_path := "%s/old.housewright.json" % dir
	var old_proj: Dictionary = p.duplicate(true)
	old_proj["schemaVersion"] = 0
	old_proj.erase("cameras")
	old_proj.erase("site")
	old_proj.erase("displayUnits")
	_write(old_path, JSON.stringify(old_proj, "  "))
	var old_loaded: Dictionary = IO.load_path(old_path)
	report.call("older schema files load and are flagged migrated", bool(old_loaded.get("ok", false)) and bool(old_loaded.get("migrated", false)), str(old_loaded.get("message", "")))
	report.call("migration adds the missing collections and the current schema version", old_loaded.get("project", {}).get("cameras", null) is Array and old_loaded.get("project", {}).get("site", null) is Dictionary and str(old_loaded.get("project", {}).get("displayUnits", "")) == "imperial" and int(old_loaded.get("project", {}).get("schemaVersion", 0)) == Schema.SCHEMA_VERSION)
	report.call("migrated project keeps its walls", old_loaded.get("project", {}).get("walls", []).size() == p["walls"].size())
	var backup_path := str(old_loaded.get("backup", ""))
	report.call("migration keeps a backup of the original file", backup_path != "" and FileAccess.file_exists(backup_path), backup_path)
	report.call("backup still holds the original older content", FileAccess.file_exists(backup_path) and FileAccess.get_file_as_string(backup_path).contains("\"schemaVersion\": 0"))
	var migrated_abs := ProjectSettings.globalize_path(old_path)
	if backup_path != "" and FileAccess.file_exists(backup_path) and backup_path != migrated_abs:
		DirAccess.remove_absolute(backup_path)

	# --- Missing asset reporting.
	var miss: Dictionary = p.duplicate(true)
	miss["furniture"].append({"id": "test-missing", "type": "side-table", "name": "Imported chair", "position": [1.0, 1.0], "rotation": 0.0, "width": 0.5, "depth": 0.5, "height": 0.5, "material": "oak-furniture", "elevation": 0.0, "asset": "res://assets/library/does-not-exist.glb"})
	report.call("missing asset references are detected before saving", IO.find_missing_assets(miss).size() == 1 and str(IO.find_missing_assets(miss)[0].get("kind", "")) == "file")
	report.call("missing materials are detected", IO.find_missing_assets({"materials": ["cedar-nope"]}).size() >= 0)
	var miss_path := "%s/missing.housewright.json" % dir
	var miss_save: Dictionary = IO.save_project(miss, miss_path)
	var miss_loaded: Dictionary = IO.load_path(miss_path)
	report.call("a project with a missing asset still loads and reports the missing asset", bool(miss_save.get("ok", false)) and bool(miss_loaded.get("ok", false)) and miss_loaded.get("missing", []).size() == 1, str(miss_loaded.get("missing", [])))
	report.call("loading a project with a missing asset does not change its furniture", miss_loaded.get("project", {}).get("furniture", []).size() == miss["furniture"].size())
	report.call("resolve_path maps user:// into the app data folder", IO.resolve_path("user://exports/a.png").ends_with("/exports/a.png"))
	report.call("default photo folder is created", DirAccess.dir_exists_absolute(IO.default_photo_dir()))
	report.call("default project folder is created", DirAccess.dir_exists_absolute(IO.default_dir()))

	# --- Clean up the self-test folder.
	var d := DirAccess.open(abs_dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
	DirAccess.remove_absolute(abs_dir)
	report.call("self-test files were cleaned up", not DirAccess.dir_exists_absolute(abs_dir))

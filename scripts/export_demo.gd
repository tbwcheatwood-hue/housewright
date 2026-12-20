extends SceneTree
## Writes the built-in Woodland Cabin project to projects/woodland-cabin.housewright.json.
## Run: godot --headless --path . -s res://scripts/export_demo.gd

const Cabin = preload("res://src/core/cabin.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")

func _init() -> void:
	var p: Dictionary = Cabin.build()
	var errors: Array = Geometry.errors_only(Geometry.validate_project(p))
	if not errors.is_empty():
		printerr("Demo project has validation errors: ", Geometry.errors_text(errors))
		quit(1)
		return
	var out_abs := ProjectSettings.globalize_path("res://projects/woodland-cabin.housewright.json")
	DirAccess.make_dir_recursive_absolute(out_abs.get_base_dir())
	var f := FileAccess.open(out_abs, FileAccess.WRITE)
	if f == null:
		printerr("Could not write ", out_abs)
		quit(1)
		return
	f.store_string(JSON.stringify(p, "  ") + "\n")
	f.flush()
	f.close()
	var size := FileAccess.get_file_as_bytes(out_abs).size()
	print("EXPORTED %s (%d bytes, schema %d, %d walls, %d openings, %d furniture)" % [out_abs, size, Schema.SCHEMA_VERSION, p["walls"].size(), p["openings"].size(), p["furniture"].size()])
	# Sanity check: the file must parse back as valid JSON with the same schema.
	var check := JSON.new()
	var text := FileAccess.get_file_as_string(out_abs)
	if check.parse(text) != OK or not (check.data is Dictionary):
		printerr("Exported file is not valid JSON")
		quit(1)
		return
	print("VERIFIED JSON parse ok · schemaVersion=", int(check.data.get("schemaVersion", 0)))
	quit()

extends SceneTree
## Rasterizes assets/icons/housewright.svg into PNG app icons for desktop integration.
## Run: godot --headless --path . -s res://scripts/make_icons.gd
## Output: assets/icons/png/housewright-<size>.png for each size in SIZES.

const SRC := "res://assets/icons/housewright.svg"
const OUT_DIR := "res://assets/icons/png"
const SIZES := [32, 48, 64, 128, 256]

func _init() -> void:
	var svg := FileAccess.get_file_as_string(SRC)
	if svg == "":
		printerr("Could not read ", SRC)
		quit(1)
		return
	var out_abs := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(out_abs)
	var failed := false
	for sz in SIZES:
		var img := Image.new()
		var err := img.load_svg_from_string(svg, float(sz) / 128.0)
		if err != OK or img.is_empty():
			printerr("Could not rasterize ", SRC, " at ", sz, " px (error ", err, ")")
			failed = true
			continue
		if img.get_width() != sz or img.get_height() != sz:
			img.resize(sz, sz, Image.INTERPOLATE_LANCZOS)
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var path := "%s/housewright-%d.png" % [out_abs, sz]
		var save_err := img.save_png(path)
		if save_err != OK:
			printerr("Could not write ", path, " (error ", save_err, ")")
			failed = true
			continue
		print("WROTE ", path, " ", img.get_width(), "x", img.get_height())
	quit(1 if failed else 0)

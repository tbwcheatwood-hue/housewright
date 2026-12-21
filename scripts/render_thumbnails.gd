extends SceneTree
## Renders gallery thumbnails for every bundled house template with the real Forward+ renderer.
##
## Usage (needs a display, not headless):
##   DISPLAY=:0 /snap/bin/godot-4 --path . -s res://scripts/render_thumbnails.gd
##   DISPLAY=:0 /snap/bin/godot-4 --path . -s res://scripts/render_thumbnails.gd -- --only=craftsman-bungalow
##   DISPLAY=:0 /snap/bin/godot-4 --path . -s res://scripts/render_thumbnails.gd -- --out=/tmp/thumbs
##
## Each thumbnail is an 800x500 PNG rendered from a SubViewport with the project's material theme
## and site preset, framed from the template's hero (cam-approach) camera with a little margin.

const IO = preload("res://src/core/project_io.gd")
const Catalog = preload("res://src/core/project_catalog.gd")
const Schema = preload("res://src/core/schema.gd")
const Builder = preload("res://src/scene/cabin_builder.gd")
const EnvironmentArt = preload("res://src/scene/environment.gd")
const Mats = preload("res://src/scene/materials.gd")

const THUMB_W := 800
const THUMB_H := 500
const FRAMES_WAIT := 12

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var only: Array = []
	var out_dir := ProjectSettings.globalize_path("res://assets/thumbnails")
	for raw in OS.get_cmdline_user_args():
		var a := str(raw)
		if a.begins_with("--only="):
			for part in a.trim_prefix("--only=").split(",", false):
				if part.strip_edges() != "":
					only.append(part.strip_edges())
		elif a.begins_with("--out="):
			out_dir = str(a.trim_prefix("--out="))
	DirAccess.make_dir_recursive_absolute(out_dir)
	var entries: Array = Catalog.load_catalog()
	if not only.is_empty():
		var filtered: Array = []
		for e in entries:
			if only.has(str(e.get("id", ""))):
				filtered.append(e)
		entries = filtered
	if entries.is_empty():
		printerr("render_thumbnails: no templates selected")
		quit(1)
		return
	var failed := 0
	for e in entries:
		var id := str(e.get("id", ""))
		var ok := await _render_one(e, out_dir)
		if not ok:
			failed += 1
	print("== thumbnails: %d rendered, %d failed ==" % [entries.size() - failed, failed])
	quit(1 if failed > 0 else 0)


func _sky_color(preset: String) -> Color:
	match preset:
		"desert_mesa": return Color(0.74, 0.78, 0.80)
		"alpine_ridge": return Color(0.62, 0.74, 0.84)
		"coastal_meadow": return Color(0.68, 0.80, 0.88)
		"urban_lot": return Color(0.72, 0.76, 0.80)
		"suburban_lawn": return Color(0.66, 0.78, 0.86)
		_: return Color(0.56, 0.66, 0.70)


func _render_one(entry: Dictionary, out_dir: String) -> bool:
	var id := str(entry.get("id", ""))
	var path := str(entry.get("file", ""))
	var loaded: Dictionary = IO.load_path(path)
	if not bool(loaded.get("ok", false)):
		printerr("FAIL %s: %s" % [id, str(loaded.get("message", "load failed"))])
		return false
	var project: Dictionary = loaded.get("project", {})
	if project.is_empty():
		printerr("FAIL %s: empty project" % id)
		return false
	Mats.set_theme(str(project.get("materialTheme", "woodland_timber")))
	var preset := str(project.get("environmentPreset", "woodland"))

	var vp := SubViewport.new()
	vp.name = "ThumbViewport"
	vp.size = Vector2i(THUMB_W, THUMB_H)
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	# --- Environment (sky colour, ambient, tonemap)
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _sky_color(preset)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.84, 0.88)
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.02
	env.glow_enabled = false
	world_env.environment = env
	vp.add_child(world_env)

	# --- Sun
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-46.0, -38.0, 0.0)
	sun.directional_shadow_max_distance = 80.0
	vp.add_child(sun)

	# --- House and site
	var house_holder := Node3D.new()
	house_holder.name = "ThumbHouse"
	vp.add_child(house_holder)
	var built: Dictionary = Builder.build_house(house_holder, project)
	var missing: Array = built.get("missing_parts", [])
	if not missing.is_empty():
		printerr("WARN %s: builder missing parts: %s" % [id, str(missing).substr(0, 180)])
	var env_parent := Node3D.new()
	env_parent.name = "ThumbSite"
	vp.add_child(env_parent)
	EnvironmentArt.build_environment(env_parent, project)

	# --- Camera from the template's hero view (approach), pulled back slightly for margin.
	var cam_rec: Dictionary = _camera_record(project, "cam-approach")
	if cam_rec.is_empty():
		cam_rec = _camera_record(project, "cam-build")
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 320.0
	if not cam_rec.is_empty():
		var pos := Schema.v3(cam_rec.get("position", [-10.0, 4.0, 12.0]))
		var target := Schema.v3(cam_rec.get("target", [0.0, 1.0, 0.0]))
		var fov := float(cam_rec.get("fov", 40.0))
		var zoom := 1.12
		cam.position = target + (pos - target) * zoom
		cam.fov = clampf(fov, 30.0, 62.0)
		cam.look_at_from_position(cam.position, target, Vector3.UP)
	else:
		cam.look_at_from_position(Vector3(-12.0, 6.0, 14.0), Vector3(0.0, 1.2, 0.0), Vector3.UP)
		cam.fov = 42.0
	cam.current = true
	vp.add_child(cam)

	for i in FRAMES_WAIT:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	var ok := false
	if img != null and img.get_width() > 0:
		if img.get_format() != Image.FORMAT_RGB8:
			img.convert(Image.FORMAT_RGB8)
		var stat := _image_stat(img)
		var out_path := "%s/%s.png" % [out_dir, id]
		var err := img.save_png(out_path)
		if err == OK:
			ok = true
			print("PASS %s -> %s  (%dx%d, lum=%.2f, spread=%.2f)" % [id, out_path, img.get_width(), img.get_height(), float(stat["lum"]), float(stat["spread"])])
			if float(stat["spread"]) < 0.015 or float(stat["lum"]) < 0.03:
				printerr("FAIL %s: rendered image looks blank (lum=%.3f spread=%.3f)" % [id, float(stat["lum"]), float(stat["spread"])])
				ok = false
		else:
			printerr("FAIL %s: could not save %s (error %d)" % [id, out_path, err])
	else:
		printerr("FAIL %s: no image from viewport" % id)
	root.remove_child(vp)
	vp.free()
	await process_frame
	return ok


func _camera_record(project: Dictionary, cam_id: String) -> Dictionary:
	for c in project.get("cameras", []):
		if c is Dictionary and str(c.get("id", "")) == cam_id:
			return c
	return {}


func _image_stat(img: Image) -> Dictionary:
	## Average luminance and colour spread from a coarse grid of samples (blank-image guard).
	var lum_sum := 0.0
	var r_min := 1.0
	var r_max := 0.0
	var g_min := 1.0
	var g_max := 0.0
	var b_min := 1.0
	var b_max := 0.0
	var count := 0
	var step_x := maxi(1, img.get_width() / 24)
	var step_y := maxi(1, img.get_height() / 16)
	for y in range(0, img.get_height(), step_y):
		for x in range(0, img.get_width(), step_x):
			var c := img.get_pixel(x, y)
			lum_sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			r_min = minf(r_min, c.r)
			r_max = maxf(r_max, c.r)
			g_min = minf(g_min, c.g)
			g_max = maxf(g_max, c.g)
			b_min = minf(b_min, c.b)
			b_max = maxf(b_max, c.b)
			count += 1
	var spread := maxf(r_max - r_min, maxf(g_max - g_min, b_max - b_min))
	return {"lum": lum_sum / maxf(1.0, float(count)), "spread": spread}

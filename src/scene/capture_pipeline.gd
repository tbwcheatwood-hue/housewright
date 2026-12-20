extends RefCounted
class_name HWCapturePipeline
## Photo Mode capture pipeline for HWSceneView.
##
## The 3D SubViewport is rendered at the exact requested resolution with capture-quality optics,
## captured without any interface, verified (PNG header and frame size), saved and then restored.
## The pipeline owns the capture flags the view reads while applying its settings.
##
## Phase 4B adds 360° equirectangular panoramas: six 90° perspective faces (front, right, back,
## left, up, down in the panorama camera's local frame) are rendered into a 3x2 atlas, then a
## canvas_item shader projects the atlas to a 2:1 equirectangular image (azimuth longitude on
## X, elevation latitude on Y, the camera's forward direction at the centre).

var viewport: SubViewport = null
var container: SubViewportContainer = null
var busy: bool = false
var capture_override: bool = false
var capture_settings: Dictionary = {}
## Called when the render state must be re-applied (view settings and layer pass).
var on_state_change: Callable = Callable()
## Called with the result dictionary when a capture succeeded.
var on_exported: Callable = Callable()

func setup(vp: SubViewport, cont: SubViewportContainer) -> void:
	viewport = vp
	container = cont

func _refresh() -> void:
	if on_state_change.is_valid():
		on_state_change.call()

static func png_dimensions(abs_path: String) -> Dictionary:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false}
	var bytes := f.get_buffer(24)
	f.close()
	if bytes.size() < 24:
		return {"ok": false}
	if bytes[0] != 0x89 or bytes[1] != 0x50 or bytes[2] != 0x4E or bytes[3] != 0x47:
		return {"ok": false}
	var w: int = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19]
	var h: int = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23]
	return {"ok": true, "width": w, "height": h}

func capture_photo(width: int, height: int, photo: Dictionary) -> Dictionary:
	if busy:
		return {"ok": false, "error": "A capture is already running."}
	if viewport == null or container == null:
		return {"ok": false, "error": "The 3D viewport is not ready."}
	busy = true
	capture_override = true
	capture_settings = photo.duplicate(true)
	var old_size := viewport.size
	var old_stretch := container.stretch
	container.stretch = false
	viewport.size = Vector2i(width, height)
	_refresh()
	# Let the renderer settle at the target resolution with capture-quality settings.
	for i in 3:
		await viewport.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = viewport.get_texture().get_image()
	var result: Dictionary = {"ok": false, "width": 0, "height": 0, "path": "", "renderer": "", "error": ""}
	if img == null or img.is_empty():
		result["error"] = "The renderer returned an empty frame."
	else:
		if img.get_format() != Image.FORMAT_RGB8 and img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var img_w := img.get_width()
		var img_h := img.get_height()
		var out_path := str(photo.get("savePath", ""))
		if out_path == "":
			var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
			out_path = "user://exports/housewright-photo-%s.png" % stamp
		var abs_path := ProjectSettings.globalize_path(out_path) if out_path.begins_with("user://") or out_path.begins_with("res://") else out_path
		DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
		var save_err := img.save_png(abs_path)
		var png_info: Dictionary = png_dimensions(abs_path) if save_err == OK else {"ok": false}
		var dims_ok: bool = bool(png_info.get("ok", false)) and int(png_info.get("width", 0)) == width and int(png_info.get("height", 0)) == height and img_w == width and img_h == height
		result["width"] = img_w
		result["height"] = img_h
		result["png_width"] = int(png_info.get("width", 0))
		result["png_height"] = int(png_info.get("height", 0))
		result["abs_path"] = abs_path
		result["path"] = out_path
		result["renderer"] = "%s %s · %s" % [RenderingServer.get_current_rendering_driver_name().capitalize(), RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()]
		result["verified"] = dims_ok and save_err == OK
		result["ok"] = dims_ok and save_err == OK
		if not bool(result["ok"]):
			result["error"] = "PNG dimensions did not match the requested %d × %d." % [width, height]
	# Restore the live view.
	capture_override = false
	capture_settings = {}
	viewport.size = old_size
	container.stretch = old_stretch
	busy = false
	_refresh()
	if bool(result.get("ok", false)) and on_exported.is_valid():
		on_exported.call(result)
	return result

# ---------------------------------------------------------------------------
# 360° equirectangular panorama
# ---------------------------------------------------------------------------
## Face order matches the atlas cells (col = idx % 3, row = idx / 3):
## 0 front (-Z), 1 right (+X), 2 back (+Z), 3 left (-X), 4 up (+Y), 5 down (-Y)
## in the panorama camera's local frame (+X right, +Y up, -Z forward).
const PANO_FACE_FORWARD: Array[Vector3] = [
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1),
	Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0),
]
const PANO_FACE_UP: Array[Vector3] = [
	Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0),
	Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1),
]
const PANO_SHADER_CODE := """shader_type canvas_item;
uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform vec2 face_grid = vec2(3.0, 2.0);
void fragment() {
	float lon = (UV.x - 0.5) * 6.28318530718;
	float lat = (0.5 - UV.y) * 3.14159265359;
	float cl = cos(lat);
	vec3 d = vec3(cl * sin(lon), sin(lat), -cl * cos(lon));
	vec3 ad = abs(d);
	int idx = 0;
	float u = 0.0;
	float v = 0.0;
	float m = 1.0;
	if (ad.x >= ad.y && ad.x >= ad.z) {
		m = ad.x;
		if (d.x > 0.0) { idx = 1; u = d.z / m; v = d.y / m; }
		else { idx = 3; u = -d.z / m; v = d.y / m; }
	} else if (ad.y >= ad.x && ad.y >= ad.z) {
		m = ad.y;
		if (d.y > 0.0) { idx = 4; u = d.x / m; v = d.z / m; }
		else { idx = 5; u = d.x / m; v = -d.z / m; }
	} else {
		m = ad.z;
		if (d.z > 0.0) { idx = 2; u = -d.x / m; v = d.y / m; }
		else { idx = 0; u = d.x / m; v = d.y / m; }
	}
	vec2 fuv = clamp(vec2(0.5 + 0.5 * u, 0.5 - 0.5 * v), vec2(0.002), vec2(0.998));
	vec2 cell = vec2(0.0, 0.0);
	if (idx == 1) { cell = vec2(1.0, 0.0); }
	else if (idx == 2) { cell = vec2(2.0, 0.0); }
	else if (idx == 3) { cell = vec2(0.0, 1.0); }
	else if (idx == 4) { cell = vec2(1.0, 1.0); }
	else if (idx == 5) { cell = vec2(2.0, 1.0); }
	COLOR = texture(atlas, (cell + fuv) / face_grid);
}
"""

static func _pano_face_basis(forward: Vector3, up: Vector3) -> Basis:
	## Camera basis looking along `forward` with `up` up (camera looks along -Z).
	var z: Vector3 = -forward.normalized()
	var x: Vector3 = up.cross(z).normalized()
	var y: Vector3 = z.cross(x).normalized()
	return Basis(x, y, z)

static func _pano_fail(message: String, extra: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": message, "width": 0, "height": 0, "path": "", "abs_path": "", "verified": false, "mode": "equirectangular", "panorama": true}
	for k in extra:
		out[k] = extra[k]
	return out

func capture_panorama(host: Node, photo: Dictionary) -> Dictionary:
	## Renders six 90° faces from the current camera position and orientation, projects them to
	## an equirectangular PNG (default 4096 × 2048) and restores the live camera and viewport.
	if busy:
		return _pano_fail("A capture is already running.")
	if viewport == null or container == null or host == null:
		return _pano_fail("The 3D viewport is not ready.")
	var camera: Camera3D = host.get("camera") as Camera3D
	if camera == null:
		return _pano_fail("The 3D camera is not ready.")
	var t0: int = Time.get_ticks_msec()
	var out_w: int = clampi(int(photo.get("panoramaWidth", 4096)), 1024, 8192)
	out_w = out_w - (out_w % 4)
	var out_h: int = out_w / 2
	var face: int = out_w / 4
	busy = true
	capture_override = true
	capture_settings = photo.duplicate(true)
	var old_size: Vector2i = viewport.size
	var old_stretch: bool = container.stretch
	var cam_xform: Transform3D = camera.global_transform
	var old_fov: float = camera.fov
	var cam_attr: CameraAttributesPractical = host.get("cam_attr") as CameraAttributesPractical
	var old_dof: bool = cam_attr.dof_blur_far_enabled if cam_attr != null else false
	container.stretch = false
	viewport.size = Vector2i(face, face)
	_refresh()
	camera.fov = 90.0
	if cam_attr != null:
		cam_attr.dof_blur_far_enabled = false
	# --- Six faces into a 3x2 atlas.
	var atlas: Image = Image.create(face * 3, face * 2, false, Image.FORMAT_RGB8)
	var base_b: Basis = cam_xform.basis.orthonormalized()
	var pos: Vector3 = cam_xform.origin
	var face_err := ""
	for i in 6:
		var fb: Basis = base_b * _pano_face_basis(PANO_FACE_FORWARD[i], PANO_FACE_UP[i])
		camera.global_transform = Transform3D(fb, pos)
		camera.fov = 90.0
		for _wait in 2:
			await viewport.get_tree().process_frame
		await RenderingServer.frame_post_draw
		var fimg: Image = viewport.get_texture().get_image()
		if fimg == null or fimg.is_empty():
			face_err = "The renderer returned an empty face (%d)." % i
			break
		if fimg.get_format() != Image.FORMAT_RGB8:
			fimg.convert(Image.FORMAT_RGB8)
		atlas.blit_rect(fimg, Rect2i(0, 0, face, face), Vector2i((i % 3) * face, (i / 3) * face))
	atlas.generate_mipmaps()
	# --- Equirectangular projection pass on the GPU.
	var result: Dictionary = {"ok": false, "error": "", "width": 0, "height": 0, "path": "", "abs_path": "", "verified": false, "mode": "equirectangular", "panorama": true, "face_size": face, "renderer": "%s %s · %s" % [RenderingServer.get_current_rendering_driver_name().capitalize(), RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()]}
	if face_err != "":
		result["error"] = face_err
	else:
		var pano_vp := SubViewport.new()
		pano_vp.size = Vector2i(out_w, out_h)
		pano_vp.disable_3d = true
		pano_vp.transparent_bg = false
		pano_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		pano_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		host.add_child(pano_vp)
		var rect := ColorRect.new()
		rect.position = Vector2.ZERO
		rect.size = Vector2(out_w, out_h)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sh := Shader.new()
		sh.code = PANO_SHADER_CODE
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("atlas", ImageTexture.create_from_image(atlas))
		rect.material = mat
		pano_vp.add_child(rect)
		for _wait2 in 3:
			await host.get_tree().process_frame
		await RenderingServer.frame_post_draw
		var pimg: Image = pano_vp.get_texture().get_image()
		host.remove_child(pano_vp)
		pano_vp.free()
		if pimg == null or pimg.is_empty():
			result["error"] = "The projection pass returned an empty frame."
		else:
			if pimg.get_format() != Image.FORMAT_RGB8 and pimg.get_format() != Image.FORMAT_RGBA8:
				pimg.convert(Image.FORMAT_RGBA8)
			var out_path := str(photo.get("savePath", ""))
			if out_path == "":
				var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
				out_path = "user://exports/housewright-panorama-%s.png" % stamp
			var abs_path := ProjectSettings.globalize_path(out_path) if out_path.begins_with("user://") or out_path.begins_with("res://") else out_path
			DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
			var save_err := pimg.save_png(abs_path)
			var png_info: Dictionary = png_dimensions(abs_path) if save_err == OK else {"ok": false}
			var img_w: int = pimg.get_width()
			var img_h: int = pimg.get_height()
			var dims_ok: bool = bool(png_info.get("ok", false)) and int(png_info.get("width", 0)) == out_w and int(png_info.get("height", 0)) == out_h and img_w == out_w and img_h == out_h
			result["width"] = img_w
			result["height"] = img_h
			result["png_width"] = int(png_info.get("width", 0))
			result["png_height"] = int(png_info.get("height", 0))
			result["abs_path"] = abs_path
			result["path"] = out_path
			result["verified"] = dims_ok and save_err == OK
			result["ok"] = dims_ok and save_err == OK
			if not bool(result["ok"]):
				result["error"] = "PNG dimensions did not match the requested %d × %d." % [out_w, out_h]
	# --- Restore the live view.
	capture_override = false
	capture_settings = {}
	camera.global_transform = cam_xform
	camera.fov = old_fov
	if cam_attr != null:
		cam_attr.dof_blur_far_enabled = old_dof
	viewport.size = old_size
	container.stretch = old_stretch
	busy = false
	_refresh()
	result["ms"] = Time.get_ticks_msec() - t0
	if bool(result.get("ok", false)) and on_exported.is_valid():
		on_exported.call(result)
	return result

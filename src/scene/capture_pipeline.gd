extends RefCounted
class_name HWCapturePipeline
## Photo Mode capture pipeline for HWSceneView.
##
## The 3D SubViewport is rendered at the exact requested resolution with capture-quality optics,
## captured without any interface, verified (PNG header and frame size), saved and then restored.
## The pipeline owns the capture flags the view reads while applying its settings.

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

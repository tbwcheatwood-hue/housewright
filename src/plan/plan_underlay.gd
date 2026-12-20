extends RefCounted
class_name HWPlanUnderlay
## Reference image layer for the 2D plan.
##
## Underlays are stored in the project as schema v2 entities:
##   {id, name, levelId, path, position:[x,z], size:[width_m, height_m], rotation, opacity,
##    locked, calibrated?, scale?, origin?}
## `position` is the north-west (top-left) corner of the image on the plan in metres, `size` is
## the image width and height in metres, and `rotation` turns the image about that corner
## (radians, positive = counter-clockwise on screen). Phase 2C adds import and 2-point
## calibration on top of this layer: it may rewrite `position`, `size`, `rotation` and the
## `calibrated`/`scale`/`origin` fields; drawing and dragging stay here.
##
## Public API:
##   draw(canvas, ctx)                - draw the active level's underlays (called from _draw)
##   hit_test(project, world)         - id of the topmost underlay under a plan point, or ""
##   begin_drag(project, world)       - start dragging an unlocked underlay; true when grabbed
##   update_drag(world)               - move the dragged underlay (snapped to the plan grid)
##   end_drag()                       - commit the new position through AppState.dispatch_command
##   cancel_drag()                    - drop the drag without touching the project
##   is_dragging() / drag_id()        - drag state for the coordinator
##   on_project_reloaded()            - forget cached images (paths may now point elsewhere)
##   invalidate(path = "")            - drop one cached image, or all of them

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const UIKit = preload("res://src/ui/uikit.gd")

const GRID_STEP := 0.05
const MISSING_COLOR := Color(0.47, 0.48, 0.43, 0.9)
const IMPORT_DIR := "user://underlays"
const SUPPORTED_EXTENSIONS := ["png", "jpg", "jpeg", "webp"]
const DEFAULT_PLAN_WIDTH_M := 12.0

var _cache: Dictionary = {}  # path -> {"texture": Texture2D or null, "failed": bool}
var _font_medium: Font
var _font_bold: Font

var _drag_id := ""
var _drag_start_world := Vector2.ZERO
var _drag_orig_pos := Vector2.ZERO
var _drag_offset := Vector2.ZERO

# 2-point calibration state (Phase 2C): the underlay being calibrated and the plan points clicked
# so far. The coordinator (HWPlanView) owns input; this module owns the state and the maths.
var _calib_id := ""
var _calib_points: Array[Vector2] = []
var _calib_hover := Vector2.ZERO


func _ensure_fonts() -> void:
	if _font_medium == null:
		_font_medium = UIKit.font("medium")
		_font_bold = UIKit.font("bold")


# ---------------------------------------------------------------------------
# Images
# ---------------------------------------------------------------------------

func _absolute_path(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path


func _entry_for(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	var entry: Dictionary = {"texture": null, "failed": true}
	if path != "":
		var abs_path := _absolute_path(path)
		if FileAccess.file_exists(abs_path):
			var img: Image = Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				var tex: ImageTexture = ImageTexture.create_from_image(img)
				entry = {"texture": tex, "failed": false}
	_cache[path] = entry
	return entry


func texture_for(u: Dictionary) -> Texture2D:
	## Loaded texture for the underlay, or null when the file is missing or unreadable.
	var tex = _entry_for(str(u.get("path", ""))).get("texture", null)
	if tex is Texture2D:
		return tex as Texture2D
	return null


func has_image(u: Dictionary) -> bool:
	return texture_for(u) != null


func on_project_reloaded() -> void:
	## Forget every cached image. Call after loading another project or undo/redo.
	invalidate("")


func invalidate(path: String = "") -> void:
	if path == "":
		_cache.clear()
	else:
		_cache.erase(path)


# ---------------------------------------------------------------------------
# Geometry helpers (shared with the renderer and hit testing)
# ---------------------------------------------------------------------------

func _underlay_level(project: Dictionary, u: Dictionary) -> String:
	return Schema.entity_level_id(project, "underlays", u)


func underlays_for_level(project: Dictionary, level_id: String) -> Array:
	var out: Array = []
	for u in project.get("underlays", []):
		if not (u is Dictionary):
			continue
		if _underlay_level(project, u) == level_id:
			out.append(u)
	return out


func corner_points(u: Dictionary) -> PackedVector2Array:
	## Four world corners of the underlay, in order: top-left, top-right, bottom-right, bottom-left.
	var pos := Vector2(float(u.get("position", [0.0, 0.0])[0]), float(u.get("position", [0.0, 0.0])[1]))
	var sz: Array = u.get("size", [0.0, 0.0])
	var w := maxf(0.0, float(sz[0]))
	var h := maxf(0.0, float(sz[1]))
	var rot := float(u.get("rotation", 0.0))
	var out := PackedVector2Array()
	for c in [Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, h), Vector2(0.0, h)]:
		out.append(pos + c.rotated(rot))
	return out


func world_point(u: Dictionary, local: Vector2) -> Vector2:
	## Plan point for a point in the underlay's local image space (metres, origin top-left).
	var pos := Vector2(float(u.get("position", [0.0, 0.0])[0]), float(u.get("position", [0.0, 0.0])[1]))
	return pos + local.rotated(float(u.get("rotation", 0.0)))


func contains_world(u: Dictionary, world: Vector2) -> bool:
	var sz: Array = u.get("size", [0.0, 0.0])
	var w := float(sz[0])
	var h := float(sz[1])
	if w <= 0.0 or h <= 0.0:
		return false
	var pos := Vector2(float(u.get("position", [0.0, 0.0])[0]), float(u.get("position", [0.0, 0.0])[1]))
	var local := (world - pos).rotated(-float(u.get("rotation", 0.0)))
	return local.x >= 0.0 and local.y >= 0.0 and local.x <= w and local.y <= h


func _display_position(u: Dictionary) -> Vector2:
	## Position shown on screen: the live drag offset is applied while dragging.
	var pos := Vector2(float(u.get("position", [0.0, 0.0])[0]), float(u.get("position", [0.0, 0.0])[1]))
	if _drag_id != "" and str(u.get("id", "")) == _drag_id:
		return pos + _drag_offset
	return pos


func _display_corners(u: Dictionary) -> PackedVector2Array:
	var sz: Array = u.get("size", [0.0, 0.0])
	var w := maxf(0.0, float(sz[0]))
	var h := maxf(0.0, float(sz[1]))
	var pos := _display_position(u)
	var rot := float(u.get("rotation", 0.0))
	var out := PackedVector2Array()
	for c in [Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, h), Vector2(0.0, h)]:
		out.append(pos + c.rotated(rot))
	return out


# ---------------------------------------------------------------------------
# Hit testing and dragging
# ---------------------------------------------------------------------------

func hit_test(project: Dictionary, world: Vector2, level_id: String = "") -> String:
	## Topmost underlay under the plan point, or "" when none. Last in the list draws on top.
	var active_id := level_id if level_id != "" else str(Schema.active_level(project, AppState.ui).get("id", Schema.default_level_id()))
	var items: Array = underlays_for_level(project, active_id)
	for i in range(items.size() - 1, -1, -1):
		var u: Dictionary = items[i]
		if contains_world(u, world):
			return str(u.get("id", ""))
	return ""


func is_dragging() -> bool:
	return _drag_id != ""


func drag_id() -> String:
	return _drag_id


func drag_offset() -> Vector2:
	return _drag_offset


func begin_drag(project: Dictionary, world: Vector2) -> bool:
	## Grabs the topmost unlocked underlay under world. Locked underlays stay put.
	var active_id := str(Schema.active_level(project, AppState.ui).get("id", Schema.default_level_id()))
	var items: Array = underlays_for_level(project, active_id)
	for i in range(items.size() - 1, -1, -1):
		var u: Dictionary = items[i]
		if not contains_world(u, world):
			continue
		if bool(u.get("locked", false)):
			return false
		_drag_id = str(u.get("id", ""))
		_drag_start_world = world
		_drag_orig_pos = Vector2(float(u.get("position", [0.0, 0.0])[0]), float(u.get("position", [0.0, 0.0])[1]))
		_drag_offset = Vector2.ZERO
		return true
	return false


func update_drag(world: Vector2) -> void:
	if _drag_id == "":
		return
	var raw := world - _drag_start_world
	_drag_offset = Vector2(snappedf(raw.x, GRID_STEP), snappedf(raw.y, GRID_STEP))


func cancel_drag() -> void:
	_drag_id = ""
	_drag_offset = Vector2.ZERO


func end_drag() -> Dictionary:
	## Commits the dragged position. Returns the AppState.dispatch_command result (or {ok: true}
	## when nothing moved).
	if _drag_id == "":
		return {"ok": true, "error": "", "detail": {}}
	var id := _drag_id
	var offset := _drag_offset
	var target := _drag_orig_pos + offset
	_drag_id = ""
	_drag_offset = Vector2.ZERO
	if offset.length() < 0.0005:
		return {"ok": true, "error": "", "detail": {"unchanged": true}}
	var res: Dictionary = AppState.dispatch_command("upsert_underlay", {
		"id": id,
		"position": [snappedf(target.x, 0.0001), snappedf(target.y, 0.0001)],
	})
	return res


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func draw(canvas: CanvasItem, ctx: Dictionary) -> void:
	## Draws active-level underlays beneath the plan geometry. `ctx` carries project, zoom,
	## center, size, active_level_id and the canvas fonts are loaded here on first use.
	var project: Dictionary = ctx.get("project", {})
	if project.is_empty():
		return
	var active_id := str(ctx.get("active_level_id", Schema.default_level_id()))
	var items: Array = underlays_for_level(project, active_id)
	if items.is_empty():
		return
	_ensure_fonts()
	var zoom := float(ctx.get("zoom", 48.0))
	var center: Vector2 = ctx.get("center", Vector2.ZERO)
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	for u in items:
		if not (u is Dictionary):
			continue
		var corners := _display_corners(u)
		if corners.size() != 4:
			continue
		var sz: Array = u.get("size", [0.0, 0.0])
		var w_m := float(sz[0])
		var h_m := float(sz[1])
		if w_m <= 0.0 or h_m <= 0.0:
			continue
		var pts := PackedVector2Array()
		for c in corners:
			pts.append((c - center) * zoom + canvas_size * 0.5)
		var opacity := clampf(float(u.get("opacity", 0.6)), 0.0, 1.0)
		var tex := texture_for(u)
		if tex != null:
			var cols := PackedColorArray([Color(1, 1, 1, opacity), Color(1, 1, 1, opacity), Color(1, 1, 1, opacity), Color(1, 1, 1, opacity)])
			var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
			canvas.draw_polygon(pts, cols, uvs, tex)
		else:
			# Missing reference image: a dashed placeholder with its name, never a crash.
			var bounds := _bounds_of(pts)
			_draw_dashed_rect(canvas, bounds, MISSING_COLOR, 1.4, 6.0, 4.0)
			canvas.draw_rect(bounds, Color(0.47, 0.48, 0.43, 0.06), true)
			var label := "Reference image missing: %s" % str(u.get("name", u.get("path", "underlay")))
			canvas.draw_string(_font_medium, bounds.position + Vector2(8.0, 18.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, MISSING_COLOR)
		# Small state tag so locked and dragged references read clearly.
		var tag := ""
		if _drag_id != "" and str(u.get("id", "")) == _drag_id:
			tag = "Moving reference"
		elif bool(u.get("locked", false)):
			tag = "Reference · locked"
		if tag != "":
			var text_w: float = _font_bold.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var tag_rect := Rect2(pts[0].x + 6.0, pts[0].y + 6.0, text_w + 14.0, 18.0)
			_draw_pill(canvas, tag_rect, Color(Schema.C_PAPER, 0.9), Color(Schema.C_INK, 0.18), 1, 6)
			canvas.draw_string(_font_bold, Vector2(tag_rect.position.x + 7.0, tag_rect.position.y + 13.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Schema.C_INK_SOFT)


func _bounds_of(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	return r


func _draw_dashed_rect(canvas: CanvasItem, rect: Rect2, color: Color, width: float = 1.6, dash: float = 6.0, gap: float = 4.0) -> void:
	var a := rect.position
	var b := Vector2(rect.end.x, rect.position.y)
	var c := rect.end
	var d := Vector2(rect.position.x, rect.end.y)
	canvas.draw_dashed_line(a, b, color, width, dash, true, true)
	canvas.draw_dashed_line(b, c, color, width, dash, true, true)
	canvas.draw_dashed_line(c, d, color, width, dash, true, true)
	canvas.draw_dashed_line(d, a, color, width, dash, true, true)


func _draw_pill(canvas: CanvasItem, rect: Rect2, bg: Color, border: Color, bw: int = 0, radius: int = 8) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = bw
	sb.border_width_top = bw
	sb.border_width_right = bw
	sb.border_width_bottom = bw
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.anti_aliasing = true
	canvas.draw_style_box(sb, rect)


# ---------------------------------------------------------------------------
# Import and 2-point calibration (Phase 2C)
# ---------------------------------------------------------------------------

static func _slug(text: String) -> String:
	var out := ""
	for i in text.length():
		var ch := text.substr(i, 1).to_lower()
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " " or ch == ".":
			out += "-"
	while out.contains("--"):
		out = out.replace("--", "-")
	return out.strip_edges().trim_prefix("-").trim_suffix("-")


static func _abs_path(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path


static func import_image_file(src_path: String, dest_name: String = "") -> Dictionary:
	## Copies a PNG / JPG / WebP reference image into user://underlays/ and reads its pixel size.
	## Returns {ok, error, path ("user://underlays/<file>"), name, width, height, bytes}.
	var out: Dictionary = {"ok": false, "error": "", "path": "", "name": "", "width": 0, "height": 0, "bytes": 0}
	var src_abs := _abs_path(src_path.strip_edges())
	if src_abs == "" or not FileAccess.file_exists(src_abs):
		out["error"] = "Image file not found: %s" % src_path.get_file()
		return out
	var ext := src_abs.get_extension().to_lower()
	if not SUPPORTED_EXTENSIONS.has(ext):
		out["error"] = "Only PNG, JPG and WebP images can be used as a reference (got .%s)." % ext
		return out
	var img: Image = Image.load_from_file(src_abs)
	if img == null or img.is_empty():
		out["error"] = "The image could not be read: %s" % src_abs.get_file()
		return out
	var stem := _slug(dest_name if dest_name.strip_edges() != "" else src_abs.get_file().get_basename())
	if stem == "":
		stem = "reference"
	var dir_abs := ProjectSettings.globalize_path(IMPORT_DIR)
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var dest_abs := dir_abs.path_join("%s.%s" % [stem, ext])
	var n := 2
	while FileAccess.file_exists(dest_abs):
		dest_abs = dir_abs.path_join("%s-%d.%s" % [stem, n, ext])
		n += 1
	var cerr: int = DirAccess.copy_absolute(src_abs, dest_abs)
	if cerr != OK:
		out["error"] = "Could not copy the image into the Housewright reference folder (error %d)." % cerr
		return out
	var file_name := dest_abs.get_file()
	out["ok"] = true
	out["path"] = "%s/%s" % [IMPORT_DIR, file_name]
	out["name"] = file_name.get_basename().capitalize()
	out["width"] = img.get_width()
	out["height"] = img.get_height()
	out["bytes"] = FileAccess.get_file_as_bytes(dest_abs).size()
	return out


static func initial_placement(width_px: int, height_px: int, project: Dictionary) -> Dictionary:
	## Places a newly imported image centred on the building footprint, about 12 m wide on the plan.
	var aspect: float = float(maxi(1, height_px)) / float(maxi(1, width_px))
	var w_m := DEFAULT_PLAN_WIDTH_M
	var h_m := w_m * aspect
	if h_m > 24.0:
		h_m = 24.0
		w_m = h_m / aspect
	var center: Vector2 = Geometry.exterior_bounds(project).get_center()
	return {
		"position": [snappedf(center.x - w_m * 0.5, 0.01), snappedf(center.y - h_m * 0.5, 0.01)],
		"size": [snappedf(w_m, 0.01), snappedf(h_m, 0.01)],
	}


static func find_underlay(project: Dictionary, id: String) -> Dictionary:
	for u in project.get("underlays", []):
		if u is Dictionary and str((u as Dictionary).get("id", "")) == id:
			return u
	return {}


static func calibration_args(project: Dictionary, id: String, world1: Vector2, world2: Vector2, real_distance_m: float) -> Dictionary:
	## Computes the upsert_underlay arguments for a 2-point calibration.
	## The clicked plan points stay fixed on the same image pixels: the image is scaled by
	## k = real_distance_m / plan_distance about world1, so `size` grows by k, `position` moves to
	## keep world1 over the same image pixel, `scale` accumulates the factor and `origin` records
	## the image-space (metres from the top-left corner, unrotated) location of the first point.
	## Returns {ok, error, args, scale_applied}.
	var out: Dictionary = {"ok": false, "error": "", "args": {}, "scale_applied": 1.0}
	var u: Dictionary = find_underlay(project, id)
	if u.is_empty():
		out["error"] = "Reference image “%s” was not found." % id
		return out
	var plan_d := world1.distance_to(world2)
	if plan_d < 0.002:
		out["error"] = "Pick two points that are further apart on the plan."
		return out
	if real_distance_m <= 0.0:
		out["error"] = "Enter a real distance greater than zero."
		return out
	var k: float = real_distance_m / plan_d
	if k < 0.001 or k > 1000.0:
		out["error"] = "That distance would scale the reference by an unrealistic factor (x%.4f)." % k
		return out
	var pos_raw: Array = u.get("position", [0.0, 0.0])
	var pos := Vector2(float(pos_raw[0]), float(pos_raw[1]))
	var sz: Array = u.get("size", [1.0, 1.0])
	var w_m: float = maxf(0.01, float(sz[0]))
	var h_m: float = maxf(0.01, float(sz[1]))
	var rot := float(u.get("rotation", 0.0))
	var local1: Vector2 = (world1 - pos).rotated(-rot)
	var new_pos: Vector2 = world1 - (local1 * k).rotated(rot)
	var old_scale := float(u.get("scale", 1.0))
	if old_scale <= 0.0:
		old_scale = 1.0
	out["ok"] = true
	out["scale_applied"] = snappedf(k, 0.0001)
	out["args"] = {
		"id": id,
		"position": [snappedf(new_pos.x, 0.0001), snappedf(new_pos.y, 0.0001)],
		"size": [snappedf(w_m * k, 0.0001), snappedf(h_m * k, 0.0001)],
		"calibrated": true,
		"scale": snappedf(old_scale * k, 0.0001),
		"origin": [snappedf(local1.x, 0.0001), snappedf(local1.y, 0.0001)],
	}
	return out


func _active_level_underlay(project: Dictionary, id: String) -> Dictionary:
	var active_id := str(Schema.active_level(project, AppState.ui).get("id", Schema.default_level_id()))
	var items: Array = underlays_for_level(project, active_id)
	for u in items:
		if str((u as Dictionary).get("id", "")) == id:
			return u
	return {}


func begin_calibration(project: Dictionary, id: String) -> bool:
	## Starts 2-point calibration for an underlay on the active level. False when it is not there.
	if _active_level_underlay(project, id).is_empty():
		return false
	_calib_id = id
	_calib_points.clear()
	_calib_hover = Vector2.ZERO
	return true


func is_calibrating() -> bool:
	return _calib_id != ""


func calibration_id() -> String:
	return _calib_id


func calibration_points() -> Array[Vector2]:
	return _calib_points.duplicate()


func update_calibration_hover(world: Vector2) -> void:
	if _calib_id != "":
		_calib_hover = world


func calibration_click(world: Vector2) -> Dictionary:
	## Registers one calibration click. After the second point the calibration ends and the
	## result {done: true, id, p1, p2} is returned; otherwise {done: false, count}.
	if _calib_id == "":
		return {"done": false, "count": 0}
	_calib_points.append(world)
	_calib_hover = world
	if _calib_points.size() >= 2:
		var id := _calib_id
		var p1: Vector2 = _calib_points[0]
		var p2: Vector2 = _calib_points[1]
		_calib_id = ""
		_calib_points.clear()
		_calib_hover = Vector2.ZERO
		return {"done": true, "id": id, "p1": p1, "p2": p2}
	return {"done": false, "count": _calib_points.size()}


func cancel_calibration() -> void:
	_calib_id = ""
	_calib_points.clear()
	_calib_hover = Vector2.ZERO


func draw_calibration(canvas: CanvasItem, ctx: Dictionary) -> void:
	## Overlay drawn on top of the plan while 2-point calibration is active: a dashed amber
	## outline on the target underlay, the first marker, a live guide line, a crosshair at the
	## pointer and the plan distance between the points.
	if _calib_id == "" or _calib_points.is_empty():
		return
	var project: Dictionary = ctx.get("project", {})
	if project.is_empty():
		return
	_ensure_fonts()
	var zoom := float(ctx.get("zoom", 48.0))
	var center: Vector2 = ctx.get("center", Vector2.ZERO)
	var canvas_size: Vector2 = ctx.get("size", Vector2.ZERO)
	var target: Dictionary = find_underlay(project, _calib_id)
	if not target.is_empty():
		var corners := corner_points(target)
		var cpts: Array[Vector2] = []
		for c in corners:
			cpts.append((c - center) * zoom + canvas_size * 0.5)
		for i in 4:
			canvas.draw_dashed_line(cpts[i], cpts[(i + 1) % 4], Color(Schema.C_AMBER, 0.85), 2.0, 8.0, true, true)
	var p1: Vector2 = _calib_points[0]
	var s1: Vector2 = (p1 - center) * zoom + canvas_size * 0.5
	_draw_calib_marker(canvas, s1, 1)
	if _calib_hover == Vector2.ZERO:
		return
	var s2: Vector2 = (_calib_hover - center) * zoom + canvas_size * 0.5
	canvas.draw_dashed_line(s1, s2, Schema.C_AMBER, 2.2, 9.0, true, true)
	_draw_calib_cross(canvas, s2)
	_draw_calib_marker(canvas, s2, 2)
	var dist_m: float = p1.distance_to(_calib_hover)
	var label := "%.2f m on plan" % dist_m
	var tw: float = _font_bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var mid := (s1 + s2) * 0.5 + Vector2(12.0, -14.0)
	var pill := Rect2(mid.x - tw * 0.5 - 9.0, mid.y - 11.0, tw + 18.0, 22.0)
	pill.position.x = clampf(pill.position.x, 8.0, maxf(8.0, canvas_size.x - pill.size.x - 8.0))
	pill.position.y = clampf(pill.position.y, 8.0, maxf(8.0, canvas_size.y - pill.size.y - 8.0))
	_draw_pill(canvas, pill, Color(Schema.C_FOREST, 0.94), Color(1, 1, 1, 0.14), 1, 11)
	canvas.draw_string(_font_bold, Vector2(pill.position.x + 9.0, pill.position.y + 15.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Schema.C_CARD)


func _draw_calib_marker(canvas: CanvasItem, at: Vector2, number: int) -> void:
	canvas.draw_circle(at, 9.0, Color(1, 1, 1, 0.96))
	canvas.draw_arc(at, 9.0, 0.0, TAU, 24, Schema.C_AMBER, 2.4, true)
	canvas.draw_string(_font_bold, at + Vector2(-3.6, 4.0), str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Schema.C_INK)


func _draw_calib_cross(canvas: CanvasItem, at: Vector2) -> void:
	var c := Color(Schema.C_FOREST, 0.9)
	canvas.draw_line(at + Vector2(-13.0, 0.0), at + Vector2(-4.0, 0.0), c, 1.6, true)
	canvas.draw_line(at + Vector2(4.0, 0.0), at + Vector2(13.0, 0.0), c, 1.6, true)
	canvas.draw_line(at + Vector2(0.0, -13.0), at + Vector2(0.0, -4.0), c, 1.6, true)
	canvas.draw_line(at + Vector2(0.0, 4.0), at + Vector2(0.0, 13.0), c, 1.6, true)

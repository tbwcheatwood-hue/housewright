extends RefCounted
class_name HWPlanTool
## Base class for the modular 2D plan tools (wall, opening, stair, mep, measure).
##
## A tool is owned by HWPlanView (plan_view.gd). It receives plan input only while its tool id
## is the active `AppState.ui.planTool`. All tools:
##   - are attached once with attach(view) and keep an untyped reference to the coordinator,
##   - return true from on_left_press / on_left_release / on_key when they handled the event,
##   - report has_state() so Esc can cancel a half-finished action before clearing selection,
##   - return a short status line from status_hint() (shown in the plan status bar),
##   - draw their live preview in draw_overlay(canvas, ctx) on top of the plan.
## `ctx` carries project, zoom, center, size, active_level_id, mouse_screen and the renderer
## state; helper to_screen() converts plan metres to local canvas pixels.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const PlanSnap = preload("res://src/plan/plan_snap.gd")
const UIKit = preload("res://src/ui/uikit.gd")

var view  # HWPlanView coordinator (untyped to avoid a cyclic class dependency)
var _font_cache: Dictionary = {}


func attach(view_ref) -> void:
	view = view_ref


func tool_id() -> String:
	return ""


# --- Lifecycle ---------------------------------------------------------------

func on_activate() -> void:
	pass


func on_deactivate() -> void:
	on_cancel()


func on_cancel() -> void:
	pass


func has_state() -> bool:
	## True while the tool holds a half-finished action (a chain, a drag, a first measure point).
	return false


# --- Input (return true when handled) -----------------------------------------

func on_left_press(_local: Vector2, _world: Vector2) -> bool:
	return false


func on_left_release(_local: Vector2, _world: Vector2) -> bool:
	return false


func on_mouse_move(_local: Vector2, _world: Vector2) -> bool:
	return false


func on_key(_event: InputEventKey) -> bool:
	return false


# --- Presentation -------------------------------------------------------------

func status_hint() -> String:
	return ""


func cursor_shape() -> int:
	return Control.CURSOR_CROSS


func draw_overlay(_canvas: CanvasItem, _ctx: Dictionary) -> void:
	pass


# --- Shared helpers -----------------------------------------------------------

static func to_screen(ctx: Dictionary, p: Vector2) -> Vector2:
	return (p - (ctx.get("center", Vector2.ZERO) as Vector2)) * float(ctx.get("zoom", 48.0)) + (ctx.get("size", Vector2.ZERO) as Vector2) * 0.5


func active_level_id() -> String:
	return str(Schema.active_level(AppState.project, AppState.ui).get("id", Schema.default_level_id()))


func active_level() -> Dictionary:
	return Schema.active_level(AppState.project, AppState.ui)


func snap_point(world: Vector2) -> Vector2:
	return PlanSnap.snap_with_endpoints(world, AppState.project)


func snap_info(world: Vector2) -> Dictionary:
	return PlanSnap.snap_with_endpoints_info(world, AppState.project)


func arr2(p: Vector2) -> Array:
	return [snappedf(p.x, 0.0001), snappedf(p.y, 0.0001)]


func show_error(msg: String) -> void:
	## Error toast plus red status hint on the plan board.
	AppState.show_toast("error", msg)
	if view != null and view.has_method("flash_error"):
		view.flash_error(msg)


func show_success(msg: String) -> void:
	AppState.show_toast("success", msg)


func run_command(op: String, args: Dictionary, ok_toast: String = "", select_kind: String = "") -> Dictionary:
	## Runs one AppState.dispatch_command and reports failures. On success selects detail.id when
	## select_kind is given, and shows ok_toast unless the project was unchanged.
	var res: Dictionary = AppState.dispatch_command(op, args)
	if not bool(res.get("ok", false)):
		var msg := str(res.get("error", ""))
		if msg == "":
			msg = "The change was rejected."
		show_error(msg)
		return res
	var detail: Dictionary = res.get("detail", {})
	var new_id := str(detail.get("id", ""))
	if select_kind != "" and new_id != "":
		AppState.set_selection(select_kind, new_id)
	if ok_toast != "" and not bool(detail.get("unchanged", false)):
		show_success(ok_toast)
	return res


func flash_hint() -> void:
	if view != null and view.has_method("emit_tool_hint"):
		view.emit_tool_hint()


# --- Tiny drawing helpers for tool overlays -------------------------------------

func font_bold() -> Font:
	if not _font_cache.has("bold"):
		_font_cache["bold"] = UIKit.font("bold")
	return _font_cache["bold"]


func font_medium() -> Font:
	if not _font_cache.has("medium"):
		_font_cache["medium"] = UIKit.font("medium")
	return _font_cache["medium"]


func text_width(text: String, fs: int) -> float:
	return font_bold().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func pill_style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.anti_aliasing = true
	return sb

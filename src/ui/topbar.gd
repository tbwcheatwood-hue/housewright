extends Control
class_name HWTopBar
## Persistent top bar: brand, workspace tabs, undo/redo, graphics quality menu, project menu.
## All actions go through AppState or HWProjectIO; the bar never edits geometry itself.

signal replay_tour_requested

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const IO = preload("res://src/core/project_io.gd")

const TABS := [
	{"id": "plan", "label": "Plan"},
	{"id": "walkthrough", "label": "Walkthrough"},
	{"id": "build", "label": "Build View"},
]
const QUALITY_INFO := {
	"edit": ["Edit", "Responsive editing"],
	"showcase": ["Showcase", "Full atmosphere"],
	"capture": ["Capture", "Slow, highest quality"],
}
const MUTED := Color(0.83, 0.82, 0.76, 0.72)

var _tab_btns: Dictionary = {}
var _undo_btn: Button
var _redo_btn: Button
var _quality_btn: Button
var _menu_btn: Button
var _project_label: Label
var _quality_popup: PanelContainer
var _menu_popup: PanelContainer
var _quality_btns: Dictionary = {}
var _menu_btns: Dictionary = {}
var _open_dialog: FileDialog
var _save_dialog: FileDialog

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_build_dialogs()
	AppState.state_changed.connect(_refresh)
	AppState.workspace_changed.connect(_on_workspace)
	AppState.view_changed.connect(_refresh)
	_refresh()
	call_deferred("_position_popups")

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.075, 0.11, 0.09, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(bg)
	add_child(bg)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.075)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.anchor_left = 0.0
	line.anchor_right = 1.0
	line.anchor_top = 1.0
	line.anchor_bottom = 1.0
	line.offset_top = -1.0
	line.offset_bottom = 0.0
	add_child(line)

	var margin := UIKit.margin(16, 9, 14, 9)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(margin)
	add_child(margin)
	var row := UIKit.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	margin.add_child(row)

	var logo := TextureRect.new()
	logo.texture = load("res://assets/icons/housewright.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(38, 40)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(logo)
	var brand := UIKit.vbox(0)
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_child(UIKit.label("Housewright", 23, Schema.C_CARD, "display"))
	_project_label = UIKit.label("Woodland Cabin", 11, MUTED, "regular")
	brand.add_child(_project_label)
	row.add_child(brand)
	row.add_child(UIKit.spacer(false, false, Vector2(16, 0)))
	# Thin divider between brand and tabs.
	var div := UIKit.divider(Color(1, 1, 1, 0.12), true, 1.0)
	div.custom_minimum_size = Vector2(1, 30)
	row.add_child(div)
	row.add_child(UIKit.spacer(false, false, Vector2(6, 0)))

	var tabs := UIKit.hbox(3)
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for t in TABS:
		var id := str(t["id"])
		var b := UIKit.compact_button(str(t["label"]), false, true, 104, 13)
		b.tooltip_text = _tab_tooltip(id)
		b.pressed.connect(_on_tab.bind(id))
		tabs.add_child(b)
		_tab_btns[id] = b
	row.add_child(tabs)
	row.add_child(UIKit.spacer())

	_undo_btn = UIKit.compact_button("Undo", false, true, 66, 12)
	_undo_btn.pressed.connect(_on_undo)
	row.add_child(_undo_btn)
	_redo_btn = UIKit.compact_button("Redo", false, true, 66, 12)
	_redo_btn.pressed.connect(_on_redo)
	row.add_child(_redo_btn)

	_quality_btn = UIKit.compact_button("Quality · Showcase", false, true, 176, 12)
	_quality_btn.tooltip_text = "Graphics quality preset. Changes rendering only — never geometry or measurements."
	_quality_btn.pressed.connect(_toggle_quality_popup)
	row.add_child(_quality_btn)

	_menu_btn = UIKit.compact_button("Menu", false, true, 70, 12)
	_menu_btn.pressed.connect(_toggle_menu_popup)
	row.add_child(_menu_btn)

	# --- Quality popup.
	_quality_popup = _dark_popup()
	var qv := UIKit.vbox(5)
	_quality_popup.add_child(qv)
	qv.add_child(_caption("GRAPHICS QUALITY"))
	for q in ["edit", "showcase", "capture"]:
		var info: Array = QUALITY_INFO[q]
		var b := UIKit.compact_button("%s  ·  %s" % [info[0], info[1]], false, true, 0.0, 12)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(252, 32)
		b.pressed.connect(_on_quality.bind(q))
		qv.add_child(b)
		_quality_btns[q] = b
	qv.add_child(UIKit.wrapped_label("Presets change rendering only. Project geometry and room measurements stay identical.", 10, MUTED, "regular", 252))
	add_child(_quality_popup)

	# --- Project / app menu.
	_menu_popup = _dark_popup()
	var mv := UIKit.vbox(3)
	_menu_popup.add_child(mv)
	mv.add_child(_caption("PROJECT & APP"))
	var items := [
		["save", "Save"], ["save_as", "Save As…"], ["open", "Open…"], ["open_cabin", "Open Demo Cabin"],
		["replay_tour", "Replay Tour"], ["help", "Help & Controls"], ["credits", "Credits"],
		["reduced", "Reduce Motion"], ["quit", "Quit"],
	]
	for it in items:
		var id := str(it[0])
		var b := UIKit.compact_button(str(it[1]), false, true, 0.0, 12)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(226, 31)
		b.pressed.connect(_on_menu_item.bind(id))
		mv.add_child(b)
		_menu_btns[id] = b
	add_child(_menu_popup)

func _tab_tooltip(id: String) -> String:
	match id:
		"plan":
			return "Plan — edit walls, openings, furniture and floors on the drawing board."
		"walkthrough":
			return "Walkthrough — orbit or walk the cabin, change light and enter Photo Mode."
		_:
			return "Build View — construction timeline, layers, section plane and cutaway reveal."

func _dark_popup() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.stylebox(Color(0.06, 0.09, 0.075, 0.97), 14, Color(1, 1, 1, 0.11), 1, 12, 12))
	p.visible = false
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.z_index = 20
	return p

func _caption(text: String) -> Label:
	var l := UIKit.label(text, 10, Color(0.88, 0.86, 0.8, 0.55), "bold")
	return l

func _build_dialogs() -> void:
	_open_dialog = FileDialog.new()
	_open_dialog.title = "Open a Housewright project"
	_open_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_open_dialog.use_native_dialog = false
	_open_dialog.add_filter("*.housewright.json, *.json", "Housewright project (*.housewright.json, *.json)")
	_open_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
	_open_dialog.size = Vector2i(860, 560)
	_open_dialog.file_selected.connect(_do_open)
	add_child(_open_dialog)

	_save_dialog = FileDialog.new()
	_save_dialog.title = "Save Housewright project as"
	_save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_save_dialog.use_native_dialog = false
	_save_dialog.add_filter("*.housewright.json, *.json", "Housewright project (*.housewright.json, *.json)")
	_save_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
	_save_dialog.current_file = "woodland-cabin.housewright.json"
	_save_dialog.size = Vector2i(860, 560)
	_save_dialog.file_selected.connect(_do_save)
	add_child(_save_dialog)

# ---------------------------------------------------------------------------
# Refresh
# ---------------------------------------------------------------------------

func _on_workspace(_ws: String) -> void:
	_refresh()

func _refresh() -> void:
	if _undo_btn == null:
		return
	var ws := AppState.workspace
	for id in _tab_btns:
		UIKit.retint_compact(_tab_btns[id], id == ws, true)
	_undo_btn.disabled = not AppState.can_undo()
	_undo_btn.text = "Undo"
	_undo_btn.tooltip_text = ("Undo %s  (Ctrl+Z)" % AppState.undo_label()) if AppState.can_undo() else "Nothing to undo yet"
	_redo_btn.disabled = not AppState.can_redo()
	_redo_btn.tooltip_text = ("Redo %s  (Ctrl+Shift+Z)" % AppState.redo_label()) if AppState.can_redo() else "Nothing to redo"
	var q := str(AppState.view.get("quality", "showcase"))
	_quality_btn.text = "Quality · %s" % str(QUALITY_INFO.get(q, ["Showcase"])[0])
	for k in _quality_btns:
		UIKit.retint_compact(_quality_btns[k], k == q, true)
	var proj_name := str(AppState.project.get("name", "Untitled"))
	_project_label.text = proj_name + ("  ·  Unsaved edits" if AppState.dirty else ("  ·  " + _file_label()))
	_menu_btns["reduced"].text = "Reduce Motion  ·  %s" % ("On" if bool(AppState.view.get("reducedMotion", false)) else "Off")
	_menu_btns["save"].disabled = false

func _file_label() -> String:
	var p := str(AppState.file_path)
	if p == "":
		return "Demo cabin"
	return p.get_file()

# ---------------------------------------------------------------------------
# Tabs and actions
# ---------------------------------------------------------------------------

func _on_tab(id: String) -> void:
	_close_popups()
	if AppState.workspace == id:
		return
	if bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
	AppState.set_workspace(id)

func _on_undo() -> void:
	_close_popups()
	AppState.undo()

func _on_redo() -> void:
	_close_popups()
	AppState.redo()

func _toggle_quality_popup() -> void:
	var show := not _quality_popup.visible
	_close_popups()
	_quality_popup.visible = show
	_position_popups()

func _toggle_menu_popup() -> void:
	var show := not _menu_popup.visible
	_close_popups()
	_menu_popup.visible = show
	_position_popups()

func _close_popups() -> void:
	_quality_popup.visible = false
	_menu_popup.visible = false

func _position_popups() -> void:
	if _quality_popup == null:
		return
	for p in [_quality_popup, _menu_popup]:
		p.size = Vector2.ZERO
		p.size = p.get_combined_minimum_size()
	var qpos := _quality_btn.global_position - global_position
	var mpos := _menu_btn.global_position - global_position
	_quality_popup.position = Vector2(clampf(qpos.x + _quality_btn.size.x - _quality_popup.size.x, 8.0, maxf(8.0, size.x - _quality_popup.size.x - 8.0)), 62.0)
	_menu_popup.position = Vector2(clampf(mpos.x + _menu_btn.size.x - _menu_popup.size.x, 8.0, maxf(8.0, size.x - _menu_popup.size.x - 8.0)), 62.0)

func _on_quality(q: String) -> void:
	_close_popups()
	AppState.set_quality(q)
	AppState.show_toast("info", "Graphics quality: %s. Rendering only — geometry and measurements are unchanged." % str(QUALITY_INFO[q][0]))

func _on_menu_item(id: String) -> void:
	_close_popups()
	match id:
		"save":
			save_current()
		"save_as":
			save_as()
		"open":
			open_dialog()
		"open_cabin":
			open_demo()
		"replay_tour":
			replay_tour_requested.emit()
		"help":
			AppState.set_ui({"dialog": "help"})
		"credits":
			AppState.set_ui({"dialog": "credits"})
		"reduced":
			var next := not bool(AppState.view.get("reducedMotion", false))
			AppState.set_view({"reducedMotion": next})
			AppState.show_toast("info", "Reduced motion %s. Scripted camera moves, reveals and wind are now %s." % ["on" if next else "off", "instant or disabled" if next else "restored"])
		"quit":
			get_tree().quit()

# ---------------------------------------------------------------------------
# Project files
# ---------------------------------------------------------------------------

func save_current() -> void:
	_close_popups()
	if str(AppState.file_path) == "":
		save_as()
		return
	_do_save(str(AppState.file_path))

func save_as() -> void:
	_close_popups()
	_save_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
	_save_dialog.current_file = "woodland-cabin.housewright.json"
	_save_dialog.popup_centered()

func open_dialog() -> void:
	_close_popups()
	_open_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
	_open_dialog.popup_centered()

func open_demo() -> void:
	_close_popups()
	AppState.reset_to_demo(false)
	AppState.show_toast("info", "Opened the built-in Woodland Cabin demo. Unsaved edits to the previous project were discarded.")

func _do_save(path: String) -> void:
	var p := path.strip_edges()
	if p == "":
		return
	if not p.to_lower().ends_with(".json"):
		p += ".housewright.json"
	var snapshot: Dictionary = AppState.project_snapshot()
	var res: Dictionary = IO.save_project(snapshot, p)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("message", "Could not save the project.")))
		return
	AppState.mark_saved(snapshot, p)

func _do_open(path: String) -> void:
	var res: Dictionary = IO.load_path(path)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("message", "Could not open that project.")))
		return
	if bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
	if bool(AppState.ui.get("tourActive", false)):
		AppState.finish_tour()
	AppState.load_project(res["project"], str(res.get("path", path)), {})
	var msg := "Opened %s" % str(res.get("path", path)).get_file()
	if bool(res.get("migrated", false)):
		msg += " · older schema migrated (backup kept)"
	var missing: Array = res.get("missing", [])
	if not missing.is_empty():
		msg += " · %d missing asset reference(s) shown as placeholders" % missing.size()
		AppState.show_toast("warning", msg)
	else:
		AppState.show_toast("success", msg)

# ---------------------------------------------------------------------------
# Dismiss popups on outside click / Escape
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _quality_popup.visible and not _menu_popup.visible:
		return
	if event is InputEventMouseButton and event.pressed:
		var pos: Vector2 = (event as InputEventMouseButton).position
		var inside := false
		for c in [_quality_popup, _menu_popup, _quality_btn, _menu_btn]:
			if c.visible and c.get_global_rect().has_point(pos):
				inside = true
				break
		if not inside:
			_close_popups()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		_close_popups()
		get_viewport().set_input_as_handled()

extends Control
class_name HWTopBar
## Persistent top bar: brand, workspace tabs, undo/redo, graphics quality menu, project menu.
## All actions go through AppState or HWProjectIO; the bar never edits geometry itself.

signal replay_tour_requested
signal library_requested

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const IO = preload("res://src/core/project_io.gd")
const PlanUnderlay = preload("res://src/plan/plan_underlay.gd")
const DxfExport = preload("res://src/core/dxf_export.gd")
const SheetExport = preload("res://src/core/sheet_export.gd")
const GLTF = preload("res://src/core/gltf_interop.gd")
const MCPPServer = preload("res://src/core/mcp_server.gd")
const VisionTrace = preload("res://src/core/vision_trace.gd")
const DEFAULT_MCP_PORT := 8765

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
var _underlay_dialog: FileDialog
var _dxf_dialog: FileDialog
var _svg_dialog: FileDialog
var _html_dialog: FileDialog
var _gltf_dialog: FileDialog

# Reference underlays & calibration panel (Phase 2C).
const TEXT := Color(0.94, 0.93, 0.88)
const MUTED_DARK := Color(0.83, 0.82, 0.76, 0.72)
var _underlay_panel: PanelContainer
var _underlay_list: VBoxContainer
var _underlay_level_label: Label
var _underlay_rows: Dictionary = {}  # underlay id -> {slider, value_label, scale_label}
var _underlay_sig: String = ""
var _underlay_dragging: bool = false
var _underlay_panel_reopen: bool = false
var _calib_dialog: PanelContainer
var _calib_name: Label
var _calib_info: Label
var _calib_input: LineEdit
var _calib_error: Label
var _calib_unit: String = "m"
var _calib_unit_btns: Dictionary = {}
var _calib_pending: Dictionary = {}  # {id, p1, p2}

# AI & MCP (Phase 4C): localhost JSON-RPC server + optional vision underlay tracing.
var _mcp_btn: Button
var _mcp_server = null  # HWMCPPServer instance, created on first start
var _mcp_port: int = DEFAULT_MCP_PORT
var _mcp_port_dialog: PanelContainer
var _mcp_port_input: LineEdit
var _mcp_port_error: Label
var _ai_dialog: PanelContainer
var _ai_endpoint: LineEdit
var _ai_model: LineEdit
var _ai_key: LineEdit
var _ai_underlay_btn: Button
var _ai_status: Label
var _ai_error: Label
var _ai_summary: Label
var _ai_scroll: ScrollContainer
var _ai_preview_box: VBoxContainer
var _ai_trace_btn: Button
var _ai_apply_btn: Button
var _ai_cancel_btn: Button
var _ai_preset_btns: Dictionary = {}
var _ai_underlays: Array = []
var _ai_underlay_idx: int = 0
var _ai_preview: Dictionary = {}
var _ai_busy: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_build_dialogs()
	_build_underlay_panel()
	_build_calib_dialog()
	_build_mcp_port_dialog()
	_build_ai_dialog()
	AppState.state_changed.connect(_refresh)
	AppState.workspace_changed.connect(_on_workspace)
	AppState.view_changed.connect(_refresh)
	resized.connect(_on_topbar_resized)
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
	row.add_child(UIKit.spacer(false, false, Vector2(6, 0)))
	var library_btn := UIKit.button("Library / New House", "accent", "xs", 11)
	library_btn.tooltip_text = "Open the house library and template gallery  (Ctrl+Shift+O)"
	library_btn.pressed.connect(func() -> void: library_requested.emit())
	row.add_child(library_btn)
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

	_mcp_btn = UIKit.compact_button("MCP off", false, true, 96, 11)
	_mcp_btn.tooltip_text = "Localhost MCP / JSON-RPC server on 127.0.0.1 (off). Click to start it."
	_mcp_btn.pressed.connect(_toggle_mcp)
	row.add_child(_mcp_btn)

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
	var menu_spec: Array = [
		["caption", "PROJECT & APP", ""],
		["item", "save", "Save"],
		["item", "save_as", "Save As…"],
		["item", "open", "Open…"],
		["item", "open_cabin", "Open Demo Cabin"],
		["item", "library", "House Library…"],
		["item", "replay_tour", "Replay Tour"],
		["item", "help", "Help & Controls"],
		["item", "credits", "Credits"],
		["item", "reduced", "Reduce Motion"],
		["item", "quit", "Quit"],
		["caption", "REFERENCE, EXPORT & IMPORT", ""],
		["item", "import_underlay", "Import Underlay (image)…"],
		["item", "underlays", "Underlays…"],
		["item", "export_dxf", "Export DXF (CAD)…"],
		["item", "export_svg", "Export Sheet (SVG)…"],
		["item", "export_html", "Export Sheet (HTML)…"],
		["item", "import_gltf", "Import glTF Furniture…"],
		["caption", "AI & MCP (LOCALHOST)", ""],
		["item", "mcp_toggle", "MCP server  ·  Off"],
		["item", "mcp_port", "MCP port…"],
		["item", "ai_trace", "AI: Trace underlay…"],
	]
	for spec in menu_spec:
		if str(spec[0]) == "caption":
			mv.add_child(UIKit.spacer(false, false, Vector2(0, 3)))
			mv.add_child(_caption(str(spec[1])))
			continue
		var id := str(spec[1])
		var b := UIKit.compact_button(str(spec[2]), false, true, 0.0, 12)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(226, 29)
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

	_underlay_dialog = FileDialog.new()
	_underlay_dialog.title = "Import a reference image (blueprint, sketch or photo)"
	_underlay_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_underlay_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_underlay_dialog.use_native_dialog = false
	_underlay_dialog.add_filter("*.png, *.jpg, *.jpeg, *.webp", "Reference image (*.png, *.jpg, *.jpeg, *.webp)")
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pics != "":
		_underlay_dialog.current_dir = pics
	_underlay_dialog.size = Vector2i(860, 560)
	_underlay_dialog.file_selected.connect(_do_import_underlay)
	add_child(_underlay_dialog)

	_dxf_dialog = FileDialog.new()
	_dxf_dialog.title = "Export DXF (CAD)"
	_dxf_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dxf_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_dxf_dialog.use_native_dialog = false
	_dxf_dialog.add_filter("*.dxf", "AutoCAD DXF (*.dxf)")
	_dxf_dialog.current_dir = ProjectSettings.globalize_path("user://exports")
	_dxf_dialog.current_file = "woodland-cabin-plan.dxf"
	_dxf_dialog.size = Vector2i(860, 560)
	_dxf_dialog.file_selected.connect(_do_export_dxf)
	add_child(_dxf_dialog)

	_svg_dialog = FileDialog.new()
	_svg_dialog.title = "Export sheet (SVG)"
	_svg_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_svg_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_svg_dialog.use_native_dialog = false
	_svg_dialog.add_filter("*.svg", "SVG sheet (*.svg)")
	_svg_dialog.current_dir = ProjectSettings.globalize_path("user://exports")
	_svg_dialog.current_file = "woodland-cabin-sheet.svg"
	_svg_dialog.size = Vector2i(860, 560)
	_svg_dialog.file_selected.connect(_do_export_svg)
	add_child(_svg_dialog)

	_html_dialog = FileDialog.new()
	_html_dialog.title = "Export sheet (print-ready HTML)"
	_html_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_html_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_html_dialog.use_native_dialog = false
	_html_dialog.add_filter("*.html", "Print-ready HTML sheet (*.html)")
	_html_dialog.current_dir = ProjectSettings.globalize_path("user://exports")
	_html_dialog.current_file = "woodland-cabin-sheet.html"
	_html_dialog.size = Vector2i(860, 560)
	_html_dialog.file_selected.connect(_do_export_html)
	add_child(_html_dialog)

	_gltf_dialog = FileDialog.new()
	_gltf_dialog.title = "Import a glTF model (.glb or .gltf)"
	_gltf_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_gltf_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_gltf_dialog.use_native_dialog = false
	_gltf_dialog.add_filter("*.glb, *.gltf", "glTF model (*.glb, *.gltf)")
	_gltf_dialog.size = Vector2i(860, 560)
	_gltf_dialog.file_selected.connect(_do_import_gltf)
	add_child(_gltf_dialog)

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
	_refresh_mcp_status()
	_refresh_underlay_panel()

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
		"library":
			library_requested.emit()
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
		"import_underlay":
			_open_underlay_import()
		"underlays":
			_open_underlay_panel()
		"export_dxf":
			_open_export_dialog(_dxf_dialog, "woodland-cabin-plan.dxf")
		"export_svg":
			_open_export_dialog(_svg_dialog, "woodland-cabin-sheet.svg")
		"export_html":
			_open_export_dialog(_html_dialog, "woodland-cabin-sheet.html")
		"import_gltf":
			_open_gltf_dialog()
		"mcp_toggle":
			_toggle_mcp()
		"mcp_port":
			_open_mcp_port_dialog()
		"ai_trace":
			_open_ai_dialog()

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
	if event is InputEventKey and event.pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		if _ai_dialog != null and _ai_dialog.visible:
			_on_ai_close()
			get_viewport().set_input_as_handled()
			return
		if _mcp_port_dialog != null and _mcp_port_dialog.visible:
			_cancel_mcp_port_dialog()
			get_viewport().set_input_as_handled()
			return
		if _calib_dialog != null and _calib_dialog.visible:
			_cancel_calibration_dialog()
			get_viewport().set_input_as_handled()
			return
		var pv_cal := _find_plan_view()
		if pv_cal != null and pv_cal.has_method("is_calibrating_underlay") and bool(pv_cal.is_calibrating_underlay()):
			pv_cal.cancel_underlay_calibration()
			get_viewport().set_input_as_handled()
			return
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


# ---------------------------------------------------------------------------
# Reference underlays, calibration, CAD / sheet export and glTF import (Phase 2C)
# ---------------------------------------------------------------------------

func _on_topbar_resized() -> void:
	_position_calib_dialog()
	_position_mcp_port_dialog()
	_position_ai_dialog()
	if _underlay_panel != null and _underlay_panel.visible:
		_layout_underlay_panel()


func _find_node_with_method(node: Node, method: String) -> Node:
	for c in node.get_children():
		if c.has_method(method):
			return c
		var deeper := _find_node_with_method(c, method)
		if deeper != null:
			return deeper
	return null


func _find_plan_view() -> Node:
	## The plan view coordinator is the only node exposing begin_underlay_calibration().
	return _find_node_with_method(get_tree().root, "begin_underlay_calibration")


func _stamp() -> String:
	var d: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d%02d%02d-%02d%02d%02d" % [int(d.get("year", 0)), int(d.get("month", 0)), int(d.get("day", 0)), int(d.get("hour", 0)), int(d.get("minute", 0)), int(d.get("second", 0))]


func _stamped_file(file_name: String) -> String:
	return "%s-%s.%s" % [file_name.get_basename(), _stamp(), file_name.get_extension()]


func _ensure_ext(path: String, ext: String) -> String:
	var p := path.strip_edges()
	if p == "":
		return ""
	if not p.to_lower().ends_with(ext):
		p += ext
	return p


# --- Underlays panel -------------------------------------------------------

func _build_underlay_panel() -> void:
	_underlay_panel = UIKit.glass_panel(16, 14, 16)
	_underlay_panel.visible = false
	_underlay_panel.z_index = 20
	_underlay_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_underlay_panel.custom_minimum_size = Vector2(348, 0)
	add_child(_underlay_panel)
	var v := UIKit.vbox(8)
	_underlay_panel.add_child(v)
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label("REFERENCE UNDERLAYS", 10, Schema.C_AMBER, "bold"))
	head.add_child(UIKit.spacer())
	var close := UIKit.compact_button("Close", false, true, 60, 11)
	close.pressed.connect(_close_underlay_panel)
	head.add_child(close)
	v.add_child(head)
	_underlay_level_label = UIKit.label("", 11, MUTED_DARK, "regular")
	v.add_child(_underlay_level_label)
	_underlay_list = UIKit.vbox(10)
	v.add_child(_underlay_list)
	var foot := UIKit.hbox(8)
	var imp := UIKit.button("Import Image…", "accent", "sm", 12)
	imp.pressed.connect(_open_underlay_import)
	foot.add_child(imp)
	foot.add_child(UIKit.wrapped_label("Blueprints, sketches or photos. PNG, JPG or WebP.", 10, MUTED_DARK, "regular", 170.0))
	v.add_child(foot)


func _open_underlay_panel() -> void:
	_close_popups()
	if _underlay_panel == null:
		return
	_underlay_sig = ""
	_underlay_panel.visible = true
	_refresh_underlay_panel()
	_layout_underlay_panel()


func _close_underlay_panel() -> void:
	if _underlay_panel != null:
		_underlay_panel.visible = false


func _layout_underlay_panel() -> void:
	if _underlay_panel == null or not _underlay_panel.visible:
		return
	_underlay_panel.size = Vector2.ZERO
	var ms := _underlay_panel.get_combined_minimum_size()
	_underlay_panel.size = Vector2(348.0, ms.y)
	# Prefer the space to the right of the plan drawing board (over the 3D companion view) so the
	# panel never covers the plan title or the drawing; fall back to the left margin.
	var x := 22.0
	var pv := _find_plan_view()
	if pv is Control and (pv as Control).is_visible_in_tree():
		var r: Rect2 = (pv as Control).get_global_rect()
		if r.size.x > 40.0:
			x = r.position.x + r.size.x + 12.0 - global_position.x
	x = clampf(x, 8.0, maxf(8.0, size.x - 356.0))
	_underlay_panel.position = Vector2(x, 78.0)


func _underlay_signature(level: Dictionary, items: Array) -> String:
	var parts: PackedStringArray = PackedStringArray([str(level.get("id", "")), str(items.size())])
	for u in items:
		var it: Dictionary = u
		parts.append("%s|%s|%s|%s|%s" % [str(it.get("id", "")), str(it.get("name", "")), str(bool(it.get("locked", false))), str(bool(it.get("calibrated", false))), str(it.get("path", ""))])
	return "\n".join(parts)


func _refresh_underlay_panel() -> void:
	if _underlay_panel == null or not _underlay_panel.visible:
		return
	var project: Dictionary = AppState.project
	var level: Dictionary = Schema.active_level(project, AppState.ui)
	var lid := str(level.get("id", Schema.default_level_id()))
	var items: Array = []
	for u in project.get("underlays", []):
		if u is Dictionary and Schema.entity_level_id(project, "underlays", u) == lid:
			items.append(u)
	_underlay_level_label.text = "Level: %s  ·  %d reference%s" % [str(level.get("name", lid)), items.size(), "" if items.size() == 1 else "s"]
	var sig := _underlay_signature(level, items)
	if sig != _underlay_sig or _underlay_rows.size() != items.size():
		_rebuild_underlay_rows(level, items)
	else:
		for u in items:
			_update_row_labels(str((u as Dictionary).get("id", "")), u as Dictionary)
	_layout_underlay_panel()


func _rebuild_underlay_rows(level: Dictionary, items: Array) -> void:
	for c in _underlay_list.get_children():
		_underlay_list.remove_child(c)
		c.free()
	_underlay_rows.clear()
	_underlay_sig = _underlay_signature(level, items)
	if items.is_empty():
		_underlay_list.add_child(UIKit.wrapped_label("No reference images on this level yet. Import a blueprint, sketch or photo, drag it into place, then calibrate it against a known wall.", 11, MUTED_DARK, "regular", 310.0))
		return
	for u in items:
		var item: Dictionary = u
		var uid := str(item.get("id", ""))
		var row_box := UIKit.vbox(4)
		var row := UIKit.hbox(6)
		var name_l := UIKit.label(str(item.get("name", uid)), 12, TEXT, "bold")
		name_l.clip_text = true
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)
		var scale_l := UIKit.label("", 10, MUTED_DARK, "regular")
		row.add_child(scale_l)
		row_box.add_child(row)
		var op_row := UIKit.hbox(6)
		op_row.add_child(UIKit.label("Opacity", 10, MUTED_DARK, "bold"))
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value = clampf(float(item.get("opacity", 0.5)), 0.0, 1.0)
		UIKit.slider_style(slider, true)
		op_row.add_child(slider)
		var val_l := UIKit.label("", 10, TEXT, "bold")
		val_l.custom_minimum_size.x = 36
		val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		op_row.add_child(val_l)
		row_box.add_child(op_row)
		var btns := UIKit.hbox(4)
		var locked := bool(item.get("locked", false))
		var lock_b := UIKit.compact_button("Locked" if locked else "Lock", locked, true, 0, 11)
		lock_b.tooltip_text = "Unlock to drag this reference on the plan again." if locked else "Lock: the reference stays put when you drag on the plan."
		lock_b.pressed.connect(_on_underlay_lock.bind(uid, not locked))
		btns.add_child(lock_b)
		var cal_b := UIKit.compact_button("Calibrate", false, true, 0, 11)
		cal_b.tooltip_text = "Click two points on a known wall, then type the real distance between them."
		cal_b.pressed.connect(_on_underlay_calibrate.bind(uid))
		btns.add_child(cal_b)
		btns.add_child(UIKit.spacer())
		var rm_b := UIKit.compact_button("Remove", false, true, 0, 11)
		rm_b.pressed.connect(_on_underlay_remove.bind(uid))
		btns.add_child(rm_b)
		row_box.add_child(btns)
		_underlay_list.add_child(row_box)
		_underlay_rows[uid] = {"slider": slider, "value_label": val_l, "scale_label": scale_l}
		slider.drag_started.connect(_on_opacity_drag_started)
		slider.drag_ended.connect(_on_opacity_drag_ended.bind(uid))
		slider.value_changed.connect(_on_opacity_changed.bind(uid))
		_update_row_labels(uid, item)


func _update_row_labels(uid: String, item: Dictionary) -> void:
	if not _underlay_rows.has(uid):
		return
	var r: Dictionary = _underlay_rows[uid]
	var slider: HSlider = r["slider"]
	var val: Label = r["value_label"]
	var scale_l: Label = r["scale_label"]
	var op := clampf(float(item.get("opacity", 0.5)), 0.0, 1.0)
	if not _underlay_dragging:
		slider.set_value_no_signal(op)
		val.text = "%d%%" % int(round(op * 100.0))
	if bool(item.get("calibrated", false)):
		scale_l.text = "Calibrated ×%.2f" % float(item.get("scale", 1.0))
	else:
		scale_l.text = "Not calibrated"


func _on_opacity_drag_started() -> void:
	_underlay_dragging = true


func _on_opacity_changed(value: float, uid: String) -> void:
	if not _underlay_rows.has(uid):
		return
	var r: Dictionary = _underlay_rows[uid]
	(r["value_label"] as Label).text = "%d%%" % int(round(value * 100.0))
	if _underlay_dragging:
		return
	_dispatch_underlay_opacity(uid, value)


func _on_opacity_drag_ended(value_changed: bool, uid: String) -> void:
	_underlay_dragging = false
	if not value_changed or not _underlay_rows.has(uid):
		return
	var slider: HSlider = _underlay_rows[uid]["slider"]
	_dispatch_underlay_opacity(uid, slider.value)


func _dispatch_underlay_opacity(uid: String, value: float) -> void:
	var res: Dictionary = AppState.dispatch_command("upsert_underlay", {"id": uid, "opacity": snappedf(clampf(value, 0.0, 1.0), 0.01)})
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The reference opacity could not be changed.")))


func _on_underlay_lock(uid: String, lock_state: bool) -> void:
	var res: Dictionary = AppState.dispatch_command("upsert_underlay", {"id": uid, "locked": lock_state})
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The reference image could not be updated.")))


func _on_underlay_remove(uid: String) -> void:
	var res: Dictionary = AppState.dispatch_command("remove_underlay", {"id": uid})
	if bool(res.get("ok", false)):
		AppState.show_toast("info", "Reference image removed · Undo brings it back")
	else:
		AppState.show_toast("error", str(res.get("error", "The reference image could not be removed.")))


func _open_underlay_import() -> void:
	_close_popups()
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pics != "":
		_underlay_dialog.current_dir = pics
	_underlay_dialog.popup_centered()


func _do_import_underlay(path: String) -> void:
	_close_popups()
	var res: Dictionary = PlanUnderlay.import_image_file(path)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The image could not be imported.")))
		return
	var project: Dictionary = AppState.project
	var level: Dictionary = Schema.active_level(project, AppState.ui)
	var place: Dictionary = PlanUnderlay.initial_placement(int(res["width"]), int(res["height"]), project)
	var cmd: Dictionary = AppState.dispatch_command("upsert_underlay", {
		"name": str(res["name"]),
		"path": str(res["path"]),
		"position": place["position"],
		"size": place["size"],
		"opacity": 0.5,
		"locked": false,
		"levelId": str(level.get("id", "")),
	})
	if not bool(cmd.get("ok", false)):
		AppState.show_toast("error", str(cmd.get("error", "The reference image could not be added.")))
		return
	AppState.show_toast("success", "Reference image added · open Underlays… to calibrate it")
	_open_underlay_panel()


# --- 2-point calibration ---------------------------------------------------

func _build_calib_dialog() -> void:
	_calib_dialog = PanelContainer.new()
	var sb := UIKit.stylebox(Schema.C_PAPER, 16, Color(Schema.C_LINE, 0.9), 1, 20, 16)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	_calib_dialog.add_theme_stylebox_override("panel", sb)
	_calib_dialog.visible = false
	_calib_dialog.z_index = 21
	_calib_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	_calib_dialog.custom_minimum_size = Vector2(360, 0)
	add_child(_calib_dialog)
	var v := UIKit.vbox(8)
	_calib_dialog.add_child(v)
	v.add_child(UIKit.label("CALIBRATE REFERENCE", 10, Schema.C_TERRACOTTA, "bold"))
	v.add_child(UIKit.label("Set the real distance", 24, Schema.C_INK, "display"))
	_calib_name = UIKit.label("", 12, Schema.C_INK_SOFT, "bold")
	v.add_child(_calib_name)
	_calib_info = UIKit.wrapped_label("", 12, Schema.C_INK_SOFT, "regular", 320.0)
	v.add_child(_calib_info)
	var row := UIKit.hbox(8)
	row.add_child(UIKit.label("Real distance", 12, Schema.C_INK, "bold"))
	_calib_input = LineEdit.new()
	_calib_input.custom_minimum_size = Vector2(110, 34)
	_calib_input.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_calib_input.add_theme_font_override("font", UIKit.font("bold"))
	_calib_input.add_theme_font_size_override("font_size", 13)
	_calib_input.add_theme_stylebox_override("normal", UIKit.stylebox(Color(1, 1, 1, 0.92), 8, Schema.C_LINE, 1, 10, 6))
	_calib_input.add_theme_stylebox_override("focus", UIKit.stylebox(Color(1, 1, 1, 1.0), 8, Schema.C_AMBER, 1, 10, 6))
	_calib_input.add_theme_color_override("font_color", Schema.C_INK)
	_calib_input.add_theme_color_override("font_placeholder_color", Schema.C_MUTED)
	_calib_input.add_theme_color_override("caret_color", Schema.C_INK)
	_calib_input.add_theme_color_override("selection_color", Color(Schema.C_AMBER, 0.45))
	_calib_input.text_submitted.connect(func(_t: String) -> void: _apply_calibration())
	row.add_child(_calib_input)
	for unit in ["m", "ft"]:
		var ub := UIKit.compact_button(unit, unit == _calib_unit, false, 42, 12)
		ub.pressed.connect(_on_calib_unit.bind(unit))
		row.add_child(ub)
		_calib_unit_btns[unit] = ub
	v.add_child(row)
	_calib_error = UIKit.wrapped_label("", 11, Schema.C_ERROR, "bold", 320.0)
	_calib_error.visible = false
	v.add_child(_calib_error)
	var btns := UIKit.hbox(8)
	btns.add_child(UIKit.spacer())
	var cancel_b := UIKit.button("Cancel", "ghost", "sm", 12)
	cancel_b.pressed.connect(func() -> void: _cancel_calibration_dialog())
	btns.add_child(cancel_b)
	var apply_b := UIKit.button("Apply scale", "primary", "sm", 12)
	apply_b.pressed.connect(func() -> void: _apply_calibration())
	btns.add_child(apply_b)
	v.add_child(btns)


func _on_underlay_calibrate(uid: String) -> void:
	_start_underlay_calibration(uid)


func _start_underlay_calibration(uid: String) -> void:
	_close_popups()
	var pv := _find_plan_view()
	if pv == null:
		AppState.show_toast("error", "Switch to the Plan workspace to calibrate a reference.")
		return
	if not pv.underlay_calibration_picked.is_connected(_on_underlay_calibration_picked):
		pv.underlay_calibration_picked.connect(_on_underlay_calibration_picked)
	if not pv.underlay_calibration_cancelled.is_connected(_on_underlay_calibration_cancelled):
		pv.underlay_calibration_cancelled.connect(_on_underlay_calibration_cancelled)
	_underlay_panel_reopen = _underlay_panel != null and _underlay_panel.visible
	if _underlay_panel != null:
		_underlay_panel.visible = false
	if not bool(pv.begin_underlay_calibration(uid)):
		AppState.show_toast("error", "That reference is not on the active level, or was removed.")
		if _underlay_panel_reopen:
			_underlay_panel_reopen = false
			_open_underlay_panel()


func _default_calib_value(plan_d: float) -> String:
	if _calib_unit == "ft":
		return "%.2f" % (plan_d / 0.3048)
	return "%.2f" % plan_d


func _on_underlay_calibration_picked(uid: String, p1: Vector2, p2: Vector2) -> void:
	_calib_pending = {"id": uid, "p1": p1, "p2": p2}
	var plan_d := p1.distance_to(p2)
	var u: Dictionary = PlanUnderlay.find_underlay(AppState.project, uid)
	_calib_name.text = str(u.get("name", uid))
	_calib_info.text = "The two points are %.2f m apart on the plan. Type the real distance between the same two points on your drawing, then apply the scale." % plan_d
	_calib_error.visible = false
	_calib_input.text = _default_calib_value(plan_d)
	_sync_calib_unit_buttons()
	_calib_dialog.visible = true
	_position_calib_dialog()
	_calib_input.grab_focus()
	_calib_input.select_all()


func _position_calib_dialog() -> void:
	if _calib_dialog == null or not _calib_dialog.visible:
		return
	_calib_dialog.size = Vector2.ZERO
	var ms := _calib_dialog.get_combined_minimum_size()
	_calib_dialog.size = Vector2(360.0, ms.y)
	var w := get_viewport_rect().size.x
	_calib_dialog.position = Vector2(clampf(w * 0.26 - 180.0, 16.0, maxf(16.0, w - 376.0)), 96.0)


func _sync_calib_unit_buttons() -> void:
	for unit in _calib_unit_btns:
		UIKit.retint_compact(_calib_unit_btns[unit], unit == _calib_unit, false)


func _on_calib_unit(unit: String) -> void:
	if unit == _calib_unit:
		return
	_calib_unit = unit
	_sync_calib_unit_buttons()
	if not _calib_pending.is_empty():
		var p1: Vector2 = _calib_pending["p1"]
		var p2: Vector2 = _calib_pending["p2"]
		_calib_input.text = _default_calib_value(p1.distance_to(p2))
	_calib_error.visible = false
	_calib_input.grab_focus()
	_calib_input.select_all()


func _apply_calibration() -> void:
	if _calib_pending.is_empty():
		return
	var raw := _calib_input.text.strip_edges().replace(",", ".")
	var val := raw.to_float()
	if raw == "" or not raw.is_valid_float() or val <= 0.0:
		_calib_error.text = "Enter a positive number for the real distance."
		_calib_error.visible = true
		_position_calib_dialog()
		return
	var real_m := val * (0.3048 if _calib_unit == "ft" else 1.0)
	var res: Dictionary = PlanUnderlay.calibration_args(AppState.project, str(_calib_pending["id"]), _calib_pending["p1"], _calib_pending["p2"], real_m)
	if not bool(res.get("ok", false)):
		_calib_error.text = str(res.get("error", "Those points cannot be used."))
		_calib_error.visible = true
		_position_calib_dialog()
		return
	var cmd: Dictionary = AppState.dispatch_command("upsert_underlay", res["args"])
	if not bool(cmd.get("ok", false)):
		_calib_error.text = str(cmd.get("error", "The reference image could not be updated."))
		_calib_error.visible = true
		_position_calib_dialog()
		return
	var k := float(res.get("scale_applied", 1.0))
	_calib_pending = {}
	_calib_dialog.visible = false
	AppState.show_toast("success", "Reference rescaled ×%.3f" % k)
	if _underlay_panel_reopen:
		_underlay_panel_reopen = false
		_open_underlay_panel()


func _cancel_calibration_dialog() -> void:
	_calib_pending = {}
	if _calib_dialog != null:
		_calib_dialog.visible = false
	var pv := _find_plan_view()
	if pv != null and pv.has_method("cancel_underlay_calibration"):
		pv.cancel_underlay_calibration()
	if _underlay_panel_reopen:
		_underlay_panel_reopen = false
		_open_underlay_panel()


func _on_underlay_calibration_cancelled() -> void:
	## The plan view left calibration mode (Esc pressed on the plan, level changed, undo...).
	_calib_pending = {}
	if _calib_dialog != null:
		_calib_dialog.visible = false
	if _underlay_panel_reopen:
		_underlay_panel_reopen = false
		_open_underlay_panel()


# --- Export & glTF import --------------------------------------------------

func _open_export_dialog(dlg: FileDialog, default_file: String) -> void:
	var dir := ProjectSettings.globalize_path("user://exports")
	DirAccess.make_dir_recursive_absolute(dir)
	dlg.current_dir = dir
	dlg.current_file = _stamped_file(default_file)
	dlg.popup_centered()


func _do_export_dxf(path: String) -> void:
	_close_popups()
	var p := _ensure_ext(path, ".dxf")
	if p == "":
		return
	var res: Dictionary = DxfExport.export_dxf(AppState.project_snapshot(), p)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The DXF could not be exported.")))
		return
	AppState.show_toast("success", "DXF exported · %d entities · %s" % [int(res.get("entities", 0)), str(res.get("path", p)).get_file()])


func _do_export_svg(path: String) -> void:
	_close_popups()
	var p := _ensure_ext(path, ".svg")
	if p == "":
		return
	var res: Dictionary = SheetExport.export_svg(AppState.project_snapshot(), p)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The sheet could not be exported.")))
		return
	AppState.show_toast("success", "SVG sheet exported: %s" % str(res.get("path", p)).get_file())


func _do_export_html(path: String) -> void:
	_close_popups()
	var p := _ensure_ext(path, ".html")
	if p == "":
		return
	var res: Dictionary = SheetExport.export_html(AppState.project_snapshot(), p)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("error", "The sheet could not be exported.")))
		return
	AppState.show_toast("success", "HTML sheet exported: %s" % str(res.get("path", p)).get_file())


func _open_gltf_dialog() -> void:
	_close_popups()
	var dl := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if dl != "":
		_gltf_dialog.current_dir = dl
	_gltf_dialog.popup_centered()


func _do_import_gltf(path: String) -> void:
	_close_popups()
	var imp: Dictionary = GLTF.import_furniture(path)
	if not bool(imp.get("ok", false)):
		AppState.show_toast("error", str(imp.get("error", "The model could not be imported.")))
		return
	# Place it at the centre of the current Plan view (snapped to the 5 cm grid).
	var pos := Vector2(0.0, 1.0)
	var pv := _find_plan_view()
	if pv != null and pv.has_method("screen_to_world"):
		pos = pv.screen_to_world(pv.size * 0.5)
	pos = Vector2(snappedf(pos.x, 0.05), snappedf(pos.y, 0.05))
	var level: Dictionary = Schema.active_level(AppState.project, AppState.ui)
	var cmd: Dictionary = AppState.dispatch_command("place_furniture", {
		"type": "custom",
		"asset": str(imp["asset"]),
		"name": str(imp["name"]),
		"width": float(imp["width"]),
		"depth": float(imp["depth"]),
		"height": float(imp["height"]),
		"position": [pos.x, pos.y],
		"rotation": 0.0,
		"elevation": 0.0,
		"material": "oak-furniture",
		"levelId": str(level.get("id", "")),
	})
	if not bool(cmd.get("ok", false)):
		AppState.show_toast("error", str(cmd.get("error", "The model was copied but could not be placed.")))
		return
	AppState.show_toast("success", "%s placed · undo removes it" % str(imp["name"]))


# ---------------------------------------------------------------------------
# AI & MCP (Phase 4C): localhost JSON-RPC server and optional vision underlay tracing
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _mcp_server != null and bool(_mcp_server.is_running()):
		_mcp_server.poll()


func _exit_tree() -> void:
	if _mcp_server != null and bool(_mcp_server.is_running()):
		_mcp_server.stop()


func _mcp_running() -> bool:
	return _mcp_server != null and bool(_mcp_server.is_running())


func _refresh_mcp_status() -> void:
	if _mcp_btn == null:
		return
	var on := _mcp_running()
	if on:
		_mcp_btn.text = "MCP on :%d" % _mcp_port
		_mcp_btn.tooltip_text = "Localhost MCP server is running at http://127.0.0.1:%d/mcp (this computer only). Click to stop." % _mcp_port
	else:
		_mcp_btn.text = "MCP off"
		_mcp_btn.tooltip_text = "Localhost MCP / JSON-RPC server on 127.0.0.1:%d (off). Click to start it." % _mcp_port
	UIKit.retint_compact(_mcp_btn, on, true)
	if _menu_btns.has("mcp_toggle"):
		_menu_btns["mcp_toggle"].text = "MCP server  ·  %s" % (("On  ·  port %d" % _mcp_port) if on else "Off")
	if _menu_btns.has("mcp_port"):
		_menu_btns["mcp_port"].text = "MCP port  ·  %d…" % _mcp_port


func _toggle_mcp() -> void:
	_close_popups()
	if _mcp_running():
		_mcp_server.stop()
		AppState.set_ui({"mcpRunning": false, "mcpPort": _mcp_port})
		AppState.show_toast("info", "MCP server stopped. The localhost port is closed.")
		_refresh_mcp_status()
		return
	if _mcp_server == null:
		_mcp_server = MCPPServer.new()
	var res: Dictionary = _mcp_server.start(_mcp_port)
	if not bool(res.get("ok", false)):
		_refresh_mcp_status()
		AppState.show_toast("error", str(res.get("error", "The MCP server could not start.")))
		return
	AppState.set_ui({"mcpRunning": true, "mcpPort": _mcp_port})
	AppState.show_toast("success", "MCP server on http://127.0.0.1:%d/mcp — tools edit this project through the same undo stack. It is local to this computer." % _mcp_port)
	_refresh_mcp_status()


func _make_paper_card(width: float) -> PanelContainer:
	var card := PanelContainer.new()
	var sb := UIKit.stylebox(Schema.C_PAPER, 16, Color(Schema.C_LINE, 0.9), 1, 20, 16)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	card.add_theme_stylebox_override("panel", sb)
	card.visible = false
	card.z_index = 21
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size = Vector2(width, 0)
	add_child(card)
	return card


func _paper_input(placeholder: String, secret: bool = false, min_w: float = 0.0) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.secret = secret
	if min_w > 0.0:
		le.custom_minimum_size = Vector2(min_w, 34)
	le.add_theme_font_override("font", UIKit.font("regular"))
	le.add_theme_font_size_override("font_size", 12)
	le.add_theme_stylebox_override("normal", UIKit.stylebox(Color(1, 1, 1, 0.92), 8, Schema.C_LINE, 1, 10, 6))
	le.add_theme_stylebox_override("focus", UIKit.stylebox(Color(1, 1, 1, 1.0), 8, Schema.C_AMBER, 1, 10, 6))
	le.add_theme_color_override("font_color", Schema.C_INK)
	le.add_theme_color_override("font_placeholder_color", Schema.C_MUTED)
	le.add_theme_color_override("caret_color", Schema.C_INK)
	le.add_theme_color_override("selection_color", Color(Schema.C_AMBER, 0.45))
	return le


func _position_card(card: PanelContainer, width: float) -> void:
	if card == null or not card.visible:
		return
	card.size = Vector2.ZERO
	var ms := card.get_combined_minimum_size()
	card.size = Vector2(width, ms.y)
	var rect := get_viewport_rect().size
	var y := clampf(86.0, 16.0, maxf(16.0, rect.y - ms.y - 16.0))
	card.position = Vector2(clampf(rect.x * 0.5 - width * 0.5, 16.0, maxf(16.0, rect.x - width - 16.0)), y)


# --- MCP port dialog --------------------------------------------------------

func _build_mcp_port_dialog() -> void:
	_mcp_port_dialog = _make_paper_card(340.0)
	var v := UIKit.vbox(8)
	_mcp_port_dialog.add_child(v)
	v.add_child(UIKit.label("MCP SERVER", 10, Schema.C_TERRACOTTA, "bold"))
	v.add_child(UIKit.label("Localhost port", 24, Schema.C_INK, "display"))
	v.add_child(UIKit.wrapped_label("The server listens on 127.0.0.1 only. Choose a port from 1024 to 65535. If the server is running it restarts on the new port.", 12, Schema.C_INK_SOFT, "regular", 300.0))
	_mcp_port_input = _paper_input("8765", false, 120.0)
	_mcp_port_input.text = str(_mcp_port)
	_mcp_port_input.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mcp_port_input.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_mcp_port_input.text_submitted.connect(func(_t: String) -> void: _apply_mcp_port())
	v.add_child(_mcp_port_input)
	_mcp_port_error = UIKit.wrapped_label("", 11, Schema.C_ERROR, "bold", 300.0)
	_mcp_port_error.visible = false
	v.add_child(_mcp_port_error)
	var btns := UIKit.hbox(8)
	btns.add_child(UIKit.spacer())
	var cancel_b := UIKit.button("Cancel", "ghost", "sm", 12)
	cancel_b.pressed.connect(func() -> void: _cancel_mcp_port_dialog())
	btns.add_child(cancel_b)
	var apply_b := UIKit.button("Apply port", "primary", "sm", 12)
	apply_b.pressed.connect(func() -> void: _apply_mcp_port())
	btns.add_child(apply_b)
	v.add_child(btns)


func _open_mcp_port_dialog() -> void:
	_close_popups()
	if _mcp_port_dialog == null:
		return
	_mcp_port_input.text = str(_mcp_port)
	_mcp_port_error.visible = false
	_mcp_port_dialog.visible = true
	_position_mcp_port_dialog()
	_mcp_port_input.grab_focus()
	_mcp_port_input.select_all()


func _cancel_mcp_port_dialog() -> void:
	if _mcp_port_dialog != null:
		_mcp_port_dialog.visible = false


func _position_mcp_port_dialog() -> void:
	_position_card(_mcp_port_dialog, 360.0)


func _apply_mcp_port() -> void:
	var raw := _mcp_port_input.text.strip_edges()
	var port := int(raw) if raw.is_valid_int() else -1
	if port < 1024 or port > 65535:
		_mcp_port_error.text = "Enter a whole number between 1024 and 65535."
		_mcp_port_error.visible = true
		_position_mcp_port_dialog()
		return
	if port == _mcp_port:
		_cancel_mcp_port_dialog()
		return
	var was_running := _mcp_running()
	if was_running:
		_mcp_server.stop()
		var res: Dictionary = _mcp_server.start(port)
		if not bool(res.get("ok", false)):
			var back: Dictionary = _mcp_server.start(_mcp_port)
			_mcp_port_error.text = "%s Still on port %d." % [str(res.get("error", "The port could not be opened.")), _mcp_port]
			_mcp_port_error.visible = true
			_position_mcp_port_dialog()
			if not bool(back.get("ok", false)):
				AppState.set_ui({"mcpRunning": false, "mcpPort": _mcp_port})
				AppState.show_toast("error", "MCP server stopped: the new port failed and the old port could not be reopened.")
			_refresh_mcp_status()
			return
	_mcp_port = port
	_mcp_port_dialog.visible = false
	AppState.set_ui({"mcpRunning": was_running, "mcpPort": _mcp_port})
	if was_running:
		AppState.show_toast("success", "MCP server now on http://127.0.0.1:%d/mcp" % _mcp_port)
	else:
		AppState.show_toast("info", "MCP port set to %d. Turn the server on from the Menu or the MCP button." % _mcp_port)
	_refresh_mcp_status()


# --- AI vision trace dialog -------------------------------------------------

func _build_ai_dialog() -> void:
	_ai_dialog = _make_paper_card(470.0)
	var v := UIKit.vbox(8)
	_ai_dialog.add_child(v)
	v.add_child(UIKit.label("AI  ·  TRACE UNDERLAY", 10, Schema.C_TERRACOTTA, "bold"))
	v.add_child(UIKit.label("Trace a reference image", 24, Schema.C_INK, "display"))
	v.add_child(UIKit.wrapped_label("Sends the chosen reference image to a local OpenAI-compatible vision endpoint (Ollama or LM Studio). The reply is shown as a preview only — nothing changes in the project until you press Apply preview.", 12, Schema.C_INK_SOFT, "regular", 430.0))
	var presets := UIKit.hbox(6)
	presets.add_child(UIKit.label("Endpoint", 11, Schema.C_INK, "bold"))
	for pr in [["ollama", "Ollama"], ["lmstudio", "LM Studio"], ["custom", "Custom"]]:
		var pb := UIKit.compact_button(str(pr[1]), false, false, 0, 11)
		pb.pressed.connect(_on_ai_preset.bind(str(pr[0])))
		presets.add_child(pb)
		_ai_preset_btns[str(pr[0])] = pb
	presets.add_child(UIKit.spacer())
	v.add_child(presets)
	_ai_endpoint = _paper_input(VisionTrace.DEFAULT_OLLAMA_URL, false, 0.0)
	_ai_endpoint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_endpoint.text_changed.connect(func(_t: String) -> void: _sync_ai_presets())
	v.add_child(_ai_endpoint)
	var row2 := UIKit.hbox(8)
	var mcol := UIKit.vbox(2)
	mcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mcol.add_child(UIKit.label("Model", 10, Schema.C_INK_SOFT, "bold"))
	_ai_model = _paper_input(VisionTrace.DEFAULT_OLLAMA_MODEL, false, 0.0)
	_ai_model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mcol.add_child(_ai_model)
	row2.add_child(mcol)
	var kcol := UIKit.vbox(2)
	kcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kcol.add_child(UIKit.label("API key (optional)", 10, Schema.C_INK_SOFT, "bold"))
	_ai_key = _paper_input("not needed for local servers", true, 0.0)
	_ai_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kcol.add_child(_ai_key)
	row2.add_child(kcol)
	v.add_child(row2)
	var urow := UIKit.hbox(8)
	urow.add_child(UIKit.label("Reference", 11, Schema.C_INK, "bold"))
	_ai_underlay_btn = UIKit.compact_button("No reference", false, false, 0, 11)
	_ai_underlay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_underlay_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_ai_underlay_btn.tooltip_text = "Click to cycle through the reference images on the active level."
	_ai_underlay_btn.pressed.connect(_on_ai_cycle_underlay)
	urow.add_child(_ai_underlay_btn)
	v.add_child(urow)
	_ai_status = UIKit.wrapped_label("", 11, Schema.C_INK_SOFT, "regular", 430.0)
	_ai_status.visible = false
	v.add_child(_ai_status)
	_ai_error = UIKit.wrapped_label("", 11, Schema.C_ERROR, "bold", 430.0)
	_ai_error.visible = false
	v.add_child(_ai_error)
	_ai_summary = UIKit.wrapped_label("", 12, Schema.C_INK, "bold", 430.0)
	_ai_summary.visible = false
	v.add_child(_ai_summary)
	_ai_scroll = ScrollContainer.new()
	_ai_scroll.custom_minimum_size = Vector2(430, 110)
	_ai_scroll.visible = false
	_ai_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ai_preview_box = UIKit.vbox(3)
	_ai_preview_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_scroll.add_child(_ai_preview_box)
	v.add_child(_ai_scroll)
	var btns := UIKit.hbox(8)
	btns.add_child(UIKit.spacer())
	_ai_cancel_btn = UIKit.button("Close", "ghost", "sm", 12)
	_ai_cancel_btn.pressed.connect(func() -> void: _on_ai_close())
	btns.add_child(_ai_cancel_btn)
	_ai_apply_btn = UIKit.button("Apply preview", "accent", "sm", 12)
	_ai_apply_btn.disabled = true
	_ai_apply_btn.pressed.connect(func() -> void: _on_ai_apply())
	btns.add_child(_ai_apply_btn)
	_ai_trace_btn = UIKit.button("Trace", "primary", "sm", 12)
	_ai_trace_btn.pressed.connect(func() -> void: _on_ai_trace())
	btns.add_child(_ai_trace_btn)
	v.add_child(btns)


func _position_ai_dialog() -> void:
	_position_card(_ai_dialog, 470.0)


func _sync_ai_presets() -> void:
	var ep := VisionTrace.normalize_endpoint(_ai_endpoint.text) if _ai_endpoint != null else ""
	for k in _ai_preset_btns:
		var active := false
		if k == "ollama":
			active = ep == VisionTrace.DEFAULT_OLLAMA_URL
		elif k == "lmstudio":
			active = ep == VisionTrace.DEFAULT_LMSTUDIO_URL
		UIKit.retint_compact(_ai_preset_btns[k], active, false)


func _on_ai_preset(which: String) -> void:
	if which == "ollama":
		_ai_endpoint.text = VisionTrace.DEFAULT_OLLAMA_URL
		if _ai_model.text.strip_edges() == "" or _ai_model.text.strip_edges() == VisionTrace.DEFAULT_LMSTUDIO_MODEL:
			_ai_model.text = VisionTrace.DEFAULT_OLLAMA_MODEL
	elif which == "lmstudio":
		_ai_endpoint.text = VisionTrace.DEFAULT_LMSTUDIO_URL
		if _ai_model.text.strip_edges() == "" or _ai_model.text.strip_edges() == VisionTrace.DEFAULT_OLLAMA_MODEL:
			_ai_model.text = VisionTrace.DEFAULT_LMSTUDIO_MODEL
	else:
		_ai_endpoint.grab_focus()
		_ai_endpoint.select_all()
	_sync_ai_presets()


func _refresh_ai_underlays() -> void:
	_ai_underlays = []
	_ai_underlay_idx = 0
	var project: Dictionary = AppState.project
	var level: Dictionary = Schema.active_level(project, AppState.ui)
	var lid := str(level.get("id", Schema.default_level_id()))
	for u in project.get("underlays", []):
		if u is Dictionary and Schema.entity_level_id(project, "underlays", u) == lid:
			_ai_underlays.append(u)
	var saved: Dictionary = {}
	var raw_saved = AppState.ui.get("aiTrace", {})
	if raw_saved is Dictionary:
		saved = raw_saved
	var want := str(saved.get("underlayId", ""))
	for i in _ai_underlays.size():
		if str((_ai_underlays[i] as Dictionary).get("id", "")) == want:
			_ai_underlay_idx = i
			break
	_update_ai_underlay_text()


func _update_ai_underlay_text() -> void:
	if _ai_underlay_btn == null:
		return
	if _ai_underlays.is_empty():
		_ai_underlay_btn.text = "No reference image on this level"
		_ai_underlay_btn.disabled = true
		_ai_underlay_btn.tooltip_text = "Import a reference image first: Menu → Import Underlay (image)…, then calibrate it on the Plan."
		return
	_ai_underlay_btn.disabled = false
	var u: Dictionary = _ai_underlays[_ai_underlay_idx]
	var cal := "calibrated" if bool(u.get("calibrated", false)) else "not calibrated"
	_ai_underlay_btn.text = "%s  ·  %d of %d  ·  %s" % [str(u.get("name", u.get("id", "Reference"))), _ai_underlay_idx + 1, _ai_underlays.size(), cal]
	_ai_underlay_btn.tooltip_text = "Click to cycle through the reference images on the active level."


func _on_ai_cycle_underlay() -> void:
	if _ai_underlays.size() <= 1:
		return
	_ai_underlay_idx = (_ai_underlay_idx + 1) % _ai_underlays.size()
	_update_ai_underlay_text()


func _current_ai_underlay() -> Dictionary:
	if _ai_underlays.is_empty() or _ai_underlay_idx < 0 or _ai_underlay_idx >= _ai_underlays.size():
		return {}
	return _ai_underlays[_ai_underlay_idx]


func _clear_ai_preview_rows() -> void:
	if _ai_preview_box == null:
		return
	for c in _ai_preview_box.get_children():
		_ai_preview_box.remove_child(c)
		c.free()


func _fill_ai_preview_rows(res: Dictionary) -> void:
	_clear_ai_preview_rows()
	for wv in res.get("walls", []):
		var w: Dictionary = wv
		var a: Array = w.get("a", [0.0, 0.0])
		var b: Array = w.get("b", [0.0, 0.0])
		var line := "%s  ·  (%.2f, %.2f) → (%.2f, %.2f)  ·  %s" % [str(w.get("name", "Wall")), float(a[0]), float(a[1]), float(b[0]), float(b[1]), str(w.get("kind", "interior"))]
		_ai_preview_box.add_child(UIKit.label(line, 11, Schema.C_INK, "regular"))
	for ov in res.get("openings", []):
		var o: Dictionary = ov
		var oline := "%s  ·  %s on %s  ·  %.2f m wide × %.2f m" % [str(o.get("label", "Opening")), str(o.get("kind", "window")), str(o.get("wallId", "")), float(o.get("width", 0.0)), float(o.get("height", 0.0))]
		_ai_preview_box.add_child(UIKit.label(oline, 11, Schema.C_INK, "regular"))


func _ai_show_error(text: String) -> void:
	_ai_status.visible = false
	_ai_error.text = text
	_ai_error.visible = true
	_position_ai_dialog()


func _open_ai_dialog() -> void:
	_close_popups()
	if _ai_dialog == null:
		return
	var saved: Dictionary = {}
	var raw_saved = AppState.ui.get("aiTrace", {})
	if raw_saved is Dictionary:
		saved = raw_saved
	_ai_endpoint.text = str(saved.get("endpoint", VisionTrace.DEFAULT_OLLAMA_URL))
	_ai_model.text = str(saved.get("model", VisionTrace.DEFAULT_OLLAMA_MODEL))
	_ai_key.text = ""
	_ai_preview = {}
	_ai_busy = false
	_ai_error.visible = false
	_ai_status.visible = false
	_ai_summary.visible = false
	_ai_scroll.visible = false
	_ai_apply_btn.disabled = true
	_ai_trace_btn.disabled = false
	_ai_trace_btn.text = "Trace"
	_clear_ai_preview_rows()
	_sync_ai_presets()
	_refresh_ai_underlays()
	_ai_dialog.visible = true
	_position_ai_dialog()


func _on_ai_close() -> void:
	if _ai_busy:
		return
	_ai_preview = {}
	_ai_error.visible = false
	_ai_status.visible = false
	_ai_summary.visible = false
	_ai_scroll.visible = false
	_ai_apply_btn.disabled = true
	_clear_ai_preview_rows()
	if _ai_dialog != null:
		_ai_dialog.visible = false


func _on_ai_trace() -> void:
	if _ai_busy:
		return
	var endpoint := _ai_endpoint.text.strip_edges()
	if endpoint == "":
		_ai_show_error("Enter the vision endpoint URL (for example %s)." % VisionTrace.DEFAULT_OLLAMA_URL)
		return
	if not (endpoint.begins_with("http://") or endpoint.begins_with("https://")):
		_ai_show_error("The endpoint must start with http:// or https://.")
		return
	var u := _current_ai_underlay()
	if u.is_empty():
		_ai_show_error("No reference image on this level. Import one with Menu → Import Underlay (image)…, then trace it here.")
		return
	var path := str(u.get("path", ""))
	if path == "" or not FileAccess.file_exists(path):
		_ai_show_error("The reference image file was not found: %s" % (path if path != "" else "(no path)"))
		return
	_ai_busy = true
	_ai_preview = {}
	_ai_error.visible = false
	_ai_summary.visible = false
	_ai_scroll.visible = false
	_ai_apply_btn.disabled = true
	_clear_ai_preview_rows()
	_ai_trace_btn.disabled = true
	_ai_trace_btn.text = "Tracing…"
	_ai_status.text = "Sending the reference image to %s. Local models can take a while — nothing is changed in the project yet." % VisionTrace.normalize_endpoint(endpoint)
	_ai_status.visible = true
	_position_ai_dialog()
	AppState.set_ui({"aiTrace": {"endpoint": endpoint, "model": _ai_model.text.strip_edges(), "underlayId": str(u.get("id", ""))}})
	var res: Dictionary = await VisionTrace.trace(path, {"endpoint": endpoint, "model": _ai_model.text.strip_edges(), "api_key": _ai_key.text}, AppState.project_snapshot(), u)
	_ai_busy = false
	if not is_instance_valid(self) or _ai_dialog == null:
		return
	_ai_trace_btn.disabled = false
	_ai_trace_btn.text = "Trace"
	if not bool(res.get("ok", false)):
		_ai_show_error(str(res.get("error", "The trace failed.")))
		return
	_ai_preview = res
	var walls: Array = res.get("walls", [])
	var openings: Array = res.get("openings", [])
	_ai_status.visible = false
	_ai_error.visible = false
	_ai_summary.text = "Preview: %d wall%s, %d opening%s — not added yet." % [walls.size(), "" if walls.size() == 1 else "s", openings.size(), "" if openings.size() == 1 else "s"]
	_ai_summary.visible = true
	_fill_ai_preview_rows(res)
	_ai_scroll.visible = true
	_ai_apply_btn.disabled = walls.is_empty() and openings.is_empty()
	var warns: Array = res.get("warnings", [])
	if not warns.is_empty():
		var notes: PackedStringArray = PackedStringArray()
		for i in mini(3, warns.size()):
			notes.append(str(warns[i]))
		_ai_status.text = "%d note%s: %s" % [warns.size(), "" if warns.size() == 1 else "s", " ".join(notes)]
		_ai_status.visible = true
	_position_ai_dialog()


func _on_ai_apply() -> void:
	if _ai_busy or _ai_preview.is_empty():
		return
	var res: Dictionary = VisionTrace.apply_preview(_ai_preview, {})
	if not bool(res.get("ok", false)):
		_ai_show_error(str(res.get("error", "Nothing could be applied.")))
		return
	var wa := int(res.get("walls_applied", 0))
	var oa := int(res.get("openings_applied", 0))
	var errs: Array = res.get("errors", [])
	_ai_preview = {}
	_on_ai_close()
	if errs.is_empty():
		AppState.show_toast("success", "AI trace applied: %d wall%s, %d opening%s · Ctrl+Z undoes it" % [wa, "" if wa == 1 else "s", oa, "" if oa == 1 else "s"])
	else:
		AppState.show_toast("warning", "AI trace applied: %d wall(s), %d opening(s). %d item(s) skipped: %s" % [wa, oa, errs.size(), str(errs[0])])

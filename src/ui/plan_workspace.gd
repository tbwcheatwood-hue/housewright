extends Control
class_name HWPlanWorkspace
## Plan workspace overlay: oatmeal paper drawing board on the left, transparent on the right
## so the live 3D scene remains visible. All edits go through AppState commands.

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const PlanViewScript = preload("res://src/plan/plan_view.gd")
const IRCValidator = preload("res://src/core/irc_validator.gd")

const FLOOR_CYCLE := ["oak-floor", "bath-tile", "plaster"]
const FLOOR_LABELS := {"oak-floor": "Oak floor", "bath-tile": "Glazed tile", "plaster": "Stone / plaster"}
const PALETTE := [
	{"type": "sofa", "label": "Sofa"},
	{"type": "armchair", "label": "Armchair"},
	{"type": "side-table", "label": "Side table"},
	{"type": "stool", "label": "Stool"},
	{"type": "dining-chair", "label": "Dining chair"},
	{"type": "plant", "label": "Plant"},
	{"type": "rug", "label": "Rug"},
	{"type": "floor-lamp", "label": "Floor lamp"},
]
const NEW_ITEM_SPECS := {
	"sofa": {"name": "Linen sofa", "width": 2.0, "depth": 0.92, "height": 0.84, "material": "linen", "collision": true},
	"armchair": {"name": "Forest linen armchair", "width": 0.82, "depth": 0.84, "height": 0.84, "material": "linen-green", "collision": true},
	"side-table": {"name": "Oak side table", "width": 0.5, "depth": 0.5, "height": 0.55, "material": "oak-furniture", "collision": true},
	"stool": {"name": "Oak stool", "width": 0.38, "depth": 0.36, "height": 0.67, "material": "oak-furniture", "collision": true},
	"dining-chair": {"name": "Dining chair", "width": 0.46, "depth": 0.48, "height": 0.86, "material": "oak-furniture", "collision": true},
	"plant": {"name": "Potted plant", "width": 0.55, "depth": 0.55, "height": 1.4, "material": "terracotta", "collision": true},
	"rug": {"name": "Jute rug", "width": 2.4, "depth": 1.7, "height": 0.012, "material": "rug-jute", "elevation": 0.006, "collision": false},
	"floor-lamp": {"name": "Smoked steel floor lamp", "width": 0.38, "depth": 0.38, "height": 1.55, "material": "smoked-metal", "collision": true},
}

var _board: Panel
var _margin: MarginContainer
var _content: VBoxContainer
var _title_label: Label
var _subtitle_label: Label
var _area_label: Label
var _area_caption: Label
var _meta_label: Label
var _deck_label: Label
var _unit_btn: Button
var _tool_btns: Dictionary = {}
var _palette_btn: Button
var _compare_btn: Button
var _fit_btn: Button
var _undo_btn: Button
var _redo_btn: Button
var _palette_panel: PanelContainer
var _palette_btns: Dictionary = {}
var _plan_host: PanelContainer
var _plan_view: Control
var _inspector_panel: PanelContainer
var _inspector_box: VBoxContainer
var _status_row: HBoxContainer
var _status_dot: Panel
var _status_label: Label

var _message := ""
var _status_override := ""
var _status_override_error := false
var _last_hint := ""
var _last_hint_error := false
var _generation := 0
var _field_busy := false
var _palette_open := false
var _placement_type := ""
var _new_item_counter := 0
# --- IRC code-check overlay state (advisory; see src/core/irc_validator.gd).
var _irc_btn: Button
var _irc_panel: PanelContainer
var _irc_summary_label: Label
var _irc_detail_label: Label
var _irc_list: VBoxContainer
var _irc_scroll: ScrollContainer
var _irc_enabled := false
var _irc_diags: Array = []
var _irc_summary: Dictionary = {}
var _irc_selected_id := ""
# --- Split view: live 3D panel beside the plan (Phase 4B).
var _split_btn: Button
var _last_split := true


func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	AppState.project_changed.connect(_on_project_changed)
	AppState.selection_changed.connect(_on_selection_changed)
	AppState.state_changed.connect(_on_state_changed)
	AppState.workspace_changed.connect(_on_workspace_changed)
	resized.connect(_layout)
	_last_split = bool(AppState.ui.get("splitView", true))
	visible = AppState.workspace == "plan"
	call_deferred("_layout")
	call_deferred("_refresh_header")
	call_deferred("_refresh_toolbar")
	call_deferred("_refresh_inspector")
	call_deferred("_refresh_irc")


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_board = Panel.new()
	_board.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := UIKit.stylebox(Schema.C_PAPER, 18, Color(Schema.C_LINE, 0.8), 1, 0, 0)
	sb.shadow_color = Color(0.02, 0.04, 0.03, 0.32)
	sb.shadow_size = 22
	sb.shadow_offset = Vector2(0, 8)
	_board.add_theme_stylebox_override("panel", sb)
	add_child(_board)

	_margin = UIKit.margin(26, 20, 26, 12)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(_margin)
	_board.add_child(_margin)

	_content = UIKit.vbox(7)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(_content)

	# --- Header.
	var over_row := UIKit.hbox(8)
	over_row.add_child(_tracked("WOODLAND CABIN · DESIGN STUDY", 10, Schema.C_INK_SOFT, 1.6))
	over_row.add_child(UIKit.spacer())
	var edu := UIKit.tag("EDUCATION ONLY", Color(Schema.C_SAGE, 0.85), Schema.C_INK_SOFT, 10)
	edu.tooltip_text = "Design exploration and education. Not permit drawings, structural analysis or building instructions."
	over_row.add_child(edu)
	_unit_btn = UIKit.button("Units · ft", "light", "xs", 11)
	_unit_btn.tooltip_text = "Switch display units between imperial and metric. Stored geometry never changes."
	_unit_btn.pressed.connect(_on_unit_pressed)
	over_row.add_child(_unit_btn)
	_split_btn = UIKit.button("Split 3D · On", "light", "xs", 11)
	_split_btn.tooltip_text = "Show or hide the live 3D view beside the plan. Drag in the plan and the 3D view follows."
	_split_btn.pressed.connect(_on_split_pressed)
	over_row.add_child(_split_btn)
	_content.add_child(over_row)

	var title_row := UIKit.hbox(10)
	_title_label = UIKit.label("Woodland Cabin", 38, Schema.C_INK, "display")
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title_label)
	var area_box := UIKit.vbox(0)
	area_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_area_label = UIKit.label("1,035 sq ft", 28, Schema.C_INK, "display")
	_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	area_box.add_child(_area_label)
	_area_caption = _tracked("INTERIOR · DERIVED LIVE", 9, Schema.C_MUTED, 1.1)
	_area_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	area_box.add_child(_area_caption)
	title_row.add_child(area_box)
	_content.add_child(title_row)

	var sub_row := UIKit.hbox(8)
	_subtitle_label = UIKit.label("Two bedrooms · one bath · one story", 13, Schema.C_INK_SOFT, "regular")
	_subtitle_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subtitle_label.clip_text = true
	sub_row.add_child(_subtitle_label)
	_meta_label = UIKit.label("2 bed · 1 bath · 4 rooms", 11, Schema.C_MUTED, "medium")
	sub_row.add_child(_meta_label)
	_deck_label = UIKit.label("Deck 398 sq ft", 11, Schema.C_MUTED, "medium")
	sub_row.add_child(_deck_label)
	_content.add_child(sub_row)
	_content.add_child(UIKit.divider(Color(Schema.C_INK, 0.1)))

	# --- Toolbar.
	var bar := UIKit.hbox(6)
	_tool_btns["select"] = UIKit.button("Select", "light", "sm", 12)
	_tool_btns["select"].tooltip_text = "Select and drag walls, openings and furniture. R rotates furniture, Delete removes it."
	_tool_btns["select"].pressed.connect(_on_select_tool)
	bar.add_child(_tool_btns["select"])
	_tool_btns["measure"] = UIKit.button("Measure", "light", "sm", 12)
	_tool_btns["measure"].tooltip_text = "Measure between any two points in both units."
	_tool_btns["measure"].pressed.connect(_on_measure_tool)
	bar.add_child(_tool_btns["measure"])
	_palette_btn = UIKit.button("Add furniture +", "light", "sm", 12)
	_palette_btn.tooltip_text = "Open the small furniture library and click the plan to place an item."
	_palette_btn.pressed.connect(_on_palette_pressed)
	bar.add_child(_palette_btn)
	_compare_btn = UIKit.button("Compare", "light", "sm", 12)
	_compare_btn.tooltip_text = "Overlay the saved version of the plan as a dashed outline in the same view."
	_compare_btn.pressed.connect(_on_compare_pressed)
	bar.add_child(_compare_btn)
	_fit_btn = UIKit.button("Fit", "light", "sm", 12)
	_fit_btn.tooltip_text = "Fit the whole plan and deck into the board (F)."
	_fit_btn.pressed.connect(_on_fit_pressed)
	bar.add_child(_fit_btn)
	_irc_btn = UIKit.button("IRC Check", "light", "sm", 11)
	_irc_btn.tooltip_text = "Toggle the IRC residential code overlay on the plan and the findings list."
	_irc_btn.pressed.connect(_on_irc_pressed)
	bar.add_child(_irc_btn)
	bar.add_child(UIKit.spacer())
	_undo_btn = UIKit.button("Undo", "light", "sm", 11)
	_undo_btn.pressed.connect(_on_undo_pressed)
	bar.add_child(_undo_btn)
	_redo_btn = UIKit.button("Redo", "light", "sm", 11)
	_redo_btn.pressed.connect(_on_redo_pressed)
	bar.add_child(_redo_btn)
	_content.add_child(bar)

	# --- Furniture palette (hidden until requested).
	_palette_panel = UIKit.panel(Color(Schema.C_CARD, 0.92), 10, Schema.C_LINE, 1, 9, 6)
	_palette_panel.visible = false
	_palette_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var pal_row := UIKit.hbox(5)
	pal_row.add_child(_tracked("LIBRARY", 9, Schema.C_MUTED, 1.2))
	for def in PALETTE:
		var t := str(def["type"])
		var b := UIKit.button(str(def["label"]), "ghost", "xs", 11)
		b.tooltip_text = "Place a %s on the plan." % str(def["label"]).to_lower()
		b.pressed.connect(_on_palette_item.bind(t))
		_palette_btns[t] = b
		pal_row.add_child(b)
	_palette_panel.add_child(pal_row)
	_content.add_child(_palette_panel)

	# --- Plan canvas.
	_plan_host = UIKit.panel(Color(1, 0.992, 0.972, 0.32), 12, Color(Schema.C_INK, 0.08), 1, 6, 6)
	_plan_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_plan_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plan_host.custom_minimum_size = Vector2(480, 300)
	_plan_host.clip_contents = true
	_plan_view = PlanViewScript.new()
	_plan_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_plan_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plan_view.custom_minimum_size = Vector2(360, 280)
	_plan_view.place_requested.connect(_on_place_requested)
	_plan_view.placement_cancelled.connect(_on_placement_cancelled)
	_plan_view.hint_changed.connect(_on_hint_changed)
	_plan_view.irc_diagnostic_clicked.connect(_on_irc_plan_clicked)
	_plan_host.add_child(_plan_view)
	_content.add_child(_plan_host)

	# --- IRC findings panel (hidden until the toggle is on, so the default plan stays clean).
	_irc_panel = UIKit.panel(Schema.C_CARD, 12, Schema.C_LINE, 1, 12, 8)
	_irc_panel.visible = false
	_irc_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var irc_box := UIKit.vbox(4)
	_irc_panel.add_child(irc_box)
	var irc_head := UIKit.hbox(8)
	irc_head.add_child(_tracked("IRC CODE CHECK", 9, Schema.C_MUTED, 1.3))
	_irc_summary_label = UIKit.label("", 11, Schema.C_INK_SOFT, "bold")
	_irc_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_irc_summary_label.clip_text = true
	irc_head.add_child(_irc_summary_label)
	var irc_hide := UIKit.button("Hide", "ghost", "xs", 11)
	irc_hide.tooltip_text = "Turn the IRC overlay and this list off."
	irc_hide.pressed.connect(_on_irc_pressed)
	irc_head.add_child(irc_hide)
	irc_box.add_child(irc_head)
	_irc_detail_label = UIKit.wrapped_label("", 11, Schema.C_INK_SOFT, "regular")
	_irc_detail_label.max_lines_visible = 3
	_irc_detail_label.custom_minimum_size.x = 200.0
	irc_box.add_child(_irc_detail_label)
	_irc_scroll = ScrollContainer.new()
	_irc_scroll.custom_minimum_size = Vector2(0, 76)
	_irc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_irc_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_irc_scroll.focus_mode = Control.FOCUS_NONE
	_irc_list = UIKit.vbox(1)
	_irc_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_irc_scroll.add_child(_irc_list)
	irc_box.add_child(_irc_scroll)
	_content.add_child(_irc_panel)

	# --- Selection inspector strip.
	_inspector_panel = UIKit.panel(Schema.C_CARD, 12, Schema.C_LINE, 1, 12, 8)
	_inspector_panel.custom_minimum_size.y = 86
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_inspector_box = UIKit.vbox(4)
	_inspector_panel.add_child(_inspector_box)
	_content.add_child(_inspector_panel)

	# --- Status / hint line.
	_status_row = UIKit.hbox(6)
	_status_dot = Panel.new()
	_status_dot.custom_minimum_size = Vector2(6, 6)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_status_dot(Schema.C_MOSS)
	_status_row.add_child(_status_dot)
	_status_label = UIKit.label("", 11, Schema.C_MUTED, "medium")
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_row.add_child(_status_label)
	_status_row.add_child(_tracked("DESIGN EXPLORATION · NOT PERMIT DRAWINGS", 9, Color(Schema.C_MUTED, 0.85), 0.9))
	_content.add_child(_status_row)


func _layout() -> void:
	if _board == null:
		return
	var avail := maxf(280.0, size.x - 28.0)
	var split := bool(AppState.ui.get("splitView", true))
	var w: float = maxf(680.0, size.x * 0.52) if split else avail
	var h := maxf(360.0, size.y - 78.0 - 14.0)
	_board.position = Vector2(14.0, 78.0)
	_board.size = Vector2(minf(w, avail), h)


func _tracked(text: String, size_px: int, color: Color, spacing: float) -> Label:
	var fv := FontVariation.new()
	fv.base_font = UIKit.font("bold")
	fv.spacing_glyph = int(round(spacing))
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", fv)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _style_status_dot(col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_left = 3
	sb.corner_radius_bottom_right = 3
	_status_dot.add_theme_stylebox_override("panel", sb)


# ---------------------------------------------------------------------------
# Signals from AppState
# ---------------------------------------------------------------------------

func _on_project_changed(reason: String) -> void:
	_refresh_header()
	if reason != "preview":
		_message = ""
		_status_override = ""
		_refresh_inspector()
		_refresh_irc()


func _on_selection_changed() -> void:
	_message = ""
	_status_override = ""
	_refresh_inspector()


func _on_state_changed() -> void:
	var split := bool(AppState.ui.get("splitView", true))
	if split != _last_split:
		_last_split = split
		_layout()
	_refresh_toolbar()


func _on_workspace_changed(ws: String) -> void:
	visible = ws == "plan"
	if not visible:
		_message = ""
		_status_override = ""


func _on_hint_changed(text: String, is_error: bool) -> void:
	_last_hint = text
	_last_hint_error = is_error
	_status_override = ""
	_render_status()


func _render_status() -> void:
	if _status_label == null:
		return
	if _status_override != "":
		_status_label.text = _status_override
		_status_label.add_theme_color_override("font_color", Schema.C_ERROR if _status_override_error else Schema.C_INK_SOFT)
		_style_status_dot(Schema.C_ERROR if _status_override_error else Schema.C_AMBER)
		return
	_status_label.text = _last_hint
	if _last_hint_error:
		_status_label.add_theme_color_override("font_color", Schema.C_ERROR)
		_style_status_dot(Schema.C_ERROR)
	elif _last_hint.begins_with("Valid, with a note"):
		_status_label.add_theme_color_override("font_color", Schema.C_WARN)
		_style_status_dot(Schema.C_AMBER)
	else:
		_status_label.add_theme_color_override("font_color", Schema.C_MUTED)
		_style_status_dot(Schema.C_MOSS)


func _set_message(text: String, is_error: bool = true) -> void:
	_message = text
	_status_override = text
	_status_override_error = is_error
	_refresh_inspector()


# ---------------------------------------------------------------------------
# Header and toolbar refresh
# ---------------------------------------------------------------------------

func _refresh_header() -> void:
	if _area_label == null or AppState.project.is_empty():
		return
	var p: Dictionary = AppState.effective_project()
	var units := str(p.get("displayUnits", "imperial"))
	var comp: Dictionary = Geometry.compute_rooms(p)
	var beds := 0
	var baths := 0
	for r in comp.get("rooms", []):
		var nm := str(r.get("name", "")).to_lower()
		if nm.begins_with("bedroom"):
			beds += 1
		if nm.begins_with("bath"):
			baths += 1
	_title_label.text = str(p.get("name", "Untitled plan"))
	var sub := str(p.get("subtitle", ""))
	if sub == "":
		sub = "One story · single roof"
	_subtitle_label.text = sub
	_area_label.text = Geometry.format_area(float(comp["totalAreaM2"]), units)
	var preview_bad := not AppState.preview.is_empty() and not bool(AppState.preview_valid)
	_area_label.add_theme_color_override("font_color", Schema.C_ERROR if preview_bad else Schema.C_INK)
	_area_caption.text = ("PREVIEW · INVALID" if preview_bad else "INTERIOR · DERIVED LIVE")
	_meta_label.text = "%d bed%s · %d bath%s · %d room%s" % [beds, ("" if beds == 1 else "s"), baths, ("" if baths == 1 else "s"), comp.get("rooms", []).size(), ("" if comp.get("rooms", []).size() == 1 else "s")]
	_deck_label.text = "Deck %s" % Geometry.format_area(float(comp["deckAreaM2"]), units, true)
	_unit_btn.text = "Units · ft" if units == "imperial" else "Units · m"
	_unit_btn.tooltip_text = "Showing imperial. Click for metric. Stored geometry never changes." if units == "imperial" else "Showing metric. Click for imperial. Stored geometry never changes."


func _short_label(label: String) -> String:
	if label == "":
		return ""
	return label if label.length() <= 16 else label.substr(0, 15) + "…"


func _set_tool_style(btn: Button, active: bool) -> void:
	UIKit.style_button(btn, "primary" if active else "light")


func _refresh_toolbar() -> void:
	if _undo_btn == null:
		return
	var tool := "measure" if str(AppState.ui.get("planTool", "select")) == "measure" else "select"
	if str(AppState.ui.get("planTool", "")) == "":
		tool = "select"
	var placing := _placement_type != ""
	for key in _tool_btns:
		var active: bool = (tool == key) and not placing
		_set_tool_style(_tool_btns[key], active)
	_palette_btn.text = "Add furniture −" if _palette_open else "Add furniture +"
	UIKit.style_button(_palette_btn, "accent" if _palette_open else "light")
	var on := bool(AppState.ui.get("compare", false))
	_compare_btn.text = "Compare · On" if on else "Compare"
	UIKit.style_button(_compare_btn, "primary" if on else "light")
	_compare_btn.tooltip_text = "Saved version overlay is on. Click to hide it." if on else "Overlay the saved version of the plan as a dashed outline in the same view."
	var can_u: bool = AppState.can_undo()
	var can_r: bool = AppState.can_redo()
	_undo_btn.disabled = not can_u
	_redo_btn.disabled = not can_r
	var ul := _short_label(AppState.undo_label())
	var rl := _short_label(AppState.redo_label())
	_undo_btn.text = ("Undo · " + ul) if ul != "" else "Undo"
	_redo_btn.text = ("Redo · " + rl) if rl != "" else "Redo"
	_undo_btn.tooltip_text = ("Undo " + AppState.undo_label() + " (Ctrl+Z)") if can_u else "Nothing to undo"
	_redo_btn.tooltip_text = ("Redo " + AppState.redo_label() + " (Ctrl+Shift+Z)") if can_r else "Nothing to redo"
	for t in _palette_btns:
		UIKit.style_button(_palette_btns[t], "accent" if t == _placement_type else "ghost")
	var split_on := bool(AppState.ui.get("splitView", true))
	if _split_btn != null:
		_split_btn.text = "Split 3D · On" if split_on else "Split 3D · Off"
		UIKit.style_button(_split_btn, "primary" if split_on else "light")
		_split_btn.tooltip_text = "The live 3D view is docked beside the plan. Click to hide it and widen the plan." if split_on else "Click to dock the live 3D view beside the plan again."
	_refresh_header()
	_refresh_irc_button()


func _on_split_pressed() -> void:
	AppState.set_ui({"splitView": not bool(AppState.ui.get("splitView", true))})
	_layout()
	_refresh_toolbar()
	call_deferred("_refit_after_split")


func _refit_after_split() -> void:
	## State changes may also be triggered elsewhere; keep the board width in step and refit
	## the plan to the new board size after a split toggle.
	var split := bool(AppState.ui.get("splitView", true))
	if split != _last_split:
		_last_split = split
	_layout()
	if _plan_view != null and visible:
		_plan_view.fit_view()


# ---------------------------------------------------------------------------
# IRC code check (advisory findings from src/core/irc_validator.gd)
# ---------------------------------------------------------------------------

func _irc_severity_color(sev: String) -> Color:
	match sev:
		"error": return Schema.C_ERROR
		"warning": return Schema.C_WARN
	return Schema.C_MOSS


func _irc_diag_by_id(id: String) -> Dictionary:
	for d in _irc_diags:
		if d is Dictionary and str(d.get("id", "")) == id:
			return d
	return {}


func _refresh_irc() -> void:
	## Runs the validator on the committed project and hands the findings to the plan overlay.
	var project: Dictionary = AppState.effective_project()
	_irc_diags = IRCValidator.validate(project)
	_irc_summary = IRCValidator.summary(_irc_diags)
	if _irc_selected_id != "" and _irc_diag_by_id(_irc_selected_id).is_empty():
		_irc_selected_id = ""
	if _plan_view != null:
		_plan_view.set_irc_diagnostics(_irc_diags)
		_plan_view.set_irc_enabled(_irc_enabled)
	# Keep the toolbar (undo/redo, compare, IRC badge) in step with a project change.
	_refresh_toolbar()
	_refresh_irc_ui()


func _refresh_irc_button() -> void:
	if _irc_btn == null:
		return
	var errors := int(_irc_summary.get("errors", 0))
	var warnings := int(_irc_summary.get("warnings", 0))
	var infos := int(_irc_summary.get("infos", 0))
	var actionable := errors + warnings
	if _irc_enabled:
		_irc_btn.text = "IRC On · %d" % actionable
	elif actionable > 0:
		_irc_btn.text = "IRC · %d" % actionable
	else:
		_irc_btn.text = "IRC Check"
	var kind := "light"
	if _irc_enabled:
		kind = "accent"
	if errors > 0:
		kind = "danger"
	UIKit.style_button(_irc_btn, kind)
	if actionable + infos == 0:
		_irc_btn.tooltip_text = "IRC code check: no findings on this plan. Click to show the checked rules."
	else:
		var parts: Array = []
		if errors > 0:
			parts.append("%d error%s" % [errors, "" if errors == 1 else "s"])
		if warnings > 0:
			parts.append("%d warning%s" % [warnings, "" if warnings == 1 else "s"])
		if infos > 0:
			parts.append("%d note%s" % [infos, "" if infos == 1 else "s"])
		_irc_btn.tooltip_text = "IRC code check: %s. Click to %s the plan overlay and the findings list." % [", ".join(parts), "hide" if _irc_enabled else "show"]


func _refresh_irc_ui() -> void:
	if _irc_panel == null:
		return
	_irc_panel.visible = _irc_enabled
	var errors := int(_irc_summary.get("errors", 0))
	var warnings := int(_irc_summary.get("warnings", 0))
	var infos := int(_irc_summary.get("infos", 0))
	var total := int(_irc_summary.get("total", 0))
	if total == 0:
		_irc_summary_label.text = "No findings · every checked rule passes"
	else:
		var parts: Array = []
		if errors > 0:
			parts.append("%d error%s" % [errors, "" if errors == 1 else "s"])
		if warnings > 0:
			parts.append("%d warning%s" % [warnings, "" if warnings == 1 else "s"])
		if infos > 0:
			parts.append("%d note%s" % [infos, "" if infos == 1 else "s"])
		_irc_summary_label.text = "%d finding%s · %s" % [total, "" if total == 1 else "s", " · ".join(parts)]
	var sel: Dictionary = _irc_diag_by_id(_irc_selected_id) if _irc_selected_id != "" else {}
	if sel.is_empty():
		_irc_detail_label.add_theme_color_override("font_color", Schema.C_INK_SOFT)
		if total > 0:
			_irc_detail_label.text = "Advisory only: findings never block an edit. Click a finding below or a marker on the plan to see what was found and how to fix it."
		else:
			_irc_detail_label.text = "Checked: bedroom egress, hallway and door widths, door swings, stairs, kitchen work triangle and aisles, bathroom clearances. Advisory only."
	else:
		var col := _irc_severity_color(str(sel.get("severity", "info")))
		_irc_detail_label.add_theme_color_override("font_color", col)
		_irc_detail_label.text = "%s · %s — %s  Suggested fix: %s" % [str(sel.get("code_ref", "")), str(sel.get("title", "")), str(sel.get("message", "")), str(sel.get("suggested_fix", ""))]
	_irc_list_refresh()
	_render_status()


func _irc_list_refresh() -> void:
	if _irc_list == null:
		return
	for c in _irc_list.get_children():
		_irc_list.remove_child(c)
		c.queue_free()
	if not _irc_enabled:
		return
	var multi_level: bool = AppState.project.get("levels", []).size() > 1
	for d_any in _irc_diags:
		var d: Dictionary = d_any
		var did := str(d.get("id", ""))
		var sev := str(d.get("severity", "info"))
		var col := _irc_severity_color(sev)
		var line := UIKit.hbox(4)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(6, 6)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_theme_stylebox_override("panel", UIKit.stylebox(col, 3, Color.TRANSPARENT, 0, 0, 0))
		line.add_child(dot)
		var lvl_txt := ""
		if multi_level:
			var lvl: Dictionary = Schema.level_by_id(AppState.project, str(d.get("level_id", "")))
			lvl_txt = " · %s" % str(lvl.get("name", str(d.get("level_id", ""))))
		var b := UIKit.button("%s · %s%s" % [str(d.get("code_ref", "")), str(d.get("title", "")), lvl_txt], "ghost", "xs", 11)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 24)
		b.clip_text = true
		b.focus_mode = Control.FOCUS_NONE
		if did == _irc_selected_id:
			UIKit.style_button(b, "light")
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_hover_color", Schema.C_INK)
		b.add_theme_color_override("font_pressed_color", Schema.C_INK)
		b.add_theme_color_override("font_hover_pressed_color", Schema.C_INK)
		b.add_theme_color_override("font_focus_color", col)
		b.tooltip_text = "%s\nSuggested fix: %s" % [str(d.get("message", "")), str(d.get("suggested_fix", ""))]
		b.pressed.connect(_on_irc_row_pressed.bind(did))
		line.add_child(b)
		_irc_list.add_child(line)


func _on_irc_pressed() -> void:
	_irc_enabled = not _irc_enabled
	if not _irc_enabled:
		_irc_selected_id = ""
		if _plan_view != null:
			_plan_view.clear_irc_focus()
	if _plan_view != null:
		_plan_view.set_irc_diagnostics(_irc_diags)
		_plan_view.set_irc_enabled(_irc_enabled)
	_refresh_irc_button()
	_refresh_irc_ui()


func _on_irc_row_pressed(diag_id: String) -> void:
	var d: Dictionary = _irc_diag_by_id(diag_id)
	if d.is_empty():
		return
	_apply_irc_focus(d)


func _on_irc_plan_clicked(diag_id: String) -> void:
	## A marker badge on the plan was clicked (HWPlanView already highlighted it).
	var d: Dictionary = _irc_diag_by_id(diag_id)
	if d.is_empty():
		return
	_apply_irc_focus(d)


func _apply_irc_focus(d: Dictionary) -> void:
	var did := str(d.get("id", ""))
	_irc_selected_id = did
	_select_irc_entity(d)
	if _plan_view != null:
		_plan_view.focus_irc(did)
	var sev := str(d.get("severity", "info"))
	_status_override = "IRC %s · %s — %s" % [str(d.get("code_ref", "")), str(d.get("title", "")), str(d.get("message", ""))]
	_status_override_error = sev == "error"
	_message = ""
	_refresh_irc_ui()


func _select_irc_entity(d: Dictionary) -> void:
	## Selects the entity a finding is about when the plan can select it.
	var id := str(d.get("entity_id", ""))
	if id == "":
		return
	match str(d.get("entity_kind", "")):
		"wall":
			if not Geometry.find_wall(AppState.project, id).is_empty():
				AppState.set_selection("wall", id)
		"opening":
			if not Geometry.find_opening(AppState.project, id).is_empty():
				AppState.set_selection("opening", id)
		"furniture":
			if not Geometry.find_furniture(AppState.project, id).is_empty():
				AppState.set_selection("furniture", id)
		"room":
			if not Geometry.find_room(AppState.project, id).is_empty():
				AppState.set_selection("room", id)


# ---------------------------------------------------------------------------
# Toolbar and palette callbacks
# ---------------------------------------------------------------------------

func _on_select_tool() -> void:
	_on_placement_cancelled()
	_plan_view.set_tool("select")
	_refresh_toolbar()


func _on_measure_tool() -> void:
	_on_placement_cancelled()
	_plan_view.set_tool("measure")
	_refresh_toolbar()


func _on_palette_pressed() -> void:
	_palette_open = not _palette_open
	_palette_panel.visible = _palette_open
	if not _palette_open:
		_plan_view.set_tool("select")
	_refresh_toolbar()


func _on_palette_item(type: String) -> void:
	if _placement_type == type:
		_plan_view.set_tool("select")
		return
	_plan_view.set_placement_type(type)
	_placement_type = type
	_refresh_toolbar()


func _on_placement_cancelled() -> void:
	if _placement_type != "":
		_placement_type = ""
	_refresh_toolbar()


func _on_compare_pressed() -> void:
	AppState.set_ui({"compare": not bool(AppState.ui.get("compare", false))})
	_refresh_toolbar()


func _on_fit_pressed() -> void:
	_plan_view.fit_view()


func _on_undo_pressed() -> void:
	AppState.undo()


func _on_redo_pressed() -> void:
	AppState.redo()


func _on_unit_pressed() -> void:
	var units := str(AppState.project.get("displayUnits", "imperial"))
	var next := "metric" if units == "imperial" else "imperial"
	AppState.set_display_units(next)
	_refresh_header()


func _on_place_requested(type: String, pos: Vector2) -> void:
	_placement_type = ""
	var spec: Dictionary = NEW_ITEM_SPECS.get(type, {})
	if spec.is_empty():
		return
	var id := _make_unique_furniture_id(type)
	var item := {
		"id": id,
		"type": type,
		"name": str(spec.get("name", type.capitalize())),
		"position": [snappedf(pos.x, 0.0001), snappedf(pos.y, 0.0001)],
		"rotation": 0.0,
		"width": float(spec.get("width", 0.6)),
		"depth": float(spec.get("depth", 0.6)),
		"height": float(spec.get("height", 0.7)),
		"material": str(spec.get("material", "oak-furniture")),
		"elevation": float(spec.get("elevation", 0.0)),
		"collision": bool(spec.get("collision", true)),
	}
	var next: Dictionary = Geometry.add_furniture(AppState.project, item)
	var res: Dictionary = AppState.commit_project(next, "Add furniture", {"furniture": [id]})
	if bool(res.get("ok", false)):
		AppState.set_selection("furniture", id)
		AppState.show_toast("success", "%s added. Drag it, rotate with R, or edit it below." % str(item["name"]))
	else:
		_set_message(Geometry.errors_text(res.get("errors", res.get("issues", [])), 1))
		AppState.show_toast("error", _message)
	_refresh_toolbar()


func _make_unique_furniture_id(type: String) -> String:
	var existing: Dictionary = {}
	for f in AppState.project.get("furniture", []):
		existing[str(f.get("id", ""))] = true
	while true:
		_new_item_counter += 1
		var candidate := "f-%s-new-%d" % [type, _new_item_counter]
		if not existing.has(candidate):
			return candidate
	return "f-new"


# ---------------------------------------------------------------------------
# Inspector
# ---------------------------------------------------------------------------

func _on_inspector_commit(gen: int, callback: Callable) -> void:
	if gen != _generation or _field_busy:
		return
	_field_busy = true
	callback.call()
	_field_busy = false


func _refresh_inspector() -> void:
	if _inspector_box == null:
		return
	_field_busy = true
	_generation += 1
	var gen := _generation
	for c in _inspector_box.get_children():
		_inspector_box.remove_child(c)
		c.queue_free()
	var sel: Dictionary = AppState.selection
	var kind := str(sel.get("kind", ""))
	var id := str(sel.get("id", ""))
	if kind == "" or id == "":
		_add_inspector_idle()
	elif kind == "wall":
		var w: Dictionary = Geometry.find_wall(AppState.project, id)
		if w.is_empty():
			_add_inspector_idle()
		else:
			_add_inspector_wall(w, gen)
	elif kind == "opening":
		var o: Dictionary = Geometry.find_opening(AppState.project, id)
		if o.is_empty():
			_add_inspector_idle()
		else:
			_add_inspector_opening(o, gen)
	elif kind == "furniture":
		var f: Dictionary = Geometry.find_furniture(AppState.project, id)
		if f.is_empty():
			_add_inspector_idle()
		else:
			_add_inspector_furniture(f, gen)
	elif kind == "room":
		var r: Dictionary = Geometry.find_room(AppState.project, id)
		if r.is_empty():
			_add_inspector_idle()
		else:
			_add_inspector_room(r, gen)
	else:
		_add_inspector_other(kind, id)
	_field_busy = false
	_render_status()


func _clear_inspector_box() -> void:
	for c in _inspector_box.get_children():
		_inspector_box.remove_child(c)
		c.queue_free()


func _add_message_row() -> void:
	if _message == "":
		return
	var m := UIKit.wrapped_label(_message, 12, Schema.C_ERROR, "medium")
	m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m.max_lines_visible = 2
	_inspector_box.add_child(m)


func _add_inspector_idle() -> void:
	var row := UIKit.hbox(10)
	row.add_child(_tracked("INSPECTOR", 9, Schema.C_MUTED, 1.3))
	var hint := UIKit.wrapped_label("Select a wall, opening, furnishing or room label on the plan or in the 3D view. Drag an object to edit it, or type a value here. The plan is never locked.", 12, Schema.C_INK_SOFT, "regular")
	row.add_child(hint)
	_inspector_box.add_child(row)


func _add_inspector_other(kind: String, id: String) -> void:
	var row := UIKit.hbox(10)
	row.add_child(_tracked("SELECTED", 9, Schema.C_MUTED, 1.3))
	var hint := UIKit.wrapped_label("The 3D view selected %s “%s”. This board edits walls, openings, furniture and rooms." % [kind, id], 12, Schema.C_INK_SOFT, "regular")
	row.add_child(hint)
	_inspector_box.add_child(row)


func _inspector_header(tag_text: String, name_text: String, right_text: String = "", right_color: Color = Schema.C_MUTED) -> HBoxContainer:
	var row := UIKit.hbox(8)
	row.add_child(UIKit.tag(tag_text, Color(Schema.C_SAGE, 0.85), Schema.C_INK_SOFT, 9))
	var nm := UIKit.label(name_text, 15, Schema.C_INK, "bold")
	nm.clip_text = true
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(nm)
	if right_text != "":
		var rt := UIKit.label(right_text, 11, right_color, "medium")
		rt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(rt)
	return row


func _add_inspector_wall(w: Dictionary, gen: int) -> void:
	var units := str(AppState.project.get("displayUnits", "imperial"))
	var sel_id := str(w.get("id", ""))
	var name_text := str(w.get("name", sel_id))
	var right := "%.2f m thick · %.2f m high" % [float(w.get("thickness", 0.12)), float(w.get("height", 3.0))]
	_inspector_box.add_child(_inspector_header("WALL", name_text, right))
	if sel_id == "w-feature":
		var feat := UIKit.wrapped_label("Featured wall · drag it on the plan to slide the partition. Doors stay attached and room areas update live.", 11, Schema.C_INK_SOFT, "italic")
		feat.max_lines_visible = 1
		feat.clip_text = true
		_inspector_box.add_child(feat)
	_add_message_row()
	var row := UIKit.hbox(8)
	var unit_word := "ft" if units == "imperial" else "m"
	var fx := _field_box("MOVE X (%s)" % unit_word.to_upper(), _make_line_edit("", 84), 84)
	var fz := _field_box("MOVE Z (%s)" % unit_word.to_upper(), _make_line_edit("", 84), 84)
	row.add_child(fx["box"])
	row.add_child(fz["box"])
	var ex: LineEdit = fx["edit"]
	var ez: LineEdit = fz["edit"]
	ex.placeholder_text = "0"
	ez.placeholder_text = "0"
	var apply := UIKit.button("Apply", "primary", "sm", 12)
	apply.size_flags_vertical = Control.SIZE_SHRINK_END
	apply.tooltip_text = "Move the wall by ΔX and ΔZ in the current units. Enter applies."
	var cb := func() -> void: _apply_wall_fields(sel_id, ex.text, ez.text, units)
	apply.pressed.connect(func() -> void: _on_inspector_commit(gen, cb))
	row.add_child(apply)
	var note := UIKit.label("Δ offset · Enter applies · negative values allowed", 11, Schema.C_MUTED, "regular")
	note.size_flags_vertical = Control.SIZE_SHRINK_END
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.clip_text = true
	row.add_child(note)
	_bind_commit(ex, gen, cb)
	_bind_commit(ez, gen, cb)
	_inspector_box.add_child(row)


func _add_inspector_opening(o: Dictionary, gen: int) -> void:
	var units := str(AppState.project.get("displayUnits", "imperial"))
	var oid := str(o.get("id", ""))
	var kind := str(o.get("kind", "window"))
	var tag: String = str({"door": "DOOR", "window": "WINDOW", "slider": "SLIDER", "opening": "OPENING"}.get(kind, "OPENING"))
	var w: Dictionary = Geometry.find_wall(AppState.project, str(o.get("wallId", "")))
	var right := str(w.get("name", ""))
	_inspector_box.add_child(_inspector_header(tag, str(o.get("label", oid)), right))
	_add_message_row()
	var row := UIKit.hbox(6)
	var fo := _field_box("OFFSET", _make_line_edit(_fmt_len(float(o.get("offset", 0.0)), units), 76), 76)
	var fw := _field_box("WIDTH", _make_line_edit(_fmt_len(float(o.get("width", 0.0)), units), 76), 76)
	var fs := _field_box("SILL", _make_line_edit(_fmt_len(float(o.get("sill", 0.0)), units), 76), 76)
	var fh := _field_box("HEIGHT", _make_line_edit(_fmt_len(float(o.get("height", 0.0)), units), 76), 76)
	row.add_child(fo["box"])
	row.add_child(fw["box"])
	row.add_child(fs["box"])
	row.add_child(fh["box"])
	var eo: LineEdit = fo["edit"]
	var ew: LineEdit = fw["edit"]
	var es: LineEdit = fs["edit"]
	var eh: LineEdit = fh["edit"]
	var apply := UIKit.button("Apply", "primary", "sm", 12)
	apply.size_flags_vertical = Control.SIZE_SHRINK_END
	apply.tooltip_text = "Apply offset, width, sill and height. Invalid edits are explained and rejected."
	var cb := func() -> void: _apply_opening_fields(oid, eo.text, ew.text, es.text, eh.text, units)
	apply.pressed.connect(func() -> void: _on_inspector_commit(gen, cb))
	row.add_child(apply)
	var del := UIKit.button("Delete", "danger", "sm", 12)
	del.size_flags_vertical = Control.SIZE_SHRINK_END
	del.tooltip_text = "Remove this opening. Undo brings it back."
	del.pressed.connect(_delete_object.bind("opening", oid))
	row.add_child(del)
	_bind_commit(eo, gen, cb)
	_bind_commit(ew, gen, cb)
	_bind_commit(es, gen, cb)
	_bind_commit(eh, gen, cb)
	_inspector_box.add_child(row)


func _add_inspector_furniture(f: Dictionary, gen: int) -> void:
	var units := str(AppState.project.get("displayUnits", "imperial"))
	var fid := str(f.get("id", ""))
	var typ := str(f.get("type", "item"))
	var tag := typ.replace("-", " ").to_upper()
	_inspector_box.add_child(_inspector_header(tag, str(f.get("name", fid)), "Furnishing"))
	_add_message_row()
	var row := UIKit.hbox(6)
	var fx := _field_box("X POSITION", _make_line_edit(_fmt_len(float(f["position"][0]), units), 82), 82)
	var fz := _field_box("Z POSITION", _make_line_edit(_fmt_len(float(f["position"][1]), units), 82), 82)
	var fr := _field_box("ROTATION (°)", _make_line_edit(_fmt_rotation(f), 62), 62)
	row.add_child(fx["box"])
	row.add_child(fz["box"])
	row.add_child(fr["box"])
	var ex: LineEdit = fx["edit"]
	var ez: LineEdit = fz["edit"]
	var er: LineEdit = fr["edit"]
	var apply := UIKit.button("Apply", "primary", "sm", 12)
	apply.size_flags_vertical = Control.SIZE_SHRINK_END
	apply.tooltip_text = "Apply position and rotation. R on the plan rotates by 15°."
	var cb := func() -> void: _apply_furniture_fields(fid, ex.text, ez.text, er.text, units)
	apply.pressed.connect(func() -> void: _on_inspector_commit(gen, cb))
	row.add_child(apply)
	var rotate := UIKit.button("Rotate 15°", "light", "sm", 11)
	rotate.size_flags_vertical = Control.SIZE_SHRINK_END
	rotate.tooltip_text = "Rotate this item clockwise by 15 degrees."
	rotate.pressed.connect(_rotate_furniture.bind(fid))
	row.add_child(rotate)
	var del := UIKit.button("Delete", "danger", "sm", 11)
	del.size_flags_vertical = Control.SIZE_SHRINK_END
	del.tooltip_text = "Remove this furnishing. Undo brings it back."
	del.pressed.connect(_delete_object.bind("furniture", fid))
	row.add_child(del)
	_bind_commit(ex, gen, cb)
	_bind_commit(ez, gen, cb)
	_bind_commit(er, gen, cb)
	_inspector_box.add_child(row)


func _add_inspector_room(r: Dictionary, gen: int) -> void:
	var units := str(AppState.project.get("displayUnits", "imperial"))
	var rid := str(r.get("id", ""))
	var comp: Dictionary = Geometry.compute_rooms(AppState.project)
	var area_m2 := 0.0
	for cr in comp.get("rooms", []):
		if str(cr.get("id", "")) == rid:
			area_m2 = float(cr.get("areaM2", 0.0))
			break
	var right := "%s · %s" % [Geometry.format_area(area_m2, units), Geometry.format_area(area_m2, "metric" if units == "imperial" else "imperial")]
	_inspector_box.add_child(_inspector_header("ROOM", str(r.get("name", rid)), right))
	_add_message_row()
	var mat := str(r.get("floorMaterial", "oak-floor"))
	var label_text := str(FLOOR_LABELS.get(mat, mat.capitalize()))
	var row := UIKit.hbox(8)
	var floor_btn := UIKit.button("Floor · %s  ↻" % label_text, "light", "sm", 12)
	floor_btn.tooltip_text = "Click to cycle the floor finish. The room area and walls do not change."
	floor_btn.pressed.connect(_cycle_floor.bind(rid))
	row.add_child(floor_btn)
	var note := UIKit.label("Area is derived from the walls; it updates as soon as a wall moves.", 11, Schema.C_MUTED, "regular")
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.clip_text = true
	row.add_child(note)
	_inspector_box.add_child(row)


func _field_box(caption: String, edit: LineEdit, width: float) -> Dictionary:
	var box := UIKit.vbox(2)
	box.custom_minimum_size.x = width
	var cap := _tracked(caption, 9, Schema.C_MUTED, 0.8)
	box.add_child(cap)
	box.add_child(edit)
	return {"box": box, "edit": edit}


func _make_line_edit(text: String, width: float) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(width, 30)
	e.select_all_on_focus = true
	e.add_theme_font_override("font", UIKit.font("medium"))
	e.add_theme_font_size_override("font_size", 12)
	e.add_theme_color_override("font_color", Schema.C_INK)
	e.add_theme_color_override("font_selected_color", Schema.C_INK)
	e.add_theme_color_override("font_placeholder_color", Color(Schema.C_MUTED, 0.6))
	e.add_theme_color_override("caret_color", Schema.C_INK)
	e.add_theme_color_override("selection_color", Color(Schema.C_AMBER, 0.45))
	e.add_theme_stylebox_override("normal", UIKit.stylebox(Color(1, 0.995, 0.975, 1.0), 7, Schema.C_LINE, 1, 8, 4))
	e.add_theme_stylebox_override("focus", UIKit.stylebox(Color(1, 1, 0.99, 1.0), 7, Schema.C_AMBER, 2, 8, 4))
	e.add_theme_stylebox_override("read_only", UIKit.stylebox(Color(Schema.C_PAPER_DEEP, 0.7), 7, Schema.C_LINE, 1, 8, 4))
	return e


func _bind_commit(edit: LineEdit, gen: int, callback: Callable) -> void:
	edit.text_submitted.connect(func(_t: String) -> void: _on_inspector_commit(gen, callback))
	edit.focus_exited.connect(func() -> void: _on_inspector_commit(gen, callback))


func _fmt_len(metres: float, units: String) -> String:
	if units == "imperial":
		return Geometry.format_feet_inches(metres)
	return "%.2f" % metres


func _fmt_rotation(f: Dictionary) -> String:
	return "%.0f" % rad_to_deg(float(f.get("rotation", 0.0)))


func _parse_number(text: String) -> float:
	var s := text.strip_edges().replace("°", "").replace(",", ".")
	if s == "":
		return NAN
	var re := RegEx.create_from_string("^[+-]?[0-9]+(?:\\.[0-9]+)?$")
	if re.search(s) == null:
		return NAN
	return float(s)


func _commit_or_explain(next: Dictionary, label: String, affected: Dictionary) -> bool:
	_message = ""
	_status_override = ""
	var res: Dictionary = AppState.commit_project(next, label, affected)
	if not bool(res.get("ok", false)):
		var msg: String = Geometry.errors_text(res.get("errors", res.get("issues", [])), 1)
		if msg == "":
			msg = "That edit is not valid, so the last valid plan was kept."
		_message = msg
		_status_override = msg
		_status_override_error = true
		AppState.show_toast("error", msg)
		_refresh_inspector()
		return false
	_message = ""
	_status_override = ""
	_refresh_inspector()
	return true


func _apply_wall_fields(wall_id: String, tx: String, tz: String, units: String) -> void:
	var dx := 0.0
	var dz := 0.0
	if tx.strip_edges() != "":
		dx = Geometry.parse_length(tx, units)
		if is_nan(dx):
			_set_message("Enter a valid X offset, for example 0, 0.30, 350 cm or 1' 2\".")
			return
	if tz.strip_edges() != "":
		dz = Geometry.parse_length(tz, units)
		if is_nan(dz):
			_set_message("Enter a valid Z offset, for example 0, -0.35, -35 cm or -1' 2\".")
			return
	if absf(dx) + absf(dz) < 0.0005:
		_set_message("Enter a non-zero offset to move the wall.", false)
		return
	var next: Dictionary = Geometry.apply_wall_move(AppState.project, wall_id, Vector2(dx, dz))
	_commit_or_explain(next, "Move wall", {"walls": [wall_id]})


func _apply_opening_fields(opening_id: String, toff: String, twidth: String, tsill: String, theight: String, units: String) -> void:
	var off := Geometry.parse_length(toff, units)
	var wid := Geometry.parse_length(twidth, units)
	var sill := Geometry.parse_length(tsill, units)
	var hei := Geometry.parse_length(theight, units)
	if is_nan(off) or is_nan(wid) or is_nan(sill) or is_nan(hei):
		_set_message("Enter valid lengths, for example 2' 6\", 5 ft 10 in or 1.25 m.")
		return
	var next: Dictionary = Geometry.apply_opening_edit(AppState.project, opening_id, {"offset": off, "width": wid, "sill": sill, "height": hei})
	_commit_or_explain(next, "Edit opening", {"openings": [opening_id]})


func _apply_furniture_fields(furniture_id: String, tx: String, tz: String, trot: String, units: String) -> void:
	var x := Geometry.parse_length(tx, units)
	var z := Geometry.parse_length(tz, units)
	var deg := _parse_number(trot)
	if is_nan(x) or is_nan(z) or is_nan(deg):
		_set_message("Enter valid numbers. Positions use the current units; rotation is in degrees.")
		return
	var next: Dictionary = Geometry.apply_furniture_edit(AppState.project, furniture_id, {"position": [snappedf(x, 0.0001), snappedf(z, 0.0001)], "rotation": deg_to_rad(deg)})
	_commit_or_explain(next, "Edit furniture", {"furniture": [furniture_id]})


func _cycle_floor(room_id: String) -> void:
	_field_busy = true
	var cur := ""
	for r in AppState.project.get("rooms", []):
		if str(r.get("id", "")) == room_id:
			cur = str(r.get("floorMaterial", "oak-floor"))
			break
	var idx := FLOOR_CYCLE.find(cur)
	var next_mat: String = FLOOR_CYCLE[(idx + 1) % FLOOR_CYCLE.size()]
	var next: Dictionary = AppState.project.duplicate(true)
	for r in next.get("rooms", []):
		if str(r.get("id", "")) == room_id:
			r["floorMaterial"] = next_mat
			break
	_field_busy = false
	_commit_or_explain(next, "Change floor finish", {"rooms": [room_id]})


func _rotate_furniture(furniture_id: String) -> void:
	_field_busy = true
	var f: Dictionary = Geometry.find_furniture(AppState.project, furniture_id)
	if f.is_empty():
		_field_busy = false
		return
	var next: Dictionary = Geometry.apply_furniture_edit(AppState.project, furniture_id, {"rotation": float(f.get("rotation", 0.0)) + PI / 12.0})
	_field_busy = false
	_commit_or_explain(next, "Rotate furniture", {"furniture": [furniture_id]})


func _delete_object(kind: String, id: String) -> void:
	_field_busy = true
	var item: Dictionary = Geometry.find_furniture(AppState.project, id) if kind == "furniture" else Geometry.find_opening(AppState.project, id)
	if item.is_empty():
		_field_busy = false
		return
	var next: Dictionary = Geometry.remove_object(AppState.project, kind, id)
	var label := "Delete furniture" if kind == "furniture" else "Delete opening"
	var key := "furniture" if kind == "furniture" else "openings"
	_message = ""
	_status_override = ""
	var res: Dictionary = AppState.commit_project(next, label, {key: [id]})
	_field_busy = false
	if bool(res.get("ok", false)):
		AppState.clear_selection()
		AppState.show_toast("success", "%s removed. Undo brings it back." % str(item.get("name", item.get("label", "Item"))))
	else:
		_set_message(Geometry.errors_text(res.get("errors", res.get("issues", [])), 1))
		AppState.show_toast("error", _message)

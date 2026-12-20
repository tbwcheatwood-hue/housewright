extends Control
class_name HWBuildPanel
## Build View overlay: stage notes, layer modes and isolate, section plane, roof-off, notes/legend
## and the bottom construction timeline. Empty areas pass mouse input to the 3D view.

signal reveal_requested

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const Layers = preload("res://src/core/layers.gd")
const Takeoff = preload("res://src/core/takeoff.gd")
const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")
const ClashDetector = preload("res://src/core/clash_detector.gd")

const STAGE_LAYER := {
	"site": "site", "foundation": "foundation", "framing": "framing",
	"rough-ins": "services", "finishes": "envelope", "complete": "furnishings",
}
const MUTED := Color(0.86, 0.84, 0.78, 0.7)
const TEXT := Color(0.94, 0.93, 0.88, 0.95)
const LEFT_W := 352.0
const RIGHT_W := 316.0
const BOM_SCROLL_H := 318.0
const BOM_NOTE := "Prices are editable placeholder estimates, not quotes. Lumber pieces are rounded up to even-foot stock; quantities come from the generated framing members and the project geometry."

var _syncing := false
var _left_panel: PanelContainer
var _left_scroll: ScrollContainer
var _right_panel: PanelContainer
var _timeline: PanelContainer

var _stage_num: Label
var _title: Label
var _cue: Label
var _body: Label
var _layer_btns: Dictionary = {}
var _section_btn: Button
var _axis_btns: Dictionary = {}
var _section_slider: HSlider
var _section_val: Label
var _pin_btn: Button
var _roof_btn: Button
var _reveal_btn: Button
var _mode_btns: Dictionary = {}
var _mode_note: Label
var _legend_btn: Button

# --- MEP sub-layers and clash check (Phase 3C).
var _mep_btns: Dictionary = {}
var _clash_btn: Button
var _clash_label: Label
var _clash_detail: Label
var _clash_list: VBoxContainer
var _elec_label: Label
var _clash_diags: Array = []
var _clash_sig: String = ""
var _clash_detail_id: String = ""

var _note_dot: Panel
var _note_title: Label
var _note_tag: Label
var _note_role: Label
var _note_body: Label
var _all_layer_dots: Dictionary = {}
var _all_layer_names: Dictionary = {}

var _play_btn: Button
var _step_back_btn: Button
var _step_fwd_btn: Button
var _stage_now: Label
var _pct_label: Label
var _scrub: HSlider
var _chip_btns: Array = []
var _timeline_note: Label

# --- BOM & Cost tab (Phase 2A).
var _bom_open: bool = false
var _bom_mode: String = "items"
var _tab_seq_btn: Button
var _tab_bom_btn: Button
var _seq_box: VBoxContainer
var _bom_box: VBoxContainer
var _bom_total_label: Label
var _bom_delta_label: Label
var _bom_meta_label: Label
var _bom_warning_label: Label
var _bom_note_label: Label
var _waste_edit: LineEdit
var _sheet_waste_edit: LineEdit
var _bom_scroll: ScrollContainer
var _bom_list: VBoxContainer
var _bom_btn_row: HBoxContainer
var _bom_price_row: HBoxContainer
var _prices_btn: Button
var _waste_pct: float = 7.0
var _sheet_waste_pct: float = 10.0
var _takeoff_override_path: String = ""
var _takeoff_cache: Dictionary = {}
var _takeoff_prev: Dictionary = {}
var _takeoff_delta: Dictionary = {}
var _takeoff_dirty: bool = true
var _takeoff_scheduled: bool = false
var _bom_prices: Dictionary = {}
var _price_edits: Dictionary = {}

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_left()
	_build_right()
	_build_timeline()
	AppState.state_changed.connect(_refresh)
	AppState.build_changed.connect(_refresh)
	AppState.workspace_changed.connect(_on_workspace)
	AppState.project_changed.connect(_on_project_changed)
	resized.connect(_layout)
	_refresh()
	call_deferred("_refresh_deferred")

func _refresh_deferred() -> void:
	_refresh()
	_layout()

func _on_workspace(_ws: String) -> void:
	_refresh()
	if _ws == "build" and _bom_open and _bom_mode == "items" and _takeoff_dirty:
		_schedule_takeoff()

# ---------------------------------------------------------------------------
# Build UI
# ---------------------------------------------------------------------------

func _caption(text: String) -> Label:
	return UIKit.label(text, 10, Color(0.88, 0.86, 0.8, 0.55), "bold")

func _dot(color: Color, sz: float = 9.0) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(sz, sz)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", UIKit.stylebox(color, int(sz), Color.TRANSPARENT, 0, 0, 0))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func _build_left() -> void:
	_left_panel = UIKit.glass_panel(18, 15, 18)
	add_child(_left_panel)
	# The left panel content can grow (MEP rows, clash list, BOM); scroll it when it does not
	# fit the window height instead of letting it run past the bottom of the screen.
	_left_scroll = ScrollContainer.new()
	_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_left_panel.add_child(_left_scroll)
	var outer := UIKit.vbox(7)
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_scroll.add_child(outer)
	var tab_row := UIKit.hbox(5)
	_tab_seq_btn = UIKit.compact_button("Sequence", true, true, 92, 11)
	_tab_seq_btn.custom_minimum_size = Vector2(92, 28)
	_tab_seq_btn.tooltip_text = "Construction sequence: stages, layers, section plane and timeline."
	_tab_seq_btn.pressed.connect(_on_tab_pressed.bind("sequence"))
	tab_row.add_child(_tab_seq_btn)
	_tab_bom_btn = UIKit.compact_button("BOM & Cost", false, true, 98, 11)
	_tab_bom_btn.custom_minimum_size = Vector2(98, 28)
	_tab_bom_btn.tooltip_text = "Live quantity takeoff and estimate from the generated framing members and the project geometry."
	_tab_bom_btn.pressed.connect(_on_tab_pressed.bind("bom"))
	tab_row.add_child(_tab_bom_btn)
	tab_row.add_child(UIKit.spacer())
	tab_row.add_child(UIKit.tag("EDUCATION ONLY", Color(Schema.C_SAGE, 0.9), Schema.C_INK_SOFT, 9))
	outer.add_child(tab_row)
	_seq_box = UIKit.vbox(7)
	outer.add_child(_seq_box)
	var v: VBoxContainer = _seq_box
	var title_row := UIKit.hbox(10)
	_stage_num = UIKit.label("06 / 06", 13, Schema.C_AMBER, "bold")
	_stage_num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_stage_num)
	_title = UIKit.label("Complete", 27, TEXT, "display")
	title_row.add_child(_title)
	v.add_child(title_row)
	_cue = UIKit.label("", 11, Schema.C_AMBER, "bold")
	v.add_child(_cue)
	_body = UIKit.wrapped_label("", 12, Color(0.9, 0.88, 0.82, 0.86), "regular", LEFT_W - 36.0)
	v.add_child(_body)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))

	v.add_child(_caption("LAYERS  ·  SHOW / GHOST / HIDE / ISOLATE"))
	for lid in Schema.LAYER_IDS:
		var row := UIKit.hbox(4)
		var lc: Color = Schema.LAYER_COLORS.get(lid, Schema.C_MOSS)
		row.add_child(_dot(lc, 9.0))
		var name_l := UIKit.label(str(Schema.LAYER_LABELS.get(lid, lid)), 12, TEXT, "bold")
		name_l.custom_minimum_size.x = 86
		name_l.clip_text = true
		if Layers.is_illustrative(lid):
			name_l.tooltip_text = "%s is an illustrative overlay, not engineered construction information." % str(Schema.LAYER_LABELS.get(lid, lid))
		row.add_child(name_l)
		row.add_child(UIKit.spacer())
		var btns := {}
		for spec in [["show", "Show"], ["ghost", "Ghost"], ["hide", "Hide"], ["iso", "Iso"]]:
			var key := str(spec[0])
			var b := UIKit.compact_button(str(spec[1]), false, true, 38.0, 10)
			b.custom_minimum_size = Vector2(40.0 if key != "iso" else 32.0, 24.0)
			b.tooltip_text = _layer_tip(str(Schema.LAYER_LABELS.get(lid, lid)), key)
			if key == "iso":
				b.pressed.connect(_on_iso.bind(lid))
			else:
				b.pressed.connect(_on_layer_mode.bind(lid, key))
			row.add_child(b)
			btns[key] = b
		_layer_btns[lid] = btns
		v.add_child(row)
	# MEP sub-layers under the Services layer.
	var mep_box := UIKit.vbox(3)
	for sys in Layers.MEP_LAYERS:
		var mrow := UIKit.hbox(4)
		var lead := UIKit.label("–", 10, MUTED, "regular")
		lead.custom_minimum_size.x = 12.0
		lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		mrow.add_child(lead)
		mrow.add_child(_dot(_mep_color(str(sys)), 7.0))
		var ml := UIKit.label(Layers.mep_label(str(sys)), 11, TEXT, "medium")
		ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ml.tooltip_text = Layers.mep_info(str(sys))
		mrow.add_child(ml)
		var mb := UIKit.compact_button("On", false, true, 44.0, 10)
		mb.custom_minimum_size = Vector2(46.0, 22.0)
		mb.tooltip_text = "Show or hide %s in the 3D view." % Layers.mep_label(str(sys))
		mb.pressed.connect(_on_mep_toggle.bind(str(sys)))
		mrow.add_child(mb)
		_mep_btns[str(sys)] = mb
		mep_box.add_child(mrow)
	v.add_child(mep_box)

	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("SECTION PLANE"))
	var sec_row := UIKit.hbox(5)
	_section_btn = UIKit.compact_button("Section · Off", false, true, 0.0, 11)
	_section_btn.custom_minimum_size = Vector2(0, 30)
	_section_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_section_btn.tooltip_text = "Clip the house with a movable section plane. Finished layers and peeled (illustrative) layers stay on opposite sides."
	_section_btn.pressed.connect(_on_section_toggle)
	sec_row.add_child(_section_btn)
	for ax in [["x", "Axis X"], ["z", "Axis Z"]]:
		var ab := UIKit.compact_button(str(ax[1]), false, true, 0.0, 11)
		ab.custom_minimum_size = Vector2(0, 30)
		ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ab.pressed.connect(_on_axis.bind(str(ax[0])))
		sec_row.add_child(ab)
		_axis_btns[str(ax[0])] = ab
	v.add_child(sec_row)
	var sec_val_row := UIKit.hbox(6)
	sec_val_row.add_child(UIKit.label("Plane position", 10, MUTED, "bold"))
	sec_val_row.add_child(UIKit.spacer())
	_section_val = UIKit.label("x = -1.20 m", 11, TEXT, "bold")
	sec_val_row.add_child(_section_val)
	v.add_child(sec_val_row)
	_section_slider = HSlider.new()
	_section_slider.min_value = -7.5
	_section_slider.max_value = 8.5
	_section_slider.step = 0.05
	_section_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.slider_style(_section_slider, true)
	_section_slider.value_changed.connect(_on_section_slide)
	v.add_child(_section_slider)
	var sec_row2 := UIKit.hbox(5)
	_pin_btn = UIKit.compact_button("Pin section · Off", false, true, 0.0, 11)
	_pin_btn.custom_minimum_size = Vector2(0, 30)
	_pin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pin_btn.tooltip_text = "Keep this section position when you switch workspaces or change stage."
	_pin_btn.pressed.connect(_on_pin)
	sec_row2.add_child(_pin_btn)
	_roof_btn = UIKit.compact_button("Roof-off · Off", false, true, 0.0, 11)
	_roof_btn.custom_minimum_size = Vector2(0, 30)
	_roof_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roof_btn.tooltip_text = "Hide the roof and ceilings in 3D only. The plan and the project are unchanged."
	_roof_btn.pressed.connect(_on_roof_toggle)
	sec_row2.add_child(_roof_btn)
	v.add_child(sec_row2)
	_reveal_btn = UIKit.button("Watch the reveal", "accent", "md", 13)
	_reveal_btn.custom_minimum_size.y = 38
	_reveal_btn.tooltip_text = "Fixed deck camera, golden-hour light: the section plane sweeps west across the house to reveal the finished rooms against the exposed frame."
	_reveal_btn.pressed.connect(func() -> void: reveal_requested.emit())
	v.add_child(_reveal_btn)

	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("TIMELINE MODE"))
	var mode_row := UIKit.hbox(5)
	for m in [["tour", "Tour"], ["inspection", "Inspection"]]:
		var mb := UIKit.compact_button(str(m[1]), false, true, 0.0, 11)
		mb.custom_minimum_size = Vector2(0, 30)
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.tooltip_text = "Tour blends layers in continuously as the timeline advances." if str(m[0]) == "tour" else "Inspection snaps to exact stage stops and shows ghost layers solid."
		mb.pressed.connect(_on_mode.bind(str(m[0])))
		mode_row.add_child(mb)
		_mode_btns[str(m[0])] = mb
	v.add_child(mode_row)
	_mode_note = UIKit.wrapped_label("", 10, MUTED, "regular", LEFT_W - 36.0)
	v.add_child(_mode_note)
	_legend_btn = UIKit.compact_button("Layer notes & legend · On", false, true, 0.0, 11)
	_legend_btn.custom_minimum_size = Vector2(0, 28)
	_legend_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_legend_btn.pressed.connect(_on_legend_toggle)
	v.add_child(_legend_btn)

	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("MEP CHECK  ·  CLASHES & ELECTRICAL"))
	var clash_row := UIKit.hbox(6)
	_clash_btn = UIKit.compact_button("Clash overlay · Off", false, true, 0.0, 11)
	_clash_btn.custom_minimum_size = Vector2(0, 28)
	_clash_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clash_btn.tooltip_text = "Highlight MEP clashes on the plan and in the 3D view. Clashes are advisory design checks, not code approval."
	_clash_btn.pressed.connect(_on_clash_toggle)
	clash_row.add_child(_clash_btn)
	_clash_label = UIKit.label("Off", 11, MUTED, "bold")
	_clash_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_clash_label.mouse_filter = Control.MOUSE_FILTER_PASS
	clash_row.add_child(_clash_label)
	v.add_child(clash_row)
	_elec_label = UIKit.wrapped_label("", 10, MUTED, "regular", LEFT_W - 36.0)
	v.add_child(_elec_label)
	_clash_list = UIKit.vbox(3)
	v.add_child(_clash_list)
	_clash_detail = UIKit.wrapped_label("", 10, Schema.C_AMBER, "regular", LEFT_W - 36.0)
	_clash_detail.visible = false
	v.add_child(_clash_detail)
	_build_bom(outer)

func _mep_color(system: String) -> Color:
	match system:
		"electrical": return Color(0.83, 0.62, 0.3, 1.0)
		"plumbing": return Color(0.31, 0.55, 0.74, 1.0)
		"hvac": return Color(0.33, 0.55, 0.42, 1.0)
	return Schema.C_MOSS

func _layer_tip(label: String, key: String) -> String:
	match key:
		"ghost": return "Ghost %s: shown as a cool dithered overlay so it reads against solid layers." % label
		"hide": return "Hide %s in this view." % label
		"iso": return "Isolate %s: hide every other layer. Click again to leave isolation." % label
		_: return "Show %s normally." % label

# ---------------------------------------------------------------------------
# BOM & Cost tab (Phase 2A)
# ---------------------------------------------------------------------------

func _style_edit(le: LineEdit, width: float = 56.0) -> void:
	le.custom_minimum_size = Vector2(width, 26)
	le.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	le.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	le.select_all_on_focus = true
	le.add_theme_font_override("font", UIKit.font("regular"))
	le.add_theme_font_size_override("font_size", 11)
	le.add_theme_color_override("font_color", TEXT)
	le.add_theme_color_override("caret_color", Schema.C_AMBER)
	le.add_theme_color_override("font_placeholder_color", MUTED)
	le.add_theme_stylebox_override("normal", UIKit.stylebox(Color(1, 1, 1, 0.07), 6, Color(1, 1, 1, 0.16), 1, 6, 3))
	le.add_theme_stylebox_override("focus", UIKit.stylebox(Color(1, 1, 1, 0.1), 6, Schema.C_AMBER, 1, 6, 3))

func _fmt_pct(v: float) -> String:
	if absf(v - round(v)) < 0.05:
		return "%d" % int(round(v))
	return "%.1f" % v

func _fmt_int(n: int) -> String:
	## 12345 -> "12,345"
	var digits: String = str(absi(n))
	var out: String = ""
	var count: int = 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if n < 0 else "") + out

func _build_bom(outer: VBoxContainer) -> void:
	_bom_box = UIKit.vbox(6)
	_bom_box.visible = false
	outer.add_child(_bom_box)
	var bx: VBoxContainer = _bom_box
	bx.add_child(_caption("BOM & COST  ·  LIVE TAKEOFF & ESTIMATE"))
	var total_row := UIKit.hbox(8)
	_bom_total_label = UIKit.label("—", 27, TEXT, "display")
	total_row.add_child(_bom_total_label)
	total_row.add_child(UIKit.spacer())
	_bom_delta_label = UIKit.label("", 11, MUTED, "bold")
	_bom_delta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bom_delta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_bom_delta_label.mouse_filter = Control.MOUSE_FILTER_PASS
	total_row.add_child(_bom_delta_label)
	bx.add_child(total_row)
	_bom_meta_label = UIKit.wrapped_label("", 10, MUTED, "regular", LEFT_W - 36.0)
	bx.add_child(_bom_meta_label)
	_bom_warning_label = UIKit.wrapped_label("", 10, Schema.C_AMBER, "regular", LEFT_W - 36.0)
	_bom_warning_label.visible = false
	bx.add_child(_bom_warning_label)
	var waste_row := UIKit.hbox(5)
	waste_row.add_child(UIKit.label("Waste %", 10, MUTED, "bold"))
	waste_row.add_child(UIKit.label("lumber", 10, MUTED, "regular"))
	_waste_edit = LineEdit.new()
	_style_edit(_waste_edit, 44.0)
	_waste_edit.text = _fmt_pct(_waste_pct)
	_waste_edit.tooltip_text = "Lumber waste allowance in percent. Pieces are rounded up after waste is added."
	_waste_edit.text_submitted.connect(_on_waste_submitted.bind(true))
	_waste_edit.focus_exited.connect(_on_waste_focus_lost.bind(true))
	waste_row.add_child(_waste_edit)
	waste_row.add_child(UIKit.label("sheets & finishes", 10, MUTED, "regular"))
	_sheet_waste_edit = LineEdit.new()
	_style_edit(_sheet_waste_edit, 44.0)
	_sheet_waste_edit.text = _fmt_pct(_sheet_waste_pct)
	_sheet_waste_edit.tooltip_text = "Waste allowance for sheet goods, roofing and flooring, in percent."
	_sheet_waste_edit.text_submitted.connect(_on_waste_submitted.bind(false))
	_sheet_waste_edit.focus_exited.connect(_on_waste_focus_lost.bind(false))
	waste_row.add_child(_sheet_waste_edit)
	waste_row.add_child(UIKit.spacer())
	bx.add_child(waste_row)
	_bom_scroll = ScrollContainer.new()
	_bom_scroll.custom_minimum_size = Vector2(LEFT_W - 36.0, BOM_SCROLL_H)
	_bom_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bom_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_bom_scroll.follow_focus = true
	_bom_scroll.add_theme_stylebox_override("panel", UIKit.stylebox(Color(0, 0, 0, 0.18), 10, Color(1, 1, 1, 0.06), 1, 8, 7))
	bx.add_child(_bom_scroll)
	_bom_list = UIKit.vbox(4)
	_bom_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bom_scroll.add_child(_bom_list)
	_bom_btn_row = UIKit.hbox(5)
	var csv_btn := UIKit.compact_button("Export CSV", false, true, 0.0, 11)
	csv_btn.custom_minimum_size = Vector2(0, 30)
	csv_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	csv_btn.tooltip_text = "Write the line items to a CSV file in the Housewright exports folder."
	csv_btn.pressed.connect(_on_export_bom.bind("csv"))
	_bom_btn_row.add_child(csv_btn)
	var json_btn := UIKit.compact_button("Export JSON", false, true, 0.0, 11)
	json_btn.custom_minimum_size = Vector2(0, 30)
	json_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	json_btn.tooltip_text = "Write the full takeoff (line items, totals, assumptions) to a JSON file."
	json_btn.pressed.connect(_on_export_bom.bind("json"))
	_bom_btn_row.add_child(json_btn)
	_prices_btn = UIKit.compact_button("Edit prices", false, true, 0.0, 11)
	_prices_btn.custom_minimum_size = Vector2(0, 30)
	_prices_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prices_btn.tooltip_text = "Edit the unit price catalog. Only changed prices are saved to your user override file."
	_prices_btn.pressed.connect(_on_toggle_prices)
	_bom_btn_row.add_child(_prices_btn)
	bx.add_child(_bom_btn_row)
	_bom_price_row = UIKit.hbox(5)
	_bom_price_row.visible = false
	var save_btn := UIKit.compact_button("Save prices", true, true, 0.0, 11)
	save_btn.custom_minimum_size = Vector2(0, 30)
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.tooltip_text = "Save the changed prices to your user override file and recalculate."
	save_btn.pressed.connect(_on_save_prices)
	_bom_price_row.add_child(save_btn)
	var back_btn := UIKit.compact_button("Back to BOM", false, true, 0.0, 11)
	back_btn.custom_minimum_size = Vector2(0, 30)
	back_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_btn.pressed.connect(_on_toggle_prices)
	_bom_price_row.add_child(back_btn)
	bx.add_child(_bom_price_row)
	_bom_note_label = UIKit.wrapped_label(BOM_NOTE, 9, Color(0.85, 0.82, 0.76, 0.55), "regular", LEFT_W - 36.0)
	bx.add_child(_bom_note_label)

func _on_tab_pressed(tab: String) -> void:
	_bom_open = tab == "bom"
	_bom_mode = "items"
	_refresh()
	if _bom_open:
		_update_bom_summary()
		_rebuild_bom_list()
		if _takeoff_dirty or _takeoff_cache.is_empty():
			_schedule_takeoff()
	_layout()

func _on_project_changed(reason: String) -> void:
	if reason == "preview":
		return
	_clash_sig = ""
	_clash_diags = []
	if reason == "load":
		_takeoff_cache = {}
		_takeoff_prev = {}
		_takeoff_delta = {}
		_bom_prices = {}
		_bom_mode = "items"
	elif not _takeoff_cache.is_empty():
		_takeoff_prev = _takeoff_cache
	_takeoff_dirty = true
	if _bom_open and AppState.workspace == "build" and _bom_mode == "items":
		_schedule_takeoff()

func _schedule_takeoff() -> void:
	if _takeoff_scheduled:
		return
	_takeoff_scheduled = true
	if _bom_note_label != null and not _takeoff_cache.is_empty():
		_bom_note_label.text = "Recalculating takeoff…"
	call_deferred("_compute_takeoff_now")

func _compute_takeoff_now() -> void:
	_takeoff_scheduled = false
	if not _bom_open or AppState.workspace != "build" or _bom_mode != "items":
		return
	if not _takeoff_dirty and not _takeoff_cache.is_empty():
		return
	var opts: Dictionary = {
		"waste_pct": _waste_pct,
		"sheet_waste_pct": _sheet_waste_pct,
		"override_path": _takeoff_override_path,
	}
	var t: Dictionary = Takeoff.compute(AppState.project, opts)
	_takeoff_cache = t
	_takeoff_dirty = false
	_takeoff_delta = {}
	if not _takeoff_prev.is_empty():
		_takeoff_delta = Takeoff.diff(_takeoff_prev, _takeoff_cache)
	_takeoff_prev = {}
	_bom_note_label.text = BOM_NOTE
	_update_bom_summary()
	if _bom_mode == "items":
		_rebuild_bom_list()
	_layout()

func _bom_currency() -> String:
	return str(_takeoff_cache.get("totals", {}).get("currency", "USD"))

func _update_bom_summary() -> void:
	if _bom_total_label == null:
		return
	if _takeoff_cache.is_empty():
		_bom_total_label.text = "—"
		_bom_delta_label.text = ""
		_bom_delta_label.tooltip_text = ""
		_bom_meta_label.text = ""
		_bom_warning_label.visible = false
		return
	var totals: Dictionary = _takeoff_cache.get("totals", {})
	var meta: Dictionary = _takeoff_cache.get("meta", {})
	var cur: String = _bom_currency()
	_bom_total_label.text = Takeoff.format_money(float(totals.get("cost", 0.0)), cur)
	var d: Dictionary = _takeoff_delta
	_bom_delta_label.tooltip_text = ""
	if d.is_empty() or not bool(d.get("changed", false)):
		_bom_delta_label.text = "No change since last edit"
		_bom_delta_label.add_theme_color_override("font_color", MUTED)
	else:
		var delta: float = float(d.get("cost_delta", 0.0))
		if absf(delta) < 0.005:
			_bom_delta_label.text = "Quantities changed, cost unchanged"
			_bom_delta_label.add_theme_color_override("font_color", Schema.C_AMBER)
		else:
			var sign_str: String = "+" if delta > 0.0 else "−"
			_bom_delta_label.text = "%s%s since last edit" % [sign_str, Takeoff.format_money(absf(delta), cur)]
			_bom_delta_label.add_theme_color_override("font_color", Schema.C_AMBER if delta > 0.0 else Schema.C_OK)
		var lines: Array[String] = []
		for dd in d.get("qty_deltas", []):
			if dd is Dictionary and lines.size() < 10:
				var qd: Dictionary = dd
				var unit_txt: String = str(qd.get("unit", ""))
				var cdelta: float = float(qd.get("delta_cost", 0.0))
				lines.append("%s: %s → %s (%s%s)" % [
					str(qd.get("label", qd.get("key", ""))),
					Takeoff.format_qty(float(qd.get("qty_prev", 0.0)), unit_txt),
					Takeoff.format_qty(float(qd.get("qty", 0.0)), unit_txt),
					"+" if cdelta >= 0.0 else "−",
					Takeoff.format_money(absf(cdelta), cur),
				])
		_bom_delta_label.tooltip_text = "\n".join(lines)
	var waste_note: String = ""
	if float(meta.get("stud_oc_mm", 0.0)) > 0.0:
		waste_note = " · studs %.1f in o.c." % (float(meta["stud_oc_mm"]) / 25.4)
	_bom_meta_label.text = "%d members · %s bf · %.1f m³ concrete · %d line items%s" % [
		int(meta.get("member_count", 0)),
		_fmt_int(int(round(float(meta.get("board_feet", 0.0))))),
		float(meta.get("concrete_m3", 0.0)),
		int(meta.get("section_count", 0)),
		waste_note,
	]
	var warn: String = str(meta.get("prices_warning", ""))
	_bom_warning_label.visible = warn != ""
	_bom_warning_label.text = warn

func _bom_row(left_title: String, left_sub: String, right_value: String, tip: String, value_color: Color = TEXT) -> Control:
	var row := UIKit.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.tooltip_text = tip
	var left := UIKit.vbox(0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UIKit.label(left_title, 11, TEXT, "bold")
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(t)
	var s := UIKit.label(left_sub, 9, MUTED, "regular")
	s.clip_text = true
	s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(s)
	row.add_child(left)
	var rv := UIKit.label(right_value, 11, value_color, "bold")
	rv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rv.custom_minimum_size.x = 74
	row.add_child(rv)
	return row

func _bom_group_header(text: String, total_text: String) -> Control:
	var row := UIKit.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UIKit.label(text.to_upper(), 9, Schema.C_AMBER, "bold")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	var r := UIKit.label(total_text, 10, Schema.C_AMBER, "bold")
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(r)
	return row

func _clear_bom_list() -> void:
	for c in _bom_list.get_children():
		_bom_list.remove_child(c)
		c.free()
	_price_edits.clear()

func _rebuild_bom_list() -> void:
	if _bom_list == null:
		return
	_clear_bom_list()
	_bom_btn_row.visible = _bom_mode == "items"
	_bom_price_row.visible = _bom_mode == "prices"
	_prices_btn.text = "Edit prices"
	if _bom_mode == "prices":
		_build_price_editor()
		return
	if _takeoff_cache.is_empty():
		_bom_list.add_child(UIKit.wrapped_label("Calculating takeoff…", 11, MUTED, "regular", LEFT_W - 56.0))
		return
	var sections: Array = _takeoff_cache.get("sections", [])
	var by_group: Dictionary = _takeoff_cache.get("totals", {}).get("by_group", {})
	var cur: String = _bom_currency()
	if sections.is_empty():
		_bom_list.add_child(UIKit.wrapped_label("No measurable members in this project yet. Add walls and openings to see a takeoff.", 11, MUTED, "regular", LEFT_W - 56.0))
		return
	var cur_group: String = ""
	for sv in sections:
		if not (sv is Dictionary):
			continue
		var s: Dictionary = sv
		var g: String = str(s.get("group", ""))
		if g != cur_group:
			cur_group = g
			_bom_list.add_child(_bom_group_header(str(Takeoff.GROUP_LABELS.get(g, g)), Takeoff.format_money(float(by_group.get(g, 0.0)), cur)))
		var unit: String = str(s.get("unit", ""))
		var qty_txt: String = "%s → %s" % [Takeoff.format_qty(float(s.get("qty", 0.0)), unit), Takeoff.format_qty(float(s.get("qty_with_waste", 0.0)), unit)]
		var sub: String = "%s @ %s each" % [qty_txt, Takeoff.format_money(float(s.get("unit_price", 0.0)), cur)]
		if float(s.get("waste_pct", 0.0)) > 0.0:
			sub += " · +%s%% waste" % _fmt_pct(float(s.get("waste_pct", 0.0)))
		var note: String = str(s.get("note", ""))
		if note != "":
			sub += note
		var tip: String = "%s\n%s" % [str(s.get("label", "")), sub]
		_bom_list.add_child(_bom_row(str(s.get("label", "")), sub, Takeoff.format_money(float(s.get("line_total", 0.0)), cur), tip))

func _build_price_editor() -> void:
	var prices: Dictionary = _bom_prices if not _bom_prices.is_empty() else Takeoff.load_prices(_takeoff_override_path)
	_bom_prices = prices
	var path_note: String = "Change a price and press Save prices. Only changed entries are saved to %s." % str(prices.get("override_path", Takeoff.USER_PRICES_PATH))
	_bom_list.add_child(UIKit.wrapped_label(path_note, 9, MUTED, "regular", LEFT_W - 56.0))
	var items: Dictionary = prices.get("items", {})
	var keys: Array = items.keys()
	keys.sort()
	for kv in keys:
		var key: String = str(kv)
		var it: Dictionary = items[kv]
		var row := UIKit.hbox(5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lv := UIKit.vbox(0)
		lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lbl := UIKit.label(str(it.get("label", key)), 10, TEXT, "regular")
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_child(lbl)
		var kl := UIKit.label("%s · per %s" % [key, str(it.get("unit", ""))], 8, MUTED, "regular")
		kl.clip_text = true
		kl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_child(kl)
		row.add_child(lv)
		var le := LineEdit.new()
		_style_edit(le, 58.0)
		le.text = "%.2f" % float(it.get("price", 0.0))
		le.tooltip_text = "%s: price per %s" % [str(it.get("label", key)), str(it.get("unit", "unit"))]
		row.add_child(le)
		_price_edits[key] = le
		_bom_list.add_child(row)

func _on_toggle_prices() -> void:
	_bom_mode = "items" if _bom_mode == "prices" else "prices"
	_rebuild_bom_list()
	_layout()

func _on_save_prices() -> void:
	var defaults: Dictionary = Takeoff.load_default_prices()
	var default_items: Dictionary = defaults.get("items", {})
	var base: Dictionary = _bom_prices.duplicate(true)
	var items: Dictionary = base.get("items", {})
	var changed: Array[String] = []
	for kv in _price_edits.keys():
		var key: String = str(kv)
		var le: LineEdit = _price_edits[key]
		var txt: String = le.text.strip_edges().replace("$", "").replace(",", "")
		if txt == "" or not txt.is_valid_float():
			AppState.show_toast("warning", "Price for %s is not a number." % key)
			return
		var v: float = maxf(0.0, txt.to_float())
		var cur: Dictionary = items.get(key, {})
		cur["price"] = snappedf(v, 0.0001)
		items[key] = cur
		var def_price: float = float(default_items.get(key, {}).get("price", 0.0))
		if absf(v - def_price) > 0.00005:
			changed.append(key)
	base["items"] = items
	var override: Dictionary = {"currency": base.get("currency", "USD"), "items": {}}
	for k in changed:
		override["items"][k] = items[k]
	var res: Dictionary = Takeoff.save_user_prices(override, _takeoff_override_path)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", "Could not save prices: %s" % str(res.get("error", "")))
		return
	_bom_prices = base
	AppState.show_toast("success", "Saved %d price override(s) to %s." % [changed.size(), str(res.get("path", ""))])
	_takeoff_prev = {}
	_takeoff_delta = {}
	_takeoff_dirty = true
	_bom_mode = "items"
	_rebuild_bom_list()
	_update_bom_summary()
	_schedule_takeoff()
	_layout()

func _apply_waste(is_lumber: bool, text: String) -> void:
	var t: String = text.strip_edges().replace("%", "")
	var v: float = 0.0
	if t.is_valid_float():
		v = clampf(t.to_float(), 0.0, 50.0)
	var cur: float = _waste_pct if is_lumber else _sheet_waste_pct
	if is_lumber:
		_waste_pct = v
	else:
		_sheet_waste_pct = v
	_waste_edit.text = _fmt_pct(_waste_pct)
	_sheet_waste_edit.text = _fmt_pct(_sheet_waste_pct)
	if absf(v - cur) < 1e-6:
		return
	_takeoff_prev = {}
	_takeoff_delta = {}
	_takeoff_dirty = true
	if _bom_open and AppState.workspace == "build" and _bom_mode == "items":
		_schedule_takeoff()

func _on_waste_submitted(text: String, is_lumber: bool) -> void:
	_apply_waste(is_lumber, text)

func _on_waste_focus_lost(is_lumber: bool) -> void:
	if _waste_edit == null:
		return
	_apply_waste(is_lumber, _waste_edit.text if is_lumber else _sheet_waste_edit.text)

func _on_export_bom(kind: String) -> void:
	if _takeoff_cache.is_empty():
		AppState.show_toast("info", "The takeoff is still being calculated.")
		return
	var res: Dictionary = Takeoff.export_csv(_takeoff_cache, "") if kind == "csv" else Takeoff.export_json(_takeoff_cache, "")
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", "Export failed: %s" % str(res.get("error", "")))
		return
	var path: String = str(res.get("path", ""))
	var shown: String = ProjectSettings.globalize_path(path) if path.begins_with("user://") else path
	AppState.show_toast("success", "%s exported: %s (%d bytes)." % [kind.to_upper(), shown, int(res.get("bytes", 0))])

func _build_right() -> void:
	_right_panel = UIKit.glass_panel(18, 15, 18)
	add_child(_right_panel)
	var v := UIKit.vbox(7)
	_right_panel.add_child(v)
	v.add_child(_caption("LAYER NOTES  ·  CLICK THE MODEL TO INSPECT"))
	var head := UIKit.hbox(7)
	_note_dot = _dot(Schema.C_MOSS, 10.0)
	head.add_child(_note_dot)
	_note_title = UIKit.label("", 21, TEXT, "display")
	head.add_child(_note_title)
	head.add_child(UIKit.spacer())
	_note_tag = UIKit.label("Modeled", 10, Schema.C_AMBER, "bold")
	head.add_child(_note_tag)
	v.add_child(head)
	_note_role = UIKit.wrapped_label("", 11, Color(0.92, 0.9, 0.84, 0.9), "regular", RIGHT_W - 36.0)
	v.add_child(_note_role)
	_note_body = UIKit.wrapped_label("", 11, MUTED, "regular", RIGHT_W - 36.0)
	v.add_child(_note_body)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("ALL LAYERS"))
	for lid in Schema.LAYER_IDS:
		var row := UIKit.hbox(7)
		var d := _dot(Schema.LAYER_COLORS.get(lid, Schema.C_MOSS), 8.0)
		d.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(d)
		_all_layer_dots[lid] = d
		var tv := UIKit.vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nl := UIKit.label(str(Schema.LAYER_LABELS.get(lid, lid)), 11, TEXT, "bold")
		tv.add_child(nl)
		_all_layer_names[lid] = nl
		var info: Dictionary = Layers.layer_info(lid)
		var nl2 := UIKit.wrapped_label(str(info.get("note", "")), 10, Color(0.84, 0.82, 0.76, 0.66), "regular", RIGHT_W - 58.0)
		tv.add_child(nl2)
		row.add_child(tv)
		v.add_child(row)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(UIKit.wrapped_label(Layers.legend_text(), 10, MUTED, "regular", RIGHT_W - 36.0))
	v.add_child(UIKit.wrapped_label(Layers.disclaimer_text(), 10, Color(0.85, 0.76, 0.6, 0.8), "regular", RIGHT_W - 36.0))

func _build_timeline() -> void:
	_timeline = UIKit.glass_panel(16, 12, 18)
	add_child(_timeline)
	var v := UIKit.vbox(6)
	_timeline.add_child(v)
	var row1 := UIKit.hbox(6)
	_play_btn = UIKit.button("Play", "accent", "sm", 12)
	_play_btn.custom_minimum_size = Vector2(76, 32)
	_play_btn.tooltip_text = "Play the construction sequence from the current stage."
	_play_btn.pressed.connect(_on_play)
	row1.add_child(_play_btn)
	_step_back_btn = UIKit.compact_button("Step back", false, true, 78, 11)
	_step_back_btn.custom_minimum_size = Vector2(78, 32)
	_step_back_btn.pressed.connect(_on_step.bind(-1))
	row1.add_child(_step_back_btn)
	_step_fwd_btn = UIKit.compact_button("Step on", false, true, 70, 11)
	_step_fwd_btn.custom_minimum_size = Vector2(70, 32)
	_step_fwd_btn.pressed.connect(_on_step.bind(1))
	row1.add_child(_step_fwd_btn)
	row1.add_child(UIKit.spacer(false, false, Vector2(4, 0)))
	_stage_now = UIKit.label("Stage 6 of 6 · Complete", 12, TEXT, "bold")
	row1.add_child(_stage_now)
	row1.add_child(UIKit.spacer())
	_pct_label = UIKit.label("100%", 11, MUTED, "bold")
	row1.add_child(_pct_label)
	v.add_child(row1)
	_scrub = HSlider.new()
	_scrub.min_value = 0.0
	_scrub.max_value = 5.0
	_scrub.step = 0.01
	_scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.slider_style(_scrub, true)
	_scrub.tooltip_text = "Scrub the build sequence. Values between stages blend layers in Tour mode."
	_scrub.value_changed.connect(_on_scrub)
	v.add_child(_scrub)
	var chips := UIKit.hbox(4)
	for i in Layers.STAGES.size():
		var st: Dictionary = Layers.STAGES[i]
		var cb := UIKit.compact_button("%s %s" % [str(st["short"]), str(st["label"])], false, true, 0.0, 10)
		cb.custom_minimum_size = Vector2(0, 28)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.pressed.connect(_on_chip.bind(i))
		chips.add_child(cb)
		_chip_btns.append(cb)
	v.add_child(chips)
	_timeline_note = UIKit.wrapped_label("Curated demo sequence — illustrative layers are for design exploration and education only, not a construction schedule or building instructions.", 10, Color(0.85, 0.82, 0.76, 0.55), "regular", 600.0)
	v.add_child(_timeline_note)

# ---------------------------------------------------------------------------
# Layout and refresh
# ---------------------------------------------------------------------------

func _fit(panel: PanelContainer, width: float) -> void:
	panel.custom_minimum_size.x = width
	panel.size = Vector2(width, 0)
	panel.size = Vector2(width, panel.get_combined_minimum_size().y)

func _layout() -> void:
	if _left_panel == null:
		return
	# Left panel: natural content height, clamped to the space above the window bottom.
	var avail_h: float = maxf(240.0, size.y - 82.0 - 16.0)
	var natural_h: float = 240.0
	if _left_scroll != null and _left_scroll.get_child_count() > 0:
		natural_h = (_left_scroll.get_child(0) as Control).get_combined_minimum_size().y + 30.0
	var left_h: float = minf(maxf(natural_h, 200.0), avail_h)
	_left_panel.custom_minimum_size = Vector2(LEFT_W, left_h)
	_left_panel.size = Vector2(LEFT_W, left_h)
	_left_panel.position = Vector2(18.0, 82.0)
	_fit(_right_panel, RIGHT_W)
	_right_panel.position = Vector2(maxf(18.0, size.x - RIGHT_W - 18.0), 82.0)
	var x0 := 18.0 + LEFT_W + 16.0
	var x1 := (size.x - RIGHT_W - 18.0) - 16.0 if _right_panel.visible else size.x - 18.0
	var tw := maxf(520.0, x1 - x0)
	_timeline.custom_minimum_size.x = tw
	_timeline.size = Vector2(tw, 0)
	_timeline.size = Vector2(tw, _timeline.get_combined_minimum_size().y)
	_timeline.position = Vector2(x0, maxf(82.0, size.y - _timeline.size.y - 16.0))

func _stage_layer(b: Dictionary) -> String:
	var iso := str(b.get("isolated", ""))
	if Schema.LAYER_IDS.has(iso):
		return iso
	var note := str(AppState.ui.get("layerNote", ""))
	if Schema.LAYER_IDS.has(note):
		return note
	var sid := str(b.get("stageInfo", {}).get("id", Layers.stage_id_at(float(b.get("stageIndex", 5.0)))))
	return str(STAGE_LAYER.get(sid, "site"))

func _refresh() -> void:
	if _left_panel == null:
		return
	var is_ws := AppState.workspace == "build"
	visible = is_ws
	if not is_ws:
		return
	_seq_box.visible = not _bom_open
	_bom_box.visible = _bom_open
	UIKit.retint_compact(_tab_seq_btn, not _bom_open, true)
	UIKit.retint_compact(_tab_bom_btn, _bom_open, true)
	var b: Dictionary = AppState.build
	var idx: float = clampf(float(b.get("stageIndex", 5.0)), 0.0, 5.0)
	var info: Dictionary = Layers.stage_info(idx)
	_syncing = true
	_stage_num.text = "%s / 06" % str(info.get("short", "06"))
	_title.text = str(info.get("title", "Complete"))
	_cue.text = str(info.get("cue", "")).to_upper()
	_body.text = str(info.get("body", ""))
	# Layers
	var layers: Dictionary = b.get("layers", {})
	var iso := str(b.get("isolated", ""))
	for lid in _layer_btns:
		var mode := str(layers.get(lid, "show"))
		var btns: Dictionary = _layer_btns[lid]
		for k in ["show", "ghost", "hide"]:
			var active: bool = (mode == k) and iso == ""
			UIKit.retint_compact(btns[k], active, true)
			btns[k].disabled = (iso != "" and iso != lid)
		UIKit.retint_compact(btns["iso"], iso == lid, true)
	# MEP sub-layers (electrical, plumbing, hvac under services).
	for sys in _mep_btns:
		var mon := Layers.mep_visible(b, str(sys))
		UIKit.retint_compact(_mep_btns[sys], mon, true)
		(_mep_btns[sys] as Button).text = "On" if mon else "Off"
		(_mep_btns[sys] as Button).disabled = (iso != "" and iso != "services")
	# Section
	var sec: Dictionary = b.get("section", Schema.default_build()["section"])
	var sec_on := bool(sec.get("enabled", false))
	var axis := str(sec.get("axis", "x"))
	var pos := float(sec.get("position", 9.5))
	_section_btn.text = "Section · On" if sec_on else "Section · Off"
	UIKit.retint_compact(_section_btn, sec_on, true)
	for ax in _axis_btns:
		UIKit.retint_compact(_axis_btns[ax], ax == axis, true)
	_section_slider.value = clampf(pos, -7.5, 8.5)
	_section_val.text = "%s = %.2f m" % [axis, pos]
	UIKit.retint_compact(_pin_btn, bool(sec.get("pinned", false)), true)
	_pin_btn.text = "Pin section · %s" % ("On" if bool(sec.get("pinned", false)) else "Off")
	var roof_off := bool(b.get("roofOff", false))
	UIKit.retint_compact(_roof_btn, roof_off, true)
	_roof_btn.text = "Roof-off · %s" % ("On" if roof_off else "Off")
	_reveal_btn.disabled = bool(AppState.ui.get("revealPlaying", false))
	_reveal_btn.text = "Revealing…" if bool(AppState.ui.get("revealPlaying", false)) else "Watch the reveal"
	# Mode
	var bm := str(b.get("mode", "tour"))
	for m in _mode_btns:
		UIKit.retint_compact(_mode_btns[m], m == bm, true)
	_mode_note.text = "Tour blends layers in as the stage advances, using dither fades." if bm == "tour" else "Inspection snaps to stage stops and shows ghost layers as solid, for exact checking."
	var legend_on := bool(AppState.ui.get("legend", true))
	UIKit.retint_compact(_legend_btn, legend_on, true)
	_legend_btn.text = "Layer notes & legend · %s" % ("On" if legend_on else "Off")
	_right_panel.visible = legend_on
	# Note panel
	var al := _stage_layer(b)
	var li: Dictionary = Layers.layer_info(al)
	_note_dot.add_theme_stylebox_override("panel", UIKit.stylebox(Schema.LAYER_COLORS.get(al, Schema.C_MOSS), 5, Color.TRANSPARENT, 0, 0, 0))
	_note_title.text = str(li.get("title", al))
	_note_tag.text = str(li.get("kind", "Modeled")).to_upper()
	_note_role.text = str(li.get("role", ""))
	_note_body.text = str(li.get("note", ""))
	for lid in _all_layer_dots:
		(_all_layer_dots[lid] as Panel).add_theme_stylebox_override("panel", UIKit.stylebox(Schema.C_AMBER if lid == al else Schema.LAYER_COLORS.get(lid, Schema.C_MOSS), 4, Color.TRANSPARENT, 0, 0, 0))
		(_all_layer_names[lid] as Label).add_theme_color_override("font_color", Schema.C_AMBER if lid == al else TEXT)
	# Timeline
	var playing := bool(b.get("playing", false))
	_play_btn.text = "Pause" if playing else "Play"
	_stage_now.text = "Stage %d of 6 · %s" % [int(info.get("index", 5)) + 1, str(info.get("label", "Complete"))]
	_pct_label.text = "%d%%" % int(round(idx / 5.0 * 100.0))
	_scrub.value = idx
	for i in _chip_btns.size():
		UIKit.retint_compact(_chip_btns[i], int(info.get("index", 5)) == i, true)
	var prose_pct := int(round(idx / 5.0 * 100.0))
	_timeline_note.text = "Curated demo sequence — illustrative layers are for design exploration and education only, not a construction schedule or building instructions.  ·  Timeline %d%%" % prose_pct
	_update_mep_check_ui()
	_syncing = false
	if _bom_box != null and _bom_box.visible:
		_update_bom_summary()
	_layout()

# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

func _on_layer_mode(lid: String, mode: String) -> void:
	AppState.set_layer_mode(lid, mode)

func _on_iso(lid: String) -> void:
	AppState.isolate_layer(lid)

func _on_mep_toggle(system: String) -> void:
	AppState.set_mep_visible(system, not Layers.mep_visible(AppState.build, system))

func _on_clash_toggle() -> void:
	var on := not bool(AppState.ui.get("clashOverlay", false))
	if not on:
		_clash_detail_id = ""
	AppState.set_ui({"clashOverlay": on, "clashFocus": ""})
	_refresh()

func _clash_ui_signature() -> String:
	var p: Dictionary = AppState.project
	return JSON.stringify(p.get("mepNodes", [])) + "|" + JSON.stringify(p.get("mepRuns", [])) + "|" + JSON.stringify(p.get("walls", [])) + "|" + JSON.stringify(p.get("openings", [])) + "|" + JSON.stringify(p.get("roofs", [])) + "|" + JSON.stringify(p.get("levels", []))

func _update_mep_check_ui() -> void:
	## Refreshes the MEP check block: clash overlay state, electrical summary and clash rows.
	if _clash_btn == null:
		return
	var overlay_on := bool(AppState.ui.get("clashOverlay", false))
	UIKit.retint_compact(_clash_btn, overlay_on, true)
	_clash_btn.text = "Clash overlay · %s" % ("On" if overlay_on else "Off")
	var diags: Array = []
	if overlay_on:
		var sig := _clash_ui_signature()
		if sig != _clash_sig or _clash_diags.is_empty():
			_clash_sig = sig
			_clash_diags = ClashDetector.detect(AppState.project)
		diags = _clash_diags
		var sm: Dictionary = ClashDetector.summary(diags)
		if diags.is_empty():
			_clash_label.text = "No clashes"
			_clash_label.add_theme_color_override("font_color", Schema.C_OK)
		else:
			_clash_label.text = "%d clash%s" % [diags.size(), "" if diags.size() == 1 else "es"]
			_clash_label.tooltip_text = "%d error(s), %d warning(s). Click the rows below or the plan markers to inspect." % [int(sm.get("errors", 0)), int(sm.get("warnings", 0))]
			_clash_label.add_theme_color_override("font_color", Schema.C_ERROR if int(sm.get("errors", 0)) > 0 else Schema.C_AMBER)
	else:
		_clash_label.text = "Off"
		_clash_label.add_theme_color_override("font_color", MUTED)
	# Electrical summary line.
	var e_sum: Dictionary = MEPBuilder.electrical_summary(AppState.project)
	var ec: int = (e_sum.get("circuits", []) as Array).size()
	if int(e_sum.get("node_count", 0)) == 0 and int(e_sum.get("run_count", 0)) == 0:
		_elec_label.text = "Electrical: none yet — add fixtures with the MEP tool in Plan."
	else:
		var line := "Electrical · %d circuit%s · %.0f W · %.1f m wire" % [ec, "" if ec == 1 else "s", float(e_sum.get("total_load_w", 0.0)), float(e_sum.get("total_wire_m", 0.0))]
		var over: Array = e_sum.get("overloaded", [])
		if not over.is_empty():
			line += " · overloaded: %s" % ", ".join(over)
		_elec_label.text = line
	# Clash rows (only while the overlay is on).
	if _clash_list != null:
		for c in _clash_list.get_children():
			_clash_list.remove_child(c)
			c.queue_free()
		if overlay_on and not diags.is_empty():
			var shown: int = mini(diags.size(), 6)
			for i in shown:
				var d: Dictionary = diags[i]
				var sev := str(d.get("severity", "warning"))
				var row_b := UIKit.compact_button("%s  %s" % ["!" if sev == "error" else "•", str(d.get("title", "Clash"))], false, true, 0.0, 10)
				row_b.custom_minimum_size = Vector2(0, 24)
				row_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				row_b.clip_text = true
				row_b.tooltip_text = "%s\nSuggested fix: %s" % [str(d.get("message", "")), str(d.get("suggested_fix", ""))]
				row_b.pressed.connect(_on_clash_row.bind(str(d.get("id", ""))))
				_clash_list.add_child(row_b)
			if diags.size() > shown:
				_clash_list.add_child(UIKit.label("+ %d more on the plan" % (diags.size() - shown), 10, MUTED, "regular"))
	if _clash_detail != null:
		var det: Dictionary = {}
		for d_v in diags:
			if d_v is Dictionary and str((d_v as Dictionary).get("id", "")) == _clash_detail_id:
				det = d_v
				break
		if det.is_empty():
			_clash_detail.visible = false
		else:
			_clash_detail.visible = true
			_clash_detail.text = "%s — %s  Fix: %s" % [str(det.get("title", "")), str(det.get("message", "")), str(det.get("suggested_fix", ""))]

func _on_clash_row(id: String) -> void:
	var d: Dictionary = {}
	for c_v in _clash_diags:
		if c_v is Dictionary and str((c_v as Dictionary).get("id", "")) == id:
			d = c_v
			break
	if d.is_empty():
		return
	_clash_detail_id = id
	var lid := str(d.get("level_id", ""))
	if lid != "" and str(AppState.ui.get("activeLevelId", "")) != lid:
		AppState.set_active_level(lid)
	AppState.set_selection(str(d.get("entity_kind", "")), str(d.get("entity_id", "")))
	AppState.set_ui({"clashFocus": id})
	_refresh()

func _on_section_toggle() -> void:
	var sec: Dictionary = AppState.build.get("section", {})
	var on := not bool(sec.get("enabled", false))
	if on:
		var pos := float(sec.get("position", 9.5))
		if pos > 6.2 or pos < -6.5:
			pos = 0.8 if str(sec.get("axis", "x")) == "x" else 1.0
		AppState.set_section_patch({"enabled": true, "position": pos})
	else:
		AppState.set_section_patch({"enabled": false})

func _on_axis(axis: String) -> void:
	AppState.set_section_patch({"axis": axis, "position": (1.0 if axis == "z" else -0.2), "enabled": true})

func _on_section_slide(val: float) -> void:
	if _syncing:
		return
	var sec: Dictionary = AppState.build.get("section", {})
	var patch := {"position": val}
	if not bool(sec.get("enabled", false)):
		patch["enabled"] = true
	AppState.set_section_patch(patch)

func _on_pin() -> void:
	AppState.set_section_patch({"pinned": not bool(AppState.build.get("section", {}).get("pinned", false))})

func _on_roof_toggle() -> void:
	AppState.set_build({"roofOff": not bool(AppState.build.get("roofOff", false))})

func _on_mode(mode: String) -> void:
	AppState.set_build_mode(mode)

func _on_legend_toggle() -> void:
	AppState.set_ui({"legend": not bool(AppState.ui.get("legend", true))})
	_refresh()
	_layout()

func _on_chip(i: int) -> void:
	AppState.set_build({"stageIndex": float(i), "playing": false})

func _on_scrub(val: float) -> void:
	if _syncing:
		return
	AppState.set_build({"stageIndex": val, "playing": false})

func _on_play() -> void:
	if bool(AppState.build.get("playing", false)):
		AppState.set_build({"playing": false})
		return
	if float(AppState.build.get("stageIndex", 5.0)) >= 4.995:
		AppState.set_build({"stageIndex": 0.0})
	AppState.set_build({"playing": true})

func _on_step(dir: int) -> void:
	var cur := float(AppState.build.get("stageIndex", 5.0))
	var target := clampf(float(int(round(cur)) + dir), 0.0, 5.0)
	AppState.set_build({"stageIndex": target, "playing": false})

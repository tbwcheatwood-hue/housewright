extends Control
class_name HWBuildPanel
## Build View overlay: stage notes, layer modes and isolate, section plane, roof-off, notes/legend
## and the bottom construction timeline. Empty areas pass mouse input to the 3D view.

signal reveal_requested

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const Layers = preload("res://src/core/layers.gd")

const STAGE_LAYER := {
	"site": "site", "foundation": "foundation", "framing": "framing",
	"rough-ins": "services", "finishes": "envelope", "complete": "furnishings",
}
const MUTED := Color(0.86, 0.84, 0.78, 0.7)
const TEXT := Color(0.94, 0.93, 0.88, 0.95)
const LEFT_W := 352.0
const RIGHT_W := 316.0

var _syncing := false
var _left_panel: PanelContainer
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

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_left()
	_build_right()
	_build_timeline()
	AppState.state_changed.connect(_refresh)
	AppState.build_changed.connect(_refresh)
	AppState.workspace_changed.connect(_on_workspace)
	resized.connect(_layout)
	_refresh()
	call_deferred("_refresh_deferred")

func _refresh_deferred() -> void:
	_refresh()
	_layout()

func _on_workspace(_ws: String) -> void:
	_refresh()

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
	var v := UIKit.vbox(7)
	_left_panel.add_child(v)
	var top := UIKit.hbox(8)
	top.add_child(_caption("BUILD VIEW  ·  CONSTRUCTION SEQUENCE"))
	top.add_child(UIKit.spacer())
	top.add_child(UIKit.tag("EDUCATION ONLY", Color(Schema.C_SAGE, 0.9), Schema.C_INK_SOFT, 9))
	v.add_child(top)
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

func _layer_tip(label: String, key: String) -> String:
	match key:
		"ghost": return "Ghost %s: shown as a cool dithered overlay so it reads against solid layers." % label
		"hide": return "Hide %s in this view." % label
		"iso": return "Isolate %s: hide every other layer. Click again to leave isolation." % label
		_: return "Show %s normally." % label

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
	_fit(_left_panel, LEFT_W)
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
	_syncing = false
	_layout()

# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

func _on_layer_mode(lid: String, mode: String) -> void:
	AppState.set_layer_mode(lid, mode)

func _on_iso(lid: String) -> void:
	AppState.isolate_layer(lid)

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

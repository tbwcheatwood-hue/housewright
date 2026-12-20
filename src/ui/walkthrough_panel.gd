extends Control
class_name HWWalkthroughPanel
## Walkthrough overlay: bookmarks, orbit/first-person mode, light, effects, quality and Photo Mode.
## Shows only in the Walkthrough workspace. Empty areas pass mouse input to the 3D view.

signal photo_save_requested

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")

const BOOKMARKS := [
	{"id": "cam-approach", "label": "Approach", "n": "01"},
	{"id": "cam-kitchen", "label": "Kitchen", "n": "02"},
	{"id": "cam-living", "label": "Living Room", "n": "03"},
	{"id": "cam-deck", "label": "Deck", "n": "04"},
]
const EFFECTS := [
	{"id": "shadows", "label": "Shadows"},
	{"id": "ao", "label": "Ambient occlusion"},
	{"id": "bloom", "label": "Bloom"},
	{"id": "fog", "label": "Fog"},
	{"id": "lightShafts", "label": "Light shafts"},
	{"id": "reflections", "label": "Reflections"},
	{"id": "dof", "label": "Depth of field"},
]
const MUTED := Color(0.86, 0.84, 0.78, 0.7)
const TEXT := Color(0.94, 0.93, 0.88, 0.95)
const LEFT_W := 320.0
const RIGHT_W := 308.0

var _syncing := false
var _photo_busy := false

var _left_panel: PanelContainer
var _right_panel: PanelContainer
var _photo_panel: PanelContainer
var _photo_badge: PanelContainer

var _bookmark_btns: Dictionary = {}
var _camera_btns: Dictionary = {}
var _light_btns: Dictionary = {}
var _effect_btns: Dictionary = {}
var _quality_btns: Dictionary = {}
var _mode_hint: Label
var _speed_slider: HSlider
var _speed_label: Label

var _res_btns: Dictionary = {}
var _exp_slider: HSlider
var _exp_label: Label
var _fov_slider: HSlider
var _fov_label: Label
var _focus_slider: HSlider
var _focus_label: Label
var _fstop_slider: HSlider
var _fstop_label: Label
var _photo_dof_btn: Button
var _capture_btn: Button
var _photo_status: Label

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_left()
	_build_right()
	_build_photo()
	_build_badge()
	AppState.state_changed.connect(_refresh)
	AppState.view_changed.connect(_refresh)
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

func _build_left() -> void:
	_left_panel = UIKit.glass_panel(18, 16, 18)
	add_child(_left_panel)
	var v := UIKit.vbox(8)
	_left_panel.add_child(v)
	v.add_child(_caption("WALKTHROUGH  ·  LIVE 3D"))
	v.add_child(UIKit.label("Walk the cabin", 28, TEXT, "display"))
	var sub := UIKit.wrapped_label("Orbit the clearing or step inside. Every view comes from the same editable project as the plan.", 12, MUTED, "regular", LEFT_W - 36.0)
	v.add_child(sub)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("BOOKMARKS"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for b in BOOKMARKS:
		var id := str(b["id"])
		var btn := UIKit.compact_button("%s  %s" % [str(b["n"]), str(b["label"])], false, true, 0.0, 12)
		btn.custom_minimum_size = Vector2(0, 34)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_bookmark.bind(id))
		grid.add_child(btn)
		_bookmark_btns[id] = btn
	v.add_child(grid)
	_mode_hint = UIKit.wrapped_label("", 11, MUTED, "italic", LEFT_W - 36.0)
	v.add_child(_mode_hint)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("CAMERA"))
	var mode_row := UIKit.hbox(6)
	for m in [["orbit", "Orbit"], ["walk", "First person"]]:
		var mb := UIKit.compact_button(str(m[1]), false, true, 0.0, 12)
		mb.custom_minimum_size = Vector2(0, 32)
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.pressed.connect(_on_camera_mode.bind(str(m[0])))
		mode_row.add_child(mb)
		_camera_btns[str(m[0])] = mb
	v.add_child(mode_row)
	var speed_row := UIKit.hbox(8)
	speed_row.add_child(UIKit.label("Move speed", 11, MUTED, "bold"))
	_speed_label = UIKit.label("×1.00", 11, TEXT, "bold")
	speed_row.add_child(UIKit.spacer())
	speed_row.add_child(_speed_label)
	v.add_child(speed_row)
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 0.4
	_speed_slider.max_value = 2.5
	_speed_slider.step = 0.05
	_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.slider_style(_speed_slider, true)
	_speed_slider.value_changed.connect(_on_speed_changed)
	v.add_child(_speed_slider)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	var photo_btn := UIKit.button("Enter Photo Mode", "accent", "lg", 14)
	photo_btn.tooltip_text = "Hide all interface chrome, frame the shot and export a clean full-resolution PNG."
	photo_btn.pressed.connect(func() -> void: AppState.set_photo_mode(true))
	v.add_child(photo_btn)
	v.add_child(UIKit.wrapped_label("Hides the interface. Frame with drag, pan and zoom, set exposure, FOV and depth of field, then capture a verified PNG.", 11, MUTED, "regular", LEFT_W - 36.0))

func _build_right() -> void:
	_right_panel = UIKit.glass_panel(18, 16, 18)
	add_child(_right_panel)
	var v := UIKit.vbox(8)
	_right_panel.add_child(v)
	v.add_child(_caption("LIGHT"))
	var lrow := UIKit.hbox(5)
	for l in [["daylight", "Daylight"], ["golden", "Golden Hour"], ["night", "Night"]]:
		var lb := UIKit.compact_button(str(l[1]), false, true, 0.0, 11)
		lb.custom_minimum_size = Vector2(0, 32)
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.pressed.connect(_on_light.bind(str(l[0])))
		lrow.add_child(lb)
		_light_btns[str(l[0])] = lb
	v.add_child(lrow)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("ATMOSPHERE & EFFECTS"))
	var egrid := GridContainer.new()
	egrid.columns = 2
	egrid.add_theme_constant_override("h_separation", 6)
	egrid.add_theme_constant_override("v_separation", 6)
	for e in EFFECTS:
		var id := str(e["id"])
		var eb := UIKit.compact_button(str(e["label"]), false, true, 0.0, 11)
		eb.custom_minimum_size = Vector2(0, 30)
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eb.clip_text = true
		eb.tooltip_text = "Toggle %s for this view. Rendering only." % str(e["label"]).to_lower()
		eb.pressed.connect(_on_effect.bind(id))
		egrid.add_child(eb)
		_effect_btns[id] = eb
	v.add_child(egrid)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("GRAPHICS QUALITY"))
	var qrow := UIKit.hbox(5)
	for q in [["edit", "Edit"], ["showcase", "Showcase"], ["capture", "Capture"]]:
		var qb := UIKit.compact_button(str(q[1]), false, true, 0.0, 11)
		qb.custom_minimum_size = Vector2(0, 32)
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.tooltip_text = "Graphics quality preset. Rendering only — geometry and measurements never change."
		qb.pressed.connect(_on_quality.bind(str(q[0])))
		qrow.add_child(qb)
		_quality_btns[str(q[0])] = qb
	v.add_child(qrow)
	v.add_child(UIKit.wrapped_label("Light, effects and quality change rendering only. Geometry, areas and measurements stay identical.", 11, MUTED, "regular", RIGHT_W - 36.0))

func _build_photo() -> void:
	_photo_panel = UIKit.glass_panel(18, 16, 18)
	add_child(_photo_panel)
	var v := UIKit.vbox(7)
	_photo_panel.add_child(v)
	v.add_child(_caption("PHOTO MODE"))
	var title_row := UIKit.hbox(8)
	title_row.add_child(UIKit.label("Frame the shot", 26, TEXT, "display"))
	title_row.add_child(UIKit.spacer())
	v.add_child(title_row)
	v.add_child(UIKit.wrapped_label("Interface is hidden in the capture. The 3D view is rendered at the full export size for a clean PNG.", 11, MUTED, "regular", RIGHT_W - 36.0))
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	v.add_child(_caption("RESOLUTION"))
	var rrow := UIKit.hbox(5)
	for r in Schema.PHOTO_RESOLUTIONS:
		var rlabel := str(r).replace("x", "×")
		var rb := UIKit.compact_button(rlabel, false, true, 0.0, 10)
		rb.custom_minimum_size = Vector2(0, 30)
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.pressed.connect(_on_resolution.bind(str(r)))
		rrow.add_child(rb)
		_res_btns[str(r)] = rb
	v.add_child(rrow)

	_exp_label = _add_slider(v, "Exposure", -2.0, 2.0, 0.05, _on_exposure)
	_exp_slider = _last_slider
	_fov_label = _add_slider(v, "Field of view", 24.0, 95.0, 1.0, _on_fov)
	_fov_slider = _last_slider
	_focus_label = _add_slider(v, "Focus distance", 0.6, 20.0, 0.1, _on_focus)
	_focus_slider = _last_slider
	_fstop_label = _add_slider(v, "Aperture", 1.4, 16.0, 0.1, _on_fstop)
	_fstop_slider = _last_slider
	var dof_row := UIKit.hbox(6)
	_photo_dof_btn = UIKit.compact_button("Depth of field  ·  Off", false, true, 0.0, 11)
	_photo_dof_btn.custom_minimum_size = Vector2(0, 30)
	_photo_dof_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_photo_dof_btn.pressed.connect(_on_photo_dof)
	dof_row.add_child(_photo_dof_btn)
	v.add_child(dof_row)
	v.add_child(UIKit.divider(Color(1, 1, 1, 0.1), false, 1.0))
	var btn_row := UIKit.hbox(6)
	_capture_btn = UIKit.button("Capture PNG", "accent", "md", 13)
	_capture_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_btn.custom_minimum_size.y = 40
	_capture_btn.pressed.connect(_on_capture)
	btn_row.add_child(_capture_btn)
	var exit_btn := UIKit.compact_button("Exit", false, true, 66, 12)
	exit_btn.custom_minimum_size = Vector2(66, 40)
	exit_btn.tooltip_text = "Exit Photo Mode and restore the interface (Esc)."
	exit_btn.pressed.connect(func() -> void: AppState.set_photo_mode(false))
	btn_row.add_child(exit_btn)
	v.add_child(btn_row)
	_photo_status = UIKit.wrapped_label("Captures save to the Housewright exports folder as verified PNGs.", 10, MUTED, "regular", RIGHT_W - 36.0)
	v.add_child(_photo_status)
	v.add_child(UIKit.wrapped_label("Drag to orbit · Right-drag to pan · Scroll to zoom · Esc exits", 10, Color(0.86, 0.84, 0.78, 0.55), "regular", RIGHT_W - 36.0))

var _last_slider: HSlider

func _add_slider(parent: VBoxContainer, title: String, mn: float, mx: float, step: float, cb: Callable) -> Label:
	var row := UIKit.hbox(8)
	row.add_child(UIKit.label(title, 11, MUTED, "bold"))
	row.add_child(UIKit.spacer())
	var val := UIKit.label("", 11, TEXT, "bold")
	row.add_child(val)
	parent.add_child(row)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.slider_style(s, true)
	s.value_changed.connect(cb)
	parent.add_child(s)
	_last_slider = s
	return val

func _build_badge() -> void:
	_photo_badge = UIKit.glass_panel(14, 8, 20)
	add_child(_photo_badge)
	var row := UIKit.hbox(8)
	var dot := ColorRect.new()
	dot.color = Schema.C_AMBER
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	row.add_child(UIKit.label("PHOTO MODE  ·  interface hidden in capture", 11, TEXT, "bold"))
	_photo_badge.add_child(row)

func _caption(text: String) -> Label:
	return UIKit.label(text, 10, Color(0.88, 0.86, 0.8, 0.55), "bold")

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _fit(panel: PanelContainer, width: float) -> void:
	panel.custom_minimum_size.x = width
	panel.size = Vector2(width, 0)
	var ms := panel.get_combined_minimum_size()
	panel.position.y = 82.0
	panel.size = Vector2(width, ms.y)

func _layout() -> void:
	if _left_panel == null:
		return
	_fit(_left_panel, LEFT_W)
	_left_panel.position.x = 18.0
	_fit(_right_panel, RIGHT_W)
	_right_panel.position.x = maxf(18.0, size.x - RIGHT_W - 18.0)
	_fit(_photo_panel, RIGHT_W)
	_photo_panel.position.x = maxf(18.0, size.x - RIGHT_W - 18.0)
	_photo_badge.reset_size()
	_photo_badge.position = Vector2(18.0, 82.0)

# ---------------------------------------------------------------------------
# Refresh
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if _left_panel == null:
		return
	var is_ws := AppState.workspace == "walkthrough"
	visible = is_ws
	if not is_ws:
		return
	var v: Dictionary = AppState.view
	var photo := bool(v.get("photoMode", false))
	_left_panel.visible = not photo
	_right_panel.visible = not photo
	_photo_panel.visible = photo
	_photo_badge.visible = photo
	_syncing = true
	var active_bm := str(AppState.ui.get("activeBookmarkId", ""))
	for id in _bookmark_btns:
		UIKit.retint_compact(_bookmark_btns[id], id == active_bm, true)
	var cm := str(v.get("cameraMode", "orbit"))
	for id in _camera_btns:
		UIKit.retint_compact(_camera_btns[id], id == cm, true)
	_mode_hint.text = ("Drag to look around · W A S D or arrow keys to walk · Shift to hurry · Click to select. You move inside the cabin, deck and steps with collision." if cm == "walk" else "Drag to orbit · Right-drag to pan · Scroll to zoom · Click any wall, opening or piece of furniture to select it, then edit in Plan.")
	_speed_slider.value = float(v.get("moveSpeed", 1.0))
	_speed_label.text = "×%.2f" % float(v.get("moveSpeed", 1.0))
	var lighting := str(v.get("lighting", "golden"))
	for id in _light_btns:
		UIKit.retint_compact(_light_btns[id], id == lighting, true)
	var effects: Dictionary = v.get("effects", {})
	for id in _effect_btns:
		var on := bool(effects.get(id, false))
		UIKit.retint_compact(_effect_btns[id], on, true)
		_effect_btns[id].text = "%s · %s" % [_effect_label(id), "On" if on else "Off"]
	var q := str(v.get("quality", "showcase"))
	for id in _quality_btns:
		UIKit.retint_compact(_quality_btns[id], id == q, true)
	var p: Dictionary = v.get("photo", {})
	for id in _res_btns:
		UIKit.retint_compact(_res_btns[id], id == str(p.get("resolution", "1920x1080")), true)
	_exp_slider.value = float(p.get("exposure", 0.0))
	_fov_slider.value = float(p.get("fov", 50.0))
	_focus_slider.value = float(p.get("focusDistance", 3.2))
	_fstop_slider.value = float(p.get("fStop", 2.8))
	_exp_label.text = "%+.2f EV" % float(p.get("exposure", 0.0))
	_fov_label.text = "%.0f°" % float(p.get("fov", 50.0))
	_focus_label.text = "%.1f m" % float(p.get("focusDistance", 3.2))
	_fstop_label.text = "f/%.1f" % float(p.get("fStop", 2.8))
	var dof := bool(p.get("dof", false))
	UIKit.retint_compact(_photo_dof_btn, dof, true)
	_photo_dof_btn.text = "Depth of field  ·  %s" % ("On" if dof else "Off")
	_capture_btn.disabled = _photo_busy
	_capture_btn.text = "Capturing…" if _photo_busy else "Capture PNG"
	_syncing = false
	_layout()

func _effect_label(id: String) -> String:
	for e in EFFECTS:
		if str(e["id"]) == id:
			return str(e["label"])
	return id

# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

func _on_bookmark(id: String) -> void:
	AppState.focus_bookmark(id)

func _on_camera_mode(mode: String) -> void:
	AppState.set_view({"cameraMode": mode})

func _on_speed_changed(val: float) -> void:
	if _syncing:
		return
	AppState.set_view({"moveSpeed": val})

func _on_light(preset: String) -> void:
	AppState.set_lighting(preset)

func _on_effect(id: String) -> void:
	var cur := bool(AppState.view.get("effects", {}).get(id, false))
	AppState.set_view({"effects": {id: not cur}})

func _on_quality(q: String) -> void:
	AppState.set_quality(q)

func _on_resolution(res: String) -> void:
	AppState.set_photo_effect("resolution", res)

func _on_exposure(val: float) -> void:
	if _syncing:
		return
	AppState.set_photo_effect("exposure", val)

func _on_fov(val: float) -> void:
	if _syncing:
		return
	AppState.set_photo_effect("fov", val)

func _on_focus(val: float) -> void:
	if _syncing:
		return
	AppState.set_photo_effect("focusDistance", val)

func _on_fstop(val: float) -> void:
	if _syncing:
		return
	AppState.set_photo_effect("fStop", val)

func _on_photo_dof() -> void:
	AppState.set_photo_effect("dof", not bool(AppState.view.get("photo", {}).get("dof", false)))

func _on_capture() -> void:
	if _photo_busy:
		return
	_photo_busy = true
	_photo_status.text = "Rendering the clean frame at full resolution…"
	_refresh()
	photo_save_requested.emit()

func show_photo_result(result: Dictionary) -> void:
	_photo_busy = false
	if bool(result.get("ok", false)):
		var abs_path := str(result.get("abs_path", result.get("path", "")))
		_photo_status.text = "Saved %d × %d PNG (verified) · %s" % [int(result.get("width", 0)), int(result.get("height", 0)), abs_path]
	else:
		_photo_status.text = "Capture failed: %s" % str(result.get("error", "The renderer did not return a PNG."))
	_refresh()
	_layout()

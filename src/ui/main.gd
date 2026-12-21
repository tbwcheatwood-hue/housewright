extends Control
## Housewright root: one editable cabin shown in Plan, Walkthrough and Build View, with the
## first-run tour, help/credits, toast, Photo Mode wiring and keyboard shortcuts.

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const IO = preload("res://src/core/project_io.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Cabin = preload("res://src/core/cabin.gd")
const SceneViewScript = preload("res://src/scene/scene_view.gd")
const PlanWorkspaceScript = preload("res://src/ui/plan_workspace.gd")
const WalkPanelScript = preload("res://src/ui/walkthrough_panel.gd")
const BuildPanelScript = preload("res://src/ui/build_panel.gd")
const TopBarScript = preload("res://src/ui/topbar.gd")
const GalleryScript = preload("res://src/ui/template_gallery.gd")

const WALKTHROUGH_BOOKMARKS := ["cam-approach", "cam-kitchen", "cam-living", "cam-deck"]
const TOUR_STEPS := [
	{
		"title": "One cabin, three views",
		"body": "Plan, Walkthrough and Build View all show this same editable project. Walls, openings, furniture and floors are ordinary project data — change one thing anywhere and every view follows.",
		"dur": 8.0,
	},
	{
		"title": "Move the partition",
		"body": "The bedroom partition is a real editable wall. It slides south, its three doors travel with it, room areas are recalculated instantly, and the 3D model previews the move live.",
		"dur": 11.0,
	},
	{
		"title": "Step into the kitchen",
		"body": "The kitchen bookmark uses the same project. From the sink you look past the island and dining table to the living room and deck. Drag to look, walk with W A S D, and switch between Day, Golden Hour and Night.",
		"dur": 10.0,
	},
	{
		"title": "Open the construction view",
		"body": "Build View reveals the stages and layers behind the finished cabin. Here a section plane peels the house open, and the envelope becomes a cool ghost overlay so the structure still reads.",
		"dur": 11.0,
	},
	{
		"title": "Rewind the build",
		"body": "Scrub the timeline back through Finishes and Rough-ins to Framing, then forward again. Only the visibility of layers changes — this is a curated, illustrative teaching sequence, never a construction schedule.",
		"dur": 11.0,
	},
	{
		"title": "Save and reopen",
		"body": "Saving writes an ordinary JSON project file. Reopening it restores the moved partition, the same room areas and the same geometry. Nothing is baked into the scene.",
		"dur": 9.5,
	},
	{
		"title": "Golden hour cutaway",
		"body": "The reveal fixes the camera on the deck at golden hour while the section plane sweeps west across the cabin, leaving finished rooms beside the exposed frame. One cabin, still editable.",
		"dur": 13.0,
	},
]

var scene_view: Control
var plan_ws: Control
var walk_panel: Control
var build_panel: Control
var topbar: Control
var template_gallery: HWTemplateGallery
var _overlay: Control

var _tour_root: Control
var _tour_card: PanelContainer
var _tour_overline: Label
var _tour_title: Label
var _tour_body: Label
var _tour_auto: Label
var _tour_progress: Control
var _tour_progress_fill: ColorRect
var _tour_back: Button
var _tour_next: Button
var _tour_skip: Button

var _dialog_root: Control
var _dialog_card: PanelContainer
var _dialog_box: VBoxContainer
var _dialog_kind := ""

var _toast_root: PanelContainer
var _toast_dot: Panel
var _toast_label: Label
var _toast_until := 0

var _last_ws := ""
var _last_photo := false
var _last_split := true
var _last_dialog := ""
var _wt_bookmark := "cam-approach"
var _dialog_open := false
var _photo_busy := false

var _tour_active := false
var _tour_step := 0
var _tour_t := 0.0
var _tour_flags: Dictionary = {}
var _tour_preview_ready := false
var _tour_stage_last := -1.0
var _last_cutaway_toast_ms := -100000

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	scene_view = SceneViewScript.new()
	add_child(scene_view)
	_anchor_top_left(scene_view)

	plan_ws = PlanWorkspaceScript.new()
	add_child(plan_ws)
	UIKit.full_rect(plan_ws)

	walk_panel = WalkPanelScript.new()
	add_child(walk_panel)
	UIKit.full_rect(walk_panel)

	build_panel = BuildPanelScript.new()
	add_child(build_panel)
	UIKit.full_rect(build_panel)

	topbar = TopBarScript.new()
	add_child(topbar)
	topbar.z_index = 10
	_anchor_top_left(topbar)

	_build_overlay()

	template_gallery = GalleryScript.new()
	add_child(template_gallery)
	UIKit.full_rect(template_gallery)
	template_gallery.z_index = 40
	template_gallery.closed.connect(_on_gallery_closed)
	topbar.library_requested.connect(_toggle_library)

	topbar.replay_tour_requested.connect(_on_replay_tour)
	walk_panel.photo_save_requested.connect(_on_photo_save_requested)
	build_panel.reveal_requested.connect(_on_reveal_requested)
	AppState.workspace_changed.connect(_on_workspace_changed)
	AppState.state_changed.connect(_on_state_changed)
	AppState.project_changed.connect(_on_project_changed_main)
	AppState.toast_requested.connect(_on_toast_requested)
	AppState.cutaway_finished.connect(_on_cutaway_finished)
	resized.connect(_layout)

	_last_ws = AppState.workspace
	_last_photo = bool(AppState.view.get("photoMode", false))
	_last_split = bool(AppState.ui.get("splitView", true))
	_layout()
	call_deferred("_startup")

func _anchor_top_left(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 0.0
	c.anchor_bottom = 0.0

func _startup() -> void:
	_layout()
	if plan_ws.has_method("_layout"):
		plan_ws.call_deferred("_layout")
	if topbar.has_method("_position_popups"):
		topbar.call_deferred("_position_popups")
	var args := OS.get_cmdline_user_args()
	var force_tour := args.has("--tour")
	var skip_tour := args.has("--skip-tour")
	if force_tour:
		start_tour()
	elif not skip_tour:
		# Normal startup: open the House Library so the user can resume the current project
		# or pick any house immediately. --skip-tour is the automation flag (no overlay).
		if template_gallery != null:
			template_gallery.open_gallery()

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _layout() -> void:
	if scene_view == null:
		return
	var w := maxf(960.0, size.x)
	var h := maxf(640.0, size.y)
	var photo := bool(AppState.view.get("photoMode", false)) and AppState.workspace == "walkthrough"
	topbar.position = Vector2(0, 0)
	topbar.size = Vector2(w, 66)
	topbar.visible = not photo
	var split := bool(AppState.ui.get("splitView", true))
	if AppState.workspace == "plan" and not photo:
		if split:
			# Docked split view: plan board on the left, live 3D scene on the right.
			scene_view.visible = true
			var bw := maxf(680.0, w * 0.52)
			var dock_x := clampf(14.0 + bw + 10.0, 0.0, maxf(0.0, w - 280.0))
			scene_view.position = Vector2(dock_x, 66.0)
			scene_view.size = Vector2(maxf(280.0, w - dock_x), maxf(300.0, h - 66.0))
		else:
			# Split off: the plan board takes the full width; the 3D scene is hidden.
			scene_view.visible = false
	else:
		scene_view.visible = true
		var top := 0.0 if photo else 66.0
		scene_view.position = Vector2(0.0, top)
		scene_view.size = Vector2(w, maxf(300.0, h - top))
	if topbar.visible and topbar.has_method("_position_popups"):
		topbar._position_popups()
	_layout_tour_card()
	_layout_toast()

func _layout_tour_card() -> void:
	if _tour_card == null:
		return
	var w := minf(620.0, size.x - 40.0)
	_tour_card.custom_minimum_size.x = w
	_tour_card.size = Vector2(w, 0)
	var ms := _tour_card.get_combined_minimum_size()
	var pos := Vector2((size.x - w) * 0.5, 82.0)
	_tour_card.position = pos
	_tour_card.size = Vector2(w, ms.y)
	_tour_card.custom_minimum_size = Vector2(w, ms.y)

func _layout_toast() -> void:
	if _toast_root == null:
		return
	# Measure the wrapped text directly from the font, so the card is sized correctly on the
	# first frame a long message appears (reading the label's minimum size in the same frame
	# its wrap width changed gave a stale, very tall height).
	var max_label := minf(620.0, maxf(200.0, size.x - 120.0))
	var text: String = _toast_label.text
	var fs: int = _toast_label.get_theme_font_size("font_size")
	var font: Font = _toast_label.get_theme_font("font")
	var single := Vector2(float(mini(text.length(), 12)) * float(fs) * 0.6, float(fs) * 1.45)
	var measured := single
	if font != null and text != "":
		single = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		measured = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, max_label, fs)
	var wraps: bool = single.x > max_label or text.contains("\n")
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wraps else TextServer.AUTOWRAP_OFF
	var label_w: float = max_label if wraps else clampf(ceilf(single.x) + 2.0, 24.0, max_label)
	var label_h: float = maxf(ceilf(measured.y) + 1.0, float(fs) * 1.45)
	_toast_label.custom_minimum_size = Vector2(label_w, label_h)
	# Give the label its final width now so it shapes (wraps) at that width before the card is
	# measured; otherwise its cached minimum height still reflects the previous width.
	_toast_label.size = Vector2(label_w, label_h)
	_toast_root.custom_minimum_size = Vector2.ZERO
	_toast_root.size = Vector2.ZERO
	var ms := _toast_root.get_combined_minimum_size()
	var y := 82.0
	if _tour_active and _tour_card != null:
		y = _tour_card.position.y + _tour_card.size.y + 10.0
	var x := clampf((size.x - ms.x) * 0.5, 12.0, maxf(12.0, size.x - ms.x - 12.0))
	_toast_root.position = Vector2(x, y)
	_toast_root.size = ms

# ---------------------------------------------------------------------------
# Overlay: tour card, toast and help/credits dialogs
# ---------------------------------------------------------------------------

func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.z_index = 20
	add_child(_overlay)
	UIKit.full_rect(_overlay)

	# --- Tour card.
	_tour_root = Control.new()
	_tour_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tour_root.visible = false
	_overlay.add_child(_tour_root)
	UIKit.full_rect(_tour_root)

	_tour_card = UIKit.panel(Color(0.06, 0.09, 0.075, 0.94), 18, Color(1, 1, 1, 0.12), 1, 20, 16)
	_tour_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style := UIKit.stylebox(Color(0.06, 0.09, 0.075, 0.94), 18, Color(1, 1, 1, 0.12), 1, 20, 16)
	card_style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	card_style.shadow_size = 18
	card_style.shadow_offset = Vector2(0, 8)
	_tour_card.add_theme_stylebox_override("panel", card_style)
	_tour_root.add_child(_tour_card)
	var cv := UIKit.vbox(7)
	_tour_card.add_child(cv)
	var tr := UIKit.hbox(8)
	_tour_overline = UIKit.label("FIRST LOOK · 1 OF 7", 10, Schema.C_AMBER, "bold")
	tr.add_child(_tour_overline)
	tr.add_child(UIKit.spacer())
	_tour_auto = UIKit.label("Auto-advances · click Next anytime", 10, Color(0.86, 0.84, 0.78, 0.55), "regular")
	tr.add_child(_tour_auto)
	cv.add_child(tr)
	_tour_title = UIKit.label("", 25, Color(0.96, 0.95, 0.9), "display")
	cv.add_child(_tour_title)
	_tour_body = UIKit.wrapped_label("", 12, Color(0.9, 0.88, 0.82, 0.88), "regular", 560.0)
	cv.add_child(_tour_body)
	_tour_progress = Control.new()
	_tour_progress.custom_minimum_size = Vector2(0, 4)
	_tour_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.add_child(_tour_progress)
	var pbg := ColorRect.new()
	pbg.color = Color(1, 1, 1, 0.1)
	pbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(pbg)
	_tour_progress.add_child(pbg)
	_tour_progress_fill = ColorRect.new()
	_tour_progress_fill.color = Schema.C_AMBER
	_tour_progress_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tour_progress_fill.anchor_left = 0.0
	_tour_progress_fill.anchor_top = 0.0
	_tour_progress_fill.anchor_bottom = 1.0
	_tour_progress_fill.anchor_right = 0.0
	_tour_progress_fill.offset_left = 0.0
	_tour_progress_fill.offset_top = 0.0
	_tour_progress_fill.offset_bottom = 0.0
	_tour_progress_fill.offset_right = 0.0
	_tour_progress.add_child(_tour_progress_fill)
	var br := UIKit.hbox(6)
	_tour_skip = UIKit.compact_button("Skip tour", false, true, 84, 11)
	_tour_skip.pressed.connect(_on_tour_skip)
	br.add_child(_tour_skip)
	br.add_child(UIKit.spacer())
	_tour_back = UIKit.compact_button("Back", false, true, 64, 11)
	_tour_back.pressed.connect(_on_tour_back)
	br.add_child(_tour_back)
	_tour_next = UIKit.button("Next", "accent", "sm", 12)
	_tour_next.custom_minimum_size = Vector2(104, 32)
	_tour_next.pressed.connect(_on_tour_next)
	br.add_child(_tour_next)
	cv.add_child(br)

	# --- Toast (top centre, under the bar / tour card).
	_toast_root = PanelContainer.new()
	_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tsb := UIKit.stylebox(Color(0.06, 0.09, 0.075, 0.94), 16, Color(1, 1, 1, 0.12), 1, 14, 8)
	tsb.shadow_color = Color(0, 0, 0, 0.3)
	tsb.shadow_size = 10
	_toast_root.add_theme_stylebox_override("panel", tsb)
	_toast_root.visible = false
	_overlay.add_child(_toast_root)
	var th := UIKit.hbox(8)
	_toast_root.add_child(th)
	_toast_dot = Panel.new()
	_toast_dot.custom_minimum_size = Vector2(9, 9)
	_toast_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toast_dot.add_theme_stylebox_override("panel", UIKit.stylebox(Schema.C_AMBER, 5, Color.TRANSPARENT, 0, 0, 0))
	_toast_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	th.add_child(_toast_dot)
	_toast_label = UIKit.label("", 12, Color(0.95, 0.94, 0.89), "bold")
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.custom_minimum_size.x = 0
	_toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(_toast_label)

	# --- Help / Credits modal.
	_dialog_root = Control.new()
	_dialog_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_root.visible = false
	_overlay.add_child(_dialog_root)
	UIKit.full_rect(_dialog_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.03, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(dim)
	_dialog_root.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(center)
	_dialog_root.add_child(center)
	_dialog_card = UIKit.panel(Schema.C_PAPER, 18, Color(Schema.C_LINE, 0.9), 1, 28, 24)
	_dialog_card.custom_minimum_size.x = 660
	_dialog_card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_dialog_card)
	_dialog_box = UIKit.vbox(10)
	_dialog_card.add_child(_dialog_box)

# ---------------------------------------------------------------------------
# AppState wiring
# ---------------------------------------------------------------------------

func _on_workspace_changed(ws: String) -> void:
	_apply_workspace(ws)
	_on_state_changed()

func _on_project_changed_main(reason: String) -> void:
	if reason == "load":
		_layout()
		if plan_ws.has_method("_layout"):
			plan_ws.call_deferred("_layout")

func _apply_workspace(ws: String) -> void:
	var prev := _last_ws
	_last_ws = ws
	_layout()
	if plan_ws.has_method("_layout"):
		plan_ws.call_deferred("_layout")
	if ws == prev:
		return
	if bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
	match ws:
		"plan":
			if prev == "walkthrough" and WALKTHROUGH_BOOKMARKS.has(str(AppState.ui.get("activeBookmarkId", ""))):
				_wt_bookmark = str(AppState.ui.get("activeBookmarkId", ""))
			var pid := str(AppState.project.get("planCameraId", "cam-plan"))
			AppState.focus_bookmark(pid, {"duration": 0.65, "lighting": false})
		"walkthrough":
			AppState.focus_bookmark(_wt_bookmark, {"duration": 0.9, "lighting": true})
		"build":
			AppState.focus_bookmark("cam-build", {"duration": 0.9, "lighting": true})

func _on_state_changed() -> void:
	if AppState.workspace != _last_ws:
		_apply_workspace(AppState.workspace)
	var photo := bool(AppState.view.get("photoMode", false)) and AppState.workspace == "walkthrough"
	if photo != _last_photo:
		_last_photo = photo
		_layout()
	elif topbar != null:
		topbar.visible = not photo
	var split_now := bool(AppState.ui.get("splitView", true))
	if split_now != _last_split:
		_last_split = split_now
		_layout()
		if plan_ws.has_method("_layout"):
			plan_ws.call_deferred("_layout")
	if AppState.workspace == "walkthrough":
		var bm := str(AppState.ui.get("activeBookmarkId", ""))
		if WALKTHROUGH_BOOKMARKS.has(bm):
			_wt_bookmark = bm
	var dialog := str(AppState.ui.get("dialog", ""))
	if dialog != _last_dialog:
		_last_dialog = dialog
		_set_dialog(dialog)
	_dialog_open = dialog != ""
	_scene_input()
	if str(AppState.ui.get("toast", "")) == "" and _toast_root.visible:
		_toast_root.visible = false

func _scene_input() -> void:
	if scene_view == null or not scene_view.has_method("set_input_enabled"):
		return
	var gallery_open: bool = template_gallery != null and template_gallery.is_open()
	var enabled: bool = not _tour_active and not _dialog_open and not _photo_busy and not gallery_open
	scene_view.set_input_enabled(enabled)

func _toggle_library() -> void:
	if template_gallery == null:
		return
	if template_gallery.is_open():
		template_gallery.close_gallery()
	else:
		template_gallery.open_gallery()
	_scene_input()

func _on_gallery_closed() -> void:
	_scene_input()

# ---------------------------------------------------------------------------
# Frame loop: timeline playback, toast timeout, tour choreography
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	AppState.advance_playback(delta)
	if _toast_root != null and _toast_root.visible and Time.get_ticks_msec() > _toast_until:
		_toast_root.visible = false
		AppState.dismiss_toast()
	if _tour_active:
		_tour_tick(delta)
	_layout_progress()

func _layout_progress() -> void:
	if _tour_progress_fill == null or not _tour_active:
		return
	var dur := float(TOUR_STEPS[_tour_step].get("dur", 9.0))
	var p := clampf(_tour_t / maxf(0.1, dur), 0.0, 1.0)
	_tour_progress_fill.anchor_right = p
	_tour_progress_fill.offset_right = 0.0

# ---------------------------------------------------------------------------
# Tour
# ---------------------------------------------------------------------------

func start_tour() -> void:
	if _tour_active:
		return
	if bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
	AppState.set_ui({"dialog": ""})
	if plan_ws != null and bool(plan_ws.get("_palette_open")) and plan_ws.has_method("_on_palette_pressed"):
		plan_ws._on_palette_pressed()
	AppState.start_tour()
	_tour_active = true
	_tour_root.visible = true
	_tour_enter(0)
	_scene_input()

func _on_replay_tour() -> void:
	if _tour_active:
		return
	AppState.reset_to_demo(false)
	start_tour()

func _on_tour_skip() -> void:
	_end_tour(false)

func _on_tour_back() -> void:
	if not _tour_active:
		return
	if _tour_step > 0:
		_tour_enter(_tour_step - 1)

func _on_tour_next() -> void:
	if not _tour_active:
		return
	if _tour_step >= TOUR_STEPS.size() - 1:
		_end_tour(true)
	else:
		_tour_enter(_tour_step + 1)

func _end_tour(completed: bool) -> void:
	if not _tour_active:
		return
	if scene_view.has_method("is_reveal_playing") and scene_view.is_reveal_playing():
		scene_view.stop_cutaway_reveal()
	AppState.set_build({"playing": false})
	AppState.set_ui({"tourHint": ""})
	_tour_active = false
	_tour_root.visible = false
	AppState.finish_tour()
	_scene_input()
	if completed:
		AppState.show_toast("success", "Tour complete. The cutaway stays pinned — scrub the timeline, move the section plane or switch layers to keep exploring.")

func _tour_enter(step: int) -> void:
	_tour_step = int(clampf(float(step), 0.0, float(TOUR_STEPS.size() - 1)))
	_tour_t = 0.0
	_tour_flags = {"preview": false, "commit": false, "ghost": false, "unghost": false, "save": false, "reopen": false, "rewound": false}
	_tour_stage_last = -1.0
	AppState.set_tour_step(_tour_step)
	_update_tour_ui()
	match _tour_step:
		0:
			AppState.set_ui({"tourHint": "This is the Woodland Cabin plan. Every wall, opening and piece of furniture here is editable."})
			if AppState.workspace != "plan":
				AppState.set_workspace("plan")
			AppState.focus_bookmark("cam-plan", {"duration": 0.8, "lighting": false})
			AppState.clear_selection()
		1:
			AppState.set_ui({"tourHint": "Drag the Bedroom partition south by 0.35 m — or watch it move. Areas, doors and the 3D view update together."})
			if AppState.workspace != "plan":
				AppState.set_workspace("plan")
			AppState.focus_bookmark("cam-plan", {"duration": 0.7, "lighting": false})
			AppState.set_selection("wall", "w-feature")
		2:
			AppState.set_ui({"tourHint": ""})
			if AppState.workspace != "walkthrough":
				AppState.set_workspace("walkthrough")
			AppState.focus_bookmark("cam-kitchen", {"duration": 1.5})
			AppState.clear_selection()
		3:
			AppState.set_ui({"tourHint": ""})
			if AppState.workspace != "build":
				AppState.set_workspace("build")
			AppState.set_build({
				"stageIndex": 5.0, "playing": false, "mode": "tour", "isolated": "", "roofOff": false,
				"layers": {"site": "show", "foundation": "show", "framing": "show", "services": "show", "envelope": "show", "finishes": "show", "furnishings": "show"},
				"section": {"enabled": true, "axis": "x", "position": 0.75, "pinned": true, "reveal": 1.0},
			})
			AppState.focus_bookmark("cam-cutaway", {"duration": 1.0, "lighting": true})
			AppState.set_ui({"legend": true, "layerNote": "framing"})
		4:
			AppState.set_ui({"tourHint": "", "layerNote": ""})
			if AppState.workspace != "build":
				AppState.set_workspace("build")
			AppState.set_build({
				"stageIndex": 5.0, "playing": false, "mode": "tour", "isolated": "", "roofOff": false,
				"layers": {"site": "show", "foundation": "show", "framing": "show", "services": "show", "envelope": "show", "finishes": "show", "furnishings": "show"},
				"section": {"enabled": false, "axis": "x", "position": 0.75, "pinned": false, "reveal": 1.0},
			})
		5:
			AppState.set_ui({"tourHint": ""})
			if AppState.workspace != "plan":
				AppState.set_workspace("plan")
			AppState.focus_bookmark("cam-plan", {"duration": 0.8, "lighting": false})
		6:
			AppState.set_ui({"tourHint": ""})
			_on_reveal_requested()

func _tour_tick(delta: float) -> void:
	_tour_t += delta
	var t := _tour_t
	match _tour_step:
		1:
			if not bool(_tour_flags.get("preview", false)) and t > 1.15:
				_tour_flags["preview"] = true
				_tour_preview_move()
			if not bool(_tour_flags.get("commit", false)) and t > 2.9:
				_tour_flags["commit"] = true
				_tour_commit_move()
		2:
			pass
		3:
			if not bool(_tour_flags.get("ghost", false)) and t > 2.4:
				_tour_flags["ghost"] = true
				AppState.set_layer_mode("envelope", "ghost")
			if not bool(_tour_flags.get("unghost", false)) and t > 6.2:
				_tour_flags["unghost"] = true
				AppState.set_layer_mode("envelope", "show")
		4:
			_tour_tick_rewind(t)
		5:
			if not bool(_tour_flags.get("save", false)) and t > 1.0:
				_tour_flags["save"] = true
				_tour_save()
			if not bool(_tour_flags.get("reopen", false)) and t > 2.7:
				_tour_flags["reopen"] = true
				_tour_reopen()
	var dur := float(TOUR_STEPS[_tour_step].get("dur", 9.0))
	if t >= dur:
		_on_tour_next()

func _tour_preview_move() -> void:
	var p: Dictionary = AppState.project
	var w: Dictionary = Geometry.find_wall(p, "w-feature")
	if w.is_empty():
		return
	var res: Dictionary = AppState.preview_wall_move("w-feature", Vector2(0.0, 0.35))
	if bool(res.get("valid", false)):
		AppState.set_preview(res["project"], res["issues"], true)
	else:
		res = AppState.preview_wall_move("w-feature", Vector2(0.0, 0.2))
		if bool(res.get("valid", false)):
			AppState.set_preview(res["project"], res["issues"], true)
	AppState.set_selection("wall", "w-feature")

func _tour_commit_move() -> void:
	var p: Dictionary = AppState.preview
	if p.is_empty():
		return
	var res: Dictionary = AppState.commit_project(p, "Move bedroom partition", {"wall": "w-feature"})
	if bool(res.get("ok", false)):
		AppState.set_selection("wall", "w-feature")
		AppState.show_toast("success", "Partition moved. Doors, room areas and the 3D model updated together — Ctrl+Z undoes it.")
		AppState.set_ui({"tourHint": "Moved. Every affected room area was recalculated. Undo with Ctrl+Z keeps the original layout."})

func _tour_tick_rewind(t: float) -> void:
	if bool(_tour_flags.get("rewound", false)):
		return
	var target := 5.0
	if t < 0.5:
		target = 5.0
	elif t < 0.8:
		target = 5.0
	elif t < 4.2:
		var k := (t - 0.8) / 3.4
		target = lerpf(5.0, 2.0, k * k * (3.0 - 2.0 * k))
	elif t < 4.9:
		target = 2.0
	elif t < 7.8:
		var k2 := (t - 4.9) / 2.9
		target = lerpf(2.0, 5.0, k2 * k2 * (3.0 - 2.0 * k2))
	else:
		target = 5.0
		_tour_flags["rewound"] = true
	if absf(target - _tour_stage_last) > 0.035 or (absf(target - 5.0) < 0.01 and absf(float(AppState.build.get("stageIndex", 5.0)) - 5.0) > 0.001) or (absf(target - 2.0) < 0.01 and absf(float(AppState.build.get("stageIndex", 2.0)) - 2.0) > 0.001):
		_tour_stage_last = target
		AppState.set_build({"stageIndex": target, "playing": false})

func _tour_save() -> void:
	var path := "user://projects/tour-woodland-cabin.housewright.json"
	var snap: Dictionary = AppState.project_snapshot()
	var res: Dictionary = IO.save_project(snap, path)
	if bool(res.get("ok", false)):
		AppState.mark_saved(snap, path)
		AppState.show_toast("success", "Saved %s — an ordinary JSON project file." % path.get_file())
	else:
		AppState.show_toast("error", str(res.get("message", "Could not save the project.")))

func _tour_reopen() -> void:
	var path := "user://projects/tour-woodland-cabin.housewright.json"
	var res: Dictionary = IO.load_path(path)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("message", "Could not reopen the saved project.")))
		return
	AppState.load_project(res["project"], str(res.get("path", path)), {"workspace": "plan", "defer_camera": true})
	AppState.focus_bookmark("cam-plan", {"immediate": true, "duration": 0.0, "lighting": false})
	AppState.set_selection("wall", "w-feature")
	AppState.show_toast("success", "Reopened the saved file: the moved partition, room areas and 3D model match what was saved.")

func _update_tour_ui() -> void:
	var st: Dictionary = TOUR_STEPS[_tour_step]
	_tour_overline.text = "FIRST LOOK  ·  %d OF %d" % [_tour_step + 1, TOUR_STEPS.size()]
	_tour_title.text = str(st.get("title", ""))
	_tour_body.text = str(st.get("body", ""))
	_tour_back.disabled = _tour_step == 0
	_tour_next.text = "Finish" if _tour_step >= TOUR_STEPS.size() - 1 else "Next"
	_tour_auto.text = "Auto-advances · click Next anytime"
	_layout_tour_card()
	_layout_progress()

# ---------------------------------------------------------------------------
# Cutaway reveal
# ---------------------------------------------------------------------------

func _on_reveal_requested() -> void:
	if scene_view.has_method("is_reveal_playing") and scene_view.is_reveal_playing():
		return
	if bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
	if AppState.workspace != "build":
		AppState.set_workspace("build")
	if _tour_active and _tour_step != 6:
		# A manual request during the tour leaves the tour cleanly.
		_tour_active = false
		_tour_root.visible = false
		AppState.finish_tour()
	AppState.set_view({"lighting": "golden"})
	AppState.set_ui({"layerNote": ""})
	AppState.set_build({
		"stageIndex": 5.0, "playing": false, "mode": "tour", "isolated": "", "roofOff": false,
		"layers": {"site": "show", "foundation": "show", "framing": "show", "services": "show", "envelope": "show", "finishes": "show", "furnishings": "show"},
		"section": {"enabled": true, "axis": "x", "position": 9.0, "pinned": true, "reveal": 0.0},
	})
	var pose: Dictionary = AppState.bookmark_pose("cam-cutaway")
	if not pose.is_empty():
		AppState.set_ui({"activeBookmarkId": "cam-cutaway"})
		scene_view.apply_camera_pose(pose, 0.0, true, "orbit", "cam-cutaway")
	AppState.set_reveal_playing(true)
	scene_view.start_cutaway_reveal(5.0, 9.0, -1.2)
	_scene_input()

func _on_cutaway_finished() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_cutaway_toast_ms < 600:
		return
	_last_cutaway_toast_ms = now
	AppState.show_toast("success", "Reveal complete. The section is pinned — drag the plane, toggle layers or scrub the timeline to inspect further.")

# ---------------------------------------------------------------------------
# Photo capture
# ---------------------------------------------------------------------------

func _on_photo_save_requested() -> void:
	if _photo_busy:
		return
	_photo_busy = true
	_scene_input()
	var photo: Dictionary = AppState.view.get("photo", {}).duplicate(true)
	var res_str := str(photo.get("resolution", "1920x1080"))
	var w := 1920
	var h := 1080
	var parts := res_str.split("x")
	if parts.size() == 2:
		w = maxi(640, int(parts[0]))
		h = maxi(360, int(parts[1]))
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var path := "user://exports/housewright-photo-%s-%dx%d.png" % [stamp, w, h]
	photo["savePath"] = path
	var result: Dictionary = await scene_view.capture_photo(w, h, photo)
	_photo_busy = false
	walk_panel.show_photo_result(result)
	_scene_input()
	if bool(result.get("ok", false)):
		AppState.show_toast("success", "Photo saved and verified: %d × %d PNG · %s" % [int(result.get("width", 0)), int(result.get("height", 0)), str(result.get("abs_path", path))])
	else:
		AppState.show_toast("error", "Photo capture failed: %s" % str(result.get("error", "no PNG was written")))

# ---------------------------------------------------------------------------
# Toast
# ---------------------------------------------------------------------------

func _on_toast_requested(kind: String, text: String) -> void:
	if _toast_root == null:
		return
	var col: Color = Schema.C_AMBER
	match kind:
		"success":
			col = Color(0.52, 0.74, 0.52)
		"error":
			col = Color(0.9, 0.42, 0.34)
		"warning":
			col = Color(0.88, 0.62, 0.3)
	_toast_dot.add_theme_stylebox_override("panel", UIKit.stylebox(col, 5, Color.TRANSPARENT, 0, 0, 0))
	_toast_label.text = text
	_toast_label.custom_minimum_size.x = minf(620.0, maxf(200.0, size.x - 120.0))
	_toast_root.visible = true
	_toast_until = Time.get_ticks_msec() + 4800
	_layout_toast()
	# Containers only settle their wrapped text after a layout pass; re-measure once after it.
	call_deferred("_relayout_toast")

func _relayout_toast() -> void:
	if _toast_root != null and _toast_root.visible:
		_layout_toast()

# ---------------------------------------------------------------------------
# Help and credits dialogs
# ---------------------------------------------------------------------------

func _set_dialog(kind: String) -> void:
	_dialog_kind = kind
	if kind == "":
		_dialog_root.visible = false
		return
	for c in _dialog_box.get_children():
		_dialog_box.remove_child(c)
		c.free()
	_dialog_root.visible = true
	if kind == "credits":
		_fill_credits()
	else:
		_fill_help()

func _dialog_heading(overline: String, title: String, intro: String) -> void:
	_dialog_box.add_child(UIKit.label(overline, 10, Schema.C_INK_SOFT, "bold"))
	_dialog_box.add_child(UIKit.label(title, 32, Schema.C_INK, "display"))
	var p := UIKit.wrapped_label(intro, 13, Schema.C_INK_SOFT, "regular", 600.0)
	_dialog_box.add_child(p)
	_dialog_box.add_child(UIKit.divider(Color(Schema.C_INK, 0.12), false, 1.0))

func _dialog_section(title: String, lines: Array) -> void:
	var box := UIKit.vbox(3)
	box.add_child(UIKit.label(title, 12, Schema.C_INK, "bold"))
	for ln in lines:
		var row := UIKit.hbox(8)
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(6, 6)
		dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		dot.add_theme_stylebox_override("panel", UIKit.stylebox(Schema.C_AMBER, 3, Color.TRANSPARENT, 0, 0, 0))
		row.add_child(UIKit.spacer(false, false, Vector2(0, 4)))
		row.add_child(dot)
		var l := UIKit.wrapped_label(str(ln), 12, Schema.C_INK_SOFT, "regular", 560.0)
		row.add_child(l)
		box.add_child(row)
	_dialog_box.add_child(box)

func _fill_help() -> void:
	_dialog_heading("HELP & CONTROLS", "Using Housewright", "Housewright is a design-exploration and education study. Nothing here is a permit drawing, a structural design, or building instructions.")
	_dialog_section("Plan", [
		"Click to select a wall, opening, room or piece of furniture. Drag a wall or furniture piece to move it; invalid drops preview in amber and explain why before you commit.",
		"Double-click or use the inspector fields for numeric entry. Use Measure for distances, Fit to reframe, and Compare to overlay the last saved version.",
		"Add furniture from the Furniture library. Undo and Redo cover every committed edit.",
	])
	_dialog_section("Walkthrough", [
		"Drag to orbit; right-drag to pan; scroll to zoom. Click any object to select it, then edit in Plan.",
		"Switch to First person to walk with W A S D or the arrow keys, Shift to hurry. You collide with walls and glass and can walk through doors, onto the deck and down the steps.",
		"Bookmarks jump to Approach, Kitchen, Living Room and Deck. Daylight, Golden Hour and Night change light only.",
		"Photo Mode (H, or the button) hides the interface. Set exposure, FOV, focus distance, aperture and depth of field, then Capture PNG for a verified clean frame.",
	])
	_dialog_section("Build View", [
		"Play, pause, step or scrub the timeline: Site, Foundation, Framing, Rough-ins, Finishes, Complete. Tour blends layers; Inspection snaps to stage stops.",
		"Every layer can be shown, ghosted, hidden or isolated. Roof-off hides the roof in 3D only.",
		"Enable the Section plane to slice the house. Finished rooms and illustrative framing stay on opposite sides; the bright band shows the cut edge. Watch the reveal runs a five-second fixed-camera cutaway.",
		"Framing, foundation and services are illustrative teaching overlays — not engineered sizes.",
	])
	_dialog_section("Files & shortcuts", [
		"Ctrl+Z undo · Ctrl+Shift+Z or Ctrl+Y redo · Ctrl+S save · H Photo Mode · Esc closes Photo Mode, dialogs and menus · F1 opens this help.",
		"Projects save as ordinary *.housewright.json files under your Housewright projects folder. Missing assets or materials are reported and shown as safe striped placeholders; the project is never silently changed.",
	])
	var close_row := UIKit.hbox(8)
	close_row.add_child(UIKit.spacer())
	var close := UIKit.button("Close", "primary", "md", 13)
	close.pressed.connect(func() -> void: AppState.set_ui({"dialog": ""}))
	close_row.add_child(close)
	_dialog_box.add_child(close_row)

func _fill_credits() -> void:
	_dialog_heading("CREDITS & LICENCES", "Built from original work", "Housewright is an original design-exploration app. No third-party models, textures, plans or photographs ship with it.")
	_dialog_section("Application & content", [
		"Design, code, procedural materials and textures, the Woodland Cabin project, 3D models and interface: original work made for Housewright.",
		"Framing, foundation and service routes are simplified illustrative geometry for education only.",
	])
	_dialog_section("Engine", [
		"Built with Godot Engine 4.8 (MIT licence) using the Forward+ Vulkan renderer.",
	])
	_dialog_section("Typefaces", [
		"DM Serif Display by Colophon Foundry / Google Fonts — SIL Open Font License 1.1.",
		"Lato by Łukasz Dziedzic — SIL Open Font License 1.1.",
	])
	_dialog_section("Your files", [
		"Projects are plain JSON. Photos are PNG files written to the Housewright exports folder. Nothing is uploaded anywhere.",
	])
	var close_row := UIKit.hbox(8)
	close_row.add_child(UIKit.spacer())
	var close := UIKit.button("Close", "primary", "md", 13)
	close.pressed.connect(func() -> void: AppState.set_ui({"dialog": ""}))
	close_row.add_child(close)
	_dialog_box.add_child(close_row)

# ---------------------------------------------------------------------------
# Keyboard shortcuts
# ---------------------------------------------------------------------------

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: InputEventKey = event
	if template_gallery != null and template_gallery.is_open():
		if k.keycode == KEY_ESCAPE:
			template_gallery.close_gallery()
			get_viewport().set_input_as_handled()
		elif k.ctrl_pressed and k.shift_pressed and k.keycode == KEY_O:
			template_gallery.close_gallery()
			get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.shift_pressed and k.keycode == KEY_O and not _tour_active:
		_toggle_library()
		get_viewport().set_input_as_handled()
		return
	if _tour_active:
		if k.keycode == KEY_ESCAPE:
			_end_tour(false)
			get_viewport().set_input_as_handled()
		elif k.keycode == KEY_RIGHT or k.keycode == KEY_ENTER:
			_on_tour_next()
			get_viewport().set_input_as_handled()
		elif k.keycode == KEY_LEFT:
			_on_tour_back()
			get_viewport().set_input_as_handled()
		return
	if _dialog_open:
		if k.keycode == KEY_ESCAPE:
			AppState.set_ui({"dialog": ""})
			get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_ESCAPE and bool(AppState.view.get("photoMode", false)):
		AppState.set_photo_mode(false)
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_F1:
		AppState.set_ui({"dialog": "help"})
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode == KEY_Z:
		if k.shift_pressed:
			AppState.redo()
		else:
			AppState.undo()
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode == KEY_Y:
		AppState.redo()
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode == KEY_S:
		topbar.save_current()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_H and AppState.workspace == "walkthrough" and not _photo_busy:
		AppState.set_photo_mode(not bool(AppState.view.get("photoMode", false)))
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_SPACE and AppState.workspace == "build" and not _photo_busy:
		var playing := bool(AppState.build.get("playing", false))
		if playing:
			AppState.set_build({"playing": false})
		else:
			if float(AppState.build.get("stageIndex", 5.0)) >= 4.995:
				AppState.set_build({"stageIndex": 0.0})
			AppState.set_build({"playing": true})
		get_viewport().set_input_as_handled()

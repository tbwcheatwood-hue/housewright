extends Control
class_name HWTemplateGallery
## House Library / Template Gallery overlay.
## Grid of bundled houses and user-saved templates with thumbnails, stats, filter pills and a live
## search. Opens bundled templates as editable copies (AppState.open_template) or jumps straight
## into a walkthrough preview. Styled with uikit.gd (oatmeal paper cards, forest ink, amber accents).

signal closed
signal template_opened(id: String)

const Schema = preload("res://src/core/schema.gd")
const UIKit = preload("res://src/ui/uikit.gd")
const Catalog = preload("res://src/core/project_catalog.gd")

const FILTERS := ["All", "Single-Story", "Multi-Level", "Modern", "Traditional", "Compact / ADU", "Shop & Garage", "Custom / Blank"]

var _open: bool = false
var _filter: String = "All"
var _search: String = ""
var _columns: int = 3

var _outer: MarginContainer
var _panel: PanelContainer
var _filter_btns: Dictionary = {}
var _search_edit: LineEdit
var _count_label: Label
var _scroll: ScrollContainer
var _cards_box: VBoxContainer
var _grid: GridContainer
var _bundled_empty: Label
var _user_grid: GridContainer
var _user_empty: Label
var _save_dialog: PanelContainer
var _save_name: LineEdit
var _save_error: Label
var _built: bool = false


func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 40
	_build()
	resized.connect(_on_resized)
	_on_resized()
	refresh()


func _build() -> void:
	if _built:
		return
	_built = true
	# --- Scrim.
	var scrim := ColorRect.new()
	scrim.color = Color(0.03, 0.045, 0.038, 0.72)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(scrim)
	add_child(scrim)

	_outer = MarginContainer.new()
	_outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(_outer)
	add_child(_outer)

	_panel = UIKit.panel(Schema.C_PAPER, 18, Schema.C_LINE, 1, 0, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := UIKit.stylebox(Schema.C_PAPER, 18, Schema.C_LINE, 1, 0, 0)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	sb.shadow_size = 28
	sb.shadow_offset = Vector2(0, 12)
	_panel.add_theme_stylebox_override("panel", sb)
	_outer.add_child(_panel)

	var pad := UIKit.margin(24, 18, 24, 16)
	_panel.add_child(pad)
	var root := UIKit.vbox(10)
	pad.add_child(root)

	# --- Header.
	var header := UIKit.hbox(10)
	root.add_child(header)
	var titles := UIKit.vbox(1)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(titles)
	titles.add_child(UIKit.label("HOUSE LIBRARY", 10, Schema.C_TERRACOTTA, "bold"))
	titles.add_child(UIKit.label("Pick a house, or start from a blank lot", 26, Schema.C_INK, "display"))
	titles.add_child(UIKit.label("Open a bundled house as an editable copy. Bundled files are never overwritten — Save writes to your own projects folder.", 11, Schema.C_MUTED, "regular"))
	var btn_row := UIKit.hbox(8)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(btn_row)
	var resume := UIKit.button("Resume current project", "accent", "sm", 12)
	resume.tooltip_text = "Close the library and keep working on the current project."
	resume.pressed.connect(close_gallery)
	btn_row.add_child(resume)
	var save_btn := UIKit.button("Save Current as Template…", "light", "sm", 12)
	save_btn.tooltip_text = "Save the current project into your personal template library (user://templates)."
	save_btn.pressed.connect(_open_save_dialog)
	btn_row.add_child(save_btn)
	var close_btn := UIKit.button("Close", "primary", "sm", 12)
	close_btn.tooltip_text = "Close the library (Esc)"
	close_btn.pressed.connect(close_gallery)
	btn_row.add_child(close_btn)

	# --- Filters and search.
	var filter_row := UIKit.hbox(6)
	root.add_child(filter_row)
	var pills := HFlowContainer.new()
	pills.add_theme_constant_override("h_separation", 5)
	pills.add_theme_constant_override("v_separation", 5)
	pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_row.add_child(pills)
	for token in FILTERS:
		var b := UIKit.button(token, "primary" if token == "All" else "light", "xs", 11)
		b.pressed.connect(_on_filter.bind(str(token)))
		pills.add_child(b)
		_filter_btns[str(token)] = b
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search houses, styles, tags…"
	_search_edit.custom_minimum_size = Vector2(248, 30)
	_search_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_line_edit(_search_edit)
	_search_edit.text_changed.connect(_on_search_changed)
	filter_row.add_child(_search_edit)

	root.add_child(UIKit.divider(Color(Schema.C_INK, 0.12), false, 1.0))

	# --- Scroll body.
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_scroll)
	_cards_box = UIKit.vbox(8)
	_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_cards_box)

	var bundled_head := UIKit.hbox(8)
	_cards_box.add_child(bundled_head)
	bundled_head.add_child(UIKit.label("BUNDLED HOUSES", 10, Schema.C_MUTED, "bold"))
	bundled_head.add_child(UIKit.spacer())
	_count_label = UIKit.label("", 10, Schema.C_MUTED, "regular")
	bundled_head.add_child(_count_label)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	_cards_box.add_child(_grid)
	_bundled_empty = UIKit.label("No houses match that filter or search.", 12, Schema.C_MUTED, "regular")
	_bundled_empty.visible = false
	_cards_box.add_child(_bundled_empty)

	_cards_box.add_child(UIKit.spacer(false, false, Vector2(0, 6)))
	var user_head := UIKit.hbox(8)
	_cards_box.add_child(user_head)
	user_head.add_child(UIKit.label("MY SAVED TEMPLATES", 10, Schema.C_MUTED, "bold"))
	user_head.add_child(UIKit.spacer())
	user_head.add_child(UIKit.label("user://templates", 10, Schema.C_MUTED, "regular"))
	_user_grid = GridContainer.new()
	_user_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_user_grid.add_theme_constant_override("h_separation", 14)
	_user_grid.add_theme_constant_override("v_separation", 14)
	_cards_box.add_child(_user_grid)
	_user_empty = UIKit.wrapped_label("No saved templates yet. Arrange or edit a project, then use “Save Current as Template…” to keep it here.", 12, Schema.C_MUTED, "regular", 520.0)
	_cards_box.add_child(_user_empty)

	_build_save_dialog()


func _style_line_edit(le: LineEdit) -> void:
	le.add_theme_font_override("font", UIKit.font("regular"))
	le.add_theme_font_size_override("font_size", 13)
	le.add_theme_color_override("font_color", Schema.C_INK)
	le.add_theme_color_override("font_placeholder_color", Color(Schema.C_MUTED, 0.85))
	le.add_theme_color_override("caret_color", Schema.C_INK)
	le.add_theme_stylebox_override("normal", UIKit.stylebox(Schema.C_CARD, 9, Schema.C_LINE, 1, 10, 5))
	le.add_theme_stylebox_override("focus", UIKit.stylebox(Schema.C_CARD, 9, Schema.C_AMBER, 1, 10, 5))


func _build_save_dialog() -> void:
	_save_dialog = UIKit.panel(Schema.C_CARD, 16, Schema.C_LINE, 1, 20, 16)
	_save_dialog.visible = false
	_save_dialog.z_index = 60
	_save_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_save_dialog)
	var v := UIKit.vbox(8)
	_save_dialog.add_child(v)
	v.add_child(UIKit.label("SAVE AS TEMPLATE", 10, Schema.C_TERRACOTTA, "bold"))
	v.add_child(UIKit.label("Save Current Project as Template", 20, Schema.C_INK, "display"))
	v.add_child(UIKit.wrapped_label("The current project is copied to user://templates as an editable template. Your open project and its file are left as they are.", 11, Schema.C_MUTED, "regular", 360.0))
	_save_name = LineEdit.new()
	_save_name.placeholder_text = "Template name"
	_save_name.custom_minimum_size = Vector2(360, 34)
	_style_line_edit(_save_name)
	_save_name.text_submitted.connect(func(_t: String) -> void: _confirm_save_template())
	v.add_child(_save_name)
	_save_error = UIKit.label("", 11, Schema.C_ERROR, "regular")
	_save_error.visible = false
	v.add_child(_save_error)
	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	var cancel := UIKit.button("Cancel", "light", "sm", 12)
	cancel.pressed.connect(_close_save_dialog)
	row.add_child(cancel)
	var save := UIKit.button("Save Template", "primary", "sm", 12)
	save.pressed.connect(_confirm_save_template)
	row.add_child(save)


func _on_resized() -> void:
	if _outer != null:
		_outer.add_theme_constant_override("margin_left", int(clampf(size.x * 0.05, 18.0, 110.0)))
		_outer.add_theme_constant_override("margin_right", int(clampf(size.x * 0.05, 18.0, 110.0)))
		_outer.add_theme_constant_override("margin_top", int(clampf(size.y * 0.04, 16.0, 44.0)))
		_outer.add_theme_constant_override("margin_bottom", int(clampf(size.y * 0.04, 16.0, 44.0)))
	if _save_dialog != null and _save_dialog.visible:
		_position_save_dialog()
	var cols := 4 if size.x >= 1560.0 else (3 if size.x >= 1200.0 else (2 if size.x >= 760.0 else 1))
	if cols != _columns or _grid == null:
		_columns = cols
		if _grid != null:
			_grid.columns = _columns
		if _user_grid != null:
			_user_grid.columns = _columns


func _position_save_dialog() -> void:
	_save_dialog.size = _save_dialog.get_combined_minimum_size()
	_save_dialog.position = Vector2(maxf(12.0, (size.x - _save_dialog.size.x) * 0.5), maxf(12.0, (size.y - _save_dialog.size.y) * 0.5))


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func is_open() -> bool:
	return _open


func open_gallery(focus_user: bool = false) -> void:
	refresh()
	visible = true
	_open = true
	_on_resized()
	if focus_user:
		call_deferred("_scroll_to_user")


func _scroll_to_user() -> void:
	if _scroll != null:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func close_gallery() -> void:
	if not _open:
		return
	_close_save_dialog()
	visible = false
	_open = false
	closed.emit()


func refresh() -> void:
	if not _built:
		return
	var entries: Array = Catalog.load_catalog()
	var user_entries: Array = Catalog.list_user_templates()
	var q := _search.strip_edges().to_lower()
	_clear_grid(_grid)
	_clear_grid(_user_grid)
	var shown := 0
	var current_id := str(AppState.project.get("id", ""))
	var current_path := str(AppState.file_path)
	for e in entries:
		if not (e is Dictionary):
			continue
		var entry: Dictionary = e
		if not _matches_filter(entry):
			continue
		if q != "" and not _matches_search(entry, q):
			continue
		var is_current := str(entry.get("id", "")) == current_id and not current_path.begins_with("user://templates/")
		_grid.add_child(_make_card(entry, false, is_current))
		shown += 1
	_bundled_empty.visible = shown == 0
	_count_label.text = "%d of %d shown" % [shown, entries.size()]
	var user_shown := 0
	for e in user_entries:
		if not (e is Dictionary):
			continue
		var uentry: Dictionary = e
		if q != "" and not _matches_search(uentry, q):
			continue
		var ucurrent := str(uentry.get("file", "")) == current_path
		_user_grid.add_child(_make_card(uentry, true, ucurrent))
		user_shown += 1
	_user_empty.visible = user_shown == 0
	_grid.columns = _columns
	_user_grid.columns = _columns


func _matches_filter(entry: Dictionary) -> bool:
	if _filter == "All":
		return true
	var tags: Array = entry.get("tags", [])
	return tags.has(_filter)


func _matches_search(entry: Dictionary, q: String) -> bool:
	var hay := "%s %s %s %s" % [str(entry.get("name", "")), str(entry.get("style", "")), str(entry.get("tagline", "")), " ".join(PackedStringArray(entry.get("tags", [])))]
	return hay.to_lower().contains(q)


func _clear_grid(g: GridContainer) -> void:
	for c in g.get_children():
		g.remove_child(c)
		c.queue_free()


func _on_filter(token: String) -> void:
	_filter = token
	for k in _filter_btns:
		UIKit.style_button(_filter_btns[k], "primary" if str(k) == _filter else "light")
	refresh()


func _on_search_changed(text: String) -> void:
	_search = text
	refresh()


# ---------------------------------------------------------------------------
# Cards
# ---------------------------------------------------------------------------

func _make_card(entry: Dictionary, is_user: bool, is_current: bool) -> PanelContainer:
	var card := UIKit.panel(Schema.C_CARD, 14, Schema.C_LINE, 1, 12, 12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := UIKit.vbox(6)
	card.add_child(v)

	# --- Thumbnail or styled placeholder.
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(_card_min_width(), 150)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UIKit.stylebox(Schema.C_FOREST_2, 9, Color.TRANSPARENT, 0, 0, 0))
	v.add_child(frame)
	var tex_path := str(entry.get("thumbnail", ""))
	var tex: Texture2D = null
	if tex_path != "" and ResourceLoader.exists(tex_path):
		tex = load(tex_path) as Texture2D
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(tr)
	else:
		var bg := ColorRect.new()
		bg.color = Schema.C_FOREST_2
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(bg)
		var cc := CenterContainer.new()
		cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(cc)
		cc.add_child(UIKit.label(_initials(str(entry.get("name", "House"))), 34, Schema.C_AMBER_SOFT, "display"))

	# --- Title row with style badge.
	var title_row := UIKit.hbox(6)
	v.add_child(title_row)
	var name_label := UIKit.wrapped_label(str(entry.get("name", "Untitled")), 18, Schema.C_INK, "display")
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.custom_minimum_size.x = 60
	title_row.add_child(name_label)
	if is_current:
		title_row.add_child(UIKit.tag("CURRENT", Schema.C_AMBER, Schema.C_INK, 9))
	var style_text := str(entry.get("style", "Custom"))
	title_row.add_child(UIKit.tag(style_text.to_upper(), Schema.C_SAGE if not is_user else Schema.C_AMBER_SOFT, Schema.C_INK, 9))

	# --- Stats line.
	var stats := _stats_text(entry)
	var stats_label := UIKit.label(stats, 11, Schema.C_INK_SOFT, "bold")
	v.add_child(stats_label)
	var tag_line := UIKit.wrapped_label(str(entry.get("tagline", "")), 11, Schema.C_MUTED, "regular", 230.0)
	tag_line.max_lines_visible = 2
	tag_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(tag_line)
	v.add_child(UIKit.spacer(false, false, Vector2(0, 1)))

	# --- Actions.
	var actions := UIKit.hbox(6)
	v.add_child(actions)
	var open_btn := UIKit.button("Open Project", "primary", "sm", 11)
	open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_btn.tooltip_text = "Open an editable copy of this house in the Plan workspace."
	open_btn.pressed.connect(_on_open_pressed.bind(entry, is_user, false))
	actions.add_child(open_btn)
	var preview_btn := UIKit.button("Preview Walkthrough", "light", "sm", 11)
	preview_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_btn.tooltip_text = "Open the house and jump straight into the 3D walkthrough."
	preview_btn.pressed.connect(_on_open_pressed.bind(entry, is_user, true))
	actions.add_child(preview_btn)
	return card


func _card_min_width() -> float:
	return 260.0


func _initials(text: String) -> String:
	var parts := text.split(" ", false)
	var out := ""
	for p in parts:
		if out.length() < 2 and p.length() > 0:
			out += p.substr(0, 1).to_upper()
	if out == "":
		out = "HW"
	return out


func _stats_text(entry: Dictionary) -> String:
	var area := float(entry.get("area_sqft", 0.0))
	var beds := int(entry.get("bedrooms", 0))
	var baths := float(entry.get("bathrooms", 0.0))
	var stories := int(entry.get("stories", 1))
	if beds <= 0 and area <= 0.0:
		return "Lot only · ready to draw"
	var bath_text := str(int(round(baths))) if absf(baths - round(baths)) < 0.01 else ("%.1f" % baths)
	var parts: Array = ["%s sq ft" % _fmt_int(int(round(area))), "%d bed" % beds, "%s bath" % bath_text, "%d %s" % [stories, "story" if stories == 1 else "stories"]]
	return "  ·  ".join(PackedStringArray(parts))


func _fmt_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s.substr(i, 1) + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" + out) if n < 0 else out


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _on_open_pressed(entry: Dictionary, is_user: bool, preview_walkthrough: bool) -> void:
	var target := str(entry.get("file", "")) if is_user else str(entry.get("id", ""))
	if target == "":
		target = str(entry.get("file", ""))
	var opts: Dictionary = {}
	if preview_walkthrough:
		opts["preview_walkthrough"] = true
	var res: Dictionary = AppState.open_template(target, opts)
	if not bool(res.get("ok", false)):
		AppState.show_toast("error", str(res.get("message", "Could not open that house template.")))
		return
	var opened_id := str(entry.get("id", target))
	visible = false
	_open = false
	closed.emit()
	template_opened.emit(opened_id)


func _open_save_dialog() -> void:
	if _save_dialog == null:
		return
	_close_save_dialog()
	_save_name.text = str(AppState.project.get("name", ""))
	_save_error.visible = false
	_save_dialog.visible = true
	_save_dialog.size = _save_dialog.get_combined_minimum_size()
	_position_save_dialog()
	_save_name.grab_focus()
	_save_name.select_all()


func _close_save_dialog() -> void:
	if _save_dialog != null:
		_save_dialog.visible = false


func _confirm_save_template() -> void:
	if _save_dialog == null or not _save_dialog.visible:
		return
	var tname := _save_name.text.strip_edges()
	if tname == "":
		_save_error.text = "Enter a template name."
		_save_error.visible = true
		_save_dialog.size = _save_dialog.get_combined_minimum_size()
		_position_save_dialog()
		return
	var res: Dictionary = AppState.save_as_custom_template(tname)
	if not bool(res.get("ok", false)):
		_save_error.text = str(res.get("message", "Could not save the template."))
		_save_error.visible = true
		_save_dialog.size = _save_dialog.get_combined_minimum_size()
		_position_save_dialog()
		return
	_close_save_dialog()
	refresh()

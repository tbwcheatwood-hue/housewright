extends RefCounted
class_name HWUIKit
## Shared visual language: oatmeal paper, forest green, warm amber, DM Serif Display + Lato.
## All controls are built in code so the project has no hand-edited scenes to merge.

const Schema = preload("res://src/core/schema.gd")

const FONT_PATHS := {
	"display": "res://assets/fonts/dmserif/DMSerifDisplay-Regular.ttf",
	"display_italic": "res://assets/fonts/dmserif/DMSerifDisplay-Italic.ttf",
	"regular": "res://assets/fonts/lato/Lato-Regular.ttf",
	"medium": "res://assets/fonts/lato/Lato-Medium.ttf",
	"bold": "res://assets/fonts/lato/Lato-Bold.ttf",
	"black": "res://assets/fonts/lato/Lato-Black.ttf",
	"italic": "res://assets/fonts/lato/Lato-Italic.ttf",
}

static var _fonts: Dictionary = {}

static func font(name: String = "regular") -> Font:
	if not _fonts.has(name):
		var path: String = FONT_PATHS.get(name, FONT_PATHS["regular"])
		_fonts[name] = load(path)
	return _fonts[name]

static func label(text: String, size: int = 15, color: Color = Schema.C_INK, font_name: String = "regular") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(font_name))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func wrapped_label(text: String, size: int = 13, color: Color = Schema.C_INK_SOFT, font_name: String = "regular", wrap_width: float = 0.0) -> Label:
	var l := label(text, size, color, font_name)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if wrap_width > 0.0:
		l.custom_minimum_size.x = wrap_width
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func stylebox(bg: Color, radius: int = 12, border: Color = Color.TRANSPARENT, border_width: int = 0, pad_h: float = 0.0, pad_v: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.border_color = border
	sb.border_width_left = border_width
	sb.border_width_top = border_width
	sb.border_width_right = border_width
	sb.border_width_bottom = border_width
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb

static func panel(bg: Color = Schema.C_CARD, radius: int = 14, border: Color = Color.TRANSPARENT, border_width: int = 0, pad_h: float = 16.0, pad_v: float = 14.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", stylebox(bg, radius, border, border_width, pad_h, pad_v))
	return p

static func glass_panel(pad_h: float = 16.0, pad_v: float = 14.0, radius: int = 18) -> PanelContainer:
	## Dark, unobtrusive overlay for the 3D frame.
	var p := panel(Color(0.06, 0.09, 0.075, 0.86), radius, Color(1, 1, 1, 0.09), 1, pad_h, pad_v)
	return p

static func paper_panel(pad_h: float = 20.0, pad_v: float = 18.0) -> PanelContainer:
	return panel(Schema.C_PAPER, 0, Color.TRANSPARENT, 0, pad_h, pad_v)

static func tag(text: String, bg: Color = Schema.C_SAGE, fg: Color = Schema.C_INK, size: int = 11) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := stylebox(bg, 20, Color.TRANSPARENT, 0, 10, 4)
	p.add_theme_stylebox_override("panel", sb)
	var l := label(text, size, fg, "bold")
	l.add_theme_constant_override("outline_size", 0)
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

static func button(text: String, kind: String = "light", size: String = "md", font_size: int = -1) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	match size:
		"xs":
			b.custom_minimum_size.y = 26
			if font_size < 0: font_size = 11
		"sm":
			b.custom_minimum_size.y = 32
			if font_size < 0: font_size = 12
		"lg":
			b.custom_minimum_size.y = 46
			if font_size < 0: font_size = 15
		_:
			b.custom_minimum_size.y = 38
			if font_size < 0: font_size = 13
	b.add_theme_font_override("font", font("bold"))
	b.add_theme_font_size_override("font_size", font_size)
	style_button(b, kind)
	return b

static func style_button(b: Button, kind: String) -> void:
	var radius := 10
	var pad_h := 14.0
	var normal: Color
	var hover: Color
	var pressed: Color
	var fg: Color
	var border := Color.TRANSPARENT
	var bw := 0
	match kind:
		"primary":
			normal = Schema.C_FOREST
			hover = Schema.C_FOREST_2
			pressed = Schema.C_FOREST_3
			fg = Schema.C_CARD
		"accent":
			normal = Schema.C_AMBER
			hover = Color(0.9, 0.7, 0.4)
			pressed = Color(0.72, 0.52, 0.24)
			fg = Schema.C_INK
		"light":
			normal = Color(1, 0.99, 0.96, 0.96)
			hover = Color(1, 1, 1, 1)
			pressed = Schema.C_PAPER_DEEP
			fg = Schema.C_INK
			border = Schema.C_LINE
			bw = 1
		"ghost":
			normal = Color(0, 0, 0, 0)
			hover = Color(0.12, 0.17, 0.14, 0.07)
			pressed = Color(0.12, 0.17, 0.14, 0.13)
			fg = Schema.C_INK
		"ghost_dark":
			normal = Color(1, 1, 1, 0.0)
			hover = Color(1, 1, 1, 0.1)
			pressed = Color(1, 1, 1, 0.18)
			fg = Color(0.94, 0.93, 0.88)
		"dark":
			normal = Color(0.12, 0.17, 0.14, 0.92)
			hover = Color(0.17, 0.24, 0.2, 0.96)
			pressed = Color(0.25, 0.34, 0.28, 0.98)
			fg = Schema.C_CARD
			border = Color(1, 1, 1, 0.14)
			bw = 1
		"dark_pill":
			normal = Color(0.055, 0.075, 0.064, 0.84)
			hover = Color(0.11, 0.16, 0.13, 0.94)
			pressed = Schema.C_AMBER
			fg = Schema.C_CARD
			radius = 20
			pad_h = 16.0
		"amber_pill":
			normal = Schema.C_AMBER
			hover = Color(0.9, 0.7, 0.4)
			pressed = Color(0.72, 0.52, 0.24)
			fg = Schema.C_INK
			radius = 20
			pad_h = 16.0
		"danger":
			normal = Color(0.7, 0.25, 0.2, 0.08)
			hover = Color(0.7, 0.25, 0.2, 0.14)
			pressed = Color(0.7, 0.25, 0.2, 0.22)
			fg = Schema.C_ERROR
			border = Color(0.7, 0.25, 0.2, 0.35)
			bw = 1
		_:
			normal = Schema.C_CARD
			hover = Color(1, 1, 1)
			pressed = Schema.C_PAPER_DEEP
			fg = Schema.C_INK
			border = Schema.C_LINE
			bw = 1
	b.add_theme_stylebox_override("normal", stylebox(normal, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("hover", stylebox(hover, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("hover_pressed", stylebox(pressed, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("disabled", stylebox(Color(normal.r, normal.g, normal.b, 0.35), radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg if kind != "dark_pill" else Schema.C_INK)
	b.add_theme_color_override("font_hover_pressed_color", fg if kind != "dark_pill" else Schema.C_INK)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.4))

static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func spacer(expand_h: bool = true, expand_v: bool = false, min_size: Vector2 = Vector2.ZERO) -> Control:
	var s := Control.new()
	if expand_h:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = min_size
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

static func divider(color: Color = Color(Schema.C_INK, 0.1), vertical: bool = false, thickness: float = 1.0) -> ColorRect:
	var d := ColorRect.new()
	d.color = color
	d.custom_minimum_size = Vector2(thickness, thickness) if not vertical else Vector2(thickness, thickness)
	if vertical:
		d.custom_minimum_size.y = 0
		d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		d.custom_minimum_size.x = 0
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d

static func margin(left: int, top: int, right: int, bottom: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", left)
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_right", right)
	m.add_theme_constant_override("margin_bottom", bottom)
	return m

static func full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

static func slider_style(s: HSlider, dark: bool = false) -> void:
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size.y = 24
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.16) if dark else Color(Schema.C_INK, 0.12)
	track.corner_radius_top_left = 3
	track.corner_radius_top_right = 3
	track.corner_radius_bottom_left = 3
	track.corner_radius_bottom_right = 3
	track.content_margin_top = 2.0
	track.content_margin_bottom = 2.0
	var fill := track.duplicate()
	fill.bg_color = Schema.C_AMBER
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _circle_tex(18, Schema.C_AMBER, Schema.C_FOREST))
	s.add_theme_icon_override("grabber_highlight", _circle_tex(20, Color(0.94, 0.76, 0.46), Schema.C_FOREST))
	s.add_theme_icon_override("grabber_disabled", _circle_tex(16, Color(0.6, 0.6, 0.6), Schema.C_FOREST))

static var _circle_cache: Dictionary = {}

static func _circle_tex(diameter: int, fill_color: Color, ring_color: Color) -> ImageTexture:
	var key := "%d_%s_%s" % [diameter, fill_color.to_html(), ring_color.to_html()]
	if _circle_cache.has(key):
		return _circle_cache[key]
	var img := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var c := (diameter - 1) * 0.5
	for y in diameter:
		for x in diameter:
			var d := Vector2(x - c, y - c).length()
			var col := Color(0, 0, 0, 0)
			if d <= c - 0.5:
				col = fill_color
			if d <= c - 0.5 and d >= c - 2.8:
				col = ring_color
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_circle_cache[key] = tex
	return tex

static func icon_glyph(glyph: String, color: Color = Schema.C_INK, size: int = 18) -> Label:
	## Small text glyph used as an icon; pairs with spoken labels so nothing relies on symbol alone.
	var l := label(glyph, size, color, "bold")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(22, 22)
	return l

static func compact_button(text: String, active: bool = false, dark: bool = true, min_w: float = 0.0, font_size: int = 11) -> Button:
	## Small segmented / pill button used by the top bar, layer rows, timelines and panels.
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(min_w, 28)
	b.clip_text = true
	b.add_theme_font_override("font", font("bold"))
	b.add_theme_font_size_override("font_size", font_size)
	var normal: Color
	var hover: Color
	var pressed: Color
	var fg: Color
	var border := Color.TRANSPARENT
	if dark:
		if active:
			normal = Schema.C_AMBER
			hover = Color(0.91, 0.71, 0.42)
			pressed = Color(0.74, 0.54, 0.25)
			fg = Schema.C_INK
		else:
			normal = Color(1, 1, 1, 0.07)
			hover = Color(1, 1, 1, 0.15)
			pressed = Color(1, 1, 1, 0.22)
			fg = Color(0.92, 0.91, 0.86)
			border = Color(1, 1, 1, 0.1)
	else:
		if active:
			normal = Schema.C_FOREST
			hover = Schema.C_FOREST_2
			pressed = Schema.C_FOREST_3
			fg = Schema.C_CARD
		else:
			normal = Color(1, 1, 1, 0.78)
			hover = Color(1, 1, 1, 1)
			pressed = Schema.C_PAPER_DEEP
			fg = Schema.C_INK
			border = Schema.C_LINE
	b.add_theme_stylebox_override("normal", stylebox(normal, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("hover", stylebox(hover, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("hover_pressed", stylebox(pressed, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("disabled", stylebox(Color(normal.r, normal.g, normal.b, 0.3), 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_hover_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.35))
	return b

static func retint_compact(b: Button, active: bool, dark: bool = true) -> void:
	## Updates an existing compact button's active styling without rebuilding it.
	var normal: Color
	var hover: Color
	var pressed: Color
	var fg: Color
	var border := Color.TRANSPARENT
	if dark:
		if active:
			normal = Schema.C_AMBER
			hover = Color(0.91, 0.71, 0.42)
			pressed = Color(0.74, 0.54, 0.25)
			fg = Schema.C_INK
		else:
			normal = Color(1, 1, 1, 0.07)
			hover = Color(1, 1, 1, 0.15)
			pressed = Color(1, 1, 1, 0.22)
			fg = Color(0.92, 0.91, 0.86)
			border = Color(1, 1, 1, 0.1)
	else:
		if active:
			normal = Schema.C_FOREST
			hover = Schema.C_FOREST_2
			pressed = Schema.C_FOREST_3
			fg = Schema.C_CARD
		else:
			normal = Color(1, 1, 1, 0.78)
			hover = Color(1, 1, 1, 1)
			pressed = Schema.C_PAPER_DEEP
			fg = Schema.C_INK
			border = Schema.C_LINE
	b.add_theme_stylebox_override("normal", stylebox(normal, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("hover", stylebox(hover, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	b.add_theme_stylebox_override("hover_pressed", stylebox(pressed, 8, border, 1 if border.a > 0.0 else 0, 7, 4))
	for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cn, fg)

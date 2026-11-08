@tool
class_name ChomuTheme
extends RefCounted
## Dark CHoMU-branded theme, built in code so it works in-game, in the editor dock and on the
## Android editor. Touch-friendly: every button/field is at least 52 px tall.

const BG := Color("0f1015")
const PANEL := Color("171922")
const CARD := Color("1e212c")
const CARD_HOVER := Color("272b39")
const LINE := Color("2d3142")
const TEXT := Color("e9eaf0")
const MUTED := Color("9097ab")
const ACCENT := Color("ff5a36")      # CHoMU orange
const ACCENT2 := Color("ff2e88")     # CHoMU pink
const GOOD := Color("4fd69c")
const WARN := Color("ffc24b")

static var _cache: Theme

static func box(bg: Color, radius := 12, border := Color(0, 0, 0, 0), bw := 0, pad := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = true
	return s

static func get_theme() -> Theme:
	if _cache:
		return _cache
	var t := Theme.new()
	t.default_font_size = 18
	# Buttons
	t.set_stylebox("normal", "Button", box(CARD, 12, LINE, 1))
	t.set_stylebox("hover", "Button", box(CARD_HOVER, 12, LINE, 1))
	t.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.35), 12, ACCENT, 2))
	t.set_stylebox("hover_pressed", "Button", box(ACCENT.darkened(0.25), 12, ACCENT, 2))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 12, ACCENT2, 2))
	t.set_stylebox("disabled", "Button", box(CARD.darkened(0.3), 12, LINE, 1))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", MUTED.darkened(0.3))
	# LineEdit
	t.set_stylebox("normal", "LineEdit", box(Color("0b0c10"), 12, LINE, 1, 14))
	t.set_stylebox("focus", "LineEdit", box(Color("0b0c10"), 12, ACCENT, 2, 14))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	# OptionButton
	t.set_stylebox("normal", "OptionButton", box(CARD, 12, LINE, 1, 14))
	t.set_stylebox("hover", "OptionButton", box(CARD_HOVER, 12, LINE, 1, 14))
	t.set_stylebox("pressed", "OptionButton", box(CARD_HOVER, 12, ACCENT, 1, 14))
	t.set_stylebox("focus", "OptionButton", box(Color(0, 0, 0, 0), 12, ACCENT2, 2))
	t.set_color("font_color", "OptionButton", TEXT)
	# Labels
	t.set_color("font_color", "Label", TEXT)
	# Panels
	t.set_stylebox("panel", "Panel", box(BG, 0))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 16, LINE, 1, 14))
	# Sliders (fat grabber for fingers)
	var track := box(Color("0b0c10"), 6, LINE, 1, 0)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(ACCENT, 6, Color(0, 0, 0, 0), 0, 0)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _dot(28, Color.WHITE, ACCENT))
	t.set_icon("grabber_highlight", "HSlider", _dot(30, Color.WHITE, ACCENT2))
	# Progress
	t.set_stylebox("background", "ProgressBar", box(Color("0b0c10"), 8, LINE, 1, 0))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, 8, Color(0, 0, 0, 0), 0, 0))
	t.set_color("font_color", "ProgressBar", TEXT)
	# Check button (plain switch, no button box around it)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		t.set_stylebox(st, "CheckButton", box(Color(0, 0, 0, 0), 10, Color(0, 0, 0, 0), 0, 8))
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_pressed_color", "CheckButton", TEXT)
	# Scrollbars: wider for touch
	var sb := box(Color(1, 1, 1, 0.04), 8, Color(0, 0, 0, 0), 0, 0)
	var gr := box(Color(1, 1, 1, 0.22), 8, Color(0, 0, 0, 0), 0, 0)
	for k in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", k, sb)
		t.set_stylebox("grabber", k, gr)
		t.set_stylebox("grabber_highlight", k, box(ACCENT, 8, Color(0, 0, 0, 0), 0, 0))
		t.set_stylebox("grabber_pressed", k, box(ACCENT2, 8, Color(0, 0, 0, 0), 0, 0))
	t.set_constant("scroll_size", "VScrollBar", 14)
	# Tabs (finger-sized)
	var tab_sel := box(PANEL, 10, ACCENT, 0, 14)
	tab_sel.border_width_bottom = 3
	tab_sel.content_margin_top = 10
	tab_sel.content_margin_bottom = 10
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	var tab_un := box(BG, 10, Color(0, 0, 0, 0), 0, 14)
	tab_un.content_margin_top = 10
	tab_un.content_margin_bottom = 10
	t.set_stylebox("tab_unselected", "TabContainer", tab_un)
	t.set_stylebox("tab_hovered", "TabContainer", box(CARD_HOVER, 10, Color(0, 0, 0, 0), 0, 14))
	t.set_stylebox("panel", "TabContainer", box(PANEL, 12, LINE, 1, 8))
	t.set_stylebox("tabbar_background", "TabContainer", box(BG, 0, Color(0, 0, 0, 0), 0, 0))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_color("font_hovered_color", "TabContainer", TEXT)
	# ItemList (shader catalog)
	t.set_stylebox("panel", "ItemList", box(Color("0b0c10"), 12, LINE, 1, 8))
	t.set_stylebox("selected", "ItemList", box(ACCENT.darkened(0.35), 8, ACCENT, 1, 6))
	t.set_stylebox("selected_focus", "ItemList", box(ACCENT.darkened(0.35), 8, ACCENT, 1, 6))
	t.set_stylebox("hovered", "ItemList", box(CARD_HOVER, 8, Color(0, 0, 0, 0), 0, 6))
	t.set_stylebox("focus", "ItemList", box(Color(0, 0, 0, 0), 12, Color(0, 0, 0, 0), 0))
	t.set_constant("v_separation", "ItemList", 14)
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	# Tooltip
	t.set_stylebox("panel", "TooltipPanel", box(CARD_HOVER, 8, LINE, 1, 10))
	_cache = t
	return t

static func _dot(size: int, inner: Color, ring: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			if d <= c - 4:
				img.set_pixel(x, y, inner)
			elif d <= c:
				img.set_pixel(x, y, ring)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

## "CHoMU" wordmark: orange CH, pink o, orange MU + a title.
static func brand(title: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var logo := RichTextLabel.new()
	logo.bbcode_enabled = true
	logo.fit_content = true
	logo.scroll_active = false
	logo.autowrap_mode = TextServer.AUTOWRAP_OFF
	logo.custom_minimum_size = Vector2(118, 0)
	logo.add_theme_font_size_override("normal_font_size", 30)
	logo.add_theme_font_size_override("bold_font_size", 30)
	logo.text = "[b][color=#ff5a36]CH[/color][color=#ff2e88]o[/color][color=#ff5a36]MU[/color][/b]"
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	logo.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	h.add_child(logo)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", TEXT)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	return h

static func chip(text: String, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", col)
	var s := box(Color(col.r, col.g, col.b, 0.14), 8, Color(col.r, col.g, col.b, 0.5), 1, 6)
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	l.add_theme_stylebox_override("normal", s)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func muted(text: String, size := 15) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", MUTED)
	return l

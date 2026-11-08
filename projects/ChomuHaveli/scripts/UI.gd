class_name UI
extends RefCounted
## Shared UI helpers: theme + settings panel.

static var _theme: Theme
static var _fonts := {}

const BONE := Color(0.93, 0.89, 0.82)
const BLOOD := Color(0.78, 0.05, 0.03)
const DIM := Color(0.62, 0.55, 0.5)

static func font(kind := "ui") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f: Font
	match kind:
		"title":
			f = load("res://assets/fonts/Creepster-Regular.ttf")
		"note":
			f = load("res://assets/fonts/SpecialElite-Regular.ttf")
		"bold":
			var v := FontVariation.new()
			v.base_font = load("res://assets/fonts/Oswald.ttf")
			v.variation_opentype = {"wght": 600}
			f = v
		_:
			var v2 := FontVariation.new()
			v2.base_font = load("res://assets/fonts/Oswald.ttf")
			v2.variation_opentype = {"wght": 420}
			f = v2
	_fonts[kind] = f
	return f

static func _sb(bg: Color, border: Color, bw := 2, radius := 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 8
	return sb

static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("ui")
	t.default_font_size = 28
	# buttons: dark, thin bone border, blood-red on hover/press
	var n := _sb(Color(0.06, 0.02, 0.02, 0.82), Color(0.93, 0.89, 0.82, 0.35))
	n.border_width_left = 4
	n.border_color = Color(0.6, 0.06, 0.04, 0.9)
	var h := _sb(Color(0.28, 0.03, 0.02, 0.92), Color(0.95, 0.25, 0.15, 1.0))
	h.border_width_left = 8
	var pr := _sb(Color(0.5, 0.04, 0.03, 1.0), Color(1, 0.4, 0.3, 1.0))
	pr.border_width_left = 8
	for st in ["normal", "disabled"]:
		t.set_stylebox(st, "Button", n)
	t.set_stylebox("hover", "Button", h)
	t.set_stylebox("pressed", "Button", pr)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_font("font", "Button", font("bold"))
	t.set_font_size("font_size", "Button", 32)
	t.set_color("font_color", "Button", BONE)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", Color(1, 0.9, 0.85))
	t.set_constant("outline_size", "Button", 0)
	# option button / popup
	for st in ["normal", "hover", "pressed", "focus"]:
		t.set_stylebox(st, "OptionButton", _sb(Color(0.08, 0.03, 0.03, 0.95), Color(0.6, 0.08, 0.05) if st != "hover" else Color(0.95, 0.25, 0.15)))
	t.set_font("font", "OptionButton", font("bold"))
	t.set_font_size("font_size", "OptionButton", 28)
	t.set_stylebox("panel", "PopupMenu", _sb(Color(0.05, 0.02, 0.02, 0.98), Color(0.6, 0.08, 0.05)))
	t.set_font_size("font_size", "PopupMenu", 30)
	t.set_color("font_color", "PopupMenu", BONE)
	t.set_color("font_hover_color", "PopupMenu", Color(1, 0.5, 0.4))
	# sliders
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.2, 0.15, 0.14, 0.9)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	track.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.7, 0.06, 0.04)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	fill.set_corner_radius_all(3)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _knob(Color(0.93, 0.89, 0.82)))
	t.set_icon("grabber_highlight", "HSlider", _knob(Color(1, 0.45, 0.35)))
	# check buttons
	t.set_font_size("font_size", "CheckButton", 28)
	# panels
	var pn := StyleBoxFlat.new()
	pn.bg_color = Color(0.025, 0.01, 0.01, 0.93)
	pn.border_color = Color(0.55, 0.06, 0.04, 0.9)
	pn.set_border_width_all(2)
	pn.border_width_top = 6
	pn.set_corner_radius_all(6)
	pn.content_margin_left = 44
	pn.content_margin_right = 44
	pn.content_margin_top = 30
	pn.content_margin_bottom = 30
	pn.shadow_color = Color(0, 0, 0, 0.75)
	pn.shadow_size = 24
	t.set_stylebox("panel", "PanelContainer", pn)
	t.set_color("font_color", "Label", BONE)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.9))
	_theme = t
	return t

static func _knob(c: Color) -> ImageTexture:
	var img := Image.create(30, 30, false, Image.FORMAT_RGBA8)
	for y in 30:
		for x in 30:
			var d := Vector2(x - 14.5, y - 14.5).length()
			var a := clampf(13.5 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	return ImageTexture.create_from_image(img)

static func button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(400, 78)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	b.pressed.connect(UI._click)
	b.mouse_entered.connect(UI._hover)
	return b

static func _click() -> void:
	Game.play_2d("res://assets/audio/creak_3.ogg", -10.0, 1.6)

static func _hover() -> void:
	pass

static func title_label(text: String, size := 96) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font("title"))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", BLOOD)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0, 0))
	l.add_theme_constant_override("outline_size", 12)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 4)
	l.add_theme_constant_override("shadow_offset_y", 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

static func label(text: String, size := 26, col := BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

static func divider() -> Control:
	var c := ColorRect.new()
	c.color = Color(0.6, 0.06, 0.04, 0.7)
	c.custom_minimum_size = Vector2(0, 2)
	return c

## Settings panel. Calls on_back when closed.
static func settings_panel(on_back: Callable) -> Control:
	var wrap := centered()
	var pc := PanelContainer.new()
	(wrap.get_meta("center") as Control).add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	pc.add_child(v)
	v.add_child(title_label("Settings", 64))
	v.add_child(divider())
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 12)
	v.add_child(g)
	g.add_child(_row_label("Graphics quality"))
	var ob := OptionButton.new()
	for n in Game.QUALITY_NAMES:
		ob.add_item(n)
	ob.selected = Game.quality
	ob.custom_minimum_size = Vector2(340, 64)
	ob.item_selected.connect(UI._set_q)
	g.add_child(ob)
	g.add_child(_row_label("Look sensitivity"))
	var s1 := HSlider.new()
	s1.min_value = 0.3
	s1.max_value = 2.5
	s1.step = 0.05
	s1.value = Game.sensitivity
	s1.custom_minimum_size = Vector2(340, 48)
	s1.value_changed.connect(UI._set_s)
	g.add_child(s1)
	g.add_child(_row_label("Master volume"))
	var s2 := HSlider.new()
	s2.min_value = 0.0
	s2.max_value = 1.0
	s2.step = 0.05
	s2.value = Game.master_volume
	s2.custom_minimum_size = Vector2(340, 48)
	s2.value_changed.connect(UI._set_v)
	g.add_child(s2)
	g.add_child(_row_label("Subtitles"))
	var c1 := CheckButton.new()
	c1.button_pressed = Game.subtitles
	c1.toggled.connect(UI._set_sub)
	g.add_child(c1)
	g.add_child(_row_label("Show FPS"))
	var c2 := CheckButton.new()
	c2.button_pressed = Game.show_fps
	c2.toggled.connect(UI._set_fps)
	g.add_child(c2)
	v.add_child(label("Low: 70% scale, no shadows   |   Medium: 85%, torch shadow   |   High: 100%, MSAA 2x, glow", 18, DIM))
	var back := button("Wapas", UI._close.bind(wrap, on_back))
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(back)
	return wrap

static func _set_q(i: int) -> void:
	Game.quality = i
	Game.save_settings()

static func _set_s(x: float) -> void:
	Game.sensitivity = x
	Game.save_settings()

static func _set_v(x: float) -> void:
	Game.master_volume = x
	Game.save_settings()

static func _set_sub(b: bool) -> void:
	Game.subtitles = b
	Game.save_settings()

static func _set_fps(b: bool) -> void:
	Game.show_fps = b
	Game.save_settings()

static func _close(pc: Control, on_back: Callable) -> void:
	pc.queue_free()
	on_back.call()

static func _row_label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 28)
	l.custom_minimum_size = Vector2(260, 0)
	return l

## Full-screen centre container with a dark dim behind (for modal panels).
static func centered(dim := 0.55) -> Control:
	var root := Control.new()
	root.theme = theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, dim)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	root.set_meta("center", cc)
	return root

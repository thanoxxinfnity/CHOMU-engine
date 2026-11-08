@tool
class_name ChomuShaderBrowser
extends Control
## CHoMU "Looks & Shaders" browser - dark CHoMU theme, touch friendly (works on phones and the
## Android editor). Search + category tabs + thumbnail cards, before/after wipe preview,
## one-tap Apply (or Live mode), and sliders for the key parameters.
## In-game: ChomuLooks.open_browser()  (works while the game is paused).
## editor_mode = true (editor dock): emits look_selected / tweak_changed; the dock applies them.

signal look_selected(look_name: String)
signal tweak_changed(key: String, value: float)
signal closed

@export var editor_mode := false
@export var show_close := true

var _grid: GridContainer
var _body: BoxContainer
var _side: Control
var _search: LineEdit
var _cat := "All"
var _cat_btns := {}
var _cards := {}
var _selected := ""
var _sel_name: Label
var _sel_desc: Label
var _sel_chips: HBoxContainer
var _compare: ChomuCompareView
var _apply_btn: Button
var _live: CheckButton
var _post_toggle: CheckButton
var _sliders := {}
var _slider_vals := {}
var _status: Label
var _suppress := false

func _ready() -> void:
	if has_node("Root"):
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = ChomuTheme.get_theme()
	_build()
	resized.connect(_relayout)
	visibility_changed.connect(_on_shown)
	_relayout()
	var looks := _looks()
	if looks:
		looks.look_changed.connect(_on_look_changed)
	var start: String = looks.current_look if looks and looks.current_look != "" else ChomuLookPresets.DEFAULT_LOOK
	_select(start, false)
	_refresh_sliders()

func _looks() -> Node:
	if editor_mode or not is_inside_tree():
		return null
	return get_node_or_null("/root/ChomuLooks")

# ------------------------------------------------------------------ layout

func _build() -> void:
	var bg := Panel.new()
	bg.name = "Root"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 14)
	bg.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)

	# header
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(ChomuTheme.brand("Looks & Shaders"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var rchip := ChomuTheme.chip(_renderer_label(), ChomuTheme.GOOD)
	rchip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(rchip)
	if not editor_mode:
		var ph := _btn("Poly Haven Assets", 0)
		ph.pressed.connect(_on_open_ph)
		head.add_child(ph)
	if show_close and not editor_mode:
		var c := _btn("Close", 0)
		c.pressed.connect(func():
			visible = false
			closed.emit())
		head.add_child(c)

	# search + category tabs
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 10)
	v.add_child(tools)
	_search = LineEdit.new()
	_search.placeholder_text = "Search looks..."
	_search.custom_minimum_size = Vector2(220, 52)
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _filter())
	tools.add_child(_search)
	var tabs_scroll := ScrollContainer.new()
	tabs_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs_scroll.custom_minimum_size.y = 56
	tools.add_child(tabs_scroll)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	tabs_scroll.add_child(tabs)
	for c in ChomuLookPresets.CATEGORIES:
		var b := _btn(c, 0)
		b.toggle_mode = true
		b.button_pressed = c == "All"
		b.pressed.connect(_on_cat.bind(c))
		tabs.add_child(b)
		_cat_btns[c] = b

	# body: grid + side panel
	_body = BoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 14)
	v.add_child(_body)
	var gs := ScrollContainer.new()
	gs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gs.size_flags_stretch_ratio = 1.7
	gs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(gs)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	gs.add_child(_grid)
	var presets := ChomuLookPresets.all()
	for look in ChomuLookPresets.order():
		_grid.add_child(_card(look, presets[look]))

	_side = _build_side()
	_body.add_child(_side)

	_status = ChomuTheme.muted("Tap a look to preview. Drag the line to compare Before / After.", 14)
	_status.clip_text = true
	v.add_child(_status)

func _build_side() -> Control:
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	_sel_name = Label.new()
	_sel_name.add_theme_font_size_override("font_size", 26)
	v.add_child(_sel_name)
	_sel_chips = HBoxContainer.new()
	v.add_child(_sel_chips)
	_sel_desc = ChomuTheme.muted("", 15)
	_sel_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sel_desc)
	_compare = ChomuCompareView.new()
	_compare.custom_minimum_size = Vector2(300, 190)
	_compare.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_compare)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	_apply_btn = _btn("Apply look", 60)
	_apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_btn.add_theme_stylebox_override("normal", ChomuTheme.box(ChomuTheme.ACCENT, 12))
	_apply_btn.add_theme_stylebox_override("hover", ChomuTheme.box(ChomuTheme.ACCENT.lightened(0.1), 12))
	_apply_btn.add_theme_stylebox_override("pressed", ChomuTheme.box(ChomuTheme.ACCENT2, 12))
	_apply_btn.add_theme_font_size_override("font_size", 22)
	_apply_btn.pressed.connect(func(): _apply(_selected))
	row.add_child(_apply_btn)
	_live = CheckButton.new()
	_live.text = "Live"
	_live.tooltip_text = "Apply instantly on tap"
	_live.custom_minimum_size.y = 56
	row.add_child(_live)

	var th := Label.new()
	th.text = "Tweak"
	th.add_theme_font_size_override("font_size", 20)
	v.add_child(th)
	for t in ChomuLookPresets.TWEAKS:
		if editor_mode and str(t[5]) == "post":
			continue # post FX is a runtime layer; editor tweaks the Environment only
		v.add_child(_slider_row(t))
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	v.add_child(row2)
	if not editor_mode:
		_post_toggle = CheckButton.new()
		_post_toggle.text = "Post FX"
		_post_toggle.button_pressed = true
		_post_toggle.custom_minimum_size.y = 56
		_post_toggle.toggled.connect(_on_post_toggled)
		row2.add_child(_post_toggle)
	var reset := _btn("Reset tweaks", 0)
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(func(): _apply(_selected if _selected != "" else ChomuLookPresets.DEFAULT_LOOK))
	row2.add_child(reset)
	return sc

func _slider_row(t: Array) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var h := HBoxContainer.new()
	v.add_child(h)
	var l := Label.new()
	l.text = str(t[1])
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 16)
	h.add_child(l)
	var val := ChomuTheme.muted("", 15)
	h.add_child(val)
	var s := HSlider.new()
	s.min_value = t[2]
	s.max_value = t[3]
	s.step = t[4]
	s.custom_minimum_size.y = 40
	s.value_changed.connect(func(x):
		val.text = ("%.3f" % x) if float(t[4]) < 0.01 else ("%.2f" % x)
		if _suppress:
			return
		var lk := _looks()
		if lk:
			lk.set_tweak(t[0], x)
		tweak_changed.emit(t[0], x))
	v.add_child(s)
	_sliders[t[0]] = s
	_slider_vals[t[0]] = val
	return v

func _btn(text: String, h: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = max(52, h)
	return b

func _relayout() -> void:
	if _body == null:
		return
	var wide := size.x >= 900.0
	_body.vertical = not wide
	_side.custom_minimum_size = Vector2(380, 0) if wide else Vector2(0, 520)
	var grid_w := size.x - (420.0 if wide else 40.0)
	_grid.columns = clampi(int(grid_w / 230.0), 1, 6)

func _renderer_label() -> String:
	var r := str(RenderingServer.get_current_rendering_method())
	return {"forward_plus": "Forward+", "mobile": "Mobile", "gl_compatibility": "Compatibility"}.get(r, r)

# ------------------------------------------------------------------ cards

func _thumb(look: String, p: Dictionary) -> Texture2D:
	var thumb := "res://addons/chomu_shaders/thumbs/%s.png" % look.to_lower()
	if ResourceLoader.exists(thumb):
		return load(thumb)
	var g := Gradient.new()
	var sw: Array = p.get("swatch", [Color.GRAY, Color.DIM_GRAY])
	g.set_color(0, sw[0])
	g.set_color(1, sw[1])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	return gt

func _card(look: String, p: Dictionary) -> Control:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(210, 214)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = p.get("desc", "")
	b.add_theme_stylebox_override("normal", ChomuTheme.box(ChomuTheme.CARD, 14, ChomuTheme.LINE, 1, 8))
	b.add_theme_stylebox_override("hover", ChomuTheme.box(ChomuTheme.CARD_HOVER, 14, ChomuTheme.LINE, 1, 8))
	b.add_theme_stylebox_override("pressed", ChomuTheme.box(ChomuTheme.CARD_HOVER, 14, ChomuTheme.ACCENT, 3, 8))
	b.add_theme_stylebox_override("hover_pressed", ChomuTheme.box(ChomuTheme.CARD_HOVER, 14, ChomuTheme.ACCENT, 3, 8))
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 8)
	b.add_child(m)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 6)
	m.add_child(vb)
	var tr := TextureRect.new()
	tr.texture = _thumb(look, p)
	tr.custom_minimum_size = Vector2(190, 118)
	tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(tr)
	var l := Label.new()
	l.text = look
	l.add_theme_font_size_override("font_size", 20)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(l)
	var chips := HBoxContainer.new()
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.add_child(ChomuTheme.chip(ChomuLookPresets.CATEGORY.get(look, ""), ChomuTheme.ACCENT2))
	chips.add_child(ChomuTheme.chip("Mobile OK", ChomuTheme.GOOD))
	if not (p.get("forward", {}) as Dictionary).is_empty():
		chips.add_child(ChomuTheme.chip("F+ extras", ChomuTheme.WARN))
	vb.add_child(chips)
	b.pressed.connect(_on_card.bind(look))
	_cards[look] = b
	return b

func _filter() -> void:
	var q := _search.text.strip_edges().to_lower()
	var presets := ChomuLookPresets.all()
	for look in _cards:
		var cat: String = ChomuLookPresets.CATEGORY.get(look, "")
		var hay: String = (look + " " + cat + " " + str(presets[look].get("desc", ""))).to_lower()
		_cards[look].visible = (_cat == "All" or cat == _cat) and (q == "" or q in hay)

func _on_cat(c: String) -> void:
	_cat = c
	for k in _cat_btns:
		_cat_btns[k].button_pressed = (k == c)
	_filter()

# ------------------------------------------------------------------ selection / apply

func _on_card(look: String) -> void:
	var again := look == _selected
	_select(look, true)
	if _live.button_pressed or again:
		_apply(look)

func _select(look: String, user := true) -> void:
	if not ChomuLookPresets.all().has(look):
		return
	_selected = look
	for k in _cards:
		_cards[k].button_pressed = (k == look)
	var p: Dictionary = ChomuLookPresets.all()[look]
	_sel_name.text = look
	_sel_desc.text = p.get("desc", "")
	for c in _sel_chips.get_children():
		c.queue_free()
	_sel_chips.add_child(ChomuTheme.chip(ChomuLookPresets.CATEGORY.get(look, ""), ChomuTheme.ACCENT2))
	_sel_chips.add_child(ChomuTheme.chip("Mobile OK", ChomuTheme.GOOD))
	var fwd: Dictionary = p.get("forward", {})
	if not fwd.is_empty():
		_sel_chips.add_child(ChomuTheme.chip("Forward+: " + ", ".join(PackedStringArray(fwd.keys())).replace("_enabled", "").replace("_", " "), ChomuTheme.WARN))
	var looks := _looks()
	var before: Texture2D = looks.before_texture if looks and looks.before_texture else null
	if before == null:
		var cur: String = looks.current_look if looks and looks.current_look != "" else ChomuLookPresets.DEFAULT_LOOK
		before = _thumb(cur, ChomuLookPresets.all().get(cur, {}))
	_compare.before = before
	_compare.after = _thumb(look, p)
	_compare.split = 0.5
	if user:
		_status.text = "Preview: %s  -  tap Apply (or tap the card again)" % look

func _apply(look: String) -> void:
	if look == "":
		return
	look_selected.emit(look)
	var l := _looks()
	if l:
		l.apply_look(look)
	_status.text = "Applied: %s" % look
	_refresh_sliders.call_deferred()

func _on_look_changed(look: String) -> void:
	_select(look, false)
	_refresh_sliders()

func _refresh_sliders() -> void:
	_suppress = true
	var l := _looks()
	for k in _sliders:
		var v := 1.0
		if l:
			v = l.get_tweak(k)
		else:
			v = _editor_default(k)
		_sliders[k].value = v
		_slider_vals[k].text = "%.2f" % v
	_suppress = false

func _editor_default(k: String) -> float:
	var p: Dictionary = ChomuLookPresets.all().get(_selected, {})
	var env: Dictionary = p.get("env", {})
	match k:
		"exposure": return float(env.get("tonemap_exposure", 1.0))
		"bloom": return float(env.get("glow_intensity", 0.0))
		"fog": return float(env.get("fog_density", 0.0))
		"sky": return float(p.get("sky", {}).get("energy", 1.0))
	return 1.0

func _on_shown() -> void:
	if visible and _selected != "":
		_select(_selected, false)

func _on_post_toggled(on: bool) -> void:
	var l := _looks()
	if l:
		l.set_post_enabled(on)

func _on_open_ph() -> void:
	var l := _looks()
	if l:
		l.open_polyhaven()

extends CanvasLayer
## In-game HUD: prompt, bars, objective, subtitles, notes, touch controls, pause, game over / win.

signal retry_pressed

var root: Control
var vignette: TextureRect
var hide_overlay: TextureRect
var fear_flash: ColorRect
var fade: ColorRect
var objective: Label
var prompt: Label
var sub_label: Label
var fps_label: Label
var battery_bar: ProgressBar
var stamina_bar: ProgressBar
var crosshair: ColorRect
var note_panel: PanelContainer
var note_title: Label
var note_text: RichTextLabel
var pause_panel: Control
var end_panel: Control
var touch_root: Node2D
var joy_base: Sprite2D
var joy_knob: Sprite2D
var buttons: Array[TouchScreenButton] = []

var _sub_t := 0.0
var _joy_index := -1
var _joy_center := Vector2.ZERO
var _look_index := -1
var _look_last := Vector2.ZERO
var _btn_touches := {}
const JOY_R := 95.0

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.hud = self
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.theme()
	add_child(root)

	vignette = _tex_rect("res://assets/ui/vignette.png")
	vignette.modulate.a = 0.75
	hide_overlay = _tex_rect("res://assets/ui/hide_overlay.png")
	hide_overlay.visible = false
	fear_flash = ColorRect.new()
	fear_flash.color = Color(0.4, 0.0, 0.0, 0.0)
	fear_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	fear_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fear_flash)

	crosshair = ColorRect.new()
	crosshair.color = Color(1, 1, 1, 0.45)
	crosshair.size = Vector2(5, 5)
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-2.5, -2.5)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	prompt = UI.label("", 30, Color(1, 0.92, 0.75))
	prompt.add_theme_font_override("font", UI.font("bold"))
	prompt.set_anchors_preset(Control.PRESET_CENTER)
	prompt.position = Vector2(-300, 40)
	prompt.size = Vector2(600, 40)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 8)
	root.add_child(prompt)

	var top := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0, 0, 0, 0.45)
	tsb.border_color = Color(0.6, 0.06, 0.04, 0.8)
	tsb.border_width_left = 4
	tsb.content_margin_left = 14
	tsb.content_margin_right = 16
	tsb.content_margin_top = 6
	tsb.content_margin_bottom = 8
	top.add_theme_stylebox_override("panel", tsb)
	top.position = Vector2(22, 16)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	top.add_child(tv)
	objective = Label.new()
	objective.add_theme_font_size_override("font_size", 24)
	objective.add_theme_color_override("font_color", Color(0.85, 0.75, 0.65))
	objective.add_theme_color_override("font_outline_color", Color.BLACK)
	objective.add_theme_constant_override("outline_size", 6)
	tv.add_child(objective)
	battery_bar = _bar(tv, "TORCH", Color(1.0, 0.78, 0.35))
	stamina_bar = _bar(tv, "SAANS", Color(0.8, 0.8, 0.85))

	sub_label = UI.label("", 30, Color(1, 1, 1))
	sub_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	sub_label.position = Vector2(-340, -330)
	sub_label.size = Vector2(680, 110)
	sub_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_label.add_theme_color_override("font_outline_color", Color.BLACK)
	sub_label.add_theme_constant_override("outline_size", 10)
	sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sub_label)

	fps_label = Label.new()
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-260, 18)
	fps_label.add_theme_font_size_override("font_size", 18)
	root.add_child(fps_label)

	_build_note()
	_build_touch()
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fade)
	create_tween().tween_property(fade, "color:a", 0.0, 2.0)
	_build_postfx()

func _tex_rect(path: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(path)
	t.set_anchors_preset(Control.PRESET_FULL_RECT)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(t)
	return t

func _bar(parent: Control, name_txt: String, col: Color) -> ProgressBar:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	var l := Label.new()
	l.text = name_txt
	l.custom_minimum_size = Vector2(70, 0)
	l.add_theme_font_override("font", UI.font("bold"))
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", col)
	h.add_child(l)
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(230, 12)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.show_percentage = false
	b.max_value = 100
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(b)
	return b

var chapter_label: Label
var postfx: ColorRect
var progress: ProgressBar
var progress_label: Label
var keypad: Control
var _keypad_cb: Callable
var _code := ""
var _code_label: Label

func set_objective(chapter: String, obj: String) -> void:
	if chapter_label == null:
		chapter_label = Label.new()
		chapter_label.add_theme_font_override("font", UI.font("bold"))
		chapter_label.add_theme_font_size_override("font_size", 18)
		chapter_label.add_theme_color_override("font_color", Color(0.85, 0.2, 0.12))
		objective.get_parent().add_child(chapter_label)
		objective.get_parent().move_child(chapter_label, 0)
	chapter_label.text = chapter.to_upper()
	objective.text = obj
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective.custom_minimum_size = Vector2(560, 0)

func chapter_card(title: String, sub: String) -> void:
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(v)
	var t := UI.title_label(title, 76)
	v.add_child(t)
	var l := UI.label(sub, 28, Color(0.85, 0.78, 0.7))
	l.add_theme_constant_override("outline_size", 8)
	v.add_child(l)
	root.add_child(cc)
	cc.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(cc, "modulate:a", 1.0, 0.8)
	tw.tween_interval(2.6)
	tw.tween_property(cc, "modulate:a", 0.0, 1.0)
	tw.tween_callback(cc.queue_free)
	Game.play_2d("res://assets/audio/sting_ambient.ogg", -10.0, 0.8)

## Rukmini's "voice": red whispered subtitle (+ whisper sound).
func voice(t: String) -> void:
	sub_label.add_theme_color_override("font_color", Color(0.95, 0.25, 0.2))
	sub_label.text = "\"" + t + "\""
	_sub_t = 4.0
	Game.play_2d("res://assets/audio/whisper_%d.ogg" % [1, 3, 5][randi() % 3], -6.0, 0.9)

func set_progress(v: float, label_txt: String) -> void:
	if progress == null:
		progress = ProgressBar.new()
		progress.set_anchors_preset(Control.PRESET_CENTER)
		progress.position = Vector2(-220, 90)
		progress.size = Vector2(440, 14)
		progress.show_percentage = false
		var fg := StyleBoxFlat.new()
		fg.bg_color = Color(0.9, 0.6, 0.2)
		progress.add_theme_stylebox_override("fill", fg)
		root.add_child(progress)
		progress_label = UI.label("", 26, Color(1, 0.85, 0.6))
		progress_label.set_anchors_preset(Control.PRESET_CENTER)
		progress_label.position = Vector2(-220, 48)
		progress_label.size = Vector2(440, 36)
		root.add_child(progress_label)
	progress.visible = v >= 0.0
	progress_label.visible = v >= 0.0
	progress.value = v * 100.0
	progress_label.text = label_txt

func hide_controls() -> void:
	touch_root.visible = false

# ---------------- sanity post-fx ----------------
func _build_postfx() -> void:
	postfx = ColorRect.new()
	postfx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	postfx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float amount = 0.0;
void fragment(){
	vec2 uv = SCREEN_UV;
	float t = TIME;
	float a = amount * amount;
	uv.x += sin(uv.y * 18.0 + t * 2.1) * 0.006 * a;
	uv.y += cos(uv.x * 14.0 + t * 1.7) * 0.004 * a;
	vec2 c = uv - 0.5;
	float ca = 0.012 * a;
	vec3 col;
	col.r = texture(screen_tex, uv + c * ca).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - c * ca).b;
	float g = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(col, vec3(g) * vec3(1.1, 0.85, 0.85), a * 0.7);
	float v = smoothstep(0.85, 0.2, length(c) * (1.0 + a * 0.8));
	col *= mix(1.0, v, a);
	col.r += a * 0.06 * (0.5 + 0.5 * sin(t * 6.0));
	COLOR = vec4(col, 1.0);
}
"""
	sm.shader = sh
	postfx.material = sm
	postfx.visible = false
	root.add_child(postfx)
	root.move_child(postfx, 0)

func set_insanity(a: float) -> void:
	if postfx == null:
		return
	var on := a > 0.3
	postfx.visible = on
	if on:
		(postfx.material as ShaderMaterial).set_shader_parameter("amount", clampf((a - 0.3) / 0.7, 0.0, 1.0))

# ---------------- keypad (tijori code) ----------------
func show_keypad(cb: Callable) -> void:
	_keypad_cb = cb
	_code = ""
	touch_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var wrap := UI.centered(0.55)
	var pc := PanelContainer.new()
	(wrap.get_meta("center") as Control).add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pc.add_child(v)
	v.add_child(UI.title_label("Tijori", 54))
	_code_label = UI.label("_ _ _ _", 52, Color(1, 0.85, 0.5))
	_code_label.add_theme_font_override("font", UI.font("bold"))
	v.add_child(_code_label)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	v.add_child(g)
	for k in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "X", "0", "OK"]:
		var b := Button.new()
		b.text = k
		b.custom_minimum_size = Vector2(110, 74)
		b.add_theme_font_size_override("font_size", 36)
		b.pressed.connect(_keypad_press.bind(k))
		g.add_child(b)
	var close := UI.button("Chhod do", _keypad_press.bind("CLOSE"))
	close.custom_minimum_size = Vector2(350, 64)
	v.add_child(close)
	root.add_child(wrap)
	keypad = wrap

func _keypad_press(k: String) -> void:
	Game.play_2d("res://assets/audio/torch_click.ogg", -8.0, 0.7)
	match k:
		"X":
			_code = ""
		"OK", "CLOSE":
			var c := _code if k == "OK" else ""
			if k == "OK" and _code.length() < 4:
				return
			keypad.queue_free()
			keypad = null
			touch_root.visible = Game.is_mobile()
			if not Game.is_mobile() and not Game.test_mode:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_keypad_cb.call(c)
			return
		_:
			if _code.length() < 4:
				_code += k
	var shown := ""
	for i in 4:
		shown += (_code[i] if i < _code.length() else "_") + " "
	_code_label.text = shown.strip_edges()

func _process(delta: float) -> void:
	var p = Game.player
	if p and is_instance_valid(p):
		battery_bar.value = p.battery
		stamina_bar.value = p.stamina
		var f: float = p.fear
		vignette.modulate.a = lerpf(vignette.modulate.a, 0.7 + f * 0.3, delta * 3.0)
		fear_flash.color.a = lerpf(fear_flash.color.a, f * 0.18 * (0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.008)), delta * 4.0)
	if _sub_t > 0.0:
		_sub_t -= delta
		if _sub_t <= 0.0:
			sub_label.text = ""
	fps_label.visible = Game.show_fps
	if Game.show_fps:
		fps_label.text = "FPS %d  |  %s  |  %d MB" % [Engine.get_frames_per_second(), Game.QUALITY_NAMES[Game.quality], int(OS.get_static_memory_usage() / 1048576.0)]
	if Input.is_action_just_pressed("pause") and not Game.over:
		toggle_pause()

func set_prompt(t: String) -> void:
	prompt.text = t

func subtitle(t: String, dur := 3.0) -> void:
	if not Game.subtitles and not t.begins_with("!"):
		return
	sub_label.add_theme_color_override("font_color", Color(1, 1, 1))
	sub_label.text = t.trim_prefix("!")
	_sub_t = dur

func set_hidden(h: bool) -> void:
	hide_overlay.visible = h
	crosshair.visible = not h
	if h:
		subtitle("!Almirah mein ho. Woh almariyan bhi kholti hai... (HIDE se bahar)", 4.0)

# ---------------- notes ----------------
func _build_note() -> void:
	note_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.78, 0.7, 0.54, 0.97)
	sb.border_color = Color(0.35, 0.22, 0.12)
	sb.set_border_width_all(3)
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	sb.content_margin_top = 28
	sb.content_margin_bottom = 28
	note_panel.add_theme_stylebox_override("panel", sb)
	note_panel.set_anchors_preset(Control.PRESET_CENTER)
	note_panel.custom_minimum_size = Vector2(860, 440)
	note_panel.position = Vector2(-430, -270)
	note_panel.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	note_panel.add_child(v)
	note_title = UI.label("", 34, Color(0.35, 0.04, 0.02))
	note_title.add_theme_font_override("font", UI.font("note"))
	v.add_child(note_title)
	note_text = RichTextLabel.new()
	note_text.fit_content = true
	note_text.custom_minimum_size = Vector2(780, 260)
	note_text.add_theme_color_override("default_color", Color(0.15, 0.08, 0.05))
	note_text.add_theme_font_size_override("normal_font_size", 27)
	note_text.add_theme_font_override("normal_font", UI.font("note"))
	v.add_child(note_text)
	var b := UI.button("Band karo", close_note)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	root.add_child(note_panel)

func show_note(title: String, text: String) -> void:
	note_title.text = title
	note_text.text = text
	note_panel.visible = true
	touch_root.visible = false
	get_tree().paused = true
	if not Game.is_mobile():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Game.subtitles:
		subtitle(text.split("\n")[0], 5.0)

func close_note() -> void:
	note_panel.visible = false
	touch_root.visible = Game.is_mobile() and not Game.over
	get_tree().paused = false
	if not Game.is_mobile() and not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---------------- touch controls ----------------
func _build_touch() -> void:
	touch_root = Node2D.new()
	add_child(touch_root)
	touch_root.visible = Game.is_mobile()
	joy_base = Sprite2D.new()
	joy_base.texture = load("res://assets/ui/joy_base.png")
	joy_base.scale = Vector2(0.78, 0.78)
	joy_base.modulate.a = 0.55
	touch_root.add_child(joy_base)
	joy_knob = Sprite2D.new()
	joy_knob.texture = load("res://assets/ui/joy_knob.png")
	touch_root.add_child(joy_knob)
	var defs := [["torch", "torch"], ["use", "interact"], ["crouch", "crouch"], ["sprint", "sprint"], ["hide", "hide"], ["pause", "pause"]]
	for d in defs:
		var b := TouchScreenButton.new()
		b.texture_normal = load("res://assets/ui/btn_%s.png" % d[0])
		b.action = d[1]
		b.passby_press = false
		b.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS
		var cs := CircleShape2D.new()
		cs.radius = 100
		b.shape = cs
		b.shape_centered = true
		b.set_meta("name", d[0])
		touch_root.add_child(b)
		buttons.append(b)
	get_viewport().size_changed.connect(_layout_touch)
	_layout_touch()

func _layout_touch() -> void:
	var vs := get_viewport().get_visible_rect().size
	joy_base.position = Vector2(190, vs.y - 175)
	joy_knob.position = joy_base.position
	var layout := {
		"use": Vector2(vs.x - 135, vs.y - 150), "sprint": Vector2(vs.x - 300, vs.y - 105),
		"crouch": Vector2(vs.x - 120, vs.y - 315), "torch": Vector2(vs.x - 270, vs.y - 265),
		"hide": Vector2(vs.x - 430, vs.y - 95), "pause": Vector2(vs.x - 64, 60),
	}
	for b in buttons:
		var n: String = b.get_meta("name")
		var sc := 0.5 if n == "pause" else (0.78 if n in ["use", "sprint"] else 0.66)
		b.scale = Vector2(sc, sc)
		b.position = layout[n] - Vector2(100, 100) * sc
		b.modulate.a = 0.85

func _on_button(pos: Vector2) -> bool:
	for b in buttons:
		var c: Vector2 = b.position + Vector2(100, 100) * b.scale
		if pos.distance_to(c) < 100.0 * b.scale.x + 8.0:
			return true
	return false

func _input(event: InputEvent) -> void:
	if not touch_root.visible or get_tree().paused:
		return
	var vs := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if _on_button(e.position):
				return
			if e.position.x < vs.x * 0.42 and _joy_index == -1:
				_joy_index = e.index
				_joy_center = e.position
				joy_base.position = e.position
				joy_knob.position = e.position
				joy_base.modulate.a = 0.9
			elif _look_index == -1:
				_look_index = e.index
				_look_last = e.position
		else:
			if e.index == _joy_index:
				_joy_index = -1
				Game.move = Vector2.ZERO
				joy_knob.position = joy_base.position
				joy_base.modulate.a = 0.55
			elif e.index == _look_index:
				_look_index = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_index:
			var off := d.position - _joy_center
			if off.length() > JOY_R:
				off = off.normalized() * JOY_R
			joy_knob.position = _joy_center + off
			Game.move = off / JOY_R
		elif d.index == _look_index:
			Game.look_delta += d.position - _look_last
			_look_last = d.position

# ---------------- pause ----------------
func toggle_pause() -> void:
	if note_panel.visible:
		close_note()
		return
	if pause_panel and is_instance_valid(pause_panel):
		_resume()
		return
	get_tree().paused = true
	touch_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var wrap := UI.centered(0.65)
	var pc := PanelContainer.new()
	(wrap.get_meta("center") as Control).add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	pc.add_child(v)
	v.add_child(UI.title_label("Ruko...", 72))
	v.add_child(UI.label("Khel ruka hai. Par woh nahi rukti.", 22, UI.DIM))
	v.add_child(UI.divider())
	v.add_child(UI.button("JAARI RAKHO", _resume))
	v.add_child(UI.button("SETTINGS", _open_settings))
	v.add_child(UI.button("MAIN MENU", Game.goto_menu))
	root.add_child(wrap)
	pause_panel = wrap

func _resume() -> void:
	if pause_panel and is_instance_valid(pause_panel):
		pause_panel.queue_free()
	pause_panel = null
	touch_root.visible = Game.is_mobile() and not Game.over
	get_tree().paused = false
	if not Game.is_mobile() and not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _open_settings() -> void:
	pause_panel.visible = false
	var s := UI.settings_panel(_settings_closed)
	root.add_child(s)

func _settings_closed() -> void:
	if pause_panel and is_instance_valid(pause_panel):
		pause_panel.visible = true
	if Game.level and Game.level.has_method("apply_quality"):
		Game.level.apply_quality()

# ---------------- end screens ----------------
func show_end(won: bool) -> void:
	show_ending("good" if won else "dead")

func show_ending(kind: String) -> void:
	Game.over = true
	touch_root.visible = false
	prompt.text = ""
	sub_label.text = ""
	if postfx:
		postfx.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var e: Array = Story.ENDINGS[kind]
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.0, 0.0, 0.0) if kind == "dead" else (Color(0.0, 0.0, 0.0, 0.0) if kind == "bad" else Color(0.06, 0.04, 0.0, 0.0))
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var vg := _tex_rect("res://assets/ui/vignette.png")
	vg.modulate = Color(0.5, 0, 0, 0) if kind == "dead" else Color(0, 0, 0, 0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(bg, "color:a", 0.94, 0.6 if kind == "dead" else 2.5)
	tw.tween_property(vg, "modulate:a", 1.0, 1.0)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.modulate.a = 0.0
	cc.add_child(v)
	var tag := UI.label({"good": "ACHCHHA ANT", "bad": "BURA ANT", "dead": "MAUT"}[kind], 22, Color(0.7, 0.6, 0.5))
	tag.add_theme_font_override("font", UI.font("bold"))
	v.add_child(tag)
	var t := UI.title_label(e[0], 104)
	if kind == "good":
		t.add_theme_color_override("font_color", Color(0.95, 0.75, 0.32))
	v.add_child(t)
	var body := UI.label(e[1], 25, Color(0.88, 0.82, 0.75))
	body.add_theme_font_override("font", UI.font("note"))
	body.custom_minimum_size = Vector2(1000, 0)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	v.add_child(_stats("ADHYAY %d/5     SAMAY %d:%02d     CHITTHIYAN %d/6     SAVES BACHE %d" % [Game.chapter, int(Game.run_time) / 60, int(Game.run_time) % 60, Game.notes_read.size(), Game.saves_left]))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	v.add_child(row)
	if kind == "dead" and not Game.checkpoint.is_empty():
		var bc := UI.button("AAKHRI DIYA SE", Game.continue_game)
		bc.custom_minimum_size = Vector2(330, 72)
		row.add_child(bc)
	var b1 := UI.button("SHURU SE", func(): retry_pressed.emit())
	b1.custom_minimum_size = Vector2(260, 72)
	row.add_child(b1)
	var b2 := UI.button("MAIN MENU", Game.goto_menu)
	b2.custom_minimum_size = Vector2(260, 72)
	row.add_child(b2)
	var t3 := create_tween()
	t3.tween_interval(0.5 if kind == "dead" else 2.0)
	t3.tween_property(v, "modulate:a", 1.0, 1.2)
	end_panel = cc

func _stats(txt: String) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.5)
	sb.border_color = Color(0.6, 0.06, 0.04, 0.8)
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	pc.add_theme_stylebox_override("panel", sb)
	var l := UI.label(txt, 24, Color(0.85, 0.8, 0.72))
	l.add_theme_font_override("font", UI.font("bold"))
	pc.add_child(l)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return pc

func flash_black(t: float) -> void:
	fade.color.a = 1.0
	create_tween().tween_property(fade, "color:a", 0.0, t)

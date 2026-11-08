extends Control
## Horror main menu: haveli backdrop with slow zoom + drifting fog + lightning flicker,
## Chomu logo, blood title, Play / Settings / Credits / Quit, ambient sound, fade transitions.

var title: Label
var menu: VBoxContainer
var left: VBoxContainer
var bg: TextureRect
var fog: TextureRect
var flash: ColorRect
var _t := 0.0
var _flash_t := 6.0
var _amb: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _modal: Control

func _ready() -> void:
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not (get_parent() is Control):
		size = get_viewport_rect().size
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	var base := ColorRect.new()
	base.color = Color(0.015, 0.006, 0.006)
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(base)
	# backdrop (rendered from the game) with slow Ken-Burns zoom
	bg = TextureRect.new()
	if ResourceLoader.exists("res://assets/ui/menu_bg.jpg"):
		bg.texture = load("res://assets/ui/menu_bg.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.modulate = Color(0.75, 0.62, 0.62)
	add_child(bg)
	# drifting fog
	fog = TextureRect.new()
	var nt := NoiseTexture2D.new()
	nt.width = 512
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.008
	fn.fractal_octaves = 4
	nt.noise = fn
	fog.texture = nt
	fog.stretch_mode = TextureRect.STRETCH_TILE
	fog.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fog.set_anchors_preset(Control.PRESET_FULL_RECT)
	fog.offset_right = 512
	fog.modulate = Color(0.55, 0.5, 0.55, 0.16)
	fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fog)
	# left-side darkening gradient for legibility
	var grad := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.92))
	g.set_color(1, Color(0, 0, 0, 0.0))
	g.add_point(0.45, Color(0, 0, 0, 0.7))
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	grad.texture = gt
	grad.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grad)
	var vig := TextureRect.new()
	vig.texture = load("res://assets/ui/vignette.png")
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vig)
	flash = ColorRect.new()
	flash.color = Color(0.75, 0.8, 1.0, 0.0)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)

	# ---- left column ----
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)
	left = VBoxContainer.new()
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 10)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	margin.add_child(left)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 12)
	var mark := TextureRect.new()
	mark.texture = load("res://assets/ui/chomu_mark.png")
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(46, 46)
	mark.modulate = Color(1, 1, 1, 0.8)
	brand.add_child(mark)
	var bl := Label.new()
	bl.text = "CHOMU ENGINE  PRESENTS"
	bl.add_theme_font_override("font", UI.font("bold"))
	bl.add_theme_font_size_override("font_size", 22)
	bl.add_theme_color_override("font_color", Color(0.85, 0.8, 0.75, 0.75))
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	brand.add_child(bl)
	left.add_child(brand)
	title = UI.title_label("CHOMU\nHAVELI", 100)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.add_theme_constant_override("line_spacing", -28)
	left.add_child(title)
	var tag := Label.new()
	tag.text = "Ek purani haveli... aur woh, jo kabhi gayi nahi."
	tag.add_theme_font_size_override("font_size", 26)
	tag.add_theme_color_override("font_color", Color(0.78, 0.68, 0.62))
	left.add_child(tag)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 12)
	left.add_child(sp)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 10)
	left.add_child(menu)
	var entries := [["NAYA KHEL  -  PLAY", _play]]
	if Game.has_save():
		entries.push_front(["JAARI RAKHO  -  CONTINUE", _continue])
	entries += [["SETTINGS", _settings], ["CREDITS", _credits], ["BAHAR JAO  -  QUIT", _quit]]
	for b in entries:
		var btn := UI.button(b[0], b[1])
		btn.custom_minimum_size = Vector2(430, 62)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		menu.add_child(btn)
	# ---- footer ----
	var hint := Label.new()
	hint.text = "Headphones lagao. Andhere mein khelo."
	hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.position = Vector2(-470, -78)
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.75, 0.6, 0.55, 0.85))
	add_child(hint)
	var ver := Label.new()
	ver.text = "v0.1  |  CHoMU Engine  |  Godot 4.7"
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.position = Vector2(-330, -44)
	ver.add_theme_font_size_override("font_size", 18)
	ver.modulate = Color(1, 1, 1, 0.45)
	add_child(ver)
	# ---- sound ----
	_amb = AudioStreamPlayer.new()
	_amb.stream = Game.loop_stream("res://assets/audio/amb_heartpiano.ogg")
	_amb.volume_db = -40.0
	add_child(_amb)
	_amb.play()
	_wind = AudioStreamPlayer.new()
	_wind.stream = Game.loop_stream("res://assets/audio/wind_loop.ogg")
	_wind.volume_db = -40.0
	add_child(_wind)
	_wind.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_amb, "volume_db", -9.0, 3.0)
	tw.tween_property(_wind, "volume_db", -20.0, 3.0)
	# intro: title and buttons fade/slide in
	left.modulate.a = 0.0
	var t2 := create_tween()
	t2.tween_interval(0.3)
	t2.tween_property(left, "modulate:a", 1.0, 1.4)

func _process(delta: float) -> void:
	_t += delta
	var z := 1.0 + 0.04 * (0.5 + 0.5 * sin(_t * 0.08))
	bg.pivot_offset = size * 0.5
	bg.scale = Vector2(z, z)
	fog.position.x = -fmod(_t * 14.0, 512.0)
	# title flicker
	var f := 1.0
	if fmod(_t, 8.0) > 7.55:
		f = 0.3 if randf() < 0.5 else 1.0
	title.modulate = Color(f, f, f, 1)
	# distant lightning
	_flash_t -= delta
	if _flash_t <= 0.0:
		_flash_t = randf_range(7.0, 14.0)
		var tw := create_tween()
		tw.tween_property(flash, "color:a", 0.18, 0.05)
		tw.tween_property(flash, "color:a", 0.0, 0.12)
		tw.tween_property(flash, "color:a", 0.1, 0.05)
		tw.tween_property(flash, "color:a", 0.0, 0.5)
		Game.play_2d("res://assets/audio/creak_%d.ogg" % (randi() % 3 + 1), -18.0, 0.5)

func _play() -> void:
	Game.play_2d("res://assets/audio/door_open_2.ogg", -2.0, 0.8)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_amb, "volume_db", -60.0, 0.5)
	tw.tween_property(_wind, "volume_db", -60.0, 0.5)
	Game.start_game()

func _continue() -> void:
	Game.play_2d("res://assets/audio/door_open_2.ogg", -2.0, 0.8)
	Game.continue_game()

func _settings() -> void:
	menu.visible = false
	_modal = UI.settings_panel(func(): menu.visible = true)
	add_child(_modal)

func _credits() -> void:
	menu.visible = false
	var wrap := UI.centered()
	var pc := PanelContainer.new()
	(wrap.get_meta("center") as Control).add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pc.add_child(v)
	v.add_child(UI.title_label("Credits", 64))
	v.add_child(UI.divider())
	var t := Label.new()
	t.text = "Kahani: Raghuveer Haveli, 1947 - ek maa, ek bachcha, ek Thakur ka paap.\nGame & design: Tejas Singh  -  CHoMU Engine (Godot 4.7.2)\nTextures & props: Poly Haven (CC0)\nSounds: Kenney.nl (CC0)  +  OpenGameArt CC0 artists: Vinrax, WuxiaScrub,\ncongusbongus, primbal, Ogrebane, techiew\nWind, heartbeat & stings: made for this game (CC0)\nFonts: Creepster, Oswald (SIL OFL)  -  Special Elite (Apache 2.0)\nFull list in CREDITS.txt"
	t.add_theme_font_size_override("font_size", 24)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var b := UI.button("Wapas", _credits_back.bind(wrap))
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	add_child(wrap)
	_modal = wrap

func _credits_back(w: Control) -> void:
	w.queue_free()
	menu.visible = true

func _quit() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate", Color(0, 0, 0, 1), 0.5)
	tw.tween_callback(get_tree().quit)

class_name ChomuLoadingScreen
extends Node
## CHoMU Loading Screen
## ---------------------------------------------------------------------------
## 1. Fades out the "Made with CHoMU Engine" boot splash (once, at game start).
## 2. Shows YOUR loading screen while the target scene loads on background threads
##    (ResourceLoader.load_threaded_request) with a real progress bar.
## 3. Fades into the loaded scene.
##
## Quick setup: set this scene as Main Scene (Project > Tools > "CHoMU: Use Loading Screen
## as Main Scene") and set Project Settings > chomu/loading_screen/target_scene.
##
## Between levels:  ChomuLoadingScreen.change_scene(get_tree(), "res://levels/level_2.tscn")
##
## Custom design: duplicate loading_screen.tscn, add your own nodes and give them these
## unique names (% in the editor) - any you add replace the built-in ones:
##   %Background (TextureRect)  %Dim (ColorRect)  %Logo (TextureRect)  %Title (Label)
##   %Progress (ProgressBar/Range)  %Status (Label)  %Tip (Label)
## Untick "use_project_settings" on the root to configure everything in the Inspector.

const Settings := preload("res://addons/chomu_loading_screen/settings.gd")

signal loading_finished(scene: Node)

@export var use_project_settings := true
@export_file("*.tscn", "*.scn") var target_scene := ""
@export var extra_preload := PackedStringArray()
@export_range(0, 10, 0.1, "suffix:s") var min_display_time := 1.5
@export var fade_from_boot_splash := true
@export_range(0, 3, 0.05, "suffix:s") var fade_time := 0.45
@export var background_color := Color(0.06, 0.07, 0.09)
@export_file("*.png", "*.jpg", "*.jpeg", "*.webp", "*.svg") var background_image := ""
@export_range(0, 1, 0.05) var background_dim := 0.35
@export_file("*.png", "*.jpg", "*.jpeg", "*.webp", "*.svg") var logo_image := ""
@export var title := ""
@export var tips := PackedStringArray()
@export_range(1, 30, 0.5, "suffix:s") var tip_interval := 4.0
@export var accent_color := Color(1.0, 0.62, 0.1)
@export var bar_background_color := Color(1, 1, 1, 0.12)
@export var text_color := Color(1, 1, 1, 0.85)
@export var loading_text := "Loading... %d%%"
@export var use_sub_threads := true

## Set by change_scene(); takes priority over target_scene for the next load.
static var next_scene := ""
static var _boot_splash_done := false
## Resources from extra_preload stay referenced here (so they stay in the cache) until
## you call ChomuLoadingScreen.release_preloaded().
static var preloaded := {}

var _layer: CanvasLayer
var _ui: Control
var _bg: TextureRect
var _dim: ColorRect
var _logo: TextureRect
var _title: Label
var _bar: Range
var _status: Label
var _tip: Label
var _paths: PackedStringArray = []
var _target := ""
var _t := 0.0
var _tip_t := 0.0
var _tip_i := 0
var _shown := 0.0
var _done := false


## Show the loading screen and load `path` (use between levels).
static func change_scene(tree: SceneTree, path: String) -> void:
	next_scene = path
	tree.change_scene_to_file("res://addons/chomu_loading_screen/loading_screen.tscn")


static func release_preloaded() -> void:
	preloaded.clear()


func _ready() -> void:
	if use_project_settings:
		_read_project_settings()
	_target = next_scene if next_scene != "" else target_scene
	next_scene = ""
	_build_ui()
	if fade_from_boot_splash and not _boot_splash_done:
		_fade_boot_splash()
	_boot_splash_done = true

	if _target == "" or not ResourceLoader.exists(_target):
		push_error("CHoMU Loading Screen: target scene not set or missing: '%s' (Project Settings > chomu/loading_screen/target_scene)" % _target)
		_status.text = "No target scene set"
		_done = true
		return
	_paths = [_target]
	for p in extra_preload:
		if p != "" and ResourceLoader.exists(p) and not _paths.has(p):
			_paths.append(p)
	for p in _paths:
		ResourceLoader.load_threaded_request(p, "", use_sub_threads)


func _read_project_settings() -> void:
	for s in Settings.list():
		set(s[0], Settings.get_value(s[0]))


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	if _tip and tips.size() > 1:
		_tip_t += delta
		if _tip_t >= tip_interval:
			_tip_t = 0.0
			_tip_i = (_tip_i + 1) % tips.size()
			_tip.text = tips[_tip_i]

	var total := 0.0
	var all_loaded := true
	for p in _paths:
		var prog := []
		var st := ResourceLoader.load_threaded_get_status(p, prog)
		match st:
			ResourceLoader.THREAD_LOAD_LOADED:
				total += 1.0
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				total += float(prog[0]) if prog.size() > 0 else 0.0
				all_loaded = false
			_:
				push_error("CHoMU Loading Screen: failed to load " + p)
				total += 1.0
	var real := total / maxf(1.0, float(_paths.size()))
	var time_cap := 1.0 if min_display_time <= 0.0 else clampf(_t / min_display_time, 0.0, 1.0)
	var shown := minf(real, time_cap)
	_shown = maxf(_shown, lerpf(_shown, shown, clampf(delta * 8.0, 0.0, 1.0)))
	if all_loaded and time_cap >= 1.0:
		_shown = 1.0
	_bar.value = _shown * 100.0
	if "%d" in loading_text:
		_status.text = loading_text % int(round(_shown * 100.0))
	else:
		_status.text = loading_text
	if all_loaded and _t >= min_display_time:
		_finish()


func _finish() -> void:
	_done = true
	var packed := ResourceLoader.load_threaded_get(_target) as PackedScene
	for p in _paths:
		if p != _target:
			var r = ResourceLoader.load_threaded_get(p)
			if r != null:
				preloaded[p] = r # keeps them in the resource cache
	if packed == null:
		_status.text = "Failed to load " + _target
		return
	var inst := packed.instantiate()
	var tree := get_tree()
	var root := tree.root
	root.add_child(inst)
	root.move_child(inst, get_index()) # draw under the loader while it fades
	tree.current_scene = inst
	loading_finished.emit(inst)
	if fade_time > 0.0:
		var tw := create_tween()
		tw.tween_property(_ui, "modulate:a", 0.0, fade_time)
		await tw.finished
	queue_free()


# --------------------------------------------------------------------------- UI

func _find(name: String) -> Node:
	return get_node_or_null("%" + name)


func _load_tex(path: String) -> Texture2D:
	if path == "":
		return null
	if path.begins_with("uid://"):
		path = ResourceUID.get_id_path(ResourceUID.text_to_id(path))
	if ResourceLoader.exists(path):
		var r = load(path)
		if r is Texture2D:
			return r
	var img := Image.load_from_file(path)
	if img and not img.is_empty():
		return ImageTexture.create_from_image(img)
	return null


func _build_ui() -> void:
	# Look up designer-made nodes before anything is moved.
	_bg = _find("Background") as TextureRect
	_dim = _find("Dim") as ColorRect
	_logo = _find("Logo") as TextureRect
	_title = _find("Title") as Label
	_bar = _find("Progress") as Range
	_status = _find("Status") as Label
	_tip = _find("Tip") as Label
	_layer = CanvasLayer.new()
	_layer.layer = 110
	add_child(_layer)
	_ui = Control.new()
	_ui.name = "UI"
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(_ui)
	# Re-parent any designer-made children so they fade with the loader.
	for c in get_children():
		if c != _layer and c is CanvasItem:
			c.reparent(_ui, false)

	var solid := ColorRect.new()
	solid.color = background_color
	solid.set_anchors_preset(Control.PRESET_FULL_RECT)
	solid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(solid)
	_ui.move_child(solid, 0)

	if _bg == null:
		_bg = TextureRect.new()
		_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui.add_child(_bg)
		_ui.move_child(_bg, 1)
		_bg.texture = _load_tex(background_image)
	if _dim == null and _bg.texture != null and background_dim > 0.0:
		_dim = ColorRect.new()
		_dim.color = Color(0, 0, 0, background_dim)
		_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui.add_child(_dim)
		_ui.move_child(_dim, 2)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_END
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 64
	box.offset_right = -64
	box.offset_top = 48
	box.offset_bottom = -48
	box.add_theme_constant_override("separation", 14)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var need_box := _logo == null or _title == null or _bar == null or _status == null or _tip == null
	if need_box:
		_ui.add_child(box)
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(spacer)

	if _logo == null:
		_logo = TextureRect.new()
		_logo.texture = _load_tex(logo_image)
		_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_logo.custom_minimum_size = Vector2(0, 220)
		_logo.visible = _logo.texture != null
		box.add_child(_logo)
		box.move_child(_logo, 0)
		var s2 := Control.new()
		s2.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(s2)
		box.move_child(s2, 0)
	if _title == null:
		_title = Label.new()
		_title.text = title
		_title.visible = title != ""
		_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title.add_theme_font_size_override("font_size", 64)
		_title.add_theme_color_override("font_color", Color.WHITE)
		_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		_title.add_theme_constant_override("outline_size", 10)
		box.add_child(_title)
	if _tip == null:
		_tip = Label.new()
		_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tip.add_theme_font_size_override("font_size", 24)
		_tip.add_theme_color_override("font_color", accent_color)
		_tip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		_tip.add_theme_constant_override("outline_size", 6)
		box.add_child(_tip)
	if _bar == null:
		var pb := ProgressBar.new()
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(0, 14)
		var fg := StyleBoxFlat.new()
		fg.bg_color = accent_color
		fg.set_corner_radius_all(7)
		var bgs := StyleBoxFlat.new()
		bgs.bg_color = bar_background_color
		bgs.set_corner_radius_all(7)
		pb.add_theme_stylebox_override("fill", fg)
		pb.add_theme_stylebox_override("background", bgs)
		box.add_child(pb)
		_bar = pb
	_bar.min_value = 0
	_bar.max_value = 100
	_bar.value = 0
	if _status == null:
		_status = Label.new()
		_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_status.add_theme_font_size_override("font_size", 20)
		_status.add_theme_color_override("font_color", text_color)
		_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		_status.add_theme_constant_override("outline_size", 5)
		box.add_child(_status)
	_status.text = loading_text % 0 if "%d" in loading_text else loading_text
	if tips.size() > 0:
		_tip_i = randi() % tips.size()
		_tip.text = tips[_tip_i]
	else:
		_tip.visible = false


## Overlay identical to the engine boot splash, faded out so the hand-off is smooth.
func _fade_boot_splash() -> void:
	if get_node_or_null("/root/ChomuBootFade") != null:
		return # the engine already injected its own fade
	if not bool(ProjectSettings.get_setting("application/boot_splash/show_image", true)):
		return
	var path := str(ProjectSettings.get_setting("application/boot_splash/image", ""))
	var tex := _load_tex(path)
	if tex == null:
		tex = _load_tex("res://addons/chomu_loading_screen/boot_splash.png")
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(holder)
	var c := ColorRect.new()
	c.color = ProjectSettings.get_setting("application/boot_splash/bg_color", Color(0.149, 0.161, 0.184))
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(c)
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(r)
	var tw := create_tween()
	tw.tween_interval(0.05)
	tw.tween_property(holder, "modulate:a", 0.0, maxf(fade_time, 0.3))
	tw.tween_callback(layer.queue_free)

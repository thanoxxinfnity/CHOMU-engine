extends Node
## Global state + settings + audio helpers (autoload "Game").

signal settings_changed
signal keys_changed(count: int)

const QUALITY_NAMES := ["Low", "Medium", "High"]
const SETTINGS_PATH := "user://settings.cfg"
const MENU_SCENE := "res://scenes/MainMenu.tscn"
const LOADING_SCENE := "res://scenes/Loading.tscn"
const LEVEL_SCENE := "res://scenes/Haveli.tscn"
const KEYS_NEEDED := 3

# collision layers (bit values)
const L_WORLD := 1
const L_PLAYER := 2
const L_GHOST := 4
const L_DOORS := 8
const L_PICKUP := 16
const L_EXTERIOR := 32

# ---- settings ----
var quality: int = 1
var sensitivity: float = 1.0
var master_volume: float = 0.9
var subtitles: bool = true
var show_fps: bool = false

# ---- virtual input from touch controls ----
var move := Vector2.ZERO
var look_delta := Vector2.ZERO

# ---- run state ----
var chapter: int = 1
var items := {}                 # quest items picked up (id -> true)
var taken: Array = []           # pickup ids already collected
var saves_left: int = 3
var checkpoint := {}            # last save (empty = none)
var restore := {}               # state to apply when the level loads
const SAVE_PATH := "user://haveli_save.cfg"
var keys: int = 0
var notes_read: Array = []
var run_time: float = 0.0
var running := false
var over := false
var player: Node3D
var ghost: Node3D
var level: Node3D
var hud: Node

# test hooks
var test_mode := false
var force_touch := false

var _audio_cache := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	_setup_buses()
	load_settings()

func _process(delta: float) -> void:
	if running and not over and not get_tree().paused:
		run_time += delta

func is_mobile() -> bool:
	return force_touch or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()

func _setup_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"sprint": [KEY_SHIFT], "crouch": [KEY_C, KEY_CTRL], "interact": [KEY_E],
		"torch": [KEY_F], "hide": [KEY_Q], "pause": [KEY_ESCAPE, KEY_P],
	}
	for a in map:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in map[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)

func _setup_buses() -> void:
	if AudioServer.get_bus_index("World") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "World")
		AudioServer.set_bus_send(i, "Master")
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.75
		rv.damping = 0.45
		rv.wet = 0.22
		rv.dry = 0.9
		rv.spread = 0.8
		AudioServer.add_bus_effect(i, rv)
	if AudioServer.get_bus_index("Ambience") == -1:
		AudioServer.add_bus()
		var j := AudioServer.bus_count - 1
		AudioServer.set_bus_name(j, "Ambience")
		AudioServer.set_bus_send(j, "Master")

# ---------------- settings ----------------
func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS_PATH) == OK:
		quality = int(c.get_value("g", "quality", default_quality()))
		sensitivity = float(c.get_value("g", "sensitivity", 1.0))
		master_volume = float(c.get_value("g", "volume", 0.9))
		subtitles = bool(c.get_value("g", "subtitles", true))
		show_fps = bool(c.get_value("g", "fps", false))
	else:
		quality = default_quality()
	_apply_volume()

func default_quality() -> int:
	# 4 GB phones: start on Medium, Low if the device reports little memory
	var mem: Dictionary = OS.get_memory_info()
	var phys: int = int(mem.get("physical", 0))
	if phys > 0 and phys < 3500 * 1024 * 1024:
		return 0
	return 1

func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("g", "quality", quality)
	c.set_value("g", "sensitivity", sensitivity)
	c.set_value("g", "volume", master_volume)
	c.set_value("g", "subtitles", subtitles)
	c.set_value("g", "fps", show_fps)
	c.save(SETTINGS_PATH)
	_apply_volume()
	settings_changed.emit()

func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.001)))

## Applies the graphics preset to a viewport + environment + lights of the level.
func apply_quality(vp: Viewport) -> void:
	if vp == null:
		return
	match quality:
		0:
			vp.scaling_3d_scale = 0.7
			vp.msaa_3d = Viewport.MSAA_DISABLED
		1:
			vp.scaling_3d_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_DISABLED
		_:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	RenderingServer.positional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_HARD if quality == 0 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)

# ---------------- run ----------------
func new_run() -> void:
	keys = 0
	chapter = 1
	items = {}
	taken = []
	notes_read = []
	run_time = 0.0
	if restore.is_empty():
		saves_left = 3
	over = false
	running = true
	move = Vector2.ZERO
	look_delta = Vector2.ZERO

func has_item(id: String) -> bool:
	return items.has(id)

func add_item(id: String) -> void:
	items[id] = true
	keys_changed.emit(items.size())

## Called by the level with the full state to save at a diya shrine.
func write_checkpoint(state: Dictionary) -> void:
	checkpoint = state
	var c := ConfigFile.new()
	c.set_value("save", "state", var_to_str(state))
	c.save(SAVE_PATH)

func has_save() -> bool:
	if not checkpoint.is_empty():
		return true
	return FileAccess.file_exists(SAVE_PATH)

func load_checkpoint() -> bool:
	if checkpoint.is_empty():
		var c := ConfigFile.new()
		if c.load(SAVE_PATH) != OK:
			return false
		var v = str_to_var(str(c.get_value("save", "state", "")))
		if not (v is Dictionary):
			return false
		checkpoint = v
	restore = checkpoint.duplicate(true)
	return true

func clear_save() -> void:
	checkpoint = {}
	restore = {}
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

func continue_game() -> void:
	if load_checkpoint():
		change_scene(LOADING_SCENE)

func restart_game() -> void:
	restore = {}
	saves_left = 3
	checkpoint = {}
	change_scene(LOADING_SCENE)

func add_key() -> void:
	keys += 1
	keys_changed.emit(keys)

func goto_menu() -> void:
	running = false
	change_scene(MENU_SCENE)

func start_game() -> void:
	restore = {}
	checkpoint = {}
	saves_left = 3
	clear_save()
	change_scene(LOADING_SCENE)

# ---------------- fade transitions ----------------
var _fade_layer: CanvasLayer
var _fade: ColorRect
var _fading := false

func _ensure_fade() -> void:
	if _fade_layer:
		return
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 100
	add_child(_fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_layer.add_child(_fade)

## Fade to black, switch scene (path or PackedScene), fade back in.
func change_scene(target, out_t := 0.45, in_t := 0.7) -> void:
	if _fading:
		return
	_fading = true
	_ensure_fade()
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, out_t)
	await tw.finished
	get_tree().paused = false
	if target is PackedScene:
		get_tree().change_scene_to_packed(target)
	else:
		get_tree().change_scene_to_file(str(target))
	await get_tree().process_frame
	await get_tree().process_frame
	var tw2 := create_tween()
	tw2.tween_property(_fade, "color:a", 0.0, in_t)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fading = false

# ---------------- audio ----------------
func sfx(path: String) -> AudioStream:
	if _audio_cache.has(path):
		return _audio_cache[path]
	var s: AudioStream = load(path)
	_audio_cache[path] = s
	return s

func loop_stream(path: String) -> AudioStream:
	var s: AudioStream = sfx(path)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	return s

## Fire-and-forget positional sound.
func play_3d(path: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, max_dist := 30.0) -> AudioStreamPlayer3D:
	var root := get_tree().current_scene
	if root == null or not (root is Node3D):
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = sfx(path)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.max_distance = max_dist
	p.unit_size = 3.0
	p.bus = "World"
	p.attenuation_filter_cutoff_hz = 6000.0
	root.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)
	return p

## Fire-and-forget 2D sound.
func play_2d(path: String, vol_db := 0.0, pitch := 1.0, bus := "Master") -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = sfx(path)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.bus = bus
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p

func vibrate(ms: int) -> void:
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)

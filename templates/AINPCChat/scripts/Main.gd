extends Node3D
## AI NPC Chat template.
## Walk up to the shopkeeper and press TALK. Replies come from a small local LLM
## (Qwen2.5-0.5B-Instruct Q4_K_M, ~398 MB, Apache-2.0) run by the NobodyWho addon.
## The model is downloaded once on first run into user://models/ (nothing is bundled).
## If the addon or model is unavailable, a scripted offline brain answers instead.

const PlayerScript := preload("res://scripts/Player.gd")
const MODEL_URL := "https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/Qwen2.5-0.5B-Instruct-Q4_K_M.gguf"
const MODEL_FILE := "user://models/Qwen2.5-0.5B-Instruct-Q4_K_M.gguf"
const MODEL_BYTES := 397808192
const PERSONA := "You are Mehra, a warm, witty shopkeeper in a fantasy village trading post. You sell swords, potions, maps and odd trinkets. Stay in character. Keep every reply under 40 words. Never mention being an AI."

var player: CharacterBody3D
var npc: Node3D
var npc_anim: AnimationPlayer
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var brain: RefCounted
var ai_mode := "scripted"      # "llm" | "scripted"
var talking := false

var _bubble: PanelContainer
var _bubble_text: RichTextLabel
var _chat_panel: PanelContainer
var _input: LineEdit
var _log: RichTextLabel
var _talk_prompt: Label
var _setup: PanelContainer
var _setup_label: Label
var _progress: ProgressBar
var _status: Label
var _http: HTTPRequest
var _reply := ""
var _blip := AudioStreamPlayer.new()

func _ready() -> void:
	_build_world()
	player = PlayerScript.new()
	add_child(player)
	player.global_position = Vector3(0, 0.1, 4.5)
	player.cam_yaw = 0.0
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "interact", "label": "TALK", "size": 1.3}, {"action": "jump", "label": "JUMP"}]
	add_child(touch)
	player.touch = touch
	_blip.stream = load("res://assets/audio/blip.wav")
	_blip.volume_db = -10.0
	add_child(_blip)
	_build_hud()
	_init_brain()

# ------------------------------------------------------------------ world
const MODELS := "res://assets/models/%s/%s.gltf"
const NPC_MODEL := "res://assets/characters/chomu_human_male.glb"
const NPC_IDLE := "Idle"
const NPC_TALK := "Interact"
const W := 6.0     # half width/depth of the shop
const H := 3.6     # wall height

func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.04, 0.035)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.45, 0.46)  # 1.5.1: neutral bounce (was orange-brown)
	env.ambient_light_energy = 0.32
	we.environment = env
	add_child(we)
	Chomu.apply_environment(env, {"glow": 0.5, "exposure": 1.0, "indoor": true, "vol_fog": 0.02, "vol_length": 16.0,
		"fog_color": Color(0.5, 0.45, 0.4), "fog_density": 0.006, "ssr": true, "saturation": 0.98, "contrast": 1.08})
	# 2K Poly Haven surfaces: worn wood planks (floor + ceiling), clay plaster (walls)
	var floor_m := Chomu.pbr("res://assets/tex/wood_floor_worn", 1.0, true)
	floor_m.uv1_scale = Vector3(0.45, 0.45, 0.45)
	var wall_m := Chomu.pbr("res://assets/tex/clay_plaster", 1.0, true)
	wall_m.uv1_scale = Vector3(0.35, 0.35, 0.35)
	var ceil_m := Chomu.pbr("res://assets/tex/wood_floor_worn", 1.0, true)
	ceil_m.uv1_scale = Vector3(0.45, 0.45, 0.45)
	ceil_m.albedo_color = Color(0.55, 0.5, 0.45)
	_box(Vector3(0, -0.1, 0), Vector3(W * 2, 0.2, W * 2 + 2), floor_m)
	_box(Vector3(0, H * 0.5, -W - 0.15), Vector3(W * 2 + 0.6, H, 0.3), wall_m)
	_box(Vector3(-W - 0.15, H * 0.5, 0), Vector3(0.3, H, W * 2 + 2), wall_m)
	_box(Vector3(W + 0.15, H * 0.5, 0), Vector3(0.3, H, W * 2 + 2), wall_m)
	_box(Vector3(0, H + 0.1, 0), Vector3(W * 2 + 0.6, 0.2, W * 2 + 2), ceil_m)
	# ceiling beams
	for z in [-4.0, -1.0, 2.0, 5.0]:
		_box(Vector3(0, H - 0.12, z), Vector3(W * 2, 0.24, 0.22), ceil_m)
	# back wall: two shelves either side of a tall drawer cabinet
	_prop("Shelf_01", Vector3(-2.3, 0, -W + 0.02), 0.0)
	_prop("Shelf_01", Vector3(2.3, 0, -W + 0.02), 0.0)
	_prop("drawer_cabinet", Vector3(0, 0, -W + 0.27), 0.0)
	# left wall: display shelves
	_prop("wooden_display_shelves_01", Vector3(-W + 0.2, 0, -3.6), 0.0)
	_prop("wooden_display_shelves_01", Vector3(-W + 0.2, 0, -2.4), 0.0)
	# counter: two worn tables end to end, raised to counter height
	for x in [-0.57, 0.57]:
		var t := _prop("wooden_table_02", Vector3(x, 0, -3.2), 0.0)
		t.scale = Vector3(1.0, 1.15, 1.0)
	# stock: crates and barrels
	_prop("wooden_crate_02", Vector3(W - 0.45, 0, -4.6), 0.0)
	_prop("wooden_crate_01", Vector3(W - 0.6, 0, -2.9), 90.0)
	_prop("wooden_crate_01", Vector3(W - 0.6, 0.35, -2.9), 80.0)
	_prop("wine_barrel_01", Vector3(W - 0.6, 0, -1.2), 20.0)
	_prop("wine_barrel_01", Vector3(-W + 0.6, 0, 0.6), -30.0)
	_prop("wooden_crate_02", Vector3(-W + 0.45, 0, 2.4), 0.0)
	# lamps: brass lantern + oil lamp on the counter, lanterns on the shelves
	var top := 0.8 * 1.15
	_prop("vintage_oil_lamp", Vector3(-0.85, top, -3.15), 0.0, false)
	_prop("Lantern_01", Vector3(0.9, top, -3.1), 30.0, false)
	_prop("Lantern_01", Vector3(-W + 0.6, 0.0, 2.4 + 0.0), 0.0, false).position.y = 0.46
	# potions (glowing glass) on the counter
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in 6:
		var b := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.025
		cm.bottom_radius = 0.05
		cm.height = 0.16
		b.mesh = cm
		var m := StandardMaterial3D.new()
		var c: Color = [Color(1, 0.2, 0.2), Color(0.2, 0.5, 1), Color(0.3, 1, 0.4), Chomu.ORANGE][rng.randi() % 4]
		m.albedo_color = Color(c, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.2
		m.roughness = 0.05
		b.material_override = m
		add_child(b)
		b.position = Vector3(-0.35 + i * 0.13, top + 0.08, -3.0 + rng.randf_range(-0.08, 0.08))
	# warm lamp lights (oil lamp, lantern, two ceiling lights)
	for p in [Vector3(-0.85, top + 0.55, -3.15), Vector3(0.9, top + 0.35, -3.1), Vector3(-2.5, H - 0.4, 0.5), Vector3(2.5, H - 0.4, 2.5)]:
		var l := OmniLight3D.new()
		l.position = p
		l.light_color = Color(1.0, 0.8, 0.58)  # 1.5.1: ~2700 K tungsten / flame (was a ~1900 K orange)
		l.light_energy = 1.5 if p.y < 2.0 else 1.3
		l.omni_range = 7.0
		l.shadow_enabled = true
		add_child(l)
	# 1.5.1: cool daylight spilling in from the street door (front of the shop) - warm/cool contrast
	var day := SpotLight3D.new()
	day.light_color = Color(0.74, 0.84, 1.0)
	day.light_energy = 2.2
	day.spot_range = 14.0
	day.spot_angle = 55.0
	day.spot_attenuation = 0.8
	day.shadow_enabled = true
	add_child(day)
	day.look_at_from_position(Vector3(0.6, H - 0.3, W + 0.8), Vector3(0, 0.6, -2.5), Vector3.UP)
	# Mehra the shopkeeper (realistic male human) behind the counter
	npc = (load(NPC_MODEL) as PackedScene).instantiate()
	add_child(npc)
	ChomuFx.fit_height(npc, 1.78)
	npc.position = Vector3(0, 0, -4.3)
	for mi in npc.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	npc_anim = ChomuFx.anim_player(npc, [NPC_IDLE, NPC_TALK])
	_npc_play(NPC_IDLE)

func _npc_play(n: String) -> void:
	if npc_anim and npc_anim.has_animation(n) and npc_anim.current_animation != n:
		npc_anim.play(n, 0.3)

## Places a Poly Haven glTF prop with its base on `pos`, optionally with a box collider.
func _prop(id: String, pos: Vector3, yaw_deg: float, collide := true) -> Node3D:
	var scn: PackedScene = load(MODELS % [id, id])
	var holder: Node3D = StaticBody3D.new() if collide else Node3D.new()
	var v: Node3D = scn.instantiate()
	holder.add_child(v)
	var ab := ChomuFx._aabb(v, Transform3D.IDENTITY)
	v.position.y = -ab.position.y
	for mi in v.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if collide:
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = ab.size
		col.shape = bs
		col.position = ab.get_center() + v.position
		holder.add_child(col)
	add_child(holder)
	holder.position = pos
	holder.rotation_degrees.y = yaw_deg
	return holder

func _box(pos: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	col.shape = bs
	sb.add_child(col)
	add_child(sb)
	return sb

# ------------------------------------------------------------------ brain
func _init_brain() -> void:
	if not ClassDB.class_exists("NobodyWhoChat"):
		_use_scripted("AI addon not available on this platform - using scripted replies")
		return
	if FileAccess.file_exists(MODEL_FILE) and FileAccess.open(MODEL_FILE, FileAccess.READ).get_length() >= MODEL_BYTES - 1024:
		_load_llm()
	else:
		_setup.visible = true

func _use_scripted(reason: String) -> void:
	ai_mode = "scripted"
	brain = load("res://scripts/NpcBrainScripted.gd").new(get_tree())
	brain.token.connect(_on_token)
	brain.finished.connect(_on_finished)
	_status.text = "Brain: scripted (" + reason + ")"
	_setup.visible = false

func _load_llm() -> void:
	_setup.visible = false
	_status.text = "Brain: loading local AI model..."
	var b = load("res://scripts/NpcBrainLLM.gd").new()
	b.token.connect(_on_token)
	b.finished.connect(_on_finished)
	var ok: bool = await b.load_model(ProjectSettings.globalize_path(MODEL_FILE), PERSONA)
	if ok:
		brain = b
		ai_mode = "llm"
		_status.text = "Brain: offline AI (Qwen2.5 0.5B via NobodyWho)"
	else:
		_use_scripted("model failed to load")

func _download_model() -> void:
	DirAccess.make_dir_recursive_absolute("user://models")
	_http = HTTPRequest.new()
	_http.download_file = MODEL_FILE + ".part"
	_http.use_threads = true
	_http.download_chunk_size = 1 << 20
	add_child(_http)
	_http.request_completed.connect(func(result, code, _h, _b):
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			DirAccess.rename_absolute(MODEL_FILE + ".part", MODEL_FILE)
			_load_llm()
		else:
			_setup_label.text = "Download failed (code %d). Check your connection and try again." % code)
	var err := _http.request(MODEL_URL)
	if err != OK:
		_setup_label.text = "Could not start download (%d)" % err
	_setup_label.text = "Downloading AI brain... keep the app open."

func _process(_d: float) -> void:
	if _http and _progress:
		var got := _http.get_downloaded_bytes()
		_progress.value = 100.0 * got / MODEL_BYTES
	# talk prompt + bubble follow the NPC head
	var near := player.global_position.distance_to(npc.global_position) < 3.2
	_talk_prompt.visible = near and not talking
	if near and not talking and Input.is_action_just_pressed("interact"):
		_open_chat()
	if _bubble.visible:
		var cam := get_viewport().get_camera_3d()
		var head := npc.global_position + Vector3(0, 2.25, 0)
		if cam and not cam.is_position_behind(head):
			var sp := cam.unproject_position(head)
			_bubble.position = sp - Vector2(_bubble.size.x * 0.5, _bubble.size.y + 10)
	if talking:
		var to := player.global_position - npc.global_position
		npc.rotation.y = lerp_angle(npc.rotation.y, atan2(to.x, to.z), 0.1)

# ------------------------------------------------------------------ chat UI
func _open_chat() -> void:
	talking = true
	_chat_panel.visible = true
	touch.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_input.grab_focus()
	if _log.text == "":
		_say_npc_line("Welcome to my shop! What can I get you?")

func _close_chat() -> void:
	talking = false
	_chat_panel.visible = false
	_bubble.visible = false
	touch.visible = Chomu.is_touch()
	if brain:
		brain.stop()
	_npc_play(NPC_IDLE)
	if not Chomu.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _send(text: String) -> void:
	text = text.strip_edges()
	if text == "" or brain == null or brain.busy:
		return
	_input.text = ""
	_log.append_text("[color=#ff5a36][b]You:[/b][/color] %s\n" % text)
	_reply = ""
	_bubble.visible = true
	_bubble_text.text = "[i]...[/i]"
	_npc_play(NPC_TALK)
	brain.ask(text)

func _say_npc_line(t: String) -> void:
	_bubble.visible = true
	_bubble_text.text = t
	_log.append_text("[color=#9fd3ff][b]Mehra:[/b][/color] %s\n" % t)

func _on_token(t: String) -> void:
	_reply += t
	_bubble_text.text = _reply
	if randf() < 0.35:
		_blip.pitch_scale = randf_range(0.9, 1.3)
		_blip.play()

func _on_finished(full: String) -> void:
	_log.append_text("[color=#9fd3ff][b]Mehra:[/b][/color] %s\n" % full.strip_edges())
	_npc_play(NPC_IDLE)

func _build_hud() -> void:
	hud = ChomuHUD.new("AI NPC Chat")
	add_child(hud)
	var r := hud.root
	_status = Chomu.label("", 16, Color(1, 1, 1, 0.75))
	_status.position = Vector2(18, 70)
	r.add_child(_status)
	_talk_prompt = Chomu.label("Press E / TALK to chat with Mehra", 24, Chomu.TEXT)
	_talk_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_talk_prompt.position = Vector2(-220, 60)
	r.add_child(_talk_prompt)
	# speech bubble (screen-space, follows the NPC)
	_bubble = PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(1, 1, 1, 0.96)
	bsb.set_corner_radius_all(18)
	bsb.set_content_margin_all(14)
	bsb.border_color = Chomu.ORANGE
	bsb.set_border_width_all(3)
	bsb.shadow_color = Color(0, 0, 0, 0.35)
	bsb.shadow_size = 8
	_bubble.add_theme_stylebox_override("panel", bsb)
	_bubble.custom_minimum_size = Vector2(380, 0)
	_bubble.size = Vector2(380, 60)
	_bubble.visible = false
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble_text = RichTextLabel.new()
	_bubble_text.bbcode_enabled = true
	_bubble_text.fit_content = true
	_bubble_text.scroll_active = false
	_bubble_text.add_theme_color_override("default_color", Color(0.1, 0.1, 0.12))
	_bubble_text.add_theme_font_size_override("normal_font_size", 20)
	_bubble_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_bubble_text)
	r.add_child(_bubble)
	# chat panel (bottom)
	_chat_panel = PanelContainer.new()
	_chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_chat_panel.offset_top = -250
	_chat_panel.offset_left = 20
	_chat_panel.offset_right = -20
	_chat_panel.offset_bottom = -16
	_chat_panel.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_chat_panel.add_child(vb)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 18)
	vb.add_child(_log)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	for q in ["Hello!", "What do you sell?", "Any quests?", "Tell me about potions"]:
		var cb := Button.new()
		cb.text = q
		cb.focus_mode = Control.FOCUS_NONE
		cb.pressed.connect(_send.bind(q))
		chips.add_child(cb)
	vb.add_child(chips)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	_input = LineEdit.new()
	_input.placeholder_text = "Say something to Mehra..."
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size = Vector2(0, 54)
	_input.virtual_keyboard_enabled = true
	_input.text_submitted.connect(_send)
	hb.add_child(_input)
	var send := Button.new()
	send.text = "SEND"
	send.custom_minimum_size = Vector2(110, 54)
	send.pressed.connect(func(): _send(_input.text))
	hb.add_child(send)
	var close := Button.new()
	close.text = "X"
	close.custom_minimum_size = Vector2(60, 54)
	close.pressed.connect(_close_chat)
	hb.add_child(close)
	vb.add_child(hb)
	r.add_child(_chat_panel)
	# first-run setup
	_setup = PanelContainer.new()
	_setup.set_anchors_preset(Control.PRESET_CENTER)
	_setup.custom_minimum_size = Vector2(560, 0)
	_setup.position = Vector2(-280, -150)
	_setup.visible = false
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 12)
	_setup.add_child(sv)
	var st := Chomu.label("Give Mehra a brain", 30, Chomu.ORANGE, false)
	sv.add_child(st)
	_setup_label = Chomu.label("This NPC runs a small AI model fully offline on your device.\nOne-time download: 398 MB (Qwen2.5-0.5B, Apache-2.0).", 18, Chomu.TEXT, false)
	_setup_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	sv.add_child(_setup_label)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 18)
	_progress.show_percentage = false
	sv.add_child(_progress)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var dl := Button.new()
	dl.text = "Download (398 MB)"
	dl.custom_minimum_size = Vector2(0, 58)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dl.pressed.connect(_download_model)
	row.add_child(dl)
	var skip := Button.new()
	skip.text = "Use scripted replies"
	skip.custom_minimum_size = Vector2(0, 58)
	skip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skip.pressed.connect(func(): _use_scripted("chosen in setup"))
	row.add_child(skip)
	sv.add_child(row)
	r.add_child(_setup)

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_wait() -> int:
	return 20

func shot_pose(i: int) -> void:
	if i == 0:
		_setup.visible = true
		_progress.value = 37.0
		player.global_position = Vector3(0.6, 0.1, 1.2)
		player.cam_yaw = deg_to_rad(10)
	else:
		_setup.visible = false
		if brain == null:
			_use_scripted("screenshot")
		player.global_position = Vector3(0.4, 0.1, -1.6)
		player.cam_yaw = deg_to_rad(15)
		player.cam_pitch = -0.15
		player.spring.spring_length = 3.2
		_open_chat()
		_send("Hello! Any quests for me?")
		await get_tree().create_timer(3.0).timeout

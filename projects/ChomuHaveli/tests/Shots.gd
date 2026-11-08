extends Node
## Screenshot driver (run under xvfb with --rendering-driver opengl3).
##   -- --shots=game   gameplay shots + menu backdrop
##   -- --shots=ui     every UI screen
const OUT := "/workspace/work/godot/haveli_shots/"
var mode := "game"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			mode = a.substr(8)
	DirAccess.make_dir_recursive_absolute(OUT)
	Game.quality = 2
	Game.test_mode = true
	Game.force_touch = true
	if mode == "game":
		_game()
	else:
		_ui()

func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("[shot] ", name)

func _level() -> Node3D:
	Game.restore = {}
	var lv: Node3D = load("res://scenes/Haveli.tscn").instantiate()
	add_child(lv)
	lv._dormant_t = 1e9
	await _wait(5)
	return lv

func _pose(lv: Node3D, pos: Vector3, yaw_deg: float, pitch_deg := 0.0, torch := true) -> void:
	var p = lv.player
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.yaw = deg_to_rad(yaw_deg)
	p.pitch = deg_to_rad(pitch_deg)
	p.torch_on = torch
	p.battery = 100.0
	p.flicker_time = 0.0

func _ghost_at(lv: Node3D, pos: Vector3, face: Vector3) -> void:
	var g = lv.ghost
	g.visible = true
	g.process_mode = Node.PROCESS_MODE_DISABLED
	g.global_position = pos
	g.look_at(Vector3(face.x, pos.y, face.z), Vector3.UP)

func _game() -> void:
	var lv := await _level()
	lv.hud.visible = false
	# 1 courtyard from the deorhi corridor, ghost under the far arches
	_pose(lv, Vector3(1.25, 0.0, 7.6), 4.0, 5.0)
	_ghost_at(lv, Vector3(1.9, 0, -2.8), Vector3(1.25, 0, 7.6))
	await _wait(40)
	await _shot("game_1_courtyard")
	var img := get_viewport().get_texture().get_image()
	img.save_jpg("/workspace/work/godot/ChomuHaveli/assets/ui/menu_bg.jpg", 0.85)
	# 2 east corridor with torch
	_pose(lv, Vector3(6.6, 0.0, 6.6), 0.0, -2.0)
	_ghost_at(lv, Vector3(0, -50, 0), Vector3.ZERO)
	await _wait(30)
	await _shot("game_2_corridor_torch")
	# 3 zenana: ghost in torchlight next to the bed
	_pose(lv, Vector3(9.2, 0.0, -1.0), -125.0, 2.0)
	_ghost_at(lv, Vector3(11.8, 0, 1.4), Vector3(9.2, 0, -1.0))
	await _wait(30)
	await _shot("game_3_zenana_ghost")
	# 4 upper gallery looking over the courtyard
	_pose(lv, Vector3(-6.6, F2(), 1.2), -90.0, -10.0)
	_ghost_at(lv, Vector3(0, -50, 0), Vector3.ZERO)
	await _wait(30)
	await _shot("game_4_upper_gallery")
	# 5 puja room diyas
	_pose(lv, Vector3(-8.4, 0.0, -11.0), 90.0, -4.0, false)
	await _wait(30)
	await _shot("game_5_puja_diyas")
	get_tree().quit()

func F2() -> float:
	return 3.6

func _ui() -> void:
	# main menu
	var mm: Control = load("res://scenes/MainMenu.tscn").instantiate()
	add_child(mm)
	await _wait(150)
	await _shot("ui_1_main_menu")
	mm._settings()
	await _wait(20)
	await _shot("ui_2_settings")
	mm._modal.queue_free()
	mm.menu.visible = true
	mm._credits()
	await _wait(20)
	await _shot("ui_3_credits")
	mm.queue_free()
	await _wait(2)
	# loading screen
	var ld: Control = load("res://scenes/Loading.tscn").instantiate()
	ld.set_process(false)
	add_child(ld)
	ld.bar.value = 62
	await _wait(10)
	await _shot("ui_4_loading")
	ld.queue_free()
	# in-game HUD with touch controls
	var lv := await _level()
	_pose(lv, Vector3(6.5, 0.0, -6.7), 0.0, -3.0)
	lv.player.stamina = 64.0
	lv.player.battery = 78.0
	await _wait(40)
	lv.hud.subtitle("Upar... koi chal raha hai.", 10.0)
	await _wait(5)
	await _shot("ui_5_hud_touch")
	lv.hud.chapter_card(Story.CHAPTERS[2].title, Story.CHAPTERS[2].sub)
	await get_tree().create_timer(1.2).timeout
	await _shot("ui_5b_chapter_card")
	await get_tree().create_timer(3.5).timeout
	lv.hud.show_keypad(func(_c): pass)
	lv.hud._keypad_press("2")
	lv.hud._keypad_press("7")
	await _wait(10)
	await _shot("ui_5c_tijori_keypad")
	lv.hud._keypad_press("CLOSE")
	lv.player.sanity = 8.0
	lv.hud.set_insanity(0.92)
	lv.hud.voice("Tumhari aankhon mein uska khoon hai...")
	await _wait(20)
	await _shot("ui_5d_low_sanity")
	lv.player.sanity = 100.0
	# note
	lv.hud.show_note(Story.NOTES["n_diary"][0], Story.NOTES["n_diary"][1])
	await _wait(10)
	await _shot("ui_6_note")
	lv.hud.close_note()
	# hiding
	var spots := get_tree().get_nodes_in_group("hide_spots")
	lv.player.enter_hide(spots[0])
	await _wait(20)
	await _shot("ui_7_hiding")
	lv.player.exit_hide()
	# pause + settings
	lv.hud.toggle_pause()
	await _wait(10)
	await _shot("ui_8_pause")
	lv.hud._resume()
	# jump scare + game over
	_pose(lv, Vector3(1.25, 0.0, 6.6), 0.0, 0.0)
	lv.ghost.activate(Vector3(1.25, 0, 5.4))
	await _wait(2)
	lv._on_caught()
	await _wait(14)
	await _shot("ui_9_jumpscare")
	await get_tree().create_timer(3.2).timeout
	await _shot("ui_10_ending_dead")
	lv.queue_free()
	await _wait(3)
	for k in ["good", "bad"]:
		var lv2 := await _level()
		_pose(lv2, Vector3(0, 0.0, 2.0) if k == "good" else Vector3(0, 0.0, 15.5), 180.0, 0.0)
		Game.chapter = 5
		Game.run_time = 1312.0
		Game.notes_read = ["a", "b", "c", "d", "e"]
		lv2.hud.show_ending(k)
		await get_tree().create_timer(4.5).timeout
		await _shot("ui_11_ending_" + k)
		lv2.queue_free()
		await _wait(3)
	get_tree().quit()

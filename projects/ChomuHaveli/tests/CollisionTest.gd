extends Node
## Headless test: drives the player into walls / furniture / doors / corners, random-walk fuzzes,
## climbs the stairs, checks the ghost navmesh + AI, and asserts the player never ends up inside
## or on the other side of solid geometry. Run with:
##   godot --headless --path . res://tests/CollisionTest.tscn --fixed-fps 60

const OUT := "/workspace/work/godot/haveli_collision_test.txt"

var level: Node3D
var player: CharacterBody3D
var cases: Array = []
var ci := -1
var frame := 0
var prev := Vector3.ZERO
var log_lines: PackedStringArray = []
var fails := 0
var checks := 0
var crossings := 0
var overlaps := 0
var rng := RandomNumberGenerator.new()
var phase := "boot"
var wait := 0
var case_fail := false
var t_start := 0

func _ready() -> void:
	Game.test_mode = true
	rng.seed = 1234
	t_start = Time.get_ticks_msec()
	level = load("res://scenes/Haveli.tscn").instantiate()
	add_child(level)
	player = level.player
	level._dormant_t = 1e9
	# wall probes: [name, start, wish dir (x,z), frames, sprint]
	cases = [
		["north outer wall (puja)", Vector3(-10, 0.05, -12.5), Vector2(0, -1), 150, true],
		["south outer wall (store)", Vector3(-10, 0.05, 12.5), Vector2(0, 1), 150, true],
		["east outer wall (zenana)", Vector3(12.5, 0.05, 2.0), Vector2(1, 0), 150, true],
		["west outer wall (stair room)", Vector3(-9.5, 0.05, -4.0), Vector2(-1, 0), 200, true],
		["inner wall corridor->kitchen side", Vector3(3.0, 0.05, -6.5), Vector2(0, -1), 150, true],
		["inner wall corridor->zenana", Vector3(6.5, 0.05, 3.0), Vector2(1, 0), 150, true],
		["closed kitchen door", Vector3(6.5, 0.05, -6.5), Vector2(0, -1), 150, true],
		["closed zenana door", Vector3(6.5, 0.05, -3.0), Vector2(1, 0), 150, true],
		["closed main gate", Vector3(0.0, 0.05, 12.0), Vector2(0, 1), 150, true],
		["pillar in arcade", Vector3(2.5, 0.05, 3.0), Vector2(0, 1), 120, true],
		["tulsi platform", Vector3(0.0, 0.05, 3.0), Vector2(0, -1), 120, true],
		["almirah in hall", Vector3(2.8, 0.05, -12.6), Vector2(1, 0), 120, true],
		["kitchen table", Vector3(9.5, 0.05, -9.3), Vector2(0, -1), 120, true],
		["day bed in zenana", Vector3(11.0, 0.05, 5.0), Vector2(1, 0), 120, true],
		["corner diagonal NE kitchen", Vector3(11.5, 0.05, -11.0), Vector2(0.7, -0.7), 200, true],
		["corner diagonal SW store", Vector3(-11.0, 0.05, 11.0), Vector2(-0.7, 0.7), 200, true],
		["stair side (under stairs)", Vector3(-11.0, 0.05, 1.0), Vector2(-1, 0), 150, true],
		["upper gallery railing", Vector3(-6.5, 3.65, 0.0), Vector2(1, 0), 150, true],
		["upper outer wall thakur", Vector3(8.0, 3.65, -11.0), Vector2(0, -1), 150, true],
		["upper stairwell railing", Vector3(-10.5, 3.65, 2.0), Vector2(-1, 0), 150, true],
	]
	_log("Chomu Haveli collision test  (physics ticks %d, player radius %.2f, safe_margin %.3f)" % [Engine.physics_ticks_per_second, player.RADIUS, player.safe_margin])
	_log("level: %d boxes, %d collision shapes, build %d ms" % [level.kit.box_count, level.kit.shape_count, level.build_ms])

func _log(s: String) -> void:
	print(s)
	log_lines.append(s)

func _overlapping() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = player.RADIUS - 0.03
	cap.height = player.capsule.height - 0.06
	q.shape = cap
	q.transform = Transform3D(Basis(), player.global_position + Vector3(0, player.capsule.height * 0.5, 0))
	q.collision_mask = Game.L_WORLD | Game.L_DOORS | Game.L_EXTERIOR
	q.exclude = [player.get_rid()]
	return not player.get_world_3d().direct_space_state.intersect_shape(q, 4).is_empty()

func _crossed(a: Vector3, b: Vector3) -> bool:
	if a.distance_to(b) < 0.0005:
		return false
	var ss := player.get_world_3d().direct_space_state
	for h in [0.5, 1.0, 1.5]:
		var q := PhysicsRayQueryParameters3D.create(a + Vector3(0, h, 0), b + Vector3(0, h, 0), Game.L_WORLD | Game.L_DOORS)
		q.exclude = [player.get_rid()]
		q.hit_from_inside = false
		if not ss.intersect_ray(q).is_empty():
			return true
	return false

func _check_step() -> void:
	checks += 1
	var p := player.global_position
	if _crossed(prev, p):
		crossings += 1
		case_fail = true
	if _overlapping():
		overlaps += 1
		case_fail = true
	if p.y < -0.5:
		case_fail = true
	prev = p

func _start_case() -> void:
	var c: Array = cases[ci]
	player.global_position = c[1]
	player.velocity = Vector3.ZERO
	player.debug_wish = c[2]
	player.debug_sprint = c[4]
	prev = c[1]
	frame = 0
	case_fail = false

func _physics_process(_d: float) -> void:
	match phase:
		"boot":
			wait += 1
			if wait > 5:
				phase = "cases"
				ci = 0
				_start_case()
		"cases":
			frame += 1
			_check_step()
			var c: Array = cases[ci]
			if frame >= c[3]:
				var p := player.global_position
				var ok := not case_fail and not _overlapping()
				if not ok:
					fails += 1
				_log("%s  %-36s end=(%.2f, %.2f, %.2f)" % ["PASS" if ok else "FAIL", c[0], p.x, p.y, p.z])
				ci += 1
				if ci >= cases.size():
					phase = "stairs"
					player.global_position = Vector3(-12.9, 0.05, 7.2)
					player.velocity = Vector3.ZERO
					player.debug_wish = Vector2(0, -1)
					player.debug_sprint = false
					prev = player.global_position
					frame = 0
					case_fail = false
				else:
					_start_case()
		"stairs":
			frame += 1
			_check_step()
			if frame >= 300:
				var p := player.global_position
				var ok := p.y > 3.4 and not case_fail
				if not ok:
					fails += 1
				_log("%s  %-36s end=(%.2f, %.2f, %.2f)  (expect y~3.6 on landing)" % ["PASS" if ok else "FAIL", "walk up the stairs", p.x, p.y, p.z])
				phase = "fuzz"
				frame = 0
				ci = 0
				_fuzz_start()
		"fuzz":
			frame += 1
			if frame % 40 == 0:
				var a := rng.randf() * TAU
				player.debug_wish = Vector2(cos(a), sin(a))
				player.debug_sprint = rng.randf() < 0.6
			_check_step()
			if frame >= 1800:
				var p := player.global_position
				var ok := not case_fail
				if not ok:
					fails += 1
				_log("%s  random walk #%d (30 s, sprint+walk)       end=(%.2f, %.2f, %.2f)" % ["PASS" if ok else "FAIL", ci + 1, p.x, p.y, p.z])
				ci += 1
				if ci >= 6:
					phase = "nav"
				else:
					frame = 0
					_fuzz_start()
		"nav":
			_test_nav()
			phase = "door"
			frame = 0
		"door":
			_door_test()
		"ghost":
			_ghost_test()
		"story_wait", "done":
			pass

func _fuzz_start() -> void:
	var starts := [Vector3(0, 0.05, 12.4), Vector3(0, 0.05, -6.5), Vector3(11, 0.05, 0), Vector3(-10, 0.05, -11), Vector3(-6.5, 3.65, -6.5), Vector3(6, 3.65, -11)]
	player.global_position = starts[ci]
	player.velocity = Vector3.ZERO
	prev = player.global_position
	case_fail = false

func _test_nav() -> void:
	var map: RID = level.nav.get_navigation_map()
	var pairs := [[Vector3(0, 0, 10.5), Vector3(11.5, 0, -9.5)], [Vector3(-6.5, 0, 6.5), Vector3(-6, 3.6, -11)], [Vector3(11, 0, 1), Vector3(8, 3.6, -11.5)]]
	for pr in pairs:
		var path := NavigationServer3D.map_get_path(map, pr[0], pr[1], true)
		var ok := path.size() > 1 and path[path.size() - 1].distance_to(pr[1]) < 1.0
		if not ok:
			fails += 1
		_log("%s  navmesh path %s -> %s  (%d points)" % ["PASS" if ok else "FAIL", str(pr[0]), str(pr[1]), path.size()])

var _door_step := 0
func _door_test() -> void:
	# open the kitchen door through the interact ray and walk through it
	frame += 1
	var door = level.doors["kitchen"]
	match _door_step:
		0:
			player.debug_wish = Vector2.ZERO
			player.debug_sprint = false
			player.global_position = Vector3(6.5, 0.05, -6.6)
			player.velocity = Vector3.ZERO
			player.yaw = 0.0
			player.pitch = 0.0
			player.head.rotation = Vector3.ZERO
			_door_step = 1
			frame = 0
		1:
			if frame == 3:
				player._update_interact()
				var tgt = player.interact_target
				var ok: bool = tgt == door
				if not ok:
					fails += 1
				_log("%s  interact ray finds kitchen door (prompt: '%s')" % ["PASS" if ok else "FAIL", tgt.get_prompt() if tgt else "none"])
				player.do_interact()
			if frame > 70:
				var ok2: bool = door.is_open
				if not ok2:
					fails += 1
				_log("%s  door opened by interact" % ("PASS" if ok2 else "FAIL"))
				player.debug_wish = Vector2(0, -1)
				prev = player.global_position
				case_fail = false
				_door_step = 2
				frame = 0
		2:
			_check_step()
			if frame > 120:
				var p := player.global_position
				var ok3 := p.z < -8.6 and not case_fail
				if not ok3:
					fails += 1
				_log("%s  walk through opened door      end=(%.2f, %.2f, %.2f)" % ["PASS" if ok3 else "FAIL", p.x, p.y, p.z])
				player.debug_wish = Vector2.ZERO
				phase = "story_wait"
				_story_test()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	_log("%s  %s" % ["PASS" if cond else "FAIL", what])

func _use(id: String) -> void:
	var p = level.pickups.get(id)
	if p and is_instance_valid(p):
		p.interact(player)
		if level.hud.note_panel.visible:
			level.hud.close_note()

func _story_test() -> void:
	_ok(Game.chapter == 1 and level.doors["stair"].locked, "story: starts in chapter 1, stair door locked")
	level.doors["stair"].interact(player)
	_ok(level.doors["stair"].locked, "story: stair door stays locked without the key")
	_use("n_munshi")
	_use("stair_key")
	await _frames(10)
	_ok(Game.chapter == 2 and Game.has_item("stair_key"), "story: stair key -> chapter 2")
	level.doors["stair"].interact(player)
	_ok(not level.doors["stair"].locked, "story: stair door unlocks with the key")
	# tijori puzzle
	level._tijori_submit("1234")
	_ok(not level.tijori_open and level.tijori_wrong == 1, "puzzle: wrong code rejected (noise + sanity hit)")
	level._tijori_submit(Story.CODE)
	await _frames(5)
	_ok(level.tijori_open and level.pickups.has("thakur_key"), "puzzle: code %s opens the tijori, Thakur key appears" % Story.CODE)
	_use("thakur_key")
	_ok(Game.chapter == 3, "story: Thakur key -> chapter 3")
	level.doors["thakur"].interact(player)
	await _frames(5)
	_ok(not level.doors["thakur"].locked and Game.chapter == 4, "story: Thakur door opens -> chapter 4")
	# checkpoint
	var before: int = Game.saves_left
	level.ghost.set_dormant(true)
	level._shrine_use(player, "shrine_puja")
	_ok(Game.saves_left == before - 1 and not Game.checkpoint.is_empty() and Game.checkpoint.chapter == 4, "save: shrine writes checkpoint (saves left %d)" % Game.saves_left)
	_use("n_diary")
	await _frames(5)
	_ok(Game.chapter == 5, "story: Thakur's diary (twist) -> chapter 5")
	_ok(level._tulsi_prompt().find("0/3") >= 0, "ritual: tulsi needs 3 items")
	for i in ["sindoor", "mangalsutra", "kangan", "gate_key"]:
		_use(i)
	_ok(level._ritual_count() == 3 and Game.has_item("gate_key"), "ritual: 3 items + gate key collected")
	var bad := 0
	for hs in get_tree().get_nodes_in_group("hide_spots"):
		var ep: Vector3 = hs.exit_position()
		player.global_position = ep
		await _frames(1)
		if _overlapping():
			bad += 1
			_log("   almirah at %s exits into geometry at %s" % [str(hs.global_position), str(ep)])
	_ok(bad == 0, "hide spots: every almirah exit point is free (%d spots)" % get_tree().get_nodes_in_group("hide_spots").size())
	# hide-spot search
	level.ghost.set_dormant(true)
	level._ended = false
	var spot = get_tree().get_nodes_in_group("hide_spots")[0]
	player.global_position = spot.exit_position()
	player.enter_hide(spot)
	var outdir: Vector3 = (spot.exit_position() - spot.global_position).normalized()
	level.ghost.activate(spot.exit_position() + outdir * 2.0)
	level.ghost.aggression = 2.0
	level.ghost.last_seen = spot.global_position
	level.ghost._set_state(level.ghost.S.SEARCH)
	var saw_check := false
	for i in 600:
		player.sanity = 100.0
		await get_tree().physics_frame
		if level.ghost.state == level.ghost.S.CHECK_HIDE:
			saw_check = true
		if level._ended or (saw_check and level.ghost.state != level.ghost.S.CHECK_HIDE):
			break
	_ok(saw_check, "ghost: searched the almirah the player hid in (%s)" % ("found + caught" if level._ended else "not found this time"))
	if player.hidden:
		player.exit_hide()
	# reset for the chase test (let the jump-scare coroutine finish first)
	await _frames(200)
	for c in level.ghost.get_children():
		if c is OmniLight3D:
			c.queue_free()
	player.shape.disabled = false
	player.hidden = false
	level._ended = false
	player.caught = false
	player.control_enabled = true
	level.ghost.set_dormant(true)
	Game.over = false
	phase = "ghost"
	frame = 0

var _g_step := 0
func _ghost_test() -> void:
	frame += 1
	var g = level.ghost
	match _g_step:
		0:
			player.global_position = Vector3(1.25, 0.05, 6.6)
			player.velocity = Vector3.ZERO
			player.torch_on = true
			g.activate(Vector3(1.25, 0, -6.5))
			g.look_at(Vector3(1.25, 0, 6.6), Vector3.UP)
			_g_step = 1
			frame = 0
		1:
			if g.state == g.S.SPOT and not has_meta("spot_logged"):
				set_meta("spot_logged", true)
				_log("PASS  ghost SPOTTED the player (shriek pose) after %d frames" % frame)
			if g.state == g.S.CHASE and not has_meta("chase_logged"):
				set_meta("chase_logged", true)
				_log("PASS  ghost saw the player and started CHASE after %d frames" % frame)
			if level._ended:
				_log("PASS  ghost caught the player -> jump scare + game over after %d frames" % frame)
				_finish()
			elif frame > 900:
				fails += 1
				_log("FAIL  ghost did not catch the player in 15 s (state %d, dist %.2f)" % [g.state, g.global_position.distance_to(player.global_position)])
				_finish()

func _finish() -> void:
	phase = "done"
	_log("----")
	_log("per-frame checks: %d   wall crossings: %d   overlaps: %d   fall resets: %d" % [checks, crossings, overlaps, player.fall_resets])
	_log("RESULT: %s  (%d failures)  in %d ms" % ["ALL PASS" if fails == 0 else "FAILURES", fails, Time.get_ticks_msec() - t_start])
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(log_lines) + "\n")
		f.close()
	get_tree().quit(0 if fails == 0 else 1)

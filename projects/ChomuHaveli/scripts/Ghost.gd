extends CharacterBody3D
## The entity. PATROL -> INVESTIGATE (heard something) -> CHASE (saw you) -> SEARCH -> PATROL.
## Uses NavigationAgent3D on a navmesh baked at runtime from the level's static colliders.

enum S { DORMANT, PATROL, INVESTIGATE, CHASE, SEARCH, LINGER, SCARE, SPOT, CHECK_HIDE }

const PATROL_SPEED := 1.35
const INVESTIGATE_SPEED := 2.0
const CHASE_SPEED := 3.55
const CATCH_DIST := 1.1

var state := S.DORMANT
var agent: NavigationAgent3D
var visual: Node3D
var arm_l: Node3D
var arm_r: Node3D
var head: Node3D
var breath: AudioStreamPlayer3D
var waypoints: Array[Vector3] = []
var _wp := 0
var target := Vector3.ZERO
var last_seen := Vector3.ZERO
var _lost_t := 0.0
var _state_t := 0.0
var _sight_t := 0.0
var _seen_recent := 0.0
var _twitch_t := 2.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _anim_t := 0.0
var _repath_t := 0.0
var aggression := 0.0          # rises with keys collected
var level: Node3D
var _checked: Array = []
var _check_spot: Node3D
var _heard_t := 0.0
var _drag_t := 0.0

signal state_changed(s: int)
signal caught_player

func _ready() -> void:
	collision_layer = Game.L_GHOST
	collision_mask = Game.L_WORLD
	safe_margin = 0.02
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	visual = GhostVisual.build()
	add_child(visual)
	arm_l = visual.get_node("ArmL")
	arm_r = visual.get_node("ArmR")
	head = visual.get_node("Head")
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.8
	agent.radius = 0.35
	agent.height = 1.8
	agent.path_max_distance = 3.0
	add_child(agent)
	breath = AudioStreamPlayer3D.new()
	breath.stream = Game.loop_stream("res://assets/audio/ghost_breath.ogg")
	breath.bus = "World"
	breath.unit_size = 2.0
	breath.max_distance = 14.0
	breath.volume_db = -2.0
	breath.pitch_scale = 0.7
	add_child(breath)
	breath.position.y = 1.7
	set_dormant(true)

func set_dormant(d: bool) -> void:
	visible = not d
	process_mode = Node.PROCESS_MODE_DISABLED if d else Node.PROCESS_MODE_INHERIT
	if d:
		state = S.DORMANT
		breath.stop()

func activate(at: Vector3) -> void:
	global_position = at
	set_dormant(false)
	_set_state(S.PATROL)
	breath.play()

func _set_state(s: int) -> void:
	if s == state:
		return
	var prev := state
	state = s
	_state_t = 0.0
	if s == S.SPOT:
		Game.play_3d("res://assets/audio/ghost_shriek.ogg", global_position + Vector3(0, 1.8, 0), 5.0, randf_range(0.85, 1.0), 40.0)
		Game.vibrate(250)
		if Game.player:
			Game.player.shake = maxf(Game.player.shake, 0.5)
	if s == S.SEARCH:
		_checked.clear()
	match s:
		S.PATROL:
			_go(waypoints[_wp] if waypoints.size() > 0 else global_position)
		S.SEARCH:
			_go(last_seen)
	state_changed.emit(s)

func _go(p: Vector3) -> void:
	var map := agent.get_navigation_map()
	if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0:
		p = NavigationServer3D.map_get_closest_point(map, p)
	target = p
	agent.target_position = p

func _arrived() -> bool:
	return agent.is_navigation_finished() or Vector2(global_position.x - target.x, global_position.z - target.z).length() < 0.9

## Noise event (footsteps, doors). radius = how far the noise carries.
func hear(pos: Vector3, radius: float) -> void:
	if state in [S.DORMANT, S.CHASE, S.SCARE, S.SPOT]:
		return
	var r := radius * (1.0 + aggression * 0.35)
	if global_position.distance_to(pos) <= r:
		_heard_t = 8.0
		last_seen = pos
		_set_state(S.INVESTIGATE)
		_go(pos)

func teleport_near_player(min_d: float, max_d: float) -> bool:
	if Game.player == null:
		return false
	var best := Vector3.INF
	var pp: Vector3 = Game.player.global_position
	for w in waypoints:
		var d := w.distance_to(pp)
		if d >= min_d and d <= max_d and absf(w.y - pp.y) < 2.0 and not _point_sees_player(w):
			if best == Vector3.INF or randf() < 0.5:
				best = w
	if best == Vector3.INF:
		return false
	global_position = best
	_set_state(S.INVESTIGATE)
	_go(pp)
	return true

func _point_sees_player(p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.6, 0), Game.player.global_position + Vector3(0, 1.4, 0), Game.L_WORLD | Game.L_DOORS)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func can_see_player() -> bool:
	var p := Game.player
	if p == null or p.hidden or p.caught:
		return false
	var eye := global_position + Vector3(0, 1.75, 0)
	var tgt: Vector3 = p.global_position + Vector3(0, 1.0 if p.crouching else 1.4, 0)
	var to := tgt - eye
	var d := to.length()
	var rng := 13.0 + aggression * 3.0
	if p.torch_on and p.battery > 0.0:
		rng += 6.0
	if p.crouching:
		rng *= 0.7
	if d > rng:
		return false
	var fwd := -global_transform.basis.z
	var flat := Vector3(to.x, 0, to.z).normalized()
	if d > 2.5 and fwd.dot(flat) < cos(deg_to_rad(65)):
		return false
	var q := PhysicsRayQueryParameters3D.create(eye, tgt, Game.L_WORLD | Game.L_DOORS)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _physics_process(delta: float) -> void:
	if state == S.DORMANT or state == S.SCARE:
		return
	_state_t += delta
	_seen_recent = maxf(_seen_recent - delta, 0.0)
	_heard_t = maxf(_heard_t - delta, 0.0)
	var p := Game.player
	# ---- perception ----
	_sight_t -= delta
	if _sight_t <= 0.0 and p:
		_sight_t = 0.12
		if can_see_player():
			last_seen = p.global_position
			_seen_recent = 1.2
			_lost_t = 0.0
			if state != S.CHASE and state != S.SPOT:
				_set_state(S.SPOT)
	# ---- state logic ----
	var speed := PATROL_SPEED + aggression * 0.2
	match state:
		S.SPOT:
			speed = 0.0
			if p:
				var tp: Vector3 = p.global_position - global_position
				rotation.y = lerp_angle(rotation.y, atan2(-tp.x, -tp.z), minf(delta * 10.0, 1.0))
			head.rotation_degrees = Vector3(-35, 0, 25)
			if _state_t > maxf(0.75 - aggression * 0.15, 0.3):
				_set_state(S.CHASE)
		S.CHECK_HIDE:
			speed = INVESTIGATE_SPEED
			if _check_spot and is_instance_valid(_check_spot):
				var ep: Vector3 = _check_spot.exit_position()
				if _arrived():
					speed = 0.0
					var tp2: Vector3 = _check_spot.global_position - global_position
					rotation.y = lerp_angle(rotation.y, atan2(-tp2.x, -tp2.z), minf(delta * 6.0, 1.0))
					if _state_t > 0.0 and not has_meta("opened"):
						set_meta("opened", true)
						_state_t = 0.0
						Game.play_3d("res://assets/audio/creak_%d.ogg" % (randi() % 3 + 1), _check_spot.global_position + Vector3(0, 1, 0), 2.0, 0.7)
						Game.play_3d("res://assets/audio/door_open_1.ogg", _check_spot.global_position + Vector3(0, 1, 0), 0.0, 0.8)
					elif has_meta("opened") and _state_t > 1.3:
						remove_meta("opened")
						_checked.append(_check_spot)
						if p and p.hidden and p.hide_spot == _check_spot:
							var chance := 0.3 + aggression * 0.22 + (0.35 if _heard_t > 0.0 else 0.0)
							if randf() < chance:
								if Game.hud:
									Game.hud.voice("Mil gaye...")
								_catch()
								return
						_set_state(S.SEARCH)
			else:
				_set_state(S.SEARCH)
		S.PATROL:
			if agent.is_navigation_finished() or _state_t > 25.0:
				_wp = (_wp + 1 + (randi() % 2)) % maxi(waypoints.size(), 1)
				_state_t = 0.0
				if waypoints.size() > 0:
					_go(waypoints[_wp])
		S.INVESTIGATE:
			speed = INVESTIGATE_SPEED
			if _arrived() or _state_t > 14.0:
				if aggression >= 1.0:
					_set_state(S.SEARCH)
				else:
					_set_state(S.LINGER)
		S.LINGER:
			speed = 0.0
			if _state_t > 3.5:
				_set_state(S.PATROL)
		S.CHASE:
			speed = CHASE_SPEED + aggression * 0.25
			if p and p.hidden:
				if _seen_recent > 0.0 and p.hide_spot:
					# saw you get in: walk to the almirah and drag you out
					_go(p.hide_spot.exit_position())
					if global_position.distance_to(p.hide_spot.exit_position()) < 0.9:
						_catch()
						return
				else:
					_set_state(S.SEARCH)
			else:
				_repath_t -= delta
				if _repath_t <= 0.0:
					_repath_t = 0.2
					_go(last_seen if _seen_recent <= 0.0 else p.global_position)
				if _seen_recent <= 0.0:
					_lost_t += delta
					if _lost_t > 5.0 or agent.is_navigation_finished():
						_set_state(S.SEARCH)
				if p and _flat_dist(p.global_position) < CATCH_DIST and absf(p.global_position.y - global_position.y) < 1.4:
					_catch()
					return
		S.SEARCH:
			speed = INVESTIGATE_SPEED
			if _arrived():
				var hs := _next_hide_spot()
				if hs and aggression > 0.0:
					_check_spot = hs
					_set_state(S.CHECK_HIDE)
					_go(hs.exit_position())
				elif _state_t > 9.0 + aggression * 4.0:
					_set_state(S.PATROL)
				elif randf() < delta * 1.2:
					_go(last_seen + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)))
			if _state_t > 16.0 + aggression * 6.0:
				_set_state(S.PATROL)
	# ---- movement ----
	var vel := Vector3.ZERO
	if speed > 0.0 and not agent.is_navigation_finished():
		var nxt := agent.get_next_path_position()
		var dir := nxt - global_position
		dir.y = 0
		if dir.length() > 0.05:
			dir = dir.normalized()
			vel = dir * speed
			var want_yaw := atan2(-dir.x, -dir.z)
			rotation.y = lerp_angle(rotation.y, want_yaw, minf(delta * 6.0, 1.0))
	elif state == S.CHASE and p:
		var to: Vector3 = p.global_position - global_position
		to.y = 0
		if to.length() > 0.05:
			vel = to.normalized() * speed
	velocity.x = vel.x
	velocity.z = vel.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	move_and_slide()
	# stuck recovery
	if vel.length() > 0.5 and global_position.distance_to(_last_pos) < speed * delta * 0.2:
		_stuck_t += delta
		if _stuck_t > 2.0:
			_stuck_t = 0.0
			_wp = randi() % maxi(waypoints.size(), 1)
			if waypoints.size() > 0 and state != S.CHASE:
				_set_state(S.PATROL)
				_go(waypoints[_wp])
	else:
		_stuck_t = 0.0
	_last_pos = global_position
	if vel.length() > 0.5:
		_drag_t -= delta
		if _drag_t <= 0.0:
			_drag_t = 0.75 if state != S.CHASE else 0.4
			Game.play_3d("res://assets/audio/step_carpet_%d.ogg" % (randi() % 4), global_position + Vector3(0, 0.1, 0), -4.0 if state != S.CHASE else 0.0, randf_range(0.55, 0.7), 18.0)
	_animate(delta, vel.length())

func _next_hide_spot() -> Node3D:
	var best: Node3D = null
	var bd := 9.0 + aggression * 2.0
	for hs in get_tree().get_nodes_in_group("hide_spots"):
		if _checked.has(hs) or absf(hs.global_position.y - global_position.y) > 2.0:
			continue
		var d: float = hs.global_position.distance_to(last_seen)
		if d < bd:
			bd = d
			best = hs
	return best

func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()

func _animate(delta: float, spd: float) -> void:
	_anim_t += delta * (1.0 + spd)
	visual.position.y = 0.05 + sin(_anim_t * 1.3) * 0.03
	var chase := state == S.CHASE
	var arm_target := -75.0 if chase else -8.0
	arm_l.rotation_degrees.x = lerpf(arm_l.rotation_degrees.x, arm_target + sin(_anim_t * 4.0) * (8.0 if chase else 2.0), delta * 5.0)
	arm_r.rotation_degrees.x = lerpf(arm_r.rotation_degrees.x, arm_target + cos(_anim_t * 4.0) * (8.0 if chase else 2.0), delta * 5.0)
	visual.rotation_degrees.x = lerpf(visual.rotation_degrees.x, -10.0 if chase else 0.0, delta * 3.0)
	_twitch_t -= delta
	if _twitch_t <= 0.0:
		_twitch_t = randf_range(0.8, 3.5)
		head.rotation_degrees = Vector3(randf_range(-15, 20), randf_range(-30, 30), randf_range(-35, 35))

func _catch() -> void:
	_set_state(S.SCARE)
	caught_player.emit()

## Places the ghost right in front of the camera for the jump scare.
func do_jump_scare(cam: Camera3D) -> void:
	state = S.SCARE
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var pos := cam.global_position + fwd * 0.62
	global_position = Vector3(pos.x, cam.global_position.y - 1.88, pos.z)
	look_at(Vector3(cam.global_position.x, global_position.y, cam.global_position.z), Vector3.UP)
	head.rotation_degrees = Vector3(-5, 0, 18)
	arm_l.rotation_degrees.x = -95
	arm_r.rotation_degrees.x = -95
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.25, 0.2)
	red.light_energy = 2.5
	red.omni_range = 2.0
	add_child(red)
	red.position = Vector3(0, 1.6, -0.5)
	var tw := create_tween()
	tw.tween_property(self, "global_position", global_position - fwd * 0.2, 0.2)

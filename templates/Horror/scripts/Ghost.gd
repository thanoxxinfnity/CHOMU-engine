extends CharacterBody3D
## Patrolling ghost: walks a waypoint loop on a runtime-baked navmesh, notices the
## player by sight (cone + line of sight, torch makes you visible from further away)
## and by sound (running), chases, searches the last known position, and catches.

signal caught_player

enum State { PATROL, CHASE, SEARCH }

@export var patrol_speed := 1.3
@export var chase_speed := 3.5
var player: Node3D
var waypoints: Array[Vector3] = []
var state := State.PATROL
var visual: Node3D
var agent := NavigationAgent3D.new()
var _wp := 0
var _last_seen := Vector3.ZERO
var _search_t := 0.0
var _los := RayCast3D.new()
var _breath := AudioStreamPlayer3D.new()
var _shriek := AudioStreamPlayer3D.new()
var _t := 0.0
var _repath := 0.0
var active := true

func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.9
	col.shape = cap
	col.position.y = 0.95
	add_child(col)
	visual = GhostVisual.build()
	add_child(visual)
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.8
	agent.radius = 0.4
	add_child(agent)
	_los.position.y = 1.7
	_los.collision_mask = 1 | 2
	_los.add_exception(self)
	add_child(_los)
	var bs: AudioStreamOggVorbis = (load("res://assets/audio/ghost_breath.ogg") as AudioStreamOggVorbis).duplicate()
	bs.loop = true
	_breath.stream = bs
	_breath.unit_size = 3.0
	_breath.max_distance = 18.0
	_breath.position.y = 1.7
	add_child(_breath)
	_breath.play()
	_shriek.stream = load("res://assets/audio/ghost_shriek.ogg")
	_shriek.unit_size = 10.0
	_shriek.position.y = 1.8
	add_child(_shriek)

func _physics_process(delta: float) -> void:
	_t += delta
	if not active or player == null:
		return
	var sees := _can_see_player()
	match state:
		State.PATROL:
			if sees or _hears_player():
				_start_chase()
			elif waypoints.size() > 0:
				if agent.is_navigation_finished() or agent.target_position.distance_to(waypoints[_wp]) > 0.5:
					if agent.is_navigation_finished():
						_wp = (_wp + 1) % waypoints.size()
					agent.target_position = waypoints[_wp]
			_move(patrol_speed, delta)
		State.CHASE:
			if sees:
				_last_seen = player.global_position
			_repath -= delta
			if _repath <= 0.0:
				_repath = 0.25
				agent.target_position = _last_seen
			_move(chase_speed, delta)
			var d := global_position.distance_to(player.global_position)
			if d < 1.2 and (player.hidden_in == null):
				caught_player.emit()
				active = false
			elif not sees and agent.is_navigation_finished():
				state = State.SEARCH
				_search_t = 6.0
		State.SEARCH:
			_search_t -= delta
			rotation.y += delta * 1.4
			if sees:
				_start_chase()
			elif _search_t <= 0.0:
				state = State.PATROL
				agent.target_position = waypoints[_wp]
	# floaty idle motion
	visual.position.y = sin(_t * 1.3) * 0.04
	var head: Node3D = visual.get_node_or_null("Head")
	if head:
		head.rotation.z = sin(_t * 0.7) * 0.25 + (0.3 if state == State.CHASE else 0.0)

func _move(speed: float, delta: float) -> void:
	var next := agent.get_next_path_position()
	var to := next - global_position
	to.y = 0
	if to.length() > 0.05:
		var dir := to.normalized()
		velocity.x = lerpf(velocity.x, dir.x * speed, delta * 6.0)
		velocity.z = lerpf(velocity.z, dir.z * speed, delta * 6.0)
		var want := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, want, clampf(delta * 6.0, 0, 1))
	else:
		velocity.x = 0
		velocity.z = 0
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	move_and_slide()

func _start_chase() -> void:
	if state != State.CHASE:
		_shriek.pitch_scale = randf_range(0.85, 1.0)
		_shriek.play()
	state = State.CHASE
	_last_seen = player.global_position
	agent.target_position = _last_seen

func _can_see_player() -> bool:
	if player.hidden_in != null:
		return false
	var to: Vector3 = player.global_position - global_position
	var d := to.length()
	var view := 13.0 + (7.0 if player.torch_on else 0.0)
	if d > view:
		return false
	var fwd := -global_basis.z
	var ang := rad_to_deg(fwd.angle_to(Vector3(to.x, 0, to.z).normalized()))
	if ang > 65.0 and d > 2.5:
		return false
	_los.target_position = _los.to_local(player.global_position + Vector3(0, 1.4, 0))
	_los.force_raycast_update()
	return _los.is_colliding() and _los.get_collider() == player

func _hears_player() -> bool:
	return player.hidden_in == null and player.noise > 0.75 and global_position.distance_to(player.global_position) < 9.0

## Called when the player hides: if the ghost is chasing and close, it saw you go in.
func player_hid(spot: Node3D) -> void:
	if state == State.CHASE and global_position.distance_to(spot.global_position) < 4.0:
		agent.target_position = spot.exit_position()
		await get_tree().create_timer(1.2).timeout
		if active and player.hidden_in == spot:
			caught_player.emit()
			active = false
	else:
		state = State.SEARCH
		_search_t = 4.0

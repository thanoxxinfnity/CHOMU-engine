extends Node3D
## Hinged door. The node itself is the hinge (at one edge of the opening, at floor level).
## The leaf is an AnimatableBody3D so it pushes the player instead of passing through.

@export var width := 1.2
@export var height := 2.4
@export var thickness := 0.08
@export var locked := false
@export var locked_msg := "Darwaza band hai..."
@export var mat: Material
@export var open_angle := 100.0

var is_open := false
var unlock_check: Callable      # optional: returns true if the player may open
var on_opened: Callable         # optional callback
var leaf: AnimatableBody3D
var _tween: Tween
var _ghost_timer := 0.0
var _target_deg := 0.0
var _base_rot := 0.0

func _ready() -> void:
	_base_rot = rotation_degrees.y
	leaf = AnimatableBody3D.new()
	leaf.name = "Leaf"
	leaf.sync_to_physics = true
	leaf.collision_layer = Game.L_DOORS
	leaf.collision_mask = 0
	leaf.set_meta("surface", "wood")
	leaf.set_meta("interact", self)
	add_child(leaf)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(width - 0.04, height - 0.02, thickness + 0.04)
	cs.shape = bs
	cs.position = Vector3(width * 0.5, height * 0.5, 0)
	leaf.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width - 0.04, height - 0.02, thickness)
	mi.mesh = bm
	mi.material_override = mat
	mi.position = cs.position
	leaf.add_child(mi)
	# iron studs / handle (cheap decoration)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.035
	tm.outer_radius = 0.05
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.25, 0.2, 0.15)
	rm.metallic = 0.8
	rm.roughness = 0.5
	ring.material_override = rm
	ring.rotation_degrees = Vector3(90, 0, 0)
	ring.position = Vector3(width - 0.15, 1.05, thickness * 0.5 + 0.03)
	leaf.add_child(ring)
	var ring2 := ring.duplicate()
	ring2.position.z = -ring.position.z
	leaf.add_child(ring2)

func get_prompt() -> String:
	if locked:
		return "Darwaza (band)"
	return "Darwaza band karo" if is_open else "Darwaza kholo"

func interact(player: Node3D) -> void:
	if locked:
		if unlock_check.is_valid() and unlock_check.call():
			locked = false
			Game.play_3d("res://assets/audio/locked.ogg", global_position + Vector3(0, 1, 0), 0.0, 0.8)
		else:
			Game.play_3d("res://assets/audio/locked.ogg", global_position + Vector3(0, 1, 0), -2.0)
			if Game.hud:
				Game.hud.subtitle(locked_msg, 2.5)
			return
	if is_open:
		close()
	else:
		open_from(player.global_position)

func open_from(pos: Vector3, speed := 0.9, sound := true) -> void:
	if locked or is_open:
		return
	if Game.test_mode: print("[Door] ", name, " open_from ", pos)
	var local := to_local(pos)
	var dir := 1.0 if local.z > 0.0 else -1.0
	_swing(open_angle * dir, speed)
	is_open = true
	if sound:
		Game.play_3d("res://assets/audio/door_open_%d.ogg" % (randi() % 2 + 1), global_position + Vector3(width * 0.5, 1.2, 0), 0.0, randf_range(0.8, 1.0))
		if Game.ghost and Game.player and pos.distance_to(Game.player.global_position) < 0.5:
			Game.ghost.hear(global_position, 7.0)
	if on_opened.is_valid():
		on_opened.call()

func close(speed := 0.9) -> void:
	if not is_open:
		return
	_swing(0.0, speed)
	is_open = false
	Game.play_3d("res://assets/audio/door_close_%d.ogg" % (randi() % 2 + 1), global_position + Vector3(width * 0.5, 1.2, 0), -2.0)

func slam() -> void:
	if not is_open:
		# fling open first then slam (scare)
		leaf.rotation_degrees.y = open_angle
		is_open = true
	_swing(0.0, 0.18)
	is_open = false
	Game.play_3d("res://assets/audio/door_slam.ogg", global_position + Vector3(width * 0.5, 1.2, 0), 6.0, 1.0, 40.0)

func _swing(deg: float, t: float) -> void:
	_target_deg = deg
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(leaf, "rotation_degrees:y", deg, t)

func _physics_process(delta: float) -> void:
	# The ghost opens doors in its way (doors are not in the ghost's collision mask).
	_ghost_timer -= delta
	if _ghost_timer > 0.0:
		return
	_ghost_timer = 0.25
	if is_open or locked or Game.ghost == null or not Game.ghost.visible:
		return
	var mid := global_position + global_transform.basis.x * width * 0.5
	if Game.ghost.global_position.distance_to(mid) < 1.9:
		open_from(Game.ghost.global_position, 0.5)

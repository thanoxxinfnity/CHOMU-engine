extends Node
class_name ChomuPhysicsScares
## Seeded impulse commands; register props in the same order for replay.
## Events record executed commands. Physics simulation itself may vary by backend.

@export var seed: int = 1:
	set(value):
		seed = value
		_rng.seed = value
@export var window_delay_ticks: int = 1
@export var impulse_strength: float = 2.0
@export_range(0.0, 1.0) var tension: float = 1.0

var current_tick: int = 0
var events: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _props: Array[RigidBody3D] = []
var _kinds: Array[String] = []
var _pending: Array[Dictionary] = []
var _director: Node = null

func _init() -> void:
	_rng.seed = seed

## Stable indices are preserved even after a prop is freed. Kind is metadata
## reserved for future scare styles; all kinds currently use a central knock.
func register_prop(body: RigidBody3D, kind: String = "knock") -> void:
	if not is_instance_valid(body) or _props.has(body):
		return
	_props.append(body)
	_kinds.append(kind)

func connect_director(director: Node) -> void:
	var callback := Callable(self, "_on_scare_window_opened")
	if is_instance_valid(_director) and _director.is_connected("scare_window_opened", callback):
		_director.disconnect("scare_window_opened", callback)
	_director = director
	if is_instance_valid(_director) and _director.has_signal("scare_window_opened"):
		_director.connect("scare_window_opened", callback)

func _on_scare_window_opened(window_tension: float) -> void:
	tension = clampf(window_tension, 0.0, 1.0)
	schedule(window_delay_ticks)

## Zero/negative delays execute on the next tick. Snapshot tension and impulse
## here so later windows cannot change an already queued command.
func schedule(tick_delay: int) -> void:
	var available: Array[int] = []
	for index in _props.size():
		if is_instance_valid(_props[index]):
			available.append(index)
	if available.is_empty():
		return
	var prop_index: int = available[_rng.randi_range(0, available.size() - 1)]
	var angle: float = _rng.randf_range(0.0, TAU)
	var impulse := Vector3(cos(angle), 0.25, sin(angle)).normalized()
	impulse *= maxf(0.0, impulse_strength) * clampf(tension, 0.0, 1.0)
	_pending.append({"tick": current_tick + maxi(1, tick_delay), "prop_index": prop_index, "impulse": impulse})

func _physics_process(_delta: float) -> void:
	current_tick += 1
	var remaining: Array[Dictionary] = []
	for command in _pending:
		var due_tick: int = command["tick"]
		if due_tick == current_tick:
			var prop_index: int = command["prop_index"]
			if is_instance_valid(_props[prop_index]):
				var body: RigidBody3D = _props[prop_index]
				body.sleeping = false
				body.apply_central_impulse(command["impulse"])
				events.append(command.duplicate())
		else:
			remaining.append(command)
	_pending = remaining

## Disable automatic physics processing when driving a replay manually.
func step_tick() -> void:
	_physics_process(0.0)

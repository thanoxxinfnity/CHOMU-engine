extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/object_pooling_factory_manager.gd")

class Bullet:
	extends Node3D
	var damage: int = 0
	var activations: int = 0
	var deactivations: int = 0
	var ticks: int = 0

	func _process(_delta: float) -> void:
		ticks += 1

	func pool_activate(context: Dictionary) -> void:
		activations += 1
		damage = context.get("damage", 1)

	func pool_deactivate() -> void:
		deactivations += 1
		damage = 0
		position = Vector3.ZERO

	func pool_save_state() -> Dictionary:
		return {"damage": damage, "position": position, "activations": activations, "deactivations": deactivations, "ticks": ticks}

	func pool_load_state(state: Dictionary) -> void:
		damage = state["damage"]
		position = state["position"]
		activations = state["activations"]
		deactivations = state["deactivations"]
		ticks = state["ticks"]

var _created: int = 0
var _acquired: int = 0
var _released: int = 0
var _exhausted: int = 0
var _reentrant_blocked: bool = false
var _partial_calls: int = 0

func _make_bullet() -> Node:
	_created += 1
	var bullet := Bullet.new()
	bullet.process_mode = Node.PROCESS_MODE_ALWAYS
	return bullet

func _partial_factory() -> Node:
	_partial_calls += 1
	return Bullet.new() if _partial_calls == 1 else null

func run(t: Node) -> void:
	var manager := Impl.new()
	t.add_child(manager)
	manager.object_acquired.connect(func(_id: StringName, _object: Node) -> void: _acquired += 1)
	manager.object_released.connect(func(_id: StringName, _object: Node) -> void: _released += 1)
	manager.pool_exhausted.connect(func(_id: StringName) -> void:
		_exhausted += 1
		_reentrant_blocked = manager.acquire(&"bullets") == null and manager.release_all() == 0
	)
	var registered: bool = manager.register_pool(&"bullets", {"capacity": 3, "factory": Callable(self, "_make_bullet")})
	var idle_ok: bool = registered and _created == 3 and manager.get_child_count() == 3
	for child in manager.get_children():
		idle_ok = idle_ok and child.process_mode == Node.PROCESS_MODE_DISABLED and not child.visible and child.deactivations == 1
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	for child in manager.get_children():
		idle_ok = idle_ok and child.ticks == 0
	t.check("S-16 prewarms fixed capacity and suspends idle nodes", idle_ok and manager.get_pool_stats(&"bullets") == {"capacity": 3, "available": 3, "in_use": 0})

	var first: Node = manager.acquire(&"bullets", {"damage": 27})
	var second: Node = manager.acquire(&"bullets")
	var third: Node = manager.acquire(&"bullets")
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var exhausted: Node = manager.acquire(&"bullets")
	t.check("S-16 activates existing slots and rejects exhaustion", first == manager.get_child(0) and second == manager.get_child(1) and third == manager.get_child(2) and first.damage == 27 and first.visible and first.process_mode == Node.PROCESS_MODE_ALWAYS and first.ticks > 0 and exhausted == null and _created == 3 and _acquired == 3 and _exhausted == 1 and _reentrant_blocked)

	first.position = Vector3(2.0, 3.0, 4.0)
	var returned: bool = manager.release(first)
	var double_return: bool = manager.release(first)
	var foreign := Node.new()
	var foreign_return: bool = manager.release(foreign)
	foreign.free()
	var reset_ok: bool = first.damage == 0 and first.position == Vector3.ZERO and not first.visible and first.process_mode == Node.PROCESS_MODE_DISABLED
	var recycled: Node = manager.acquire(&"bullets", {"damage": 9})
	t.check("S-16 release resets and deterministically reuses identity", returned and not double_return and not foreign_return and reset_ok and recycled == first and recycled.damage == 9 and _created == 3 and _released == 1)

	manager.release(third)
	manager.release(second)
	first.position = Vector3(8.0, -1.0, 2.0)
	var snapshot: Dictionary = manager.save_state()
	var clone := Impl.new()
	t.add_child(clone)
	clone.register_pool(&"bullets", {"capacity": 3, "factory": Callable(self, "_make_bullet")})
	var loaded: bool = clone.load_state(snapshot)
	var restored_first: Node = clone.get_child(0)
	var payload_ok: bool = restored_first.damage == 9 and restored_first.position == first.position and restored_first.visible and not clone.get_child(1).visible
	var same_state: bool = clone.save_state() == snapshot
	var expected_next: Node = manager.acquire(&"bullets")
	var actual_next: Node = clone.acquire(&"bullets")
	t.check("S-16 snapshot restores payload occupancy and free-stack order", loaded and payload_ok and same_state and expected_next == second and actual_next == clone.get_child(1) and clone.get_pool_stats(&"bullets")["in_use"] == 2)

	var before: Dictionary = clone.save_state()
	var bad: Dictionary = before.duplicate(true)
	bad["pools"]["bullets"]["free_indices"] = [2, 2]
	var bad_duplicate: bool = not clone.load_state(bad)
	bad = before.duplicate(true)
	bad["pools"]["bullets"]["slots"][2]["active"] = true
	var bad_membership: bool = not clone.load_state(bad)
	bad = before.duplicate(true)
	bad["pools"]["bullets"]["capacity"] = 7
	var bad_capacity: bool = not clone.load_state(bad)
	bad = before.duplicate(true)
	bad["pools"]["bullets"]["free_indices"] = [-1]
	var bad_index: bool = not clone.load_state(bad)
	t.check("S-16 malformed snapshots fail atomically", bad_duplicate and bad_membership and bad_capacity and bad_index and not clone.load_state({}) and clone.save_state() == before)

	var child_count: int = manager.get_child_count()
	var invalid_ok: bool = not manager.register_pool(&"bullets", {"capacity": 1, "factory": Callable(self, "_make_bullet")})
	invalid_ok = invalid_ok and not manager.register_pool(&"bad", {"capacity": 0, "factory": Callable(self, "_make_bullet")})
	invalid_ok = invalid_ok and not manager.register_pool(&"partial", {"capacity": 2, "factory": Callable(self, "_partial_factory")})
	invalid_ok = invalid_ok and not manager.register_pool(&"missing", {"capacity": 1})
	t.check("S-16 validates definitions and rolls back partial prewarm", invalid_ok and manager.get_child_count() == child_count and manager.get_pool_stats(&"partial").is_empty() and manager.acquire(&"unknown") == null and manager.release_all(&"unknown") == 0)

	var stress_ok: bool = true
	var created_before: int = _created
	for iteration in 256:
		var slot: Node = manager.acquire(&"bullets", {"damage": iteration})
		stress_ok = stress_ok and slot == third and slot.damage == iteration
		stress_ok = manager.release(slot) and stress_ok
	t.check("S-16 repeated hot-path recycling has stable identity and capacity", stress_ok and _created == created_before and manager.get_child_count() == 3 and manager.get_pool_stats(&"bullets")["in_use"] == 2)

	var isolated: Dictionary = manager.save_state()
	isolated["pools"]["bullets"]["slots"][0]["state"]["damage"] = -999
	isolated["pools"]["bullets"]["free_indices"].clear()
	t.check("S-16 snapshots cannot mutate live payloads or allocator state", first.damage == 9 and manager.get_pool_stats(&"bullets")["available"] == 1 and manager.save_state()["pools"]["bullets"]["free_indices"] == [2])

	var prototype := Node2D.new()
	var scene := PackedScene.new()
	var packed: int = scene.pack(prototype)
	prototype.free()
	var scene_ok: bool = manager.register_pool(&"fx", {"capacity": 2, "scene": scene})
	var fx: Node = manager.acquire(&"fx")
	var released_count: int = manager.release_all(&"bullets")
	t.check("S-16 PackedScene pools stay independent during bulk release", packed == OK and scene_ok and fx is Node2D and fx.visible and released_count == 2 and manager.get_pool_stats(&"bullets")["available"] == 3 and manager.get_pool_stats(&"fx")["in_use"] == 1)

	var safe_remove: bool = not manager.unregister_pool(&"fx")
	var forced_remove: bool = manager.unregister_pool(&"fx", true)
	var all_released: int = clone.release_all()
	var clone_removed: bool = clone.unregister_pool(&"bullets")
	t.check("S-16 teardown enforces ownership and frees all slots", safe_remove and forced_remove and not is_instance_valid(fx) and manager.get_pool_stats(&"fx").is_empty() and all_released == 2 and clone_removed and clone.get_child_count() == 0 and manager.unregister_pool(&"bullets") and manager.get_child_count() == 0)
	clone.free()
	manager.free()

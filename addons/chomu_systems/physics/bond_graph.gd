extends Node3D
class_name ChomuBondGraph
## Local stress propagation and release of chunks disconnected from every anchor.

signal chunk_released(index: int)

var _chunks: Array[RigidBody3D] = []
var _anchored: Array[bool] = []
var _released: Array[bool] = []
var _adjacency: Array[Dictionary] = []
var _active_bonds: Dictionary = {}

func add_chunk(body: RigidBody3D, anchored: bool = false) -> int:
	var index: int = _chunks.size()
	_chunks.append(body)
	_anchored.append(anchored)
	_released.append(false)
	_adjacency.append({})
	if not anchored:
		body.freeze = true
	return index

func add_bond(a: int, b: int, strength: float) -> void:
	if not _valid_index(a) or not _valid_index(b) or a == b:
		return
	_adjacency[a][b] = strength
	_adjacency[b][a] = strength
	_active_bonds[_bond_key(a, b)] = strength

func apply_impact(chunk: int, force: float) -> void:
	if not _valid_index(chunk) or not is_finite(force) or force <= 0.0:
		return
	# Visit each chunk at its shortest distance from the impact. Breaks are
	# deferred so the entire impact propagates through the original topology.
	var queue: Array[int] = [chunk]
	var stresses: Dictionary = {chunk: force}
	var broken_bonds: Array[Vector2i] = []
	var head: int = 0
	while head < queue.size():
		var current: int = queue[head]
		var stress: float = stresses[current]
		head += 1
		for neighbor: int in _adjacency[current]:
			var strength: float = _adjacency[current][neighbor]
			if stress > strength:
				broken_bonds.append(Vector2i(current, neighbor))
			if not stresses.has(neighbor):
				stresses[neighbor] = stress * 0.5
				queue.append(neighbor)
	for bond: Vector2i in broken_bonds:
		_adjacency[bond.x].erase(bond.y)
		_adjacency[bond.y].erase(bond.x)
		_active_bonds.erase(_bond_key(bond.x, bond.y))
	_release_unanchored_components()

func bonds_remaining() -> int:
	return _active_bonds.size()

func is_connected_to_anchor(i: int) -> bool:
	if not _valid_index(i):
		return false
	return _anchor_connected_chunks().has(i)

func _release_unanchored_components() -> void:
	var connected: Dictionary = _anchor_connected_chunks()
	# Commit all states before emitting signals so listeners see the final graph.
	var newly_released: Array[int] = []
	for index: int in range(_chunks.size()):
		if connected.has(index) or _released[index]:
			continue
		_released[index] = true
		if is_instance_valid(_chunks[index]):
			_chunks[index].freeze = false
			newly_released.append(index)
	for index: int in newly_released:
		chunk_released.emit(index)

func _anchor_connected_chunks() -> Dictionary:
	var connected: Dictionary = {}
	var queue: Array[int] = []
	for index: int in range(_chunks.size()):
		if _anchored[index]:
			connected[index] = true
			queue.append(index)
	var head: int = 0
	while head < queue.size():
		var current: int = queue[head]
		head += 1
		for neighbor: int in _adjacency[current]:
			if not connected.has(neighbor):
				connected[neighbor] = true
				queue.append(neighbor)
	return connected

func _valid_index(index: int) -> bool:
	return index >= 0 and index < _chunks.size()

func _bond_key(a: int, b: int) -> String:
	return "%d,%d" % [mini(a, b), maxi(a, b)]

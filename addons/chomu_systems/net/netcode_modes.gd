extends RefCounted
class_name ChomuNetcodeModes
## In-process netcode models. Tick 0 is the initial state; steps return new states.

class SnapshotClient:
	extends RefCounted

	var state: Dictionary = {}
	var current_tick: int = 0
	var pending_inputs: Dictionary = {}
	var _snapshots: Dictionary = {}
	var _initialized: bool = false

	func push_snapshot(server_tick: int, snapshot_state: Dictionary) -> void:
		_snapshots[server_tick] = snapshot_state.duplicate(true)
		if not _initialized:
			state = snapshot_state.duplicate(true)
			current_tick = server_tick
			_initialized = true

	func sample(render_tick: float, delay_ticks: int = 2) -> Dictionary:
		if _snapshots.is_empty():
			return {}
		var ticks: Array = _snapshots.keys()
		ticks.sort()
		var target: float = render_tick - float(delay_ticks)
		if target <= float(ticks[0]):
			return _snapshots[ticks[0]].duplicate(true)
		for index in range(1, ticks.size()):
			var upper_tick: int = ticks[index]
			if target > float(upper_tick):
				continue
			var lower_tick: int = ticks[index - 1]
			var lower: Dictionary = _snapshots[lower_tick]
			var upper: Dictionary = _snapshots[upper_tick]
			if target == float(upper_tick):
				return upper.duplicate(true)
			var weight: float = (target - float(lower_tick)) / float(upper_tick - lower_tick)
			var result: Dictionary = lower.duplicate(true)
			for key in lower:
				if not upper.has(key):
					continue
				if typeof(lower[key]) == TYPE_FLOAT and typeof(upper[key]) == TYPE_FLOAT:
					result[key] = lerpf(lower[key], upper[key], weight)
				elif typeof(lower[key]) == TYPE_VECTOR3 and typeof(upper[key]) == TYPE_VECTOR3:
					var start: Vector3 = lower[key]
					result[key] = start.lerp(upper[key], weight)
			return result
		return _snapshots[ticks[-1]].duplicate(true)

	func predict(input: Variant, step: Callable) -> Dictionary:
		_initialized = true
		current_tick += 1
		pending_inputs[current_tick] = input.duplicate(true) if input is Dictionary or input is Array else input
		var replay_input: Variant = pending_inputs[current_tick]
		if replay_input is Dictionary or replay_input is Array:
			replay_input = replay_input.duplicate(true)
		var next_state: Dictionary = step.call(state.duplicate(true), replay_input)
		state = next_state.duplicate(true)
		return state.duplicate(true)

	func reconcile(server_tick: int, server_state: Dictionary, step: Callable) -> Dictionary:
		_initialized = true
		state = server_state.duplicate(true)
		current_tick = server_tick
		var ticks: Array = pending_inputs.keys()
		ticks.sort()
		for tick in ticks:
			if tick <= server_tick:
				pending_inputs.erase(tick)
				continue
			var replay_input: Variant = pending_inputs[tick]
			if replay_input is Dictionary or replay_input is Array:
				replay_input = replay_input.duplicate(true)
			var next_state: Dictionary = step.call(state.duplicate(true), replay_input)
			state = next_state.duplicate(true)
			current_tick = tick
		return state.duplicate(true)


class RollbackSession:
	extends RefCounted

	var current_tick: int = 0
	var state: Dictionary = {}
	var rollbacks: int = 0
	var _step: Callable
	var _inputs: Dictionary = {}
	var _players: Dictionary = {}
	var _history: Dictionary = {}
	var _used_inputs: Dictionary = {}
	var _last_inputs: Dictionary = {}

	func _init(step: Callable, initial_state: Dictionary) -> void:
		_step = step
		state = initial_state.duplicate(true)
		_history[0] = state.duplicate(true)

	func add_local_input(tick: int, player: Variant, input: Variant) -> void:
		_store_input(tick, player, input)

	func add_remote_input(tick: int, player: Variant, input: Variant) -> void:
		_store_input(tick, player, input)

	func advance() -> int:
		_simulate(current_tick + 1)
		return current_tick

	func state_at(tick: int) -> Dictionary:
		return _history.get(tick, {}).duplicate(true)

	func _store_input(tick: int, player: Variant, input: Variant) -> void:
		if tick < 1:
			return
		_players[player] = true
		if not _inputs.has(tick):
			_inputs[tick] = {}
		_inputs[tick][player] = input.duplicate(true) if input is Dictionary or input is Array else input
		if tick > current_tick:
			return
		var used: Dictionary = _used_inputs[tick]
		if used.has(player) and used[player] == input:
			return
		var destination: int = current_tick
		rollbacks += 1
		state = _history[tick - 1].duplicate(true)
		_last_inputs = _used_inputs.get(tick - 1, {}).duplicate(true)
		current_tick = tick - 1
		while current_tick < destination:
			_simulate(current_tick + 1)

	func _simulate(tick: int) -> void:
		var confirmed: Dictionary = _inputs.get(tick, {})
		var inputs: Dictionary = _last_inputs.duplicate(true)
		for player in _players:
			if confirmed.has(player):
				var input: Variant = confirmed[player]
				inputs[player] = input.duplicate(true) if input is Dictionary or input is Array else input
		# A player with no input ever received is omitted; thereafter repeat last.
		_used_inputs[tick] = inputs.duplicate(true)
		_last_inputs = inputs.duplicate(true)
		var next_state: Dictionary = _step.call(state.duplicate(true), inputs.duplicate(true))
		state = next_state.duplicate(true)
		current_tick = tick
		_history[tick] = state.duplicate(true)

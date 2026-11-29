extends RefCounted
class_name ChomuHTN
## Ordered depth-first HTN search. Callbacks must be deterministic and synchronous.
## Effects receive branch-local, deep-copied state; preconditions must be read-only.

var last_plan: Array[String] = []
var cache_hits: int = 0

var _primitives: Dictionary = {}
var _compounds: Dictionary = {}
var _cache: Dictionary = {}
var _jobs: Array[Dictionary] = []
var _running: bool = false
var _root: String = ""
var _state_hash: int = 0
var _planned_state_hash: int = 0
var _has_planned_state: bool = false


func add_primitive(task_name: String, precond: Callable, effect: Callable) -> void:
	_primitives[task_name] = {"precond": precond, "effect": effect}
	_compounds.erase(task_name)
	_invalidate()


func add_compound(task_name: String, methods: Array) -> void:
	_compounds[task_name] = methods.duplicate(true)
	_primitives.erase(task_name)
	_invalidate()


func plan(root_task: String, state: Dictionary) -> Array[String]:
	start(root_task, state)
	while not step(1000):
		pass
	return last_plan.duplicate()


## Replaces any pending search. Cached results finish immediately.
func start(root_task: String, state: Dictionary) -> void:
	_jobs.clear()
	last_plan.clear()
	_root = root_task
	_state_hash = state.hash()
	_running = true
	if _cache.has(_state_hash):
		var roots: Dictionary = _cache[_state_hash]
		if roots.has(_root):
			cache_hits += 1
			_finish(roots[_root])
			return
	_jobs.append({"tasks": [root_task], "state": state.duplicate(true), "plan": []})


## Executes at least one search operation. A callback cannot be interrupted,
## so the budget is cooperative and may be exceeded by an individual callback.
func step(budget_usec: int) -> bool:
	if not _running:
		return true
	var began: int = Time.get_ticks_usec()
	while _running:
		if _jobs.is_empty():
			_finish([])
			break
		_advance()
		if _running and _jobs.is_empty():
			_finish([])
		if Time.get_ticks_usec() - began >= maxi(1, budget_usec):
			break
	return not _running


func needs_replan(state: Dictionary) -> bool:
	return not _has_planned_state or state.hash() != _planned_state_hash


func _advance() -> void:
	var job: Dictionary = _jobs.pop_back()
	var world: Dictionary = job["state"]
	# Method preconditions run only when their alternative is actually visited.
	if job.has("precond"):
		var method_precond: Callable = job["precond"]
		if not method_precond.call(world):
			return
	var tasks: Array = job["tasks"]
	var actions: Array = job["plan"]
	if tasks.is_empty():
		_finish(actions)
		return
	var task_name: String = tasks.pop_front()
	if _primitives.has(task_name):
		var primitive: Dictionary = _primitives[task_name]
		var precond: Callable = primitive["precond"]
		if not precond.call(world):
			return
		var effect: Callable = primitive["effect"]
		effect.call(world)
		actions.append(task_name)
		_jobs.append({"tasks": tasks, "state": world, "plan": actions})
	elif _compounds.has(task_name):
		var methods: Array = _compounds[task_name]
		# LIFO alternatives preserve declaration order and restore both state
		# and the primitive prefix when any later subtask fails.
		for index in range(methods.size() - 1, -1, -1):
			var method: Dictionary = methods[index]
			var pending: Array = method["subtasks"].duplicate()
			pending.append_array(tasks)
			_jobs.append({
				"tasks": pending,
				"state": world.duplicate(true),
				"plan": actions.duplicate(),
				"precond": method["precond"],
			})
	# An unknown task or a compound without methods fails this branch.


func _finish(actions: Array) -> void:
	last_plan.assign(actions)
	_jobs.clear()
	_running = false
	_planned_state_hash = _state_hash
	_has_planned_state = true
	var roots: Dictionary = _cache.get(_state_hash, {})
	roots[_root] = last_plan.duplicate()
	_cache[_state_hash] = roots


func _invalidate() -> void:
	_cache.clear()
	_jobs.clear()
	_running = false
	_has_planned_state = false
	last_plan.clear()

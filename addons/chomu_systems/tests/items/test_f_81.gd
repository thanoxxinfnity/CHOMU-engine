extends RefCounted
const Impl := preload("res://addons/chomu_systems/ai/htn_planner.gd")


func run(t: Node) -> void:
	var planner = Impl.new()
	var always: Callable = func(_state: Dictionary) -> bool: return true
	var noop: Callable = func(_state: Dictionary) -> void: pass
	planner.add_primitive("patrol", always, noop)
	planner.add_primitive("attack", func(state: Dictionary) -> bool: return state["enemy_visible"], noop)
	planner.add_compound("guard", [
		{"name": "fight", "precond": func(state: Dictionary) -> bool: return state["enemy_visible"], "subtasks": ["attack"]},
		{"name": "watch", "precond": always, "subtasks": ["patrol"]},
	])
	var world: Dictionary = {"enemy_visible": false}
	t.check("F-81 guard patrol", planner.plan("guard", world) == ["patrol"], "Hidden enemy selects patrol")
	world["enemy_visible"] = true
	t.check("F-81 guard attack", planner.plan("guard", world) == ["attack"], "Visible enemy selects first applicable method")
	var hits: int = planner.cache_hits
	var cached: Array[String] = planner.plan("guard", world)
	cached.clear()
	t.check("F-81 cache reuse", planner.cache_hits == hits + 1 and planner.last_plan == ["attack"], "Cache hit returns an independent result")
	var unchanged: bool = not planner.needs_replan(world)
	world["enemy_visible"] = false
	t.check("F-81 world hash", unchanged and planner.needs_replan(world), "Changed state requires replanning")
	t.check("F-81 cache root key", planner.plan("patrol", world) == ["patrol"] and planner.plan("unknown", world).is_empty(), "Roots do not share cached plans")

	var search = Impl.new()
	search.add_primitive("dirty", always, func(state: Dictionary) -> void: state["nested"]["value"] = 99)
	search.add_primitive("blocked", func(_state: Dictionary) -> bool: return false, noop)
	search.add_primitive("clean", func(state: Dictionary) -> bool: return state["nested"]["value"] == 1, noop)
	search.add_compound("choose", [
		{"name": "fails_late", "precond": always, "subtasks": ["dirty", "blocked"]},
		{"name": "fallback", "precond": always, "subtasks": ["clean"]},
	])
	var original: Dictionary = {"nested": {"value": 1}}
	t.check("F-81 backtracking", search.plan("choose", original) == ["clean"], "Failed subtask restores state and primitive prefix for second method")
	t.check("F-81 state isolation", original["nested"]["value"] == 1, "Effects never mutate caller state")

	var sliced = Impl.new()
	sliced.add_primitive("tick", always, func(state: Dictionary) -> void: state["count"] += 1)
	sliced.add_primitive("complete", func(state: Dictionary) -> bool: return state["count"] == 256, noop)
	var subtasks: Array[String] = []
	for index in range(256):
		subtasks.append("tick")
	subtasks.append("complete")
	sliced.add_compound("long", [{"name": "sequence", "precond": always, "subtasks": subtasks}])
	var initial: Dictionary = {"count": 0}
	sliced.start("long", initial)
	initial["count"] = -1
	var calls: int = 1
	var done: bool = sliced.step(1)
	while not done and calls < 2000:
		calls += 1
		done = sliced.step(1)
	t.check("F-81 sliced search", done and calls > 1 and sliced.last_plan.size() == 257 and sliced.last_plan.back() == "complete", "Tiny budgets resume search and preserve simulated effects and input snapshot")
	var full: Array[String] = sliced.last_plan.duplicate()
	sliced.add_compound("long", [{"name": "shorter", "precond": always, "subtasks": ["tick"]}])
	t.check("F-81 definition invalidation", full.size() == 257 and sliced.plan("long", {"count": 0}) == ["tick"], "Changing task definitions invalidates old cached plans")

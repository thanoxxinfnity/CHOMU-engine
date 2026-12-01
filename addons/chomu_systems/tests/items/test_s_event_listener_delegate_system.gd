extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/event_listener_delegate_system.gd")

var _log: Array = []
var _bus = null
var _victim: int = 0
var _changed: bool = false
var _nested_count: int = 0
var _boundary_ok: bool = false

func run(t: Node) -> void:
	var bus = Impl.new()
	bus.register_delegate(&"low", func(data: Dictionary): _log.append("low:%d" % data["keys"]))
	bus.register_delegate(&"high", func(_data: Dictionary): _log.append("high"))
	bus.register_delegate(&"tie", func(_data: Dictionary): _log.append("tie"))
	bus.add_listener(&"OnKeyPicked", &"low", -2)
	bus.add_listener(&"OnKeyPicked", &"high", 3)
	bus.add_listener(&"OnKeyPicked", &"tie", 3)
	var delivered: int = bus.fire_event(&"OnKeyPicked", {"keys": 7})
	t.check("S-90 priority and FIFO payload delivery", delivered == 3 and _log == ["high", "tie", "low:7"], str(_log))
	_log.clear()
	var death_token: int = bus.add_listener(&"OnPlayerDeath", &"high")
	bus.fire_event(&"OnPlayerDeath")
	bus.remove_listener(death_token)
	bus.remove_listener(death_token)
	t.check("S-90 event isolation and exact removal", _log == ["high"] and bus.fire_event(&"OnPlayerDeath") == 0 and bus.listener_count(&"OnKeyPicked") == 3)

	_bus = Impl.new()
	_bus.register_delegate(&"mutate", Callable(self, "_mutate"))
	_bus.register_delegate(&"old", func(_data: Dictionary): _log.append("old"))
	_bus.register_delegate(&"new", func(_data: Dictionary): _log.append("new"))
	_bus.add_listener(&"change", &"mutate", 10)
	_victim = _bus.add_listener(&"change", &"old")
	_log.clear()
	_bus.fire_event(&"change")
	var first_log: Array = _log.duplicate()
	_log.clear()
	_bus.fire_event(&"change")
	t.check("S-90 deferred listener mutations", first_log == ["mutate", "old"] and _log == ["mutate", "new"] and _boundary_ok, str([first_log, _log]))
	_bus = null

	_bus = Impl.new()
	_bus.register_delegate(&"once", Callable(self, "_recursive_once"))
	_bus.register_delegate(&"regular", func(_data: Dictionary): _log.append("regular"))
	_bus.add_listener(&"recursive", &"once", 10, true)
	_bus.add_listener(&"recursive", &"regular")
	_log.clear()
	delivered = _bus.fire_event(&"recursive")
	t.check("S-90 recursive one-shot claims", delivered == 2 and _nested_count == 1 and _log == ["once", "regular", "regular"] and _bus.listener_count() == 1)
	_bus = null

	var state: Dictionary = bus.save_state()
	var restored = Impl.new()
	var json_state: Dictionary = JSON.parse_string(JSON.stringify(state))
	var loaded: bool = restored.load_state(json_state)
	_log.clear()
	var skipped: int = restored.fire_event(&"OnKeyPicked", {"keys": 8})
	restored.register_delegate(&"high", func(_data: Dictionary): _log.append("restored"))
	delivered = restored.fire_event(&"OnKeyPicked", {"keys": 8})
	var new_token: int = restored.add_listener(&"new_event", &"high")
	t.check("S-90 JSON save load and runtime rebinding", loaded and skipped == 0 and delivered == 1 and _log == ["restored"] and new_token == state["next_id"])
	var before: Dictionary = restored.save_state()
	var corrupt: Dictionary = before.duplicate(true)
	corrupt["listeners"].append(corrupt["listeners"][0].duplicate(true))
	var rejected: bool = not restored.load_state(corrupt)
	var unchanged: bool = restored.save_state() == before
	state["listeners"].clear()
	t.check("S-90 invalid loads atomic and snapshots detached", rejected and unchanged and bus.listener_count() == 3 and not restored.load_state({"version": 2}))

	var target: Node = Node.new()
	bus.register_delegate(&"dead", Callable(target, "set_meta"))
	bus.add_listener(&"dead_event", &"dead", 0, true)
	target.free()
	var dead_skipped: bool = bus.fire_event(&"dead_event") == 0 and bus.listener_count(&"dead_event") == 1
	bus.register_delegate(&"dead", func(_data: Dictionary): _log.append("rebound"))
	t.check("S-90 freed delegate and one-shot rebinding", dead_skipped and bus.fire_event(&"dead_event") == 1 and bus.fire_event(&"dead_event") == 0)
	bus.clear_listeners(&"OnKeyPicked")
	var isolated_clear: bool = bus.listener_count() == 0
	bus.add_listener(&"a", &"high")
	bus.add_listener(&"b", &"high")
	bus.unregister_delegate(&"high")
	var unbound: bool = bus.fire_event(&"a") == 0 and bus.listener_count() == 2
	bus.clear_listeners()
	t.check("S-90 clear unbind and invalid input", isolated_clear and unbound and bus.listener_count() == 0 and bus.add_listener(&"", &"high") == 0 and not bus.register_delegate(&"bad", Callable()))

	_bus = Impl.new()
	_bus.register_delegate(&"recurse", Callable(self, "_recurse_to_limit"))
	_bus.add_listener(&"limit", &"recurse")
	_nested_count = 0
	_bus.fire_event(&"limit")
	t.check("S-90 bounded recursive dispatch", _nested_count == Impl.MAX_DISPATCH_DEPTH and _bus.listener_count() == 1 and not _bus.save_state().is_empty())
	_bus.clear_listeners()
	_bus = null

func _mutate(_data: Dictionary) -> void:
	_log.append("mutate")
	if not _changed:
		_changed = true
		_bus.remove_listener(_victim)
		_bus.add_listener(&"change", &"new")
		_boundary_ok = _bus.listener_count() == 2 and _bus.save_state().is_empty() and not _bus.load_state({})

func _recursive_once(data: Dictionary) -> void:
	_log.append("once")
	_nested_count = _bus.fire_event(&"recursive", data)

func _recurse_to_limit(data: Dictionary) -> void:
	_nested_count += 1
	_bus.fire_event(&"limit", data)

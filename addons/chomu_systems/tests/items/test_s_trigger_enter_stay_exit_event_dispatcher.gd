extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/trigger_enter_stay_exit_event_dispatcher.gd")

func run(t: Node) -> void:
	var dispatcher := Impl.new()
	var events: Array = []
	dispatcher.entered.connect(func(id: StringName): events.append(["enter", str(id)]))
	dispatcher.stayed.connect(func(id: StringName, elapsed: float, delta: float): events.append(["stay", str(id), elapsed, delta]))
	dispatcher.exited.connect(func(id: StringName, elapsed: float): events.append(["exit", str(id), elapsed]))
	dispatcher.step([&"b", "a", "b"], 0.5)
	t.check("S-49 sorted unique enters", events == [["enter", "a"], ["enter", "b"]])
	events.clear()
	dispatcher.step(["b", "a"], 0.25)
	t.check("S-49 stay timing", events == [["stay", "a", 0.25, 0.25], ["stay", "b", 0.25, 0.25]])
	events.clear()
	dispatcher.step(["c", "b"], 0.5)
	t.check("S-49 exit before sorted stay and enter", events == [["exit", "a", 0.25], ["stay", "b", 0.75, 0.5], ["enter", "c"]], str(events))
	var saved: Dictionary = dispatcher.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var loaded: bool = restored.load_state(decoded)
	restored.step(["b", "c"], 0.25)
	var records: Array = restored.save_state()["occupants"]
	t.check("S-49 JSON restore resumes durations", loaded and records == [{"id": "b", "elapsed": 1.0}, {"id": "c", "elapsed": 0.25}], str(records))
	var before: Dictionary = dispatcher.save_state()
	var rejected: bool = not dispatcher.step(["b", 12], 0.1) and not dispatcher.step([], -1.0) and not dispatcher.step([], INF)
	var malformed: Dictionary = saved.duplicate(true)
	malformed["occupants"].append({"id": "b", "elapsed": 0.0})
	rejected = rejected and not dispatcher.load_state(malformed)
	t.check("S-49 invalid operations are atomic", rejected and dispatcher.save_state() == before)
	var reentrant: Array = []
	dispatcher.entered.connect(func(_id: StringName): reentrant.append(dispatcher.step([], 0.0)); reentrant.append(dispatcher.load_state(saved)); reentrant.append(dispatcher.get_occupants()))
	dispatcher.step(["d"], 0.0)
	t.check("S-49 callbacks see committed state and reject mutation", reentrant == [false, false, [&"d"]])
	dispatcher.free()
	restored.free()

	var zone := Area3D.new()
	zone.collision_layer = 0
	zone.collision_mask = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 4.0)
	shape.shape = box
	zone.add_child(shape)
	t.add_child(zone)
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.set_meta("trigger_id", "player")
	body.add_to_group("players")
	var body_shape := CollisionShape3D.new()
	body_shape.shape = SphereShape3D.new()
	body.add_child(body_shape)
	t.add_child(body)
	var physics_dispatcher := Impl.new()
	physics_dispatcher.body_group = &"players"
	var physics_events: Array = []
	physics_dispatcher.entered.connect(func(id: StringName): physics_events.append(["enter", str(id)]))
	physics_dispatcher.exited.connect(func(id: StringName, _elapsed: float): physics_events.append(["exit", str(id)]))
	physics_dispatcher.bind_area(zone)
	t.add_child(physics_dispatcher)
	await t.physics_frames(6)
	t.check("S-49 actual Area3D body enters and stays", physics_events == [["enter", "player"]] and physics_dispatcher.save_state()["occupants"][0]["elapsed"] > 0.0)
	body.position = Vector3(20.0, 0.0, 0.0)
	await t.physics_frames(6)
	t.check("S-49 actual Area3D body exits once", physics_events == [["enter", "player"], ["exit", "player"]] and physics_dispatcher.get_occupants().is_empty())
	body.position = Vector3.ZERO
	await t.physics_frames(6)
	body.remove_from_group("players")
	await t.physics_frames(3)
	t.check("S-49 reentry and live group filtering", physics_events == [["enter", "player"], ["exit", "player"], ["enter", "player"], ["exit", "player"]], str(physics_events))
	physics_dispatcher.free()
	body.free()
	zone.free()

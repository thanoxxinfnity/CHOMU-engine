extends RefCounted
const Impl := preload("res://addons/chomu_systems/tools/agent_command_bus.gd")


func run(t: Node) -> void:
	var root := Node3D.new()
	var target := Node3D.new()
	target.name = "Target"
	root.add_child(target)
	t.add_child(root)
	var bus := Impl.new(root)
	var calls: Array[int] = [0]
	bus.register_command("typed", {"amount": TYPE_INT}, func(args: Dictionary, tx) -> bool:
		calls[0] += 1
		return tx.set_property(target, &"position", Vector3(args["amount"], 0, 0))
	)
	var result: Dictionary = bus.execute("typed", {"amount": 3.0})
	t.check("F-27 Wrong type has no side effects", not result["ok"] and not result["error"].is_empty() and calls[0] == 0 and target.position == Vector3.ZERO and bus.history().is_empty(), "Exact typeof validation precedes callbacks")
	var missing: Dictionary = bus.execute("typed", {})
	var extra: Dictionary = bus.execute("typed", {"amount": 3, "extra": true})
	var unknown: Dictionary = bus.execute("unknown", {})
	t.check("F-27 Reject malformed commands", not missing["ok"] and not extra["ok"] and not unknown["ok"] and calls[0] == 0 and bus.history().is_empty())
	result = bus.execute("set_property", {"path": "Target", "prop": "position", "value": Vector3(1, 2, 3)})
	t.check("F-27 Set property", result["ok"] and result["error"] == "" and target.position == Vector3(1, 2, 3) and bus.history() == ["set_property"])
	var undone: bool = bus.undo()
	t.check("F-27 Undo restores property", undone and target.position == Vector3.ZERO and bus.history().is_empty() and not bus.undo())
	var redone: bool = bus.redo()
	t.check("F-27 Redo reapplies property", redone and target.position == Vector3(1, 2, 3) and bus.history() == ["set_property"] and not bus.redo())
	bus.register_command("fail", {}, func(_args: Dictionary, tx) -> bool:
		tx.set_property(target, &"position", Vector3(9, 9, 9))
		tx.set_property(target, &"visible", false)
		return false
	)
	result = bus.execute("fail", {})
	t.check("F-27 Failed callback rolls back", not result["ok"] and not result["error"].is_empty() and target.position == Vector3(1, 2, 3) and target.visible and bus.history() == ["set_property"])
	result = bus.execute("rename_node", {"path": "Target", "new_name": "Renamed"})
	var renamed: bool = result["ok"] and target.name == &"Renamed"
	undone = bus.undo()
	var restored: bool = undone and target.name == &"Target"
	redone = bus.redo()
	t.check("F-27 Rename undo redo", renamed and restored and redone and target.name == &"Renamed" and bus.history() == ["set_property", "rename_node"])
	bus.undo()
	result = bus.execute("fail", {})
	var invalid: Dictionary = bus.execute("typed", {"amount": "bad"})
	redone = bus.redo()
	t.check("F-27 Failures preserve redo", not result["ok"] and not invalid["ok"] and redone and target.name == &"Renamed" and target.position == Vector3(1, 2, 3))
	bus.undo()
	result = bus.execute("typed", {"amount": 7})
	t.check("F-27 New commit clears redo", result["ok"] and target.position == Vector3(7, 0, 0) and not bus.redo() and bus.history() == ["set_property", "typed"])
	var before: Array[String] = bus.history()
	var escaped: Dictionary = bus.execute("set_property", {"path": "..", "prop": "name", "value": &"Escaped"})
	var wrong_property: Dictionary = bus.execute("set_property", {"path": "Target", "prop": "position", "value": 42})
	var absent: Dictionary = bus.execute("set_property", {"path": "Missing", "prop": "position", "value": Vector3.ZERO})
	t.check("F-27 Target and value guards", not escaped["ok"] and not wrong_property["ok"] and not absent["ok"] and target.position == Vector3(7, 0, 0) and bus.history() == before)
	root.free()

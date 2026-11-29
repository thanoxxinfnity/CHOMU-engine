extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/inventory_system.gd")

func run(t: Node) -> void:
	var inventory := Impl.new()
	var definitions: Dictionary = {"potion-guid": 5, "sword-guid": 1}
	var configured: bool = inventory.configure(4, definitions)
	definitions["potion-guid"] = 99
	t.check("S-01 configuration and owned definitions", configured and inventory.capacity() == 4 and inventory.get_slot(0) == {"guid": "", "quantity": 0} and inventory.save_state()["stack_limits"]["potion-guid"] == 5)

	var events: Array = []
	inventory.changed.connect(func(indices: PackedInt32Array): events.append(indices))
	var added: int = inventory.add_item("potion-guid", 7)
	var moved: int = inventory.move_item(0, 2, 2)
	var filled: int = inventory.add_item("potion-guid", 4)
	t.check("S-01 stacks refill before empty slots", added == 7 and moved == 2 and filled == 4 and inventory.get_slot(0)["quantity"] == 5 and inventory.get_slot(1)["quantity"] == 4 and inventory.get_slot(2)["quantity"] == 2 and inventory.get_slot(3)["quantity"] == 0)
	t.check("S-01 batched change indices", events.size() == 3 and events[0] == PackedInt32Array([0, 1]) and events[1] == PackedInt32Array([0, 2]) and events[2] == PackedInt32Array([0, 1]))

	var sword_added: int = inventory.add_item("sword-guid", 2)
	var rejected: int = inventory.move_item(0, 3, 1)
	var swapped: int = inventory.move_item(0, 3)
	var merged: int = inventory.move_item(2, 1)
	t.check("S-01 full capacity swaps and bounded merge", sword_added == 1 and rejected == 0 and swapped == 5 and merged == 1 and inventory.get_slot(0)["guid"] == "sword-guid" and inventory.get_slot(1)["quantity"] == 5 and inventory.get_slot(2)["quantity"] == 1)

	var removed: int = inventory.remove_item("potion-guid", 99)
	t.check("S-01 removal clears depleted slots", removed == 11 and inventory.count_item("potion-guid") == 0 and inventory.count_item("sword-guid") == 1 and inventory.get_slot(1) == {"guid": "", "quantity": 0})
	var before: Dictionary = inventory.save_state()
	var event_count: int = events.size()
	var invalid_results: bool = inventory.add_item("unknown", 5) == 0 and inventory.add_item("potion-guid", -1) == 0 and inventory.remove_item("", 2) == 0 and inventory.move_item(-1, 0) == 0 and inventory.move_item(0, 0) == 0 and inventory.move_item(0, 1, -2) == 0
	var bad_config: bool = inventory.configure(2, {"bad": 0})
	t.check("S-01 invalid operations preserve state and events", invalid_results and not bad_config and inventory.get_slot(99).is_empty() and inventory.save_state() == before and events.size() == event_count)

	inventory.add_item("potion-guid", 8)
	var snapshot: Dictionary = inventory.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	var loaded: bool = restored.load_state(decoded)
	var same_before: bool = restored.save_state() == snapshot
	decoded["slots"][0] = "tampered"
	snapshot["stack_limits"]["potion-guid"] = 100
	var next_original: int = inventory.add_item("potion-guid", 20)
	var next_restored: int = restored.add_item("potion-guid", 20)
	t.check("S-01 JSON snapshot detached and deterministic", loaded and same_before and next_original == next_restored and restored.save_state() == inventory.save_state())

	var stable: Dictionary = restored.save_state()
	var broken: Array = []
	var bad: Dictionary = stable.duplicate(true)
	bad["version"] = 2
	broken.append(bad)
	bad = stable.duplicate(true)
	bad["quantities"][0] = 0.5
	broken.append(bad)
	bad = stable.duplicate(true)
	bad["slots"][0] = "unknown"
	broken.append(bad)
	bad = stable.duplicate(true)
	bad["quantities"][1] = 6
	broken.append(bad)
	bad = stable.duplicate(true)
	bad["quantities"].pop_back()
	broken.append(bad)
	var restore_events: Array = []
	restored.changed.connect(func(indices: PackedInt32Array): restore_events.append(indices))
	var all_rejected: bool = true
	for entry: Dictionary in broken:
		if restored.load_state(entry):
			all_rejected = false
	t.check("S-01 corrupt snapshots rejected atomically", all_rejected and restored.save_state() == stable and restore_events.is_empty())

	restored.clear()
	restored.clear()
	var clear_ok: bool = restored.count_item("potion-guid") == 0 and restored.count_item("sword-guid") == 0 and restored.capacity() == 4 and restore_events.size() == 1
	var zero_ok: bool = restored.configure(0, {}) and restored.add_item("potion-guid") == 0
	var empty_snapshot: Dictionary = restored.save_state()
	t.check("S-01 clear idempotent and zero capacity restorable", clear_ok and zero_ok and inventory.load_state(empty_snapshot) and inventory.capacity() == 0)

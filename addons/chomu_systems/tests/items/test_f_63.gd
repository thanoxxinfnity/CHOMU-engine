extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/transaction.gd")


class Values:
	extends RefCounted
	var first: int = 1
	var second: String = "original"
	var third: bool = false


func run(t: Node) -> void:
	var tx := Impl.new()
	var values := Values.new()
	var signals_seen: Array[String] = []
	tx.committed.connect(func(): signals_seen.append("commit"))
	tx.rolled_back.connect(func(): signals_seen.append("rollback"))
	tx.begin()
	tx.set_property(values, &"first", 10)
	tx.set_property(values, &"second", "changed")
	tx.set_property(values, &"third", true)
	tx.rollback()
	t.check("F-63 rollback restores all three properties", values.first == 1 and values.second == "original" and not values.third)

	tx.begin()
	tx.set_property(values, &"first", 2)
	tx.set_property(values, &"first", 3)
	tx.rollback()
	t.check("F-63 repeated edits unwind in reverse", values.first == 1)

	var parent := Node3D.new()
	var child := Node.new()
	var sibling := Node.new()
	t.add_child(parent)
	parent.add_child(child)
	parent.add_child(sibling)
	var succeeded: bool = tx.run(func(edit):
		edit.set_property(parent, &"position", Vector3.ONE)
		edit.remove_child(parent, child)
		return false
	)
	t.check("F-63 run failure leaves scene unchanged", not succeeded and parent.position == Vector3.ZERO and child.get_parent() == parent and child.get_index() == 0)

	tx.begin()
	var removed: bool = tx.remove_child(parent, child)
	var kept_alive: bool = is_instance_valid(child) and child.get_parent() == null
	tx.rollback()
	t.check("F-63 removal preserves child and sibling order", removed and kept_alive and parent.get_child(0) == child and parent.get_child(1) == sibling)

	var added := Node.new()
	tx.begin()
	var attached: bool = tx.add_child(parent, added)
	tx.rollback()
	t.check("F-63 add rollback detaches live child", attached and is_instance_valid(added) and added.get_parent() == null and parent.get_child_count() == 2)
	added.free()

	signals_seen.clear()
	succeeded = tx.run(func(edit): return edit.set_property(values, &"first", 42))
	tx.rollback()
	t.check("F-63 committed transaction stays applied", succeeded and values.first == 42 and signals_seen == ["commit"])

	var events: Array[String] = []
	tx.begin()
	tx.call_op(func(): events.append("do1"), func(): events.append("undo1"))
	tx.call_op(func(): events.append("do2"), func(): events.append("undo2"))
	var applied_immediately: bool = events == ["do1", "do2"]
	tx.rollback()
	t.check("F-63 call operations execute and undo in reverse", applied_immediately and events == ["do1", "do2", "undo2", "undo1"])

	signals_seen.clear()
	succeeded = tx.run(func(edit):
		edit.set_property(values, &"first", 99)
		edit.set_property(values, &"missing", 1)
		return true
	)
	t.check("F-63 missing property aborts despite true return", not succeeded and values.first == 42 and signals_seen == ["rollback"] and not tx.commit())

	events.clear()
	succeeded = tx.run(func(edit):
		edit.set_property(values, &"first", 99)
		return edit.call_op(func():
			events.append("partial")
			return false
		, func(): events.clear())
	)
	t.check("F-63 failed callback undoes its partial work", not succeeded and events.is_empty() and values.first == 42)

	var doomed := Node3D.new()
	var doomed_ref: WeakRef = weakref(doomed)
	tx.begin()
	tx.set_property(values, &"first", 99)
	tx.set_property(doomed, &"position", Vector3.ONE)
	doomed.free()
	var accepted: bool = tx.set_property(doomed_ref.get_ref(), &"position", Vector3.ZERO)
	t.check("F-63 freed target rolls back surviving objects", not accepted and values.first == 42 and not tx.commit())
	parent.free()

extends RefCounted
class_name ChomuTransaction
## Immediate, undoable edits. Callbacks report failure by returning false.
## Godot runtime errors cannot be caught; callbacks must provide a valid undo.

signal committed
signal rolled_back

var _active: bool = false
var _failed: bool = false
var _operations: Array[Dictionary] = []


func begin() -> bool:
	if _active:
		return false
	_operations.clear()
	_failed = false
	_active = true
	return true


func set_property(obj: Object, prop: StringName, value: Variant) -> bool:
	if not _active:
		return false
	if not is_instance_valid(obj) or not _has_property(obj, prop):
		return _fail()
	_operations.append({"kind": "property", "object": weakref(obj), "property": prop, "old": obj.get(prop)})
	obj.set(prop, value)
	return _active and not _failed


func add_child(parent: Node, child: Node) -> bool:
	if not _active:
		return false
	if not is_instance_valid(parent) or not is_instance_valid(child):
		return _fail()
	if child == parent or child.get_parent() != null or child.is_ancestor_of(parent):
		return _fail()
	_operations.append({"kind": "add", "parent": weakref(parent), "child": weakref(child)})
	parent.add_child(child)
	if not is_instance_valid(child) or child.get_parent() != parent:
		return _fail()
	return _active and not _failed


func remove_child(parent: Node, child: Node) -> bool:
	if not _active:
		return false
	if not is_instance_valid(parent) or not is_instance_valid(child):
		return _fail()
	if child.get_parent() != parent:
		return _fail()
	# Detached Nodes stay alive until explicitly freed; never queue_free here.
	_operations.append({"kind": "remove", "parent": weakref(parent), "child": weakref(child), "index": child.get_index()})
	parent.remove_child(child)
	return _active and not _failed


func call_op(do: Callable, undo: Callable) -> bool:
	if not _active:
		return false
	if not do.is_valid() or not undo.is_valid():
		return _fail()
	# Record first: even a partially applied callback returning false is undone.
	_operations.append({"kind": "call", "undo": undo})
	var result: Variant = do.call()
	if result is bool and result == false:
		return _fail()
	return _active and not _failed


func commit() -> bool:
	if not _active or _failed:
		return false
	_operations.clear()
	_active = false
	committed.emit()
	return true


func rollback() -> void:
	if not _active:
		return
	_active = false
	for i in range(_operations.size() - 1, -1, -1):
		var operation: Dictionary = _operations[i]
		match operation["kind"]:
			"property":
				var obj: Object = operation["object"].get_ref()
				if is_instance_valid(obj) and _has_property(obj, operation["property"]):
					obj.set(operation["property"], operation["old"])
			"add", "remove":
				var parent: Node = operation["parent"].get_ref()
				var child: Node = operation["child"].get_ref()
				if not is_instance_valid(parent) or not is_instance_valid(child):
					continue
				if operation["kind"] == "add":
					if child.get_parent() == parent:
						parent.remove_child(child)
				elif child.get_parent() == null:
					parent.add_child(child)
					parent.move_child(child, mini(int(operation["index"]), parent.get_child_count() - 1))
			"call":
				var undo: Callable = operation["undo"]
				if undo.is_valid():
					undo.call()
	_operations.clear()
	rolled_back.emit()


func run(fn: Callable) -> bool:
	if not begin():
		return false
	if not fn.is_valid():
		return _fail()
	var result: Variant = fn.call(self)
	if result is bool and result == false:
		return _fail()
	return commit()


func _fail() -> bool:
	_failed = true
	rollback()
	return false


func _has_property(obj: Object, prop: StringName) -> bool:
	for info: Dictionary in obj.get_property_list():
		if StringName(info["name"]) == prop:
			return true
	return false

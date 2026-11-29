extends RefCounted
class_name ChomuAgentCommandBus
## Commands must make reversible changes through tx and return a bool.
## history() lists applied commands; redo runs the registered callback again.

const Transaction := preload("res://addons/chomu_systems/tools/transaction.gd")

class UndoableTransaction:
	extends Transaction
	var _saved: Array[Dictionary] = []

	func commit() -> bool:
		var pending: Array[Dictionary] = _operations.duplicate()
		if not super.commit():
			return false
		_saved = pending
		return true

	func undo_committed() -> void:
		begin()
		_operations = _saved.duplicate()
		rollback()
		_saved.clear()

var _root: WeakRef
var _commands: Dictionary = {}
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _busy: bool = false


func _init(root: Node) -> void:
	_root = weakref(root)
	register_command("set_property", {"path": TYPE_STRING, "prop": TYPE_STRING, "value": TYPE_NIL}, _set_property)
	# Only this built-in accepts any Variant for value; registered schemas are exact.
	_commands["set_property"]["variant_value"] = true
	register_command("rename_node", {"path": TYPE_STRING, "new_name": TYPE_STRING}, _rename_node)


func register_command(command_name: String, schema: Dictionary, do_fn: Callable) -> bool:
	if _busy or command_name.is_empty() or not do_fn.is_valid():
		return false
	for argument: Variant in schema:
		if typeof(argument) != TYPE_STRING or typeof(schema[argument]) != TYPE_INT:
			return false
		if int(schema[argument]) < TYPE_NIL or int(schema[argument]) >= TYPE_MAX:
			return false
	_commands[command_name] = {"schema": schema.duplicate(), "callback": do_fn, "variant_value": false}
	return true


func execute(command_name: String, args: Dictionary) -> Dictionary:
	if _busy:
		return _error("Command bus is busy")
	if not _commands.has(command_name):
		return _error("Unknown command: " + command_name)
	var entry: Dictionary = _commands[command_name]
	var schema: Dictionary = entry["schema"]
	for argument: Variant in schema:
		if not args.has(argument):
			return _error("Missing argument: " + str(argument))
	for argument: Variant in args:
		if not schema.has(argument):
			return _error("Extra argument: " + str(argument))
		if entry["variant_value"] and argument == "value":
			continue
		if typeof(args[argument]) != int(schema[argument]):
			return _error("Wrong type for argument: " + str(argument))
	var record: Dictionary = {"command": command_name, "args": args.duplicate(true), "callback": entry["callback"]}
	if not _apply(record):
		return _error("Command failed: " + command_name)
	_undo_stack.append(record)
	_redo_stack.clear()
	return {"ok": true, "error": ""}


func undo() -> bool:
	if _busy or _undo_stack.is_empty():
		return false
	_busy = true
	var record: Dictionary = _undo_stack.pop_back()
	record["transaction"].undo_committed()
	record.erase("transaction")
	_redo_stack.append(record)
	_busy = false
	return true


func redo() -> bool:
	if _busy or _redo_stack.is_empty():
		return false
	var record: Dictionary = _redo_stack.back()
	if not _apply(record):
		return false
	_redo_stack.pop_back()
	_undo_stack.append(record)
	return true


func history() -> Array[String]:
	var result: Array[String] = []
	for record: Dictionary in _undo_stack:
		result.append(record["command"])
	return result


func _apply(record: Dictionary) -> bool:
	_busy = true
	var tx := UndoableTransaction.new()
	tx.begin()
	var callback: Callable = record["callback"]
	var result: Variant = callback.call(record["args"].duplicate(true), tx)
	var succeeded: bool = typeof(result) == TYPE_BOOL and result == true
	if succeeded:
		succeeded = tx.commit()
	if not succeeded:
		tx.rollback()
		# Also undo a callback that committed its transaction prematurely.
		tx.undo_committed()
	else:
		record["transaction"] = tx
	_busy = false
	return succeeded


func _resolve(path: String) -> Node:
	var root: Node = _root.get_ref()
	var node_path := NodePath(path)
	if not is_instance_valid(root) or path.is_empty() or node_path.is_absolute() or node_path.get_subname_count() != 0:
		return null
	if ".." in path.split("/"):
		return null
	return root.get_node_or_null(node_path)


func _set_property(args: Dictionary, tx: Transaction) -> bool:
	var target: Node = _resolve(args["path"])
	if target == null:
		return false
	var property_name := StringName(args["prop"])
	var value: Variant = args["value"]
	for info: Dictionary in target.get_property_list():
		if StringName(info["name"]) != property_name:
			continue
		var property_type: int = info["type"]
		if property_type != TYPE_NIL and typeof(value) != property_type:
			if property_type != TYPE_OBJECT or value != null:
				return false
		return tx.set_property(target, property_name, value)
	return false


func _rename_node(args: Dictionary, tx: Transaction) -> bool:
	var target: Node = _resolve(args["path"])
	var new_name: String = args["new_name"]
	if target == null or new_name.is_empty() or new_name == "." or new_name == ".." or new_name.validate_node_name() != new_name:
		return false
	var parent: Node = target.get_parent()
	if parent != null:
		for sibling: Node in parent.get_children():
			if sibling != target and sibling.name == StringName(new_name):
				return false
	return tx.set_property(target, &"name", StringName(new_name))


func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}

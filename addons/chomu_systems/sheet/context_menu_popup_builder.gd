extends RefCounted
class_name ChomuContextMenuPopupBuilder
## Data-driven context commands for hierarchy/asset panels. No scene or rendering is
## needed for validation, activation, or persistence. Popup nodes are created only
## on demand; the caller owns them and must free them with their parent.
## Items: {id: String, label: String, children: Array, disabled: bool,
## visible: bool, checkable: bool, checked: bool, radio_group: String,
## payload: Variant}. A separator is {separator: true, label: String}.
## IDs are globally unique, including submenu IDs. Radio groups are global and
## mutually exclusive. Payload/context should contain serializable data only.
## Input order defines menu order and numeric popup IDs; randomness is not used.

signal command_selected(command_id: String, context: Dictionary, payload: Variant, checked: bool)

const MAX_ITEMS: int = 512
const MAX_DEPTH: int = 16

## Diagnostic for the last failed set_items/load_state operation.
var last_error: String = ""
var _items: Array = []
var _context: Dictionary = {}
var _by_id: Dictionary = {}
var _parents: Dictionary = {}

## Replace the complete menu atomically. Reject malformed/oversized trees.
## Hidden entries remain in state but are omitted from generated popups.
func set_items(items: Array) -> bool:
	last_error = ""
	var candidate: Array = items.duplicate(true)
	var ids: Dictionary = {}
	var parents: Dictionary = {}
	var radios: Dictionary = {}
	var count: Array[int] = [0]
	if not _validate(candidate, "", 0, ids, parents, radios, count):
		return false
	_items = candidate
	_by_id = ids
	_parents = parents
	return true

## Return an isolated snapshot; callers cannot mutate internal state.
func get_items() -> Array:
	return _items.duplicate(true)

## Capture the clicked object/asset selection as plain data, not Node references.
func set_context(context: Dictionary) -> void:
	_context = context.duplicate(true)

func get_context() -> Dictionary:
	return _context.duplicate(true)

## Execute a leaf command. Disabled/hidden ancestors also block execution.
## Checkboxes toggle; radio commands select without toggling off. State changes
## precede the signal, so listeners may immediately save the resulting state.
func activate(command_id: String) -> bool:
	if not _by_id.has(command_id):
		return false
	var item: Dictionary = _by_id[command_id]
	if item.has("children") and not item["children"].is_empty():
		return false
	var cursor: String = command_id
	while cursor != "":
		var ancestor: Dictionary = _by_id[cursor]
		if ancestor.get("disabled", false) or not ancestor.get("visible", true):
			return false
		cursor = _parents[cursor]
	if item.get("checkable", false):
		var group: String = item.get("radio_group", "")
		if group.is_empty():
			item["checked"] = not item.get("checked", false)
		else:
			for other: Dictionary in _by_id.values():
				if other.get("radio_group", "") == group:
					other["checked"] = other["id"] == command_id
	command_selected.emit(command_id, get_context(), _copy_value(item.get("payload")), item.get("checked", false))
	return true

## Versioned plain Dictionary state, including check/radio values and context.
func save_state() -> Dictionary:
	return {"version": 1, "items": get_items(), "context": get_context()}

## Restore atomically. Invalid versions/data leave the previous state intact.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not state.get("items") is Array or not state.get("context") is Dictionary:
		last_error = "Expected version 1, items Array and context Dictionary."
		return false
	if not set_items(state["items"]):
		return false
	set_context(state["context"])
	return true

## Create a PopupMenu snapshot under parent. For a right click (or long press),
## set popup.position to the screen position, then call popup.popup(). Rebuild
## after structural changes. Command activation refreshes visible check marks.
## No nodes are retained by this builder. Null parent returns null.
func build_popup(parent: Node) -> PopupMenu:
	if parent == null:
		return null
	var popup := PopupMenu.new()
	parent.add_child(popup)
	var counter: Array[int] = [0]
	_fill_popup(popup, _items, counter, popup)
	return popup

func _validate(items: Array, parent_id: String, depth: int, ids: Dictionary, parents: Dictionary, radios: Dictionary, count: Array[int]) -> bool:
	if depth > MAX_DEPTH:
		return _fail("Menu exceeds maximum depth.")
	for value: Variant in items:
		count[0] += 1
		if count[0] > MAX_ITEMS or not value is Dictionary:
			return _fail("Menu exceeds item limit or contains a non-Dictionary entry.")
		var item: Dictionary = value
		for key: String in ["separator", "disabled", "visible", "checkable", "checked"]:
			if item.has(key) and not item[key] is bool:
				return _fail("Expected bool: " + key)
		if item.has("label") and not item["label"] is String:
			return _fail("Expected String label.")
		if item.get("separator", false):
			if item.has("id") or item.has("children"):
				return _fail("Separators cannot have IDs or children.")
			continue
		if not item.get("id") is String or str(item.get("id", "")).is_empty():
			return _fail("Commands and submenus need a nonempty String ID.")
		var command_id: String = item["id"]
		if ids.has(command_id):
			return _fail("Duplicate ID: " + command_id)
		if item.has("children") and not item["children"] is Array:
			return _fail("Expected children Array.")
		if not item.get("radio_group", "") is String:
			return _fail("Expected String radio_group.")
		var children: Array = item.get("children", [])
		var checkable: bool = item.get("checkable", false)
		var group: String = item.get("radio_group", "")
		if (checkable and not children.is_empty()) or (not checkable and (item.get("checked", false) or not group.is_empty())):
			return _fail("Only checkable leaves may be checked or belong to radio groups.")
		if not group.is_empty() and item.get("checked", false):
			if radios.has(group):
				return _fail("Multiple checked commands in radio group: " + group)
			radios[group] = true
		ids[command_id] = item
		parents[command_id] = parent_id
		if not children.is_empty() and not _validate(children, command_id, depth + 1, ids, parents, radios, count):
			return false
	return true

func _fail(message: String) -> bool:
	last_error = message
	return false

func _copy_value(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value

func _fill_popup(popup: PopupMenu, items: Array, counter: Array[int], root: PopupMenu) -> void:
	popup.id_pressed.connect(_on_popup_pressed.bind(popup, root))
	for item: Dictionary in items:
		var numeric_id: int = counter[0]
		counter[0] += 1
		if not item.get("visible", true):
			continue
		var label: String = item.get("label", item.get("id", ""))
		if item.get("separator", false):
			popup.add_separator(label, numeric_id)
			continue
		var children: Array = item.get("children", [])
		if not children.is_empty():
			var submenu := PopupMenu.new()
			submenu.name = "Submenu_%d" % numeric_id
			popup.add_child(submenu)
			_fill_popup(submenu, children, counter, root)
			popup.add_submenu_item(label, String(submenu.name), numeric_id)
		elif not str(item.get("radio_group", "")).is_empty():
			popup.add_radio_check_item(label, numeric_id)
		elif item.get("checkable", false):
			popup.add_check_item(label, numeric_id)
		else:
			popup.add_item(label, numeric_id)
		var index: int = popup.item_count - 1
		popup.set_item_metadata(index, item["id"])
		popup.set_item_disabled(index, item.get("disabled", false))
		popup.set_item_checked(index, item.get("checked", false))

func _on_popup_pressed(numeric_id: int, popup: PopupMenu, root: PopupMenu) -> void:
	var index: int = popup.get_item_index(numeric_id)
	if index < 0:
		return
	var command_id: Variant = popup.get_item_metadata(index)
	if command_id is String and activate(command_id) and is_instance_valid(root):
		_refresh_checks(root)

func _refresh_checks(popup: PopupMenu) -> void:
	for index: int in popup.item_count:
		var command_id: Variant = popup.get_item_metadata(index)
		if command_id is String and _by_id.has(command_id):
			popup.set_item_checked(index, _by_id[command_id].get("checked", false))
	for child: Node in popup.get_children():
		if child is PopupMenu:
			_refresh_checks(child)

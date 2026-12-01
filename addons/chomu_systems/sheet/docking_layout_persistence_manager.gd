extends RefCounted
class_name ChomuDockingLayoutPersistenceManager
## Renderer-independent docking persistence. An ImGui/UI adapter captures this data
## and applies build_restore_plan(); this class never creates controls or dock IDs.
## State: {version: 1, root: Node, floating: {panel_id: [x,y,w,h]}, hidden: [id]}.
## Node is {} (empty root only), {type:"tabs", panels:[id], active:id}, or
## {type:"split", axis:"horizontal"|"vertical", ratio:0..1, first:Node, second:Node}.
## Horizontal divides left/right; vertical divides top/bottom. Floating rectangles
## use viewport-relative coordinates in [0,1]. Every panel ID occurs exactly once.
## Hidden IDs preserve closed panels. IDs are stable, nonempty application strings.

signal layout_changed

const VERSION: int = 1
const MAX_PANELS: int = 256
const MAX_DEPTH: int = 32
const MAX_FILE_BYTES: int = 262144

var _layout: Dictionary = {"version": VERSION, "root": {}, "floating": {}, "hidden": []}

## Return an owned snapshot containing JSON-safe values only.
func save_state() -> Dictionary:
	return _layout.duplicate(true)

## Validate and atomically replace state. Unknown fields are discarded; malformed
## or future versions return false without changing state or emitting a signal.
func load_state(state: Dictionary) -> bool:
	if not _number(state.get("version")) or float(state["version"]) != float(VERSION):
		return false
	var seen: Dictionary = {}
	var root = state.get("root")
	if not root is Dictionary or not _validate_node(root, seen, 0, true):
		return false
	var floating = state.get("floating")
	var hidden = state.get("hidden")
	if not floating is Dictionary or not hidden is Array:
		return false
	for panel_id in floating:
		if not _claim_id(panel_id, seen) or not _valid_rect(floating[panel_id]):
			return false
	for panel_id in hidden:
		if not _claim_id(panel_id, seen):
			return false
	var clean_floating: Dictionary = {}
	var floating_ids: Array = floating.keys()
	floating_ids.sort()
	for panel_id in floating_ids:
		var rect: Array = floating[panel_id]
		clean_floating[panel_id] = [float(rect[0]), float(rect[1]), float(rect[2]), float(rect[3])]
	var clean_hidden: Array = hidden.duplicate()
	clean_hidden.sort()
	var next: Dictionary = {"version": VERSION, "root": _copy_node(root), "floating": clean_floating, "hidden": clean_hidden}
	if next != _layout:
		_layout = next
		layout_changed.emit()
	return true

## Forget the saved arrangement. Emits only when state actually changes.
func clear() -> void:
	load_state({"version": VERSION, "root": {}, "floating": {}, "hidden": []})

## Select a docked tab by stable ID. Returns false for hidden/floating/unknown IDs.
func set_active_panel(panel_id: String) -> bool:
	var tabs: Dictionary = _find_tabs(_layout["root"], panel_id)
	if tabs.is_empty():
		return false
	if tabs["active"] != panel_id:
		tabs["active"] = panel_id
		layout_changed.emit()
	return true

## Build a transient restore plan without altering saved state. Missing panels
## are pruned, empty branches removed, and single-child splits collapsed. New
## available IDs appear in sorted `unplaced` for the adapter's default docking.
## Floating rects become Rect2 pixels, constrained to the supplied viewport.
## Invalid viewports return {}. Tab order and split ratios remain deterministic.
func build_restore_plan(available_panels: PackedStringArray, viewport: Rect2) -> Dictionary:
	if not viewport.position.is_finite() or not viewport.size.is_finite() or viewport.size.x <= 0.0 or viewport.size.y <= 0.0:
		return {}
	var available: Dictionary = {}
	for panel_id in available_panels:
		if not panel_id.is_empty():
			available[panel_id] = true
	var used: Dictionary = {}
	var root: Dictionary = _prune(_layout["root"], available, used)
	var floating: Dictionary = {}
	for panel_id in _layout["floating"]:
		if available.has(panel_id):
			used[panel_id] = true
			var rect: Array = _layout["floating"][panel_id]
			floating[panel_id] = Rect2(viewport.position + Vector2(rect[0], rect[1]) * viewport.size, Vector2(rect[2], rect[3]) * viewport.size)
	var hidden: Array = []
	for panel_id in _layout["hidden"]:
		if available.has(panel_id):
			used[panel_id] = true
			hidden.append(panel_id)
	var unplaced: Array = []
	for panel_id in available:
		if not used.has(panel_id):
			unplaced.append(panel_id)
	unplaced.sort()
	return {"root": root, "floating": floating, "hidden": hidden, "unplaced": unplaced}

## Persist a JSON snapshot with FileAccess. Returns a Godot Error code.
func save_to_file(path: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(save_state()))
	file.flush()
	var result: Error = file.get_error()
	file.close()
	return result

## Read bounded JSON input and validate it atomically. Corrupt/oversized files
## return ERR_INVALID_DATA; filesystem errors retain their FileAccess error code.
func load_from_file(path: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	if file.get_length() > MAX_FILE_BYTES:
		file.close()
		return ERR_INVALID_DATA
	var contents: String = file.get_as_text()
	file.close()
	var parser: JSON = JSON.new()
	if parser.parse(contents) != OK:
		return ERR_INVALID_DATA
	var data = parser.data
	if not data is Dictionary:
		return ERR_INVALID_DATA
	return OK if load_state(data) else ERR_INVALID_DATA

func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

func _claim_id(value: Variant, seen: Dictionary) -> bool:
	if not value is String or value.is_empty() or value.length() > 256 or seen.has(value) or seen.size() >= MAX_PANELS:
		return false
	seen[value] = true
	return true

func _validate_node(node: Dictionary, seen: Dictionary, depth: int, allow_empty: bool) -> bool:
	if depth > MAX_DEPTH:
		return false
	if node.is_empty():
		return allow_empty
	match node.get("type"):
		"tabs":
			var panels = node.get("panels")
			if not panels is Array or panels.is_empty():
				return false
			for panel_id in panels:
				if not _claim_id(panel_id, seen):
					return false
			return node.get("active") is String and panels.has(node["active"])
		"split":
			var ratio = node.get("ratio")
			if not _number(ratio) or float(ratio) <= 0.0 or float(ratio) >= 1.0:
				return false
			if node.get("axis") != "horizontal" and node.get("axis") != "vertical":
				return false
			var first = node.get("first")
			var second = node.get("second")
			return first is Dictionary and second is Dictionary and _validate_node(first, seen, depth + 1, false) and _validate_node(second, seen, depth + 1, false)
	return false

func _valid_rect(value: Variant) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for component in value:
		if not _number(component):
			return false
	return value[0] >= 0.0 and value[1] >= 0.0 and value[2] > 0.0 and value[3] > 0.0 and value[0] + value[2] <= 1.0 and value[1] + value[3] <= 1.0

func _copy_node(node: Dictionary) -> Dictionary:
	if node.is_empty():
		return {}
	if node["type"] == "tabs":
		return {"type": "tabs", "panels": node["panels"].duplicate(), "active": node["active"]}
	return {"type": "split", "axis": node["axis"], "ratio": float(node["ratio"]), "first": _copy_node(node["first"]), "second": _copy_node(node["second"])}

func _find_tabs(node: Dictionary, panel_id: String) -> Dictionary:
	if node.is_empty():
		return {}
	if node["type"] == "tabs":
		return node if node["panels"].has(panel_id) else {}
	var found: Dictionary = _find_tabs(node["first"], panel_id)
	return found if not found.is_empty() else _find_tabs(node["second"], panel_id)

func _prune(node: Dictionary, available: Dictionary, used: Dictionary) -> Dictionary:
	if node.is_empty():
		return {}
	if node["type"] == "tabs":
		var panels: Array = []
		for panel_id in node["panels"]:
			if available.has(panel_id):
				panels.append(panel_id)
				used[panel_id] = true
		if panels.is_empty():
			return {}
		return {"type": "tabs", "panels": panels, "active": node["active"] if panels.has(node["active"]) else panels[0]}
	var first: Dictionary = _prune(node["first"], available, used)
	var second: Dictionary = _prune(node["second"], available, used)
	if first.is_empty():
		return second
	if second.is_empty():
		return first
	return {"type": "split", "axis": node["axis"], "ratio": node["ratio"], "first": first, "second": second}

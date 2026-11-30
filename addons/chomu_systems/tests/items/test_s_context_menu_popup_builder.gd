extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/context_menu_popup_builder.gd")

func run(t: Node) -> void:
	var builder := Impl.new()
	var source: Array = [
		{"id": "asset", "label": "Asset", "children": [
			{"id": "open", "label": "Open", "payload": {"operation": "open"}},
			{"separator": true},
			{"id": "favorite", "label": "Favorite", "checkable": true},
			{"id": "small", "checkable": true, "radio_group": "view", "checked": true},
			{"id": "large", "checkable": true, "radio_group": "view"}
		]},
		{"id": "locked", "disabled": true, "children": [{"id": "delete"}]},
		{"id": "hidden", "visible": false, "children": [{"id": "secret"}]}
	]
	t.check("S-72 accepts hierarchical data", builder.set_items(source), builder.last_error)
	source[0]["children"][0]["id"] = "tampered"
	var snapshot: Array = builder.get_items()
	snapshot[0]["children"].clear()
	t.check("S-72 isolates input and snapshots", builder.get_items()[0]["children"].size() == 5 and builder.activate("open"))
	var events: Array = []
	builder.command_selected.connect(func(command_id: String, context: Dictionary, payload: Variant, checked: bool) -> void:
		events.append({"id": command_id, "context": context, "payload": payload, "checked": checked})
	)
	var context: Dictionary = {"selection": ["res://models/tree.tscn"], "panel": "assets"}
	builder.set_context(context)
	context["selection"].clear()
	builder.activate("open")
	var event: Dictionary = events[0]
	var emitted_ok: bool = event["id"] == "open" and event["payload"]["operation"] == "open" and event["context"]["selection"].size() == 1
	event["context"]["selection"].clear()
	event["payload"]["operation"] = "changed"
	t.check("S-72 emits isolated command context and payload", emitted_ok and builder.get_context()["selection"].size() == 1 and builder.get_items()[0]["children"][0]["payload"]["operation"] == "open")
	var before_events: int = events.size()
	var blocked: bool = not builder.activate("delete") and not builder.activate("secret") and not builder.activate("asset") and not builder.activate("missing")
	t.check("S-72 blocks inaccessible commands and submenu activation", blocked and events.size() == before_events)
	builder.activate("favorite")
	var first_checked: bool = events.back()["checked"]
	builder.activate("favorite")
	builder.activate("large")
	builder.activate("large")
	var leaves: Array = builder.get_items()[0]["children"]
	t.check("S-72 toggles checkboxes and selects radios exclusively", first_checked and not leaves[2].get("checked", false) and not leaves[3]["checked"] and leaves[4]["checked"])
	var saved: Dictionary = builder.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(saved))
	t.check("S-72 persists state through JSON dictionary round trip", restored.load_state(decoded) and restored.save_state() == saved, restored.last_error)
	var invalid: Array = [{"id": "duplicate"}, {"id": "duplicate"}]
	var invalid_radios: Array = [{"id": "a", "checkable": true, "radio_group": "g", "checked": true}, {"id": "b", "checkable": true, "radio_group": "g", "checked": true}]
	var rejects: bool = not restored.set_items(invalid) and not restored.set_items(invalid_radios) and not restored.load_state({"version": 2, "items": [], "context": {}}) and not restored.set_items([{"id": "bad", "disabled": "yes"}])
	t.check("S-72 rejects invalid updates atomically", rejects and restored.save_state() == saved)
	var oversized: Array = []
	for index: int in Impl.MAX_ITEMS + 1:
		oversized.append({"id": str(index)})
	var deep: Array = [{"id": "bottom"}]
	for index: int in Impl.MAX_DEPTH + 1:
		deep = [{"id": "level_%d" % index, "children": deep}]
	t.check("S-72 bounds memory and recursion", not restored.set_items(oversized) and not restored.set_items(deep) and restored.save_state() == saved)
	var popup: PopupMenu = builder.build_popup(t)
	var submenu: PopupMenu = popup.get_node(NodePath(popup.get_item_submenu(0))) as PopupMenu
	var layout_ok: bool = popup.item_count == 2 and popup.is_item_disabled(1) and submenu.item_count == 5 and submenu.is_item_separator(1) and submenu.is_item_checkable(2) and submenu.is_item_radio_checkable(4) and submenu.is_item_checked(4)
	t.check("S-72 builds real PopupMenu hierarchy without rendering", layout_ok)
	submenu.id_pressed.emit(submenu.get_item_id(2))
	submenu.id_pressed.emit(submenu.get_item_id(3))
	t.check("S-72 popup signals dispatch commands and refresh checks", submenu.is_item_checked(2) and submenu.is_item_checked(3) and not submenu.is_item_checked(4) and events.back()["id"] == "small")
	popup.free()

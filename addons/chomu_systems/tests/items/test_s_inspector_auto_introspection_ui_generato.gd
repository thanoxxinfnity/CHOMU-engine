extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/inspector_auto_introspection_ui_generato.gd")

class DemoComponent:
	extends RefCounted
	@export var speed: float = 3.5
	@export var title: String = "Pilot"
	@export var enabled: bool = true
	@export var hidden_value: int = 9
	var _internal: int = 4

	func _get_property_list() -> Array[Dictionary]:
		return [
			{"name": "locked", "type": TYPE_INT, "usage": PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY}
		]

	func _get(property_name: StringName) -> Variant:
		if property_name == &"locked":
			return 11
		return null

func run(t: Node) -> void:
	var component := DemoComponent.new()
	var generator := Impl.new()
	var fields: Array[Dictionary] = generator.generate_fields(component)
	t.check("S-101 generated editor fields", fields.size() == 4, str(fields.size()))
	t.check("S-101 fields are deterministically sorted", fields[0]["name"] == "enabled" and fields[1]["name"] == "hidden_value" and fields[2]["name"] == "speed" and fields[3]["name"] == "title")
	var update: Dictionary = generator.apply_values(component, {"speed": 7.25, "title": "Scout", "missing": 1, "enabled": 3})
	t.check("S-101 applies matching values", update["applied"].size() == 2 and component.speed == 7.25 and component.title == "Scout")
	t.check("S-101 rejects unknown and wrong type values", update["rejected"].size() == 2)
	generator.set_include_read_only(true)
	var with_read_only: Array[Dictionary] = generator.generate_fields(component)
	t.check("S-101 can include read-only fields", with_read_only.size() == 5 and with_read_only[2]["name"] == "locked")
	var saved: Dictionary = generator.save_state()
	generator.set_sort_fields(false)
	t.check("S-101 restores saved configuration", generator.load_state(saved) and generator.save_state()["sort_fields"] == true)
	t.check("S-101 rejects incompatible state", not generator.load_state({"version": 999}))

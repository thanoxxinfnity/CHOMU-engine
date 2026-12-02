extends RefCounted
class_name ChomuInspectorAutoIntrospectionUiGenerato

signal fields_generated(fields: Array)

const STATE_VERSION: int = 1

var _include_read_only: bool = false
var _sort_fields: bool = true

## Builds a data-only inspector model from an object's editor-visible properties.
## Each field includes name, type, hint, hint_string, usage, value, and editable.
## Group and subgroup markers are carried forward as the field's section name.
func generate_fields(component: Object) -> Array[Dictionary]:
	var fields: Array[Dictionary] = []
	if component == null:
		fields_generated.emit(fields)
		return fields
	var section: String = ""
	for item in component.get_property_list():
		var property: Dictionary = item
		var usage: int = int(property.get("usage", 0))
		var property_name: String = str(property.get("name", ""))
		if (usage & PROPERTY_USAGE_GROUP) != 0 or (usage & PROPERTY_USAGE_SUBGROUP) != 0:
			section = str(property.get("name", ""))
			continue
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		if property_name.is_empty() or property_name.begins_with("_") or property_name == "script" or property_name == "Built-in script":
			continue
		var editable: bool = (usage & PROPERTY_USAGE_READ_ONLY) == 0
		if not editable and not _include_read_only:
			continue
		fields.append({
			"name": property_name,
			"type": int(property.get("type", TYPE_NIL)),
			"hint": int(property.get("hint", PROPERTY_HINT_NONE)),
			"hint_string": str(property.get("hint_string", "")),
			"usage": usage,
			"section": section,
			"value": _copy_value(component.get(property_name)),
			"editable": editable
		})
	if _sort_fields:
		fields.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return str(a["name"]) < str(b["name"])
		)
	fields_generated.emit(fields)
	return fields

## Applies a map of property names to values. Returns applied and rejected names.
## Values must match the reflected Variant type; unknown and read-only properties are rejected.
func apply_values(component: Object, values: Dictionary) -> Dictionary:
	var result: Dictionary = {"applied": [], "rejected": []}
	if component == null:
		for key in values:
			result["rejected"].append(str(key))
		return result
	var metadata: Dictionary = {}
	for item in component.get_property_list():
		var property: Dictionary = item
		metadata[str(property.get("name", ""))] = property
	for key in values:
		var property_name: String = str(key)
		if not metadata.has(property_name):
			result["rejected"].append(property_name)
			continue
		var property: Dictionary = metadata[property_name]
		var usage: int = int(property.get("usage", 0))
		var current: Variant = component.get(property_name)
		var incoming: Variant = values[key]
		if (usage & PROPERTY_USAGE_EDITOR) == 0 or (usage & PROPERTY_USAGE_READ_ONLY) != 0 or typeof(current) != typeof(incoming):
			result["rejected"].append(property_name)
			continue
		component.set(property_name, _copy_value(incoming))
		result["applied"].append(property_name)
	return result

## Sets whether reflected read-only fields are included in generated models.
func set_include_read_only(enabled: bool) -> void:
	_include_read_only = enabled

## Sets stable alphabetical ordering for generated fields.
func set_sort_fields(enabled: bool) -> void:
	_sort_fields = enabled

## Returns the generator's configuration in a versioned Dictionary.
func save_state() -> Dictionary:
	return {
		"version": STATE_VERSION,
		"include_read_only": _include_read_only,
		"sort_fields": _sort_fields
	}

## Restores configuration from save_state(). Unknown versions are rejected.
func load_state(state: Dictionary) -> bool:
	if int(state.get("version", -1)) != STATE_VERSION:
		return false
	_include_read_only = bool(state.get("include_read_only", false))
	_sort_fields = bool(state.get("sort_fields", true))
	return true

func _copy_value(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	return value

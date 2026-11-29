extends RefCounted
class_name ChomuSceneQuery
## Queries the root itself and its descendants, in scene order.
## Comma-separated terms are ANDed. Errors clear results and set last_error.

var last_error: String = ""

func query(root: Node, expr: String) -> Array[Node]:
	last_error = ""
	var results: Array[Node] = []
	var terms: Array[Dictionary] = []
	for raw_term in expr.split(",", true):
		var term: Dictionary = _parse_term(raw_term.strip_edges())
		if not last_error.is_empty():
			return results
		terms.append(term)
	if not is_instance_valid(root):
		last_error = "Query root must be a valid Node."
		return results
	_visit(root, terms, results)
	return results

func run_console_line(root: Node, line: String) -> String:
	var results: Array[Node] = query(root, line)
	if not last_error.is_empty():
		return "Error: " + last_error
	var lines: PackedStringArray = PackedStringArray(["%d node(s)" % results.size()])
	for node in results:
		lines.append(str(node.get_path()) if node.is_inside_tree() else str(root.get_path_to(node)))
	return "\n".join(lines)

func _parse_term(term: String) -> Dictionary:
	if term.begins_with("group:") or term.begins_with("!group:"):
		var negated: bool = term.begins_with("!")
		var group_name: String = term.substr(7 if negated else 6).strip_edges()
		if not group_name.is_empty():
			return {"kind": "group", "key": group_name, "negated": negated}
	elif term.begins_with("has:"):
		var property_key: String = term.substr(4).strip_edges()
		if property_key.is_valid_identifier():
			return {"kind": "has", "key": property_key}
	elif term.begins_with("meta:"):
		var assignment: PackedStringArray = term.substr(5).split("=", true)
		if assignment.size() == 2:
			var meta_key: String = assignment[0].strip_edges()
			var meta_value: String = assignment[1].strip_edges()
			if meta_key.is_valid_identifier() and not meta_value.is_empty():
				return {"kind": "meta", "key": meta_key, "value": meta_value}
	elif term.begins_with("name~"):
		var pattern: String = term.substr(5).strip_edges()
		if not pattern.is_empty():
			return {"kind": "name", "value": pattern}
	elif term.begins_with("prop:"):
		var comparison := RegEx.new()
		comparison.compile("^prop:([A-Za-z_][A-Za-z0-9_]*)\\s*([<>=])\\s*(.+)$")
		var found: RegExMatch = comparison.search(term)
		if found != null:
			var number_text: String = found.get_string(3).strip_edges()
			if number_text.is_valid_float() and is_finite(number_text.to_float()):
				return {"kind": "prop", "key": found.get_string(1), "op": found.get_string(2), "value": number_text.to_float()}
	elif term.is_valid_identifier():
		return {"kind": "class", "key": term}
	last_error = "Invalid query term: '%s'" % term
	return {}

func _visit(node: Node, terms: Array[Dictionary], results: Array[Node]) -> void:
	var matches_all: bool = true
	for term in terms:
		if not _matches(node, term):
			matches_all = false
			break
	if matches_all:
		results.append(node)
	for child in node.get_children():
		_visit(child, terms, results)

func _has_property(node: Node, property_key: String) -> bool:
	for property_info in node.get_property_list():
		if str(property_info["name"]) == property_key:
			return true
	return false

func _matches(node: Node, term: Dictionary) -> bool:
	var property_key: String = term.get("key", "")
	match term["kind"]:
		"class":
			return node.is_class(property_key)
		"group":
			return node.is_in_group(property_key) != bool(term["negated"])
		"has":
			return node.has_meta(property_key) or _has_property(node, property_key)
		"meta":
			return node.has_meta(property_key) and str(node.get_meta(property_key)) == term["value"]
		"name":
			return str(node.name).match(term["value"])
		"prop":
			if not _has_property(node, property_key):
				return false
			var value: Variant = node.get(property_key)
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				return false
			match term["op"]:
				"<":
					return float(value) < float(term["value"])
				">":
					return float(value) > float(term["value"])
				"=":
					return float(value) == float(term["value"])
	return false

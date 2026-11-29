extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/scene_query.gd")

class HealthNode:
	extends Node3D
	var health: float = 100.0

func run(t: Node) -> void:
	var console := Impl.new()
	var root := Node.new()
	root.name = "QueryFixture"
	t.add_child(root)
	var wraith_one := HealthNode.new()
	wraith_one.name = "Wraith_01"
	wraith_one.health = 25.0
	root.add_child(wraith_one)
	wraith_one.add_to_group("enemies")
	wraith_one.set_meta("faction", "red")
	var wraith_two := HealthNode.new()
	wraith_two.name = "Wraith_02"
	wraith_two.health = 75.0
	root.add_child(wraith_two)
	wraith_two.add_to_group("enemies")
	wraith_two.add_to_group("dead")
	wraith_two.set_meta("faction", "red")
	var guard := HealthNode.new()
	guard.name = "Guard"
	guard.health = 50.0
	wraith_one.add_child(guard)
	guard.add_to_group("enemies")
	var healer := HealthNode.new()
	healer.name = "Healer"
	root.add_child(healer)
	var decoration := Node3D.new()
	decoration.name = "Decoration"
	decoration.set_meta("health", 10)
	root.add_child(decoration)

	t.check("F-24 Class and recursive traversal", console.query(root, "Node3D").size() == 5 and console.query(root, "Node").size() == 6, "Includes root and nested descendants using is_class")
	t.check("F-24 Group", console.query(root, "group:enemies").size() == 3, "Three enemies")
	t.check("F-24 Negation and comparison", console.query(root, "group:enemies, !group:dead, prop:health<50") == [wraith_one], "Only living low-health enemy")
	t.check("F-24 Property or metadata existence", console.query(root, "has:health").size() == 5 and console.query(root, "has:missing").is_empty(), "Four real properties and one metadata entry")
	t.check("F-24 Metadata equality", console.query(root, "meta:faction=red") == [wraith_one, wraith_two] and console.query(root, "meta:faction=blue").is_empty(), "Matches existing metadata values")
	t.check("F-24 Name glob", console.query(root, "name~Wraith*") == [wraith_one, wraith_two], "String.match glob")
	t.check("F-24 Numeric operators", console.query(root, "prop:health=50") == [guard] and console.query(root, "prop:health>75") == [healer] and console.query(root, "prop:name=50").is_empty() and console.query(root, "prop:health<2.6e1") == [wraith_one], "Equality, greater-than, exponent, and exclusion of metadata/non-numbers")
	t.check("F-24 Combined terms", console.query(root, " Node3D, group:enemies, meta:faction=red, name~Wraith*, prop:health>50 ") == [wraith_two], "All comma-separated terms must match")
	var rejects_malformed: bool = true
	for bad_expr in ["", "Node,", "group:", "!group:", "has:", "meta:faction", "name~", "prop:health<=50", "prop:health=oops", "Node, invalid:term"]:
		if not console.query(root, bad_expr).is_empty() or console.last_error.is_empty():
			rejects_malformed = false
	t.check("F-24 Parse errors", rejects_malformed and console.run_console_line(root, "prop:").begins_with("Error: "), "Malformed terms return no results and explain the error")
	var output: String = console.run_console_line(root, "name~Wraith*")
	t.check("F-24 Console output and error reset", output == "2 node(s)\n%s\n%s" % [wraith_one.get_path(), wraith_two.get_path()] and console.last_error.is_empty() and console.run_console_line(root, "name~Absent*") == "0 node(s)", "Count, node paths, zero results, and cleared errors")
	root.free()

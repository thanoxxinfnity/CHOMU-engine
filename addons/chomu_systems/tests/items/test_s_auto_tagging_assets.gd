extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/auto_tagging_assets.gd")

func run(t: Node) -> void:
	var system := Impl.new(42)
	
	# Setup rules
	var rule_wood := Impl.TagRule.new("material_wood", "wood", {}, 1.0)
	var rule_metal := Impl.TagRule.new("material_metal", "metal", {}, 1.0)
	var rule_heavy := Impl.TagRule.new("weight_heavy", "", {"mass": "high"}, 2.0)
	var rule_prop := Impl.TagRule.new("type_prop", "props/", {"static": true}, 0.5)
	
	system.add_rule(rule_wood)
	system.add_rule(rule_metal)
	system.add_rule(rule_heavy)
	system.add_rule(rule_prop)

	# Test 1: Simple path match
	var tags1: Array[String] = system.tag_asset("res://assets/wood_table.tres")
	t.check("S-62 Path match", "material_wood" in tags1, "Should tag wood based on path")

	# Test 2: Property match
	var tags2: Array[String] = system.tag_asset("res://assets/generic_box.tres", {"mass": "high"})
	t.check("S-62 Property match", "weight_heavy" in tags2, "Should tag heavy based on properties")

	# Test 3: Combined match and weighting
	var tags3: Array[String] = system.tag_asset("res://assets/props/wood_beam.tres", {"mass": "high", "static": true})
	t.check("S-62 Combined match", tags3.size() == 3, "Should match multiple rules")
	t.check("S-62 Weight sorting", tags3[0] == "weight_heavy", "Highest weight should be first")

	# Test 4: State persistence
	var state := system.save_state()
	var system2 := Impl.new()
	system2.load_state(state)
	
	var tags4: Array[String] = system2.get_tags_for_asset("res://assets/props/wood_beam.tres")
	t.check("S-62 Save/Load state", tags4.size() == 3 and tags4[0] == "weight_heavy", "State should persist tags and rules")

	# Test 5: Determinism
	var system_a := Impl.new(100)
	var system_b := Impl.new(100)
	
	system_a.add_rule(Impl.TagRule.new("tag_B", "test", {}, 1.0))
	system_a.add_rule(Impl.TagRule.new("tag_A", "test", {}, 1.0))
	system_b.add_rule(Impl.TagRule.new("tag_B", "test", {}, 1.0))
	system_b.add_rule(Impl.TagRule.new("tag_A", "test", {}, 1.0))
	
	var res_a: Array[String] = system_a.tag_asset("test_asset")
	var res_b: Array[String] = system_b.tag_asset("test_asset")
	t.check("S-62 Determinism", res_a == res_b, "Same seed and rules should produce identical tag order")

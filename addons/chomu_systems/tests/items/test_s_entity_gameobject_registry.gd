extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/entity_gameobject_registry.gd")

func run(t: Node) -> void:
	var reg := Impl.new()
	
	# Test 1: Basic Registration and Retrieval
	var node_a = Node3D.new()
	t.add_child(node_a)
	reg.register_entity(101, "enemy", node_a)
	
	var ent = reg.get_entity(101)
	t.check("S-88 registration", ent != null and ent.type == "enemy", "Entity should be registered with correct type")
	t.check("S-88 node link", ent.node == node_a, "Entity should link to the provided node")
	
	# Test 2: Type Indexing
	reg.register_entity(102, "enemy")
	reg.register_entity(201, "pickup")
	
	var enemies = reg.get_entities_by_type("enemy")
	t.check("S-88 type query", enemies.size() == 2, "Should find exactly 2 enemies")
	
	# Test 3: Tagging System
	reg.add_tag(101, "boss")
	reg.add_tag(102, "minion")
	reg.add_tag(201, "gold")
	
	t.check("S-88 tag check", reg.has_tag(101, "boss"), "Entity 101 should have boss tag")
	t.check("S-88 tag query", reg.get_entities_with_tag("gold").size() == 1, "Should find 1 gold entity")
	
	# Test 4: Unregistration
	reg.unregister_entity(102)
	t.check("S-88 unregister", reg.get_entity(102) == null, "Entity 102 should be gone")
	t.check("S-88 type index cleanup", reg.get_entities_by_type("enemy").size() == 1, "Enemy count should decrease")
	
	# Test 5: Save/Load State
	var state = reg.save_state()
	var reg2 := Impl.new()
	
	# Create a dummy node map for loading
	var node_map = { 101: node_a }
	reg2.load_state(state, node_map)
	
	var ent2 = reg2.get_entity(101)
	t.check("S-88 load state", ent2 != null and ent2.type == "enemy", "Loaded entity should retain type")
	t.check("S-88 load tags", ent2.tags.has("boss"), "Loaded entity should retain tags")
	t.check("S-88 load node", ent2.node == node_a, "Loaded entity should be re-linked to node via map")
	
	# Cleanup
	node_a.queue_free()

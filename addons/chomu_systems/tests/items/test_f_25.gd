extends RefCounted
const Impl := preload("res://addons/chomu_systems/tools/embedding_search.gd")

func run(t: Node) -> void:
	var vector := Impl.embed("basement flickering light")
	var magnitude := 0.0
	for value in vector:
		magnitude += value * value
	t.check("F-25 embedding dimension and normalization", vector.size() == 256 and absf(sqrt(magnitude) - 1.0) < 0.00001, "256 dimensions, unit L2 norm")
	t.check("F-25 deterministic tokenization", vector == Impl.embed("BASEMENT, flickering LIGHT!") and vector == Impl.embed("light basement flickering"), "Case, punctuation and word order preserve features")
	var empty_vector := Impl.embed("   ! ")
	var zero_norm := 0.0
	for value in empty_vector:
		zero_norm += value * value
	var index := Impl.new()
	t.check("F-25 empty inputs and limits", zero_norm == 0.0 and index.search("light").is_empty() and index.brute_force("light").is_empty(), "Empty embeddings are finite zero vectors; empty index has no hits")
	index.add("basement", "basement flickering light")
	index.add("kitchen", "kitchen lamp")
	index.add("attic", "attic door")
	var hits := index.search("flickering lights in the basement")
	t.check("F-25 natural query ranks basement first", hits.size() == 3 and hits[0]["id"] == "basement", str(hits))
	var ordered := true
	var seen: Dictionary = {}
	var previous := 2.0
	for hit in hits:
		var score: float = hit["score"]
		ordered = ordered and score <= previous and score >= -1.0 and score <= 1.0 and not seen.has(hit["id"])
		previous = score
		seen[hit["id"]] = true
	t.check("F-25 unique sorted cosine hits", ordered and hits == index.brute_force("flickering lights in the basement"), "Small connected graph agrees with exhaustive ranking")
	t.check("F-25 k boundaries", index.search("light", 0).is_empty() and index.search("light", -1).is_empty() and index.brute_force("light", -2).is_empty() and index.search("light", 1).size() == 1 and index.brute_force("light", 99).size() == 3, "No placeholders or negative slicing")

	var corpus := Impl.new()
	var rooms: Array[String] = ["basement", "kitchen", "attic", "garage", "bedroom", "hallway", "garden", "office"]
	var objects: Array[String] = ["light", "lamp", "door", "window", "table", "chair", "switch", "cabinet"]
	var states: Array[String] = ["flickering", "broken", "wooden", "bright", "dusty", "red", "open", "locked"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 25047
	for i in range(96):
		var description := "%s %s %s object%d" % [rooms[rng.randi_range(0, 7)], states[rng.randi_range(0, 7)], objects[rng.randi_range(0, 7)], i]
		corpus.add(i, description)
	var bounded := true
	var reciprocal := true
	for i in range(corpus._nodes.size()):
		var record = corpus._nodes[i]
		bounded = bounded and record.neighbors.size() <= Impl.M
		var neighbor_set: Dictionary = {}
		for neighbor_idx in record.neighbors:
			reciprocal = reciprocal and neighbor_idx != i and not neighbor_set.has(neighbor_idx) and corpus._nodes[neighbor_idx].neighbors.has(i)
			neighbor_set[neighbor_idx] = true
	t.check("F-25 graph bounded and bidirectional", bounded and reciprocal, "96 insertions, M=8, no duplicate or self edges")
	var agreements := 0
	for i in range(20):
		var query := "%s %s in the %s" % [states[rng.randi_range(0, 7)], objects[rng.randi_range(0, 7)], rooms[rng.randi_range(0, 7)]]
		var approximate := corpus.search(query, 1)
		var exact := corpus.brute_force(query, 1)
		if not approximate.is_empty() and approximate[0]["id"] == exact[0]["id"]:
			agreements += 1
	t.check("F-25 approximate top-1 recall", agreements >= 18, "%d/20 seeded random queries over 96 objects" % agreements)

	var root := Node.new()
	root.name = "Basement"
	var light := Node3D.new()
	light.name = "Fixture"
	light.add_to_group("flickering_lights")
	light.set_meta("description", "basement flickering light")
	root.add_child(light)
	var door := Node.new()
	door.name = "AtticDoor"
	root.add_child(door)
	var scene_index := Impl.new()
	scene_index.index_scene(null)
	scene_index.index_scene(root)
	var scene_hits := scene_index.search("flickering lights in the basement", 1)
	var includes_all_fields := scene_index._nodes.size() == 3
	var expected := Impl.embed("Fixture Node3D flickering_lights basement flickering light")
	includes_all_fields = includes_all_fields and scene_index._nodes[1].vector == expected
	t.check("F-25 scene traversal and fields", includes_all_fields, "Every node includes name, class, groups and description")
	t.check("F-25 scene result is a usable handle", scene_hits.size() == 1 and instance_from_id(scene_hits[0]["id"]) == light, "Instance ID resolves to basement fixture")
	root.free()

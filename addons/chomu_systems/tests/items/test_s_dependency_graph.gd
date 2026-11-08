extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/dependency_graph.gd")

func run(t: Node) -> void:
	var graph := Impl.new()
	
	# F-80-1: Basic dependency addition and retrieval
	graph.add_dependency("A", "B")
	graph.add_dependency("B", "C")
	var deps_a := graph.get_dependencies_recursive("A")
	t.check("F-80-1 recursive deps", deps_a.size() == 2, "A should depend on B and C")
	t.check("F-80-1 contains B", "B" in deps_a, "A's deps should contain B")
	t.check("F-80-1 contains C", "C" in deps_a, "A's deps should contain C")
	
	# F-80-2: Reverse dependency (dependents)
	var dependents_c := graph.get_dependents_recursive("C")
	t.check("F-80-2 recursive dependents", dependents_c.size() == 2, "C should be depended on by A and B")
	t.check("F-80-2 contains A", "A" in dependents_c, "C's dependents should contain A")
	
	# F-80-3: Topological Sort (Linear)
	# A -> B -> C. Sort should be [C, B, A] (dependencies first)
	var sorted := graph.get_topological_sort()
	t.check("F-80-3 sort order", sorted.size() == 3 and sorted[0] == "C" and sorted[2] == "A", "Sort should be C, B, A")
	
	# F-80-4: Cycle Detection
	graph.add_dependency("C", "A") # Create cycle A -> B -> C -> A
	t.check("F-80-4 cycle detection", graph.has_cycle() == true, "Graph should detect cycle")
	t.check("F-80-4 sort empty on cycle", graph.get_topological_sort().is_empty(), "Sort should return empty on cycle")
	
	# F-80-5: Node Removal
	graph.remove_node("B")
	# Now A depends on nothing (B is gone), C depends on A.
	var deps_a_post := graph.get_dependencies_recursive("A")
	t.check("F-80-5 remove node deps", deps_a_post.is_empty(), "A should have no deps after B is removed")
	
	# F-80-6: Save/Load State
	var graph2 := Impl.new()
	graph2.add_dependency("X", "Y")
	var state := graph2.save_state()
	
	var graph3 := Impl.new()
	graph3.load_state(state)
	var deps_x := graph3.get_dependencies_recursive("X")
	t.check("F-80-6 save load", deps_x.size() == 1 and deps_x[0] == "Y", "X should depend on Y after load")

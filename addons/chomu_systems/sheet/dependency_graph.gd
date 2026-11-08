extends RefCounted
class_name ChomuDependencyGraph

## A general-purpose Directed Acyclic Graph (DAG) implementation for managing 
## dependencies between arbitrary nodes.
## 
## This system allows registering nodes and defining directed edges (A depends on B).
## It provides utilities for topological sorting, cycle detection, and recursive 
## dependency resolution.

# Internal storage: node_id -> { "dependencies": Array[String], "dependents": Array[String] }
var _nodes: Dictionary = {}

## Registers a node in the graph. If the node already exists, it remains untouched.
func add_node(node_id: String) -> void:
	if not _nodes.has(node_id):
		_nodes[node_id] = {
			"dependencies": [], # Nodes this node depends on (out-edges)
			"dependents": []    # Nodes that depend on this node (in-edges)
		}

## Adds a directed dependency: 'node' depends on 'dependency'.
## Returns true if the edge was added, false if it already existed.
func add_dependency(node: String, dependency: String) -> bool:
	if node == dependency:
		push_error("ChomuDependencyGraph: Self-dependency not allowed.")
		return false
	
	add_node(node)
	add_node(dependency)
	
	var node_data = _nodes[node]
	if dependency in node_data["dependencies"]:
		return false
	
	node_data["dependencies"].append(dependency)
	_nodes[dependency]["dependents"].append(node)
	return true

## Removes a specific dependency edge.
func remove_dependency(node: String, dependency: String) -> bool:
	if not _nodes.has(node) or not _nodes.has(dependency):
		return false
	
	var node_data = _nodes[node]
	if dependency in node_data["dependencies"]:
		node_data["dependencies"].erase(dependency)
		_nodes[dependency]["dependents"].erase(node)
		return true
	return false

## Removes a node and all associated edges from the graph.
func remove_node(node_id: String) -> bool:
	if not _nodes.has(node_id):
		return false
	
	# Remove edges where this node is the dependency
	for dependent in _nodes[node_id]["dependents"]:
		_nodes[dependent]["dependencies"].erase(node_id)
	
	# Remove edges where this node is the dependent
	for dependency in _nodes[node_id]["dependencies"]:
		_nodes[dependency]["dependents"].erase(node_id)
	
	_nodes.erase(node_id)
	return true

## Returns a list of nodes that 'node_id' depends on, recursively.
func get_dependencies_recursive(node_id: String) -> Array[String]:
	var result: Array[String] = []
	var visited: Dictionary = {}
	
	var stack: Array[String] = []
	if _nodes.has(node_id):
		stack.append(node_id)
	
	while stack.size() > 0:
		var current := stack.pop_back()
		if visited.has(current):
			continue
		visited[current] = true
		
		if current != node_id:
			result.append(current)
			
		if _nodes.has(current):
			for dep in _nodes[current]["dependencies"]:
				stack.append(dep)
				
	return result

## Returns a list of nodes that depend on 'node_id', recursively.
func get_dependents_recursive(node_id: String) -> Array[String]:
	var result: Array[String] = []
	var visited: Dictionary = {}
	
	var stack: Array[String] = []
	if _nodes.has(node_id):
		stack.append(node_id)
	
	while stack.size() > 0:
		var current := stack.pop_back()
		if visited.has(current):
			continue
		visited[current] = true
		
		if current != node_id:
			result.append(current)
			
		if _nodes.has(current):
			for dep in _nodes[current]["dependents"]:
				stack.append(dep)
				
	return result

## Performs a topological sort of the graph.
## Returns an ordered list of nodes such that for every edge (u, v), u comes before v.
## If a cycle is detected, returns an empty array.
func get_topological_sort() -> Array[String]:
	return _topological_sort_internal()

func _topological_sort_internal() -> Array[String]:
	var sorted: Array[String] = []
	var state: Dictionary = {} # node -> 0:unvisited, 1:visiting, 2:visited
	
	# _nodes.keys() returns a plain Array, cannot be assigned to Array[String] directly
	var nodes_list = _nodes.keys()
	
	for node_variant in nodes_list:
		var node := str(node_variant)
		if state.get(node, 0) == 0:
			var stack: Array[Dictionary] = [{"node": node, "idx": 0}]
			while stack.size() > 0:
				var curr = stack[stack.size() - 1]
				var u = curr["node"]
				
				if state.get(u, 0) == 0:
					state[u] = 1
				
				var deps = _nodes[u]["dependencies"]
				if curr["idx"] < deps.size():
					var v = deps[curr["idx"]]
					curr["idx"] += 1
					if state.get(v, 0) == 1:
						return [] # Cycle
					if state.get(v, 0) == 0:
						stack.append({"node": v, "idx": 0})
				else:
					state[u] = 2
					sorted.append(u)
					stack.pop_back()
	
	return sorted

## Checks if the graph contains any cycles.
func has_cycle() -> bool:
	return get_topological_sort().is_empty() and not _nodes.is_empty()

## Serializes the graph state to a Dictionary.
func save_state() -> Dictionary:
	var state: Dictionary = {}
	for node in _nodes:
		state[node] = _nodes[node]["dependencies"].duplicate()
	return state

## Loads the graph state from a Dictionary.
func load_state(data: Dictionary) -> void:
	_nodes.clear()
	for node in data:
		var deps = data[node]
		add_node(node)
		for dep in deps:
			add_dependency(node, dep)

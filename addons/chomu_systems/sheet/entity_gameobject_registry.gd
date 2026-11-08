extends RefCounted
class_name ChomuEntityGameobjectRegistry

## S-88 Entity / GameObject Registry
## A centralized, data-driven registry for tracking entities/game objects in a scene.
## Designed for mobile-first performance (low RAM, O(1) lookups) and deterministic state.
##
## This registry decouples the existence of a game object from its Node representation,
## allowing systems to query entities without needing direct references to the SceneTree.

## Represents a registered entity's metadata and state.
class EntityData:
	var id: Variant
	var type: String
	var tags: Array[String]
	var properties: Dictionary
	var node: Node = null # Optional reference to a Godot Node

	func _init(p_id: Variant, p_type: String):
		id = p_id
		type = p_type
		tags = []
		properties = {}

# Internal storage: Map of ID -> EntityData
var _entities: Dictionary = {}
# Index for fast type-based queries: Map of Type -> Set of IDs
var _type_index: Dictionary = {}

## Registers a new entity into the system.
## If the ID already exists, it updates the existing entity.
## @param p_id: Unique identifier (int or String).
## @param p_type: Category/Type of the entity (e.g., "enemy", "pickup").
## @param p_node: Optional Node associated with this entity.
## @return The registered EntityData object.
func register_entity(p_id: Variant, p_type: String, p_node: Node = null) -> EntityData:
	if _entities.has(p_id):
		var existing = _entities[p_id]
		existing.node = p_node if p_node else existing.node
		return existing

	var data := EntityData.new(p_id, p_type)
	data.node = p_node
	_entities[p_id] = data
	
	if not _type_index.has(p_type):
		_type_index[p_type] = {}
	_type_index[p_type][p_id] = true
	
	return data

## Removes an entity from the registry.
## @return True if the entity was found and removed.
func unregister_entity(p_id: Variant) -> bool:
	if not _entities.has(p_id):
		return false
	
	var data = _entities[p_id]
	var type = data.type
	
	if _type_index.has(type):
		_type_index[type].erase(p_id)
		if _type_index[type].is_empty():
			_type_index.erase(type)
			
	_entities.erase(p_id)
	return true

## Retrieves an entity by its ID.
## @return The EntityData or null if not found.
func get_entity(p_id: Variant) -> EntityData:
	return _entities.get(p_id)

## Returns a list of all entity IDs belonging to a specific type.
## @return Array of IDs.
func get_entities_by_type(p_type: String) -> Array:
	if not _type_index.has(p_type):
		return []
	return _type_index[p_type].keys()

## Adds a tag to an entity for flexible grouping.
func add_tag(p_id: Variant, p_tag: String) -> bool:
	var entity = get_entity(p_id)
	if entity and not entity.tags.has(p_tag):
		entity.tags.append(p_tag)
		return true
	return false

## Checks if an entity has a specific tag.
func has_tag(p_id: Variant, p_tag: String) -> bool:
	var entity = get_entity(p_id)
	return entity.tags.has(p_tag) if entity else false

## Returns all entity IDs that possess the given tag.
func get_entities_with_tag(p_tag: String) -> Array:
	var results: Array = []
	for id in _entities.keys():
		if has_tag(id, p_tag):
			results.append(id)
	return results

## Serializes the registry state to a Dictionary for saving/loading.
## Nodes are not serialized as they are scene-dependent.
func save_state() -> Dictionary:
	var state = {
		"entities": {}
	}
	for id in _entities.keys():
		var e = _entities[id]
		state["entities"][str(id)] = {
			"id": id,
			"type": e.type,
			"tags": e.tags,
			"properties": e.properties
		}
	return state

## Restores the registry state from a Dictionary.
## @param p_data: The state dictionary.
## @param p_node_map: Optional map of ID -> Node to re-link scene objects.
func load_state(p_data: Dictionary, p_node_map: Dictionary = {}) -> void:
	_entities.clear()
	_type_index.clear()
	
	if not p_data.has("entities"):
		return
		
	for key in p_data["entities"].keys():
		var entry = p_data["entities"][key]
		var id = entry["id"]
		var type = entry["type"]
		
		var node = p_node_map.get(id)
		var entity = register_entity(id, type, node)
		entity.tags = entry["tags"]
		entity.properties = entry["properties"].duplicate()

## Returns the total number of registered entities.
func count() -> int:
	return _entities.size()

extends RefCounted
class_name ChomuNavmeshStreaming

## ChomuNavmeshStreaming implements a spatial streaming system for NavigationMeshes.
## In large open worlds, loading the entire navmesh into memory is prohibitive.
## This system divides the world into a grid of 'tiles'. Based on a focal point 
## (e.g., the player), it determines which tiles should be loaded/unloaded.
##
## It does not handle the actual baking of navmeshes, but manages the 
## lifecycle of NavigationRegion3D nodes.

## Configuration for the streaming system.
class StreamingConfig:
	var tile_size: float = 32.0
	var load_radius: float = 64.0
	var unload_radius: float = 96.0 # Hysteresis to prevent thrashing
	var max_load_per_frame: int = 1

## Represents a single navmesh tile's metadata.
class NavTile:
	var id: String
	var center: Vector3
	var resource_path: String
	var is_loaded: bool = false
	var region_node: NavigationRegion3D = null

var _config: StreamingConfig
var _tiles: Dictionary
var _active_tiles: Array[String]

func _init(config: StreamingConfig = null):
	if config:
		_config = config
	else:
		_config = StreamingConfig.new()
	_tiles = {} # String (id) -> NavTile
	_active_tiles = []

## Registers a navmesh tile available for streaming.
## [brb]id: Unique identifier for the tile.
## [brb]center: World position of the tile center.
## [brb]resource_path: Path to the .tres NavigationMesh resource.
func register_tile(id: String, center: Vector3, resource_path: String) -> void:
	var tile := NavTile.new()
	tile.id = id
	tile.center = center
	tile.resource_path = resource_path
	_tiles[id] = tile

## Updates the streaming state based on the current focal position.
## Returns a Dictionary containing lists of tiles to load and unload.
func update_streaming(focal_pos: Vector3) -> Dictionary:
	var to_load: Array[String] = []
	var to_unload: Array[String] = []
	
	# 1. Check for tiles that should be unloaded
	for id in _active_tiles:
		var tile = _tiles.get(id)
		if tile and focal_pos.distance_to(tile.center) > _config.unload_radius:
			to_unload.append(id)
	
	# 2. Check for tiles that should be loaded
	for id in _tiles:
		var tile = _tiles[id]
		if not tile.is_loaded:
			if focal_pos.distance_to(tile.center) <= _config.load_radius:
				to_load.append(id)
	
	# Limit loading to prevent frame spikes
	if to_load.size() > _config.max_load_per_frame:
		to_load = to_load.slice(0, _config.max_load_per_frame)
		
	return {
		"load": to_load,
		"unload": to_unload
	}

## Marks a tile as loaded and associates it with a node.
func mark_loaded(id: String, node: NavigationRegion3D) -> void:
	if _tiles.has(id):
		var tile = _tiles[id]
		tile.is_loaded = true
		tile.region_node = node
		if not _active_tiles.has(id):
			_active_tiles.append(id)

## Marks a tile as unloaded.
func mark_unloaded(id: String) -> void:
	if _tiles.has(id):
		var tile = _tiles[id]
		tile.is_loaded = false
		tile.region_node = null
		_active_tiles.erase(id)

## Serializes the current streaming state.
func save_state() -> Dictionary:
	return {
		"active_tiles": _active_tiles.duplicate()
	}

## Restores the streaming state.
func load_state(data: Dictionary) -> void:
	var active := data.get("active_tiles", [])
	_active_tiles = []
	for id in active:
		if _tiles.has(id):
			_tiles[id].is_loaded = true
			_active_tiles.append(id)

## Returns the list of currently active tile IDs.
func get_active_tiles() -> Array[String]:
	return _active_tiles

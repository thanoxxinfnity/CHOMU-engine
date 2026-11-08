extends RefCounted
class_name ChomuCasImporterCache

## CAS Importer Cache - A reusable cache system for CAS (Compressed Animation Sequence) importer data.
## Uses a hash-based lookup for fast asset retrieval and supports state serialization.
## Designed for the CHoMU Systems addon asset pipeline.

## Cache entry structure for storing imported CAS data
class CacheEntry:
	var source_path: String = ""
	var import_timestamp: int = 0
	var metadata: Dictionary = {}
	var cached_data: Dictionary = {}
	
	func to_dict() -> Dictionary:
		return {
			"source_path": source_path,
			"import_timestamp": import_timestamp,
			"metadata": metadata,
			"cached_data": cached_data
		}
		
	func from_dict(data: Dictionary) -> void:
		source_path = data.get("source_path", "")
		import_timestamp = data.get("import_timestamp", 0)
		metadata = data.get("metadata", {})
		cached_data = data.get("cached_data", {})

## Configuration for cache behavior
class CacheConfig:
	var max_entries: int = 1000
	var auto_prune: bool = true
	var enable_timestamp_validation: bool = true
	
	func to_dict() -> Dictionary:
		return {
			"max_entries": max_entries,
			"auto_prune": auto_prune,
			"enable_timestamp_validation": enable_timestamp_validation
		}
		
	func from_dict(data: Dictionary) -> void:
		max_entries = data.get("max_entries", 1000)
		auto_prune = data.get("auto_prune", true)
		enable_timestamp_validation = data.get("enable_timestamp_validation", true)

## Internal cache storage: path_hash -> CacheEntry
var _cache: Dictionary = {}
var _config: CacheConfig = CacheConfig.new()
var _stats: Dictionary = {
	"hits": 0,
	"misses": 0,
	"evictions": 0,
	"entries": 0
}

## Initializes the cache with optional configuration
func _init(config: CacheConfig = null) -> void:
	if config != null:
		_config = config
	_cache = {}
	_stats = {
		"hits": 0,
		"misses": 0,
		"evictions": 0,
		"entries": 0
	}

## Generates a deterministic hash for the given path
func _hash_path(path: String) -> String:
	# Use Godot's built-in hash for deterministic results
	return str(path.hash())

## Checks if an entry exists in the cache
func has_entry(path: String) -> bool:
	var hash = _hash_path(path)
	return _cache.has(hash)

## Retrieves a cache entry by path. Returns null if not found or invalid.
func get_entry(path: String) -> CacheEntry:
	var hash = _hash_path(path)
	if not _cache.has(hash):
		_stats["misses"] += 1
		return null
	
	var entry := _cache[hash] as CacheEntry
	if entry == null:
		_stats["misses"] += 1
		return null
	
	# Validate timestamp if enabled
	if _config.enable_timestamp_validation:
		# Only validate if the source file exists
		if FileAccess.file_exists(entry.source_path):
			var file_time := FileAccess.get_modified_time(entry.source_path)
			if file_time > entry.import_timestamp:
				# Source file has been modified, invalidate entry
				_stats["misses"] += 1
				return null
		# If file doesn't exist, we still allow the entry (for testing/virtual paths)
	
	_stats["hits"] += 1
	return entry

## Stores a cache entry for the given path
func store_entry(path: String, entry: CacheEntry) -> void:
	var hash = _hash_path(path)
	
	# Check if we need to prune
	if _config.auto_prune and _cache.size() >= _config.max_entries:
		_prune_oldest()
	
	# Update the entry's source path
	entry.source_path = path
	# Only update timestamp if not already set (for new entries)
	if entry.import_timestamp == 0:
		entry.import_timestamp = Time.get_unix_time_from_system()
	
	_cache[hash] = entry
	_stats["entries"] = _cache.size()

## Creates a new cache entry with the given data
func create_entry(path: String, metadata: Dictionary = {}, cached_data: Dictionary = {}) -> CacheEntry:
	var entry := CacheEntry.new()
	entry.source_path = path
	entry.import_timestamp = Time.get_unix_time_from_system()
	entry.metadata = metadata
	entry.cached_data = cached_data
	return entry

## Removes an entry from the cache by path. Returns true if removed.
func remove_entry(path: String) -> bool:
	var hash = _hash_path(path)
	if _cache.has(hash):
		_cache.erase(hash)
		_stats["entries"] = _cache.size()
		return true
	return false

## Clears all entries from the cache
func clear() -> void:
	_cache.clear()
	_stats["entries"] = 0

## Prunes the oldest entries to make room for new ones
func _prune_oldest() -> void:
	if _cache.is_empty():
		return
	
	# Find the oldest entry
	var oldest_hash: String = ""
	var oldest_time: int = 9223372036854775807  # INT64_MAX
	
	for hash in _cache.keys():
		var entry := _cache[hash] as CacheEntry
		if entry != null and entry.import_timestamp < oldest_time:
			oldest_time = entry.import_timestamp
			oldest_hash = hash
	
	if oldest_hash != "":
		_cache.erase(oldest_hash)
		_stats["evictions"] += 1

## Returns cache statistics
func get_stats() -> Dictionary:
	return {
		"hits": _stats["hits"],
		"misses": _stats["misses"],
		"hit_rate": _stats["hits"] / float(max(_stats["hits"] + _stats["misses"], 1)),
		"evictions": _stats["evictions"],
		"entries": _stats["entries"],
		"capacity": _config.max_entries
	}

## Resets all statistics
func reset_stats() -> void:
	_stats = {
		"hits": 0,
		"misses": 0,
		"evictions": 0,
		"entries": 0
	}

## Updates the cache configuration
func set_config(config: CacheConfig) -> void:
	_config = config
	# Prune if we exceed new max entries
	if _config.auto_prune and _cache.size() > _config.max_entries:
		while _cache.size() > _config.max_entries:
			_prune_oldest()

## Returns the current configuration
func get_config() -> CacheConfig:
	return _config

## Serializes the cache state to a Dictionary for saving
func save_state() -> Dictionary:
	var entries: Array = []
	for hash in _cache.keys():
		var entry := _cache[hash] as CacheEntry
		if entry != null:
			entries.append({
				"hash": hash,
				"data": entry.to_dict()
			})
	
	return {
		"config": _config.to_dict(),
		"entries": entries,
		"stats": _stats
	}

## Deserializes the cache state from a Dictionary
func load_state(data: Dictionary) -> void:
	_config.from_dict(data.get("config", {}))
	_stats = data.get("stats", {
		"hits": 0,
		"misses": 0,
		"evictions": 0,
		"entries": 0
	})
	
	_cache.clear()
	var entries := data.get("entries", [])
	for entry_data in entries:
		var entry := CacheEntry.new()
		entry.from_dict(entry_data.get("data", {}))
		var hash = entry_data.get("hash", "")
		_cache[hash] = entry
	
	_stats["entries"] = _cache.size()

## Returns the number of entries currently in the cache
func get_entry_count() -> int:
	return _cache.size()

## Checks if a path's entry is valid (exists and source file hasn't changed)
func is_valid(path: String) -> bool:
	return get_entry(path) != null

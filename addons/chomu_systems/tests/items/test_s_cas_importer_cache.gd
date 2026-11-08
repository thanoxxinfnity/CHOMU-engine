extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/cas_importer_cache.gd")

func run(t: Node) -> void:
	# F-65.1: Test basic cache operations
	var cache := Impl.new()
	var entry := cache.create_entry("res://test/path.cas", {"format": "cas"}, {"frames": 100})
	cache.store_entry("res://test/path.cas", entry)
	
	t.check("F-65.1.1 cache has entry after store", cache.has_entry("res://test/path.cas"), "Entry should exist after storing")
	
	# F-65.1.2: Test retrieval
	var retrieved := cache.get_entry("res://test/path.cas")
	t.check("F-65.1.2 retrieved entry has correct path", retrieved != null and retrieved.source_path == "res://test/path.cas", "Retrieved entry should have correct path")
	
	# F-65.1.3: Test stats tracking
	var stats := cache.get_stats()
	t.check("F-65.1.3 cache stats show hit", stats["hits"] == 1, "Should have 1 hit after retrieval")
	
	# F-65.1.4: Test miss tracking
	var miss_entry := cache.get_entry("res://nonexistent.cas")
	t.check("F-65.1.4 cache stats show miss", miss_entry == null, "Should return null for nonexistent path")
	stats = cache.get_stats()
	t.check("F-65.1.5 cache stats show miss count", stats["misses"] == 1, "Should have 1 miss")
	
	# F-65.1.5: Test remove entry
	var removed := cache.remove_entry("res://test/path.cas")
	t.check("F-65.1.6 remove returns true for existing entry", removed, "Should return true when removing existing entry")
	t.check("F-65.1.7 entry removed from cache", not cache.has_entry("res://test/path.cas"), "Entry should not exist after removal")
	
	# F-65.1.6: Test clear
	cache.store_entry("res://test/a.cas", cache.create_entry("res://test/a.cas"))
	cache.store_entry("res://test/b.cas", cache.create_entry("res://test/b.cas"))
	cache.clear()
	t.check("F-65.1.8 cache cleared", cache.get_entry_count() == 0, "Cache should be empty after clear")
	
	# F-65.1.7: Test entry count
	cache.store_entry("res://test/c.cas", cache.create_entry("res://test/c.cas"))
	t.check("F-65.1.9 entry count correct", cache.get_entry_count() == 1, "Entry count should be 1")

	# F-65.2: Test configuration
	var config := Impl.CacheConfig.new()
	config.max_entries = 2
	config.auto_prune = true
	var cache2 := Impl.new(config)
	
	# F-65.2.1: Test max entries limit
	cache2.store_entry("res://test/1.cas", cache2.create_entry("res://test/1.cas"))
	cache2.store_entry("res://test/2.cas", cache2.create_entry("res://test/2.cas"))
	cache2.store_entry("res://test/3.cas", cache2.create_entry("res://test/3.cas"))
	
	t.check("F-65.2.1 cache respects max_entries", cache2.get_entry_count() <= 2, "Cache should not exceed max_entries")
	
	# F-65.2.2: Test eviction stats
	var stats2 := cache2.get_stats()
	t.check("F-65.2.2 eviction occurred", stats2["evictions"] >= 1, "Should have at least 1 eviction")

	# F-65.3: Test state serialization
	var cache3 := Impl.new()
	cache3.store_entry("res://test/serialized.cas", cache3.create_entry("res://test/serialized.cas", {"key": "value"}, {"data": 123}))
	
	# F-65.3.1: Test save_state
	var state := cache3.save_state()
	t.check("F-65.3.1 state has config", state.has("config"), "State should have config")
	t.check("F-65.3.2 state has entries", state.has("entries"), "State should have entries")
	t.check("F-65.3.3 state has stats", state.has("stats"), "State should have stats")
	
	# F-65.3.4: Test load_state
	var cache4 := Impl.new()
	cache4.load_state(state)
	t.check("F-65.3.4 loaded cache has entry", cache4.has_entry("res://test/serialized.cas"), "Loaded cache should have the entry")
	
	var loaded_entry := cache4.get_entry("res://test/serialized.cas")
	t.check("F-65.3.5 loaded entry has correct metadata", loaded_entry != null and loaded_entry.metadata.get("key") == "value", "Loaded entry should have correct metadata")
	t.check("F-65.3.6 loaded entry has correct cached_data", loaded_entry != null and loaded_entry.cached_data.get("data") == 123, "Loaded entry should have correct cached_data")
	
	# F-65.3.5: Test stats persistence
	var loaded_stats := cache4.get_stats()
	t.check("F-65.3.7 stats persisted correctly", loaded_stats["hits"] == 1, "Stats should be persisted")

	# F-65.4: Test config update
	var new_config := Impl.CacheConfig.new()
	new_config.max_entries = 1
	cache3.set_config(new_config)
	t.check("F-65.4.1 config updated", cache3.get_config().max_entries == 1, "Config should be updated")
	
	# F-65.4.2: Test prune on config change
	cache3.store_entry("res://test/new.cas", cache3.create_entry("res://test/new.cas"))
	t.check("F-65.4.2 cache pruned on config change", cache3.get_entry_count() <= 1, "Cache should be pruned after config change")

	# F-65.5: Test hash consistency
	var cache5 := Impl.new()
	# Disable timestamp validation for this test since we're not using real files
	var test_config := Impl.CacheConfig.new()
	test_config.enable_timestamp_validation = false
	cache5.set_config(test_config)
	
	cache5.store_entry("res://test/hash.cas", cache5.create_entry("res://test/hash.cas"))
	
	# Same path should always retrieve the same entry
	var entry1 := cache5.get_entry("res://test/hash.cas")
	var entry2 := cache5.get_entry("res://test/hash.cas")
	t.check("F-65.5.1 hash is consistent", entry1 != null and entry2 != null and entry1.source_path == entry2.source_path, "Same path should retrieve same entry")
	
	# F-65.5.2: Test different paths have different hashes
	cache5.store_entry("res://test/other.cas", cache5.create_entry("res://test/other.cas"))
	t.check("F-65.5.2 different paths have different entries", cache5.get_entry_count() == 2, "Different paths should have different entries")

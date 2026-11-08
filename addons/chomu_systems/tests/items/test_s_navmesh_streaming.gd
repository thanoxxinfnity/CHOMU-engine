extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/navmesh_streaming.gd")

func run(t: Node) -> void:
	# Setup
	var config := Impl.StreamingConfig.new()
	config.tile_size = 10.0
	config.load_radius = 20.0
	config.unload_radius = 30.0
	config.max_load_per_frame = 1
	
	var streamer := Impl.new(config)
	
	# Register tiles in a line: (0,0,0), (20,0,0), (40,0,0)
	streamer.register_tile("T0", Vector3(0, 0, 0), "res://t0.tres")
	streamer.register_tile("T1", Vector3(20, 0, 0), "res://t1.tres")
	streamer.register_tile("T2", Vector3(40, 0, 0), "res://t2.tres")
	
	# Test 1: Initial load at origin
	var res1 := streamer.update_streaming(Vector3(0, 0, 0))
	t.check("S-110 Load nearby", "T0" in res1.load, "T0 should be requested for load at origin")
	
	# Simulate loading T0
	var node0 := NavigationRegion3D.new()
	t.add_child(node0)
	streamer.mark_loaded("T0", node0)
	
	# Test 2: Move towards T1, T0 still in range
	var res2 := streamer.update_streaming(Vector3(15, 0, 0))
	t.check("S-110 Load next", "T1" in res2.load, "T1 should be requested as we move closer")
	
	# Simulate loading T1
	var node1 := NavigationRegion3D.new()
	t.add_child(node1)
	streamer.mark_loaded("T1", node1)
	
	# Test 3: Move far away to trigger unload of T0
	# focal_pos = (45, 0, 0). Dist to T0 = 45. 45 > unload_radius(30).
	var res3 := streamer.update_streaming(Vector3(45, 0, 0))
	t.check("S-110 Unload distant", "T0" in res3.unload, "T0 should be unloaded when distance > 30")
	
	# Simulate unloading T0
	streamer.mark_unloaded("T0")
	node0.queue_free()
	
	# Test 4: Hysteresis check
	# Move back to (25, 0, 0). Dist to T0 = 25. 
	# 25 < unload_radius(30) but 25 > load_radius(20).
	# T0 should NOT be re-loaded yet.
	var res4 := streamer.update_streaming(Vector3(25, 0, 0))
	t.check("S-110 Hysteresis", not "T0" in res4.load, "T0 should not reload until distance <= 20")
	
	# Test 5: Max load per frame
	# Register a far tile and move to a spot where 2 tiles are new.
	streamer.register_tile("T3", Vector3(-10, 0, 0), "res://t3.tres")
	# Current active: T1. At (0,0,0), T0 (dist 0) and T3 (dist 10) are both <= load_radius(20).
	var res5 := streamer.update_streaming(Vector3(0, 0, 0))
	t.check("S-110 Load Limit", res5.load.size() <= config.max_load_per_frame, "Should respect max_load_per_frame")
	
	# Test 6: State Persistence
	var state := streamer.save_state()
	var streamer2 := Impl.new(config)
	streamer2.register_tile("T0", Vector3(0, 0, 0), "res://t0.tres")
	streamer2.register_tile("T1", Vector3(20, 0, 0), "res://t1.tres")
	streamer2.load_state(state)
	t.check("S-110 State Load", streamer2.get_active_tiles().size() > 0, "Active tiles should be restored from state")
	
	# Cleanup
	node1.queue_free()

extends RefCounted

const Impl = preload("res://addons/chomu_systems/sheet/character_controller.gd")

func run(t: Node) -> void:
	var config = Impl.ControllerConfig.new()
	var state = Impl.ControllerState.new()
	
	# Setup a floor for collision tests
	var floor_node = StaticBody3D.new()
	var col_shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	col_shape.shape = box
	floor_node.add_child(col_shape)
	floor_node.position = Vector3(0, -1, 0)
	t.add_child(floor_node)
	
	# Wait for physics state to sync
	await t.physics_frames(1)
	var space = t.get_world_3d().direct_space_state
	
	# Test 1: Gravity application
	state.position = Vector3(0, 10, 0)
	state.is_grounded = false
	state = Impl.step(0.1, state, config, Vector3.ZERO, false, space)
	t.check("S-67 Gravity", state.velocity.y < 0, "Velocity should be negative after gravity step")
	
	# Test 2: Grounding
	state.position = Vector3(0, 0.1, 0)
	state.velocity = Vector3(0, -10, 0)
	state = Impl.step(0.1, state, config, Vector3.ZERO, false, space)
	t.check("S-67 Grounding", state.is_grounded == true, "Character should be grounded on floor")
	t.check("S-67 Ground Velocity", state.velocity.y >= 0, "Vertical velocity should be reset on ground")
	
	# Test 3: Horizontal Movement
	state.position = Vector3(0, 0, 0)
	state.is_grounded = true
	var input = Vector3(1, 0, 0) # Move Right
	state = Impl.step(0.1, state, config, input, false, space)
	t.check("S-67 Movement", state.velocity.x > 0, "Character should move in input direction")
	t.check("S-67 Position Change", state.position.x > 0, "Position should update based on velocity")
	
	# Test 4: Jumping
	state.is_grounded = true
	state = Impl.step(0.1, state, config, Vector3.ZERO, true, space)
	t.check("S-67 Jump", state.velocity.y > 0, "Velocity should be positive after jump")
	t.check("S-67 Jump Grounded", state.is_grounded == false, "Should not be grounded immediately after jump")
	
	# Test 5: Save/Load State
	var saved = Impl.save_state(state)
	var loaded = Impl.load_state(saved)
	t.check("S-67 Serialization Pos", loaded.position == state.position, "Loaded position matches")
	t.check("S-67 Serialization Vel", loaded.velocity == state.velocity, "Loaded velocity matches")
	
	floor_node.queue_free()

extends RefCounted
class_name ChomuCharacterController

## S-67 Character Controller
## A data-driven, headless physics controller for characters.
## This implementation handles movement, gravity, jumping, and basic collision 
## response using a kinematic-style approach.

class ControllerConfig:
	## Maximum horizontal movement speed
	var max_speed: float = 5.0
	## Acceleration rate (units/s^2)
	var acceleration: float = 50.0
	## Deceleration rate (units/s^2)
	var friction: float = 40.0
	## Gravity strength (units/s^2)
	var gravity: float = 20.0
	## Jump impulse (initial upward velocity)
	var jump_force: float = 8.0
	## Maximum slope angle in degrees
	var max_slope_angle: float = 45.0
	## Air control multiplier (0.0 to 1.0)
	var air_control: float = 0.3

class ControllerState:
	var position: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var is_grounded: bool = false
	var last_ground_normal: Vector3 = Vector3.UP

## Core logic for the character controller
static func step(
	delta: float, 
	state: ControllerState, 
	config: ControllerConfig, 
	input_dir: Vector3, 
	jump_requested: bool, 
	space_state: PhysicsDirectSpaceState3D
) -> ControllerState:
	# 1. Handle Gravity
	if not state.is_grounded:
		state.velocity.y -= config.gravity * delta
	
	# 2. Handle Jumping
	if state.is_grounded and jump_requested:
		state.velocity.y = config.jump_force
		state.is_grounded = false

	# 3. Horizontal Movement
	var current_accel = config.acceleration if state.is_grounded else config.acceleration * config.air_control
	var target_vel = input_dir.normalized() * config.max_speed
	
	var horizontal_vel = Vector3(state.velocity.x, 0, state.velocity.z)
	var target_horizontal = Vector3(target_vel.x, 0, target_vel.z)
	
	if target_horizontal.length() > 0.01:
		horizontal_vel = horizontal_vel.move_toward(target_horizontal, current_accel * delta)
	else:
		horizontal_vel = horizontal_vel.move_toward(Vector3.ZERO, config.friction * delta)
	
	state.velocity.x = horizontal_vel.x
	state.velocity.z = horizontal_vel.z

	# 4. Collision and Movement (Kinematic Simulation)
	var motion = state.velocity * delta
	var remaining_motion = motion
	var collision_count = 0
	var max_collisions = 4
	
	state.is_grounded = false
	
	while remaining_motion.length() > 0.001 and collision_count < max_collisions:
		collision_count += 1
		
		var query = PhysicsRayQueryParameters3D.new()
		query.from = state.position
		query.to = state.position + remaining_motion
		
		var result = space_state.intersect_ray(query)
		
		if result:
			var hit_pos = result.position
			var hit_normal = result.normal
			
			var dist_to_hit = state.position.distance_to(hit_pos)
			var motion_fraction = dist_to_hit / remaining_motion.length()
			
			state.position += remaining_motion * motion_fraction
			
			# Slide logic: project remaining motion onto the plane of the hit normal
			var dot = remaining_motion.dot(hit_normal)
			remaining_motion = remaining_motion - hit_normal * dot
			
			var slope_angle = rad_to_deg(acos(hit_normal.dot(Vector3.UP)))
			if slope_angle <= config.max_slope_angle:
				state.is_grounded = true
				state.last_ground_normal = hit_normal
				if state.velocity.y < 0:
					state.velocity.y = 0
		else:
			state.position += remaining_motion
			remaining_motion = Vector3.ZERO

	return state

## Serializes the current state to a dictionary
static func save_state(state: ControllerState) -> Dictionary:
	return {
		"position": state.position,
		"velocity": state.velocity,
		"is_grounded": state.is_grounded,
		"last_ground_normal": state.last_ground_normal
	}

## Restores state from a dictionary
static func load_state(data: Dictionary) -> ControllerState:
	var state = ControllerState.new()
	state.position = data.get("position", Vector3.ZERO)
	state.velocity = data.get("velocity", Vector3.ZERO)
	state.is_grounded = data.get("is_grounded", false)
	state.last_ground_normal = data.get("last_ground_normal", Vector3.UP)
	return state

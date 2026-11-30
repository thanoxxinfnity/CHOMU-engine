extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/crouch_prone.gd")

func run(t: Node) -> void:
	var body := CharacterBody3D.new()
	var capsule := CollisionShape3D.new()
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.35
	capsule_shape.height = 1.8
	capsule.shape = capsule_shape
	capsule.position.y = 0.9
	body.add_child(capsule)
	t.add_child(body)
	var system = Impl.new()
	system.setup(body, capsule)
	t.check("S-74 starts standing", is_equal_approx(system.current_height, 1.8), "standing dimensions")
	t.check("S-74 crouch request accepted", system.request_pose(Impl.Pose.CROUCHING), "clearance available")
	system.update(0.1)
	t.check("S-74 height interpolates during transition", system.current_height < 1.8 and system.current_height > 1.2, "height interpolates")
	t.check("S-74 speed mult interpolates", system.speed_multiplier < 1.0 and system.speed_multiplier > 0.65, "speed interpolates")
	system.update(0.1)
	t.check("S-74 reaches crouch capsule", is_equal_approx(capsule_shape.height, 1.2) and is_equal_approx(system.speed_multiplier, 0.65), "capsule and speed updated")
	var saved: Dictionary = system.save_state()
	var restored = Impl.new()
	restored.load_state(saved)
	t.check("S-74 saves and restores pose state", restored.current_pose == Impl.Pose.CROUCHING and is_equal_approx(restored.current_height, 1.2), "snapshot restored")
	var ceiling := StaticBody3D.new()
	var ceiling_collision := CollisionShape3D.new()
	var ceiling_shape := BoxShape3D.new()
	ceiling_shape.size = Vector3(3.0, 0.2, 3.0)
	ceiling_collision.shape = ceiling_shape
	ceiling_collision.position = Vector3(0.0, 1.42, 0.0)
	ceiling.add_child(ceiling_collision)
	t.add_child(ceiling)
	await t.physics_frames(2)
	var accepted_stand: bool = system.request_pose(Impl.Pose.STANDING)
	t.check("S-74 blocks standing under ceiling", not accepted_stand and system.current_pose == Impl.Pose.CROUCHING, "overlap prevents stand")
	ceiling.free()
	body.free()

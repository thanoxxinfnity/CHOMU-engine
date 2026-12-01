extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/fov_dynamic_zoom_controller.gd")

func run(t: Node) -> void:
	var controller := Impl.new()
	var configured: bool = controller.configure({"base_fov": 60.0, "max_fov": 100.0, "start_speed": 10.0, "full_speed": 30.0, "widen_half_life": 0.0, "recover_half_life": 0.0})
	var low: float = controller.advance(-5.0, 0.1)
	var threshold: float = controller.advance(10.0, 0.1)
	var middle: float = controller.advance(20.0, 0.1)
	var high: float = controller.advance(1000.0, 0.1)
	t.check("S-91 speed mapping and saturation", configured and low == 60.0 and threshold == 60.0 and middle == 80.0 and high == 100.0, "start/full thresholds, midpoint, negative speed and upper clamp")

	controller.configure({"speed_power": 2.0})
	t.check("S-91 configurable response curve", is_equal_approx(controller.advance(20.0, 0.1), 70.0), "squared half speed produces quarter stretch")
	controller.configure({"speed_power": 1.0})
	t.check("S-91 velocity input", is_equal_approx(controller.advance_velocity(Vector3(12.0, 16.0, 0.0), 0.1), 80.0), "3D velocity magnitude is 20 units/sec")

	controller.configure({"widen_half_life": 0.5, "recover_half_life": 1.0})
	controller.reset()
	var widened: float = controller.advance(30.0, 0.5)
	var recovered: float = controller.advance(0.0, 1.0)
	t.check("S-91 asymmetric half life damping", is_equal_approx(widened, 80.0) and is_equal_approx(recovered, 70.0), "widen and recover each halve their remaining error")

	var subdivided := Impl.new()
	subdivided.configure(controller.get_config())
	subdivided.reset()
	controller.reset()
	var single_step: float = controller.advance(30.0, 1.0)
	for index: int in 100:
		subdivided.advance(30.0, 0.01)
	t.check("S-91 timestep subdivision", absf(single_step - subdivided.get_fov()) < 0.00001 and single_step <= 100.0, "100 steps equal one step at constant target without overshoot")

	controller.configure({"enabled": false})
	var disabled: float = controller.advance(100.0, 1.0)
	controller.reset(100.0)
	t.check("S-91 disable and camera cut reset", is_equal_approx(disabled, 75.0) and controller.get_fov() == 60.0 and controller.get_target_fov() == 60.0, "disable recovers to base; reset snaps immediately")

	controller.configure({"enabled": true})
	controller.advance(23.0, 0.17)
	var saved: Dictionary = controller.save_state()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var restored := Impl.new()
	var loaded: bool = restored.load_state(decoded)
	var same_target: bool = is_equal_approx(restored.get_target_fov(), controller.get_target_fov())
	var continued: bool = is_equal_approx(restored.advance(28.0, 0.13), controller.advance(28.0, 0.13))
	saved["config"]["base_fov"] = 12.0
	var detached: Dictionary = controller.get_config()
	detached["max_fov"] = 130.0
	t.check("S-91 save load deterministic continuation", loaded and same_target and continued and controller.get_config()["base_fov"] == 60.0 and controller.get_config()["max_fov"] == 100.0, "JSON round trip restores configuration and damping; snapshots are independent")

	var before: Dictionary = controller.save_state()
	var rejected: bool = not controller.configure({"full_speed": 10.0})
	rejected = not controller.configure({"base_fov": NAN}) and rejected
	rejected = not controller.configure({"enabled": 1}) and rejected
	rejected = not controller.configure({"typo": 4.0}) and rejected
	rejected = not controller.configure({"recover_half_life": -1.0}) and rejected
	rejected = not controller.configure({"max_fov": 180.0}) and rejected
	rejected = not controller.configure({"speed_power": 0.0}) and rejected
	t.check("S-91 configuration validation is atomic", rejected and before == controller.save_state(), "bad types, unknown keys and invalid bounds leave state intact")

	var bad_state: Dictionary = before.duplicate(true)
	bad_state["version"] = 2
	var invalid_state: bool = not controller.load_state(bad_state)
	bad_state = before.duplicate(true)
	bad_state["current_fov"] = INF
	invalid_state = not controller.load_state(bad_state) and invalid_state
	bad_state = before.duplicate(true)
	bad_state["last_speed"] = -1.0
	invalid_state = not controller.load_state(bad_state) and invalid_state
	bad_state = before.duplicate(true)
	bad_state["config"].erase("base_fov")
	invalid_state = not controller.load_state(bad_state) and invalid_state
	t.check("S-91 state validation is atomic", invalid_state and before == controller.save_state(), "unknown version, nonfinite FOV, negative speed and missing configuration rejected")

	controller.advance(NAN, 1.0)
	controller.advance(10.0, INF)
	controller.advance(10.0, -0.1)
	controller.advance_velocity(Vector3(INF, 0.0, 0.0), 1.0)
	var reset_rejected: bool = not controller.reset(NAN)
	var unchanged: bool = before == controller.save_state()
	var frozen_fov: float = controller.get_fov()
	controller.advance(30.0, 0.0)
	t.check("S-91 invalid samples and paused time", reset_rejected and unchanged and frozen_fov == controller.get_fov() and controller.get_target_fov() == 100.0, "invalid samples ignored; zero delta changes target only")

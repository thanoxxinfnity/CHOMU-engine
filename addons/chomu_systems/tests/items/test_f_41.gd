extends RefCounted

const Impl := preload("res://addons/chomu_systems/ai/light_exposure.gd")
const Probe := preload("res://addons/chomu_systems/core/light_probe.gd")

func run(t: Node) -> void:
	var fixture := Node3D.new()
	t.add_child(fixture)
	var first := Marker3D.new()
	var second := Marker3D.new()
	var third := BoneAttachment3D.new()
	fixture.add_child(first)
	fixture.add_child(second)
	fixture.add_child(third)
	second.position = Vector3(20.0, 0.0, 0.0)
	third.position = Vector3(40.0, 0.0, 0.0)
	var meter := Impl.new()
	meter.targets = [first, second, third]
	fixture.add_child(meter)
	Probe.invalidate()
	await t.physics_frames(5)
	t.check("F-41 ambient", is_equal_approx(meter.exposure(), 0.02), "Unlit markers publish ambient")
	var count_before: int = meter._total_samples
	var single_sample: bool = true
	for i in 6:
		await t.physics_frames(1)
		single_sample = single_sample and meter._samples_this_frame == 1
	t.check("F-41 one evaluation per physics tick", single_sample and meter._total_samples - count_before == 6, "Count actual estimate calls over six ticks")
	# Drive individual ticks explicitly to assert exact publication timing.
	meter.set_physics_process(false)
	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 1.0, 0.0)
	light.omni_range = 5.0
	fixture.add_child(light)
	Probe.invalidate()
	meter._initialize_values()
	meter._physics_process(0.016)
	t.check("F-41 delayed publication", is_equal_approx(meter.exposure(), 0.02) and meter._samples_this_frame == 1, "A new reading stays pending for one tick")
	meter._physics_process(0.016)
	# First point = .02 + (1 - 1/5)^2 = .66; mean = .2333333.
	var weighted: float = (0.66 + (0.66 + 0.02 + 0.02) / 3.0) * 0.5
	t.check("F-41 max weighted average", is_equal_approx(meter.exposure(), weighted), "Bright marker influences both mean and maximum")
	meter.weight_max = false
	meter._physics_process(0.016)
	t.check("F-41 average compatibility", is_equal_approx(meter.exposure(), (0.66 + 0.04) / 3.0), "weight_max=false keeps ordinary averaging")
	meter.weight_max = true
	light.position = second.position + Vector3(0.0, 1.0, 0.0)
	meter.set_physics_process(true)
	await t.physics_frames(5)
	t.check("F-41 moving light refresh", is_equal_approx(meter.exposure(), weighted), "Round robin refreshes all markers after moving the light")
	t.check("F-41 observer distance", is_equal_approx(meter.visibility_for(0.0), meter.exposure()) and meter.visibility_for(100.0) < meter.visibility_for(10.0) and is_equal_approx(meter.visibility_for(-10.0), meter.exposure()), "Visibility falls with nonnegative distance")
	meter.set_physics_process(false)
	# Replace targets while a lit result is pending, without changing the count.
	meter.sample_points = [third, third, third]
	for i in 4:
		meter._physics_process(0.016)
	t.check("F-41 target replacement and alias", meter.targets == meter.sample_points and is_equal_approx(meter.exposure(), 0.02), "Same-sized replacement discards stale readings")
	meter.targets = [first]
	first.free()
	meter._physics_process(0.016)
	var invalid_ok: bool = meter._samples_this_frame == 0 and is_equal_approx(meter.exposure(), 0.02)
	meter.targets.clear()
	meter._physics_process(0.016)
	t.check("F-41 invalid and empty targets", invalid_ok and meter._samples_this_frame == 0 and is_equal_approx(meter.exposure(), 0.02), "Freed and missing points fall back to ambient without probing")
	fixture.free()
	Probe.invalidate()

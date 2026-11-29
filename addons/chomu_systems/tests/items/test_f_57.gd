extends RefCounted

const Impl := preload("res://addons/chomu_systems/physics/wind_grid.gd")

func run(t: Node) -> void:
	var origin := Vector3(3.0, -2.0, 7.0)
	var grid := Impl.new(4, 2.0, origin)
	var initialized := true
	for z in range(4):
		for y in range(4):
			for x in range(4):
				var stored: Vector3 = grid._grid[grid._get_index(x, y, z)]
				initialized = initialized and stored.length() > 0.0 and grid.sample(origin + Vector3(x, y, z) * 2.0).is_equal_approx(stored)
	t.check("F-57 initialized nodes", initialized, "Every node matches its stored wind before stepping")

	var expected := Vector3.ZERO
	var lower := Vector3(INF, INF, INF)
	var upper := Vector3(-INF, -INF, -INF)
	for z in range(2):
		for y in range(2):
			for x in range(2):
				var neighbor: Vector3 = grid._grid[grid._get_index(x, y, z)]
				expected += neighbor / 8.0
				lower = lower.min(neighbor)
				upper = upper.max(neighbor)
	var middle: Vector3 = grid.sample(origin + Vector3.ONE)
	t.check("F-57 trilinear center", middle.is_equal_approx(expected) and middle.is_equal_approx(middle.clamp(lower, upper)), "All eight neighbors contribute with bounded components")
	var singleton := Impl.new(0, 0.0, origin)
	t.check("F-57 edge clamping", grid.sample(origin - Vector3.ONE * 0.5).is_equal_approx(grid._grid[0]) and grid.sample(origin + Vector3.ONE * 99.0).is_equal_approx(grid._grid[63]) and singleton.sample(origin + Vector3.ONE).is_finite(), "Both edges clamp and degenerate dimensions remain usable")

	var slices_correct := true
	for call_index in range(5):
		var before: Array[Vector3] = grid._grid.duplicate()
		grid.step(0.37)
		var changed_on_slice := false
		for z in range(4):
			for y in range(4):
				for x in range(4):
					var index: int = grid._get_index(x, y, z)
					if grid._grid[index] != before[index]:
						slices_correct = slices_correct and z == call_index % 4
						changed_on_slice = true
		slices_correct = slices_correct and changed_on_slice and grid._current_slice == (call_index + 1) % 4
	t.check("F-57 one slice per step", slices_correct, "Five calls update only the scheduled plane, including wraparound")

	var impulse_grid := Impl.new(3, 1.0)
	var center := Vector3.ONE
	var center_index: int = impulse_grid._get_index(1, 1, 1)
	var velocity := Vector3(12.0, 4.0, -2.0)
	impulse_grid.add_impulse(center, velocity, 2.0, 4.0)
	var center_delta: Vector3 = impulse_grid.sample(center) - impulse_grid._grid[center_index]
	var half_delta: Vector3 = impulse_grid.sample(center + Vector3.RIGHT) - impulse_grid._grid[impulse_grid._get_index(2, 1, 1)]
	var edge_delta: Vector3 = impulse_grid.sample(center + Vector3.RIGHT * 2.0) - impulse_grid._grid[impulse_grid._get_index(2, 1, 1)]
	t.check("F-57 impulse strength and radius", center_delta.is_equal_approx(velocity) and half_delta.is_equal_approx(velocity * 0.5) and edge_delta.is_zero_approx(), "Custom duration preserves initial velocity; radius falls off linearly")
	impulse_grid.step(2.0)
	var halfway: Vector3 = impulse_grid.sample(center) - impulse_grid._grid[center_index]
	impulse_grid.step(2.1)
	t.check("F-57 impulse decay", halfway.is_equal_approx(velocity * 0.5) and impulse_grid.sample(center).is_equal_approx(impulse_grid._grid[center_index]) and impulse_grid._impulses.is_empty(), "Half strength halfway through, then removed")
	impulse_grid.add_impulse(center, velocity, 0.0)
	impulse_grid.add_impulse(center, velocity, 1.0, 0.0)
	impulse_grid.add_impulse(center, velocity, 2.0)
	impulse_grid.add_impulse(center, velocity, 2.0)
	t.check("F-57 impulses accumulate", (impulse_grid.sample(center) - impulse_grid._grid[center_index]).is_equal_approx(velocity * 2.0), "Overlapping impulses add; invalid radius and duration are ignored")

	var waves: Array = [
		{"dir": Vector2(3.0, 4.0), "amp": 1.0, "wavelength": 10.0, "steepness": 0.5},
		{"dir": Vector2(0.0, 1.0), "amp": 0.5, "wavelength": 10.0, "steepness": 0.2}
	]
	var bounded := true
	for i in range(80):
		var height: float = Impl.gerstner_height(float(i) * 0.7, -float(i), float(i) * 0.13, waves)
		bounded = bounded and absf(height) <= 1.5 + 0.00001
	t.check("F-57 gerstner height bounds", bounded, "Sampled heights stay within the sum of amplitudes")
	var period := TAU / sqrt(9.81 * TAU / 10.0)
	var periodic := true
	for i in range(12):
		var time := float(i) * 0.17
		periodic = periodic and Impl.gerstner(1.2, 3.4, time, waves).is_equal_approx(Impl.gerstner(1.2, 3.4, time + period, waves))
	t.check("F-57 gerstner time period", periodic, "Equal wavelengths repeat after the deep-water period")
	var flat_wave: Array = [{"dir": Vector2.RIGHT, "amp": 2.0, "wavelength": 8.0, "steepness": 0.25}]
	var crest: Vector3 = Impl.gerstner(2.0, 5.0, 0.0, flat_wave)
	var trough_start: Vector3 = Impl.gerstner(0.0, 5.0, 0.0, flat_wave)
	t.check("F-57 gerstner displacement", crest.is_equal_approx(Vector3(0.0, 2.0, 0.0)) and trough_start.is_equal_approx(Vector3(0.5, 0.0, 0.0)) and Impl.gerstner(7.0, 9.0, 2.0, []).is_zero_approx() and is_equal_approx(crest.y, Impl.gerstner_height(2.0, 5.0, 0.0, flat_wave)), "Analytic vertical and horizontal displacement; empty ocean is zero")

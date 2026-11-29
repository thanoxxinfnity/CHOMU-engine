extends RefCounted

const Impl := preload("res://addons/chomu_systems/core/thermal_pid.gd")

func run(t: Node) -> void:
	var pid := Impl.new()
	var cool_ok: bool = true
	for step in range(600):
		var output: float = pid.update(1.0, 0.1)
		cool_ok = cool_ok and output == 0.0 and pid.stage() == 0
	t.check("F-03 steady cool stays idle", cool_ok, "600 cool samples")

	var escalation: Array[int] = [0]
	for step in range(1800):
		var headroom: float = maxf(0.0, 1.0 - float(step) / 600.0)
		pid.update(headroom, 0.1)
		if pid.stage() != escalation[-1]:
			escalation.append(pid.stage())
	t.check("F-03 falling headroom sheds load in order", escalation == [0, 1, 2, 3], str(escalation))

	var recovery: Array[int] = [pid.stage()]
	for step in range(600):
		pid.update(1.0, 0.1)
		if pid.stage() != recovery[-1]:
			recovery.append(pid.stage())
	t.check("F-03 recovery restores load in order", recovery == [3, 2, 1, 0], str(recovery))

	var windup := Impl.new()
	var bounded: bool = true
	for step in range(2400):
		var headroom: float = -10.0 if step < 1200 else 10.0
		var output: float = windup.update(headroom, 0.1)
		bounded = bounded and output >= 0.0 and output <= 3.0 and absf(windup._integral) <= Impl.INTEGRAL_LIMIT
	t.check("F-03 output and integral remain bounded", bounded and windup.stage() == 0, "Sustained heat followed by cooling")

	var hysteresis := Impl.new()
	var hysteresis_ok: bool = hysteresis.stage(0.74) == 0
	hysteresis_ok = hysteresis.stage(0.76) == 1 and hysteresis_ok
	hysteresis_ok = hysteresis.stage(0.30) == 1 and hysteresis_ok
	hysteresis_ok = hysteresis.stage(0.24) == 0 and hysteresis_ok
	t.check("F-03 stage hysteresis holds both boundaries", hysteresis_ok, "0.25 margins around 0.5")

	var stable := Impl.new()
	# Enter stage 1 before settling at target; test retained integral as well.
	for step in range(20):
		stable.update(0.0, 0.1)
	var previous: int = stable.stage()
	var changes: int = 0
	for step in range(600):
		stable.update(stable.target_headroom, 0.1)
		if stable.stage() != previous:
			changes += 1
		previous = stable.stage()
	t.check("F-03 target does not oscillate", changes <= 2, "%d changes over 600 samples" % changes)

	var legacy := Impl.new()
	legacy.kp = 20.0
	legacy.ki = 0.0
	legacy.kd = 0.0
	var legacy_ok: bool = true
	for expected in range(1, 4):
		var output: float = legacy.update(0.0, 0.1)
		legacy_ok = legacy.stage() == expected and legacy.stage(output) == expected and legacy_ok
	t.check("F-03 legacy stage output stays compatible", legacy_ok, "One stage per sample even at saturated output")

	var held_stage: int = legacy.stage()
	var invalid_ok: bool = legacy.update(1.0, 0.0) == 3.0
	invalid_ok = legacy.update(1.0, -0.1) == 3.0 and invalid_ok
	invalid_ok = legacy.update(NAN, 0.1) == 3.0 and invalid_ok
	invalid_ok = legacy.update(1.0, INF) == 3.0 and invalid_ok
	t.check("F-03 invalid samples hold state", invalid_ok and legacy.stage() == held_stage, "Zero/negative dt and nonfinite samples")

	var derivative := Impl.new()
	derivative.kp = 0.0
	derivative.ki = 0.0
	derivative.kd = 1.0
	var first: float = derivative.update(0.25, 0.1)
	var falling: float = derivative.update(0.15, 0.1)
	var settled: float = derivative.update(0.15, 0.1)
	t.check("F-03 derivative responds only to change", first == 0.0 and absf(falling - 1.0) < 0.0001 and settled == 0.0, "No first-sample derivative kick")

	var mapping_ok: bool = Impl.headroom_from_temp(30.0) == 1.0 and Impl.headroom_from_temp(50.0) == 0.0
	mapping_ok = absf(Impl.headroom_from_temp(41.5) - 0.5) < 0.0001 and mapping_ok
	mapping_ok = Impl.headroom_from_temp(30.0, 20.0, 40.0) == 0.5 and mapping_ok
	mapping_ok = Impl.headroom_from_temp(40.0, 40.0, 40.0) == 0.0 and mapping_ok
	t.check("F-03 temperature fallback maps and clamps", mapping_ok, "Default, custom, and degenerate temperature spans")

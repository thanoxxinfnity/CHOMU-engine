extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/perf_regression.gd")

func run(t: Node) -> void:
	var perf := Impl.new()
	var samples := PackedFloat32Array()
	for index in range(100, 0, -1):
		samples.append(float(index))
	var result: Dictionary = perf.record_flythrough(samples, "high")
	t.check("F-31 nearest-rank statistics preserve input", result == {"tier": "high", "avg": 50.5, "p95": 95.0, "p99": 99.0, "count": 100} and samples[0] == 100.0, str(result))
	var empty: Dictionary = perf.record_flythrough(PackedFloat32Array(), "low")
	t.check("F-31 empty run has zero statistics", empty == {"tier": "low", "avg": 0.0, "p95": 0.0, "p99": 0.0, "count": 0}, str(empty))

	var baseline_path: String = "user://test_baseline_f31.json"
	var issue_path: String = "user://test_issue_f31.md"
	for output_path in [baseline_path, issue_path]:
		if FileAccess.file_exists(output_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(output_path))
	perf.save_baseline(baseline_path, [result, empty])
	var loaded: Array = perf.load_baseline(baseline_path)
	# JSON numbers load as floats, so compare the numeric values individually.
	var roundtrip: bool = loaded.size() == 2
	if roundtrip:
		for index in range(2):
			var original: Dictionary = [result, empty][index]
			for key in original:
				roundtrip = roundtrip and loaded[index].get(key) == original[key]
	t.check("F-31 baseline roundtrip and missing baseline", roundtrip and perf.load_baseline(baseline_path + ".missing").is_empty(), str(loaded))
	t.check("F-31 identical dictionary and legacy array runs", perf.compare(result, result.duplicate()).is_empty() and perf.compare(loaded, [result, empty]).is_empty(), "No identical run regresses")

	var slower: Dictionary = result.duplicate()
	slower["p95"] = float(result["p95"]) * 1.05
	var regressions: Array = perf.compare(result, slower)
	var expected: bool = regressions.size() == 1
	if expected:
		var regression: Dictionary = regressions[0]
		expected = regression["tier"] == "high" and regression["metric"] == "p95" and regression["base"] == 95.0 and is_equal_approx(regression["now"], 99.75) and is_equal_approx(regression["pct"], 0.05)
	t.check("F-31 five percent slower p95 reports full record", expected, str(regressions))
	var slight: Dictionary = {"tier": "high", "avg": 51.51, "p95": 96.9, "p99": 100.98}
	t.check("F-31 two percent and exact threshold are ignored", perf.compare(result, slight).is_empty() and perf.compare({"tier": "low", "p95": 100.0}, {"tier": "low", "p95": 103.0}).is_empty(), "Threshold is strictly greater than three percent")
	t.check("F-31 tiers match and custom thresholds apply", perf.compare({"high": result, "low": empty}, {"high": slower, "unknown": slower}, 0.06).is_empty() and perf.compare({"high": result}, {"high": slower}, 0.04).size() == 1 and perf.compare(empty, {"tier": "low", "avg": 10.0}).is_empty(), "Unmatched tiers and zero baselines are skipped")

	var skipped: bool = not perf.write_issue(issue_path, []) and not FileAccess.file_exists(issue_path)
	var written: bool = perf.write_issue(issue_path, regressions)
	var content: String = ""
	if FileAccess.file_exists(issue_path):
		var file: FileAccess = FileAccess.open(issue_path, FileAccess.READ)
		content = file.get_as_text()
		file.close()
	var untouched: bool = not perf.write_issue(issue_path, [])
	if FileAccess.file_exists(issue_path):
		var file: FileAccess = FileAccess.open(issue_path, FileAccess.READ)
		untouched = untouched and file.get_as_text() == content
		file.close()
	t.check("F-31 markdown written only for regressions", skipped and written and untouched and content.contains("# Performance Regression Report") and content.contains("| high | p95 | 95.00 ms | 99.75 ms | +5.00% |"), content)

	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(10.0, 0.0, 0.0))
	curve.add_point(Vector3(10.0, 10.0, 0.0))
	var points: PackedVector3Array = Impl.FlyThrough.camera_path_points(curve, 5)
	t.check("F-31 camera samples arc length and endpoints", points.size() == 5 and points[0].is_equal_approx(Vector3.ZERO) and points[1].distance_to(Vector3(5.0, 0.0, 0.0)) < 0.01 and points[2].distance_to(Vector3(10.0, 0.0, 0.0)) < 0.01 and points[4].is_equal_approx(Vector3(10.0, 10.0, 0.0)), str(points))
	var single_curve := Curve3D.new()
	single_curve.add_point(Vector3.ONE)
	t.check("F-31 camera handles empty single and invalid requests", Impl.FlyThrough.camera_path_points(null, 5).is_empty() and Impl.FlyThrough.camera_path_points(Curve3D.new(), 5).is_empty() and Impl.FlyThrough.camera_path_points(curve, 0).is_empty() and Impl.FlyThrough.camera_path_points(curve, 1) == PackedVector3Array([Vector3.ZERO]) and Impl.FlyThrough.camera_path_points(single_curve, 2) == PackedVector3Array([Vector3.ONE, Vector3.ONE]), "Degenerate paths are deterministic")
	for output_path in [baseline_path, issue_path]:
		if FileAccess.file_exists(output_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(output_path))

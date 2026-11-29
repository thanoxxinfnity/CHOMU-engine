extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/strategic_influence_map_grid.gd")

func run(t: Node) -> void:
	var grid := Impl.new()
	var empty := Impl.new()
	t.check("S-08 empty state", empty.load_state(empty.save_state()) and empty.find_best_cell() == Vector2i(-1, -1) and empty.get_plane(0).is_empty())
	var configured: bool = grid.configure(5, 5, 2.0, Vector2(-5.0, -5.0))
	t.check("S-08 coordinates and boundaries", configured and grid.cell_to_world(Vector2i(2, 2)) == Vector2.ZERO and grid.world_to_cell(Vector2(-5, -5)) == Vector2i.ZERO and grid.world_to_cell(Vector2(5, 0)) == Vector2i(-1, -1) and grid.world_to_cell(Vector2(-5.01, 0)) == Vector2i(-1, -1))
	grid.set_source(20, Vector2.ZERO, 4.0, 8.0, Impl.Channel.DANGER)
	var plane: PackedFloat32Array = grid.get_plane(Impl.Channel.DANGER)
	t.check("S-08 radial falloff and row-major layout", plane.size() == 25 and is_equal_approx(plane[12], 8.0) and is_equal_approx(plane[13], 4.0) and is_zero_approx(plane[14]) and is_equal_approx(plane[18], 8.0 * (1.0 - sqrt(0.5))))
	grid.set_source(10, Vector2.ZERO, 4.0, 2.0, Impl.Channel.DANGER)
	grid.set_source(30, Vector2.ZERO, 4.0, 12.0, Impl.Channel.SAFE)
	grid.set_source(40, Vector2.ZERO, 4.0, 3.0, Impl.Channel.HOTSPOT)
	t.check("S-08 additive isolated channels and zones", is_equal_approx(grid.get_influence(Vector2i(2, 2), 1), 10.0) and grid.classify(Vector2i(2, 2)) == Impl.Zone.DANGER and grid.classify(Vector2i(2, 2), 11.0) == Impl.Zone.HOTSPOT and grid.classify(Vector2i(2, 2), 11.0, 1.0, 4.0) == Impl.Zone.SAFE and grid.classify(Vector2i.ZERO) == Impl.Zone.NEUTRAL)
	t.check("S-08 utility selection and stable ties", grid.find_best_cell() == Vector2i(2, 2) and grid.find_best_cell(Vector3(0, -1, 0)) == Vector2i.ZERO and grid.find_best_cell(Vector3(0, 0, 1)) == Vector2i(2, 2) and grid.find_best_cell(Vector3.ZERO) == Vector2i.ZERO)
	plane[12] = 999.0
	grid.set_source(20, Vector2(-4, -4), 1.0, 7.0, Impl.Channel.DANGER)
	var removed: bool = grid.remove_source(10)
	t.check("S-08 movement removal and owned snapshots", removed and not grid.remove_source(999) and is_zero_approx(grid.get_influence(Vector2i(2, 2), 1)) and is_equal_approx(grid.get_influence(Vector2i.ZERO, 1), 7.0))
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(grid.save_state()))
	var loaded: bool = restored.load_state(decoded)
	t.check("S-08 JSON state round trip", loaded and restored.get_dimensions() == Vector2i(5, 5) and restored.cell_to_world(Vector2i.ZERO) == Vector2(-4, -4) and restored.get_plane(0) == grid.get_plane(0) and restored.get_plane(1) == grid.get_plane(1) and restored.get_plane(2) == grid.get_plane(2))
	var invalid: Dictionary = grid.save_state()
	invalid["sources"].append(invalid["sources"][0].duplicate())
	var before: Dictionary = restored.save_state()
	var rejected: bool = not restored.load_state(invalid)
	invalid = grid.save_state()
	invalid["sources"][0]["channel"] = 1.5
	rejected = rejected and not restored.load_state(invalid)
	t.check("S-08 invalid operations are atomic", rejected and restored.save_state() == before and not restored.configure(Impl.MAX_CELLS, 2) and not restored.set_source(99, Vector2.ZERO, -1, 2, 0) and not restored.set_source(99, Vector2.ZERO, 1, INF, 0) and not restored.set_source(99, Vector2.ZERO, 1, 2, 3) and restored.save_state() == before)
	var reverse := Impl.new()
	reverse.configure(5, 5, 2.0, Vector2(-5, -5))
	for offset in range(decoded["sources"].size() - 1, -1, -1):
		var source: Dictionary = decoded["sources"][offset]
		reverse.set_source(int(source["id"]), Vector2(source["x"], source["y"]), source["radius"], source["strength"], int(source["channel"]))
	t.check("S-08 source order determinism", reverse.get_plane(0) == grid.get_plane(0) and reverse.get_plane(1) == grid.get_plane(1) and reverse.get_plane(2) == grid.get_plane(2))
	grid.clear_sources()
	grid.set_source(0, Vector2(-6, -4), 4.0, 10.0, 2)
	var clipped: bool = is_equal_approx(grid.get_influence(Vector2i.ZERO, 2), 5.0) and is_zero_approx(grid.get_influence(Vector2i(1, 0), 2)) and grid.get_influence(Vector2i(-1, 0), 2) == 0.0
	grid.clear_sources()
	t.check("S-08 off-grid source clipping and clear", clipped and grid.get_plane(0).count(0.0) == 25 and grid.get_plane(1).count(0.0) == 25 and grid.get_plane(2).count(0.0) == 25)

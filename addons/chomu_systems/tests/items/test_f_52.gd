extends RefCounted
const Impl := preload("res://addons/chomu_systems/ai/hearing_propagation.gd")

class Listener extends Node3D:
	var heard_count: int = 0
	var heard_source: Vector3 = Vector3.ZERO
	var heard_loudness: float = 0.0

	func hear(source: Vector3, loudness: float) -> void:
		heard_count += 1
		heard_source = source
		heard_loudness = loudness

func run(t: Node) -> void:
	var hearing := Impl.new()
	t.check("F-52 empty graph is unreachable", is_inf(hearing.path_distance(Vector3.ZERO, Vector3.ONE)), "No route without navigation data")
	var points := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 10), Vector3(2, 0, 10), Vector3(2, 0, 0), Vector3(50, 0, 0)])
	var edges: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 3)]
	hearing.build_from_points(points, edges)
	var corridor_distance: float = hearing.path_distance(points[0], points[3])
	t.check("F-52 U corridor follows navigation edges", is_equal_approx(corridor_distance, 22.0), "Path is 22; direct distance is 2")
	var quiet: float = hearing.loudness_at(points[0], points[3], 2.0)
	t.check("F-52 U corridor reduces loudness", is_equal_approx(quiet, 0.9), "loudness=%f" % quiet)
	t.check("F-52 unreachable gives zero loudness", is_inf(hearing.path_distance(points[0], points[4])) and hearing.loudness_at(points[0], points[4], 100.0) == 0.0, "Disconnected point stays inaudible")
	t.check("F-52 bidirectional corridor", is_equal_approx(hearing.path_distance(points[3], points[0]), 22.0), "Built edges work in both directions")
	var graph := AStar3D.new()
	graph.add_point(10, Vector3.ZERO)
	graph.add_point(20, Vector3(5, 0, 0))
	graph.connect_points(10, 20)
	hearing.set_astar(graph)
	t.check("F-52 straight corridor matches euclidean", is_equal_approx(hearing.path_distance(Vector3.ZERO, Vector3(5, 0, 0)), 5.0), "Injected AStar3D uses arbitrary point IDs")
	var quarter: float = hearing.loudness_at(Vector3.ZERO, Vector3(5, 0, 0), 1.0)
	t.check("F-52 loudness_at quarter reach", is_equal_approx(quarter, 0.75), "loudness=%f" % quarter)
	t.check("F-52 endpoint connectors included", is_equal_approx(hearing.path_distance(Vector3(-2, 0, 0), Vector3(8, 0, 0)), 10.0), "Two connector segments plus graph path")
	t.check("F-52 attenuation boundaries and custom falloff", hearing.loudness_at(Vector3.ZERO, Vector3.ZERO, 2.0) == 2.0 and hearing.loudness_at(Vector3.ZERO, Vector3(5, 0, 0), 1.0, 5.0) == 0.0 and hearing.loudness_at(Vector3.ZERO, Vector3.ZERO, 0.0) == 0.0 and hearing.loudness_at(Vector3.ZERO, Vector3.ZERO, 1.0, 0.0) == 0.0, "Full volume at source; zero at reach and for invalid strength/reach")
	var listener := Listener.new()
	t.add_child(listener)
	listener.position = Vector3(5, 0, 0)
	hearing.apply_to(listener, Vector3.ZERO, 1.0)
	hearing.apply_to(listener, Vector3.ZERO, 0.1)
	t.check("F-52 apply_to delivers only audible sounds", listener.heard_count == 1 and listener.heard_source == Vector3.ZERO and is_equal_approx(listener.heard_loudness, 0.75), "Audible event forwarded with attenuated strength")
	listener.free()

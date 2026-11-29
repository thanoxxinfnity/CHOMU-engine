extends RefCounted
class_name ChomuHearingPropagation
## Hearing attenuated by corridor length, including travel to graph endpoints.

var _astar: AStar3D = AStar3D.new()
var _nav_map: RID = RID()

func build_from_points(points: PackedVector3Array, edges: Array[Vector2i]) -> void:
	_astar = AStar3D.new()
	for index in points.size():
		_astar.add_point(index, points[index])
	for edge in edges:
		if edge.x != edge.y and _astar.has_point(edge.x) and _astar.has_point(edge.y):
			_astar.connect_points(edge.x, edge.y, true)

func set_astar(a: AStar3D) -> void:
	_astar = a

func set_nav_map(map_rid: RID) -> void:
	_nav_map = map_rid

func path_distance(from: Vector3, to: Vector3) -> float:
	var path: PackedVector3Array
	if _nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(_nav_map) > 0:
		var start: Vector3 = NavigationServer3D.map_get_closest_point(_nav_map, from)
		var destination: Vector3 = NavigationServer3D.map_get_closest_point(_nav_map, to)
		path = NavigationServer3D.map_get_path(_nav_map, start, destination, true)
		# Navigation may return a partial path for disconnected islands.
		if path.is_empty() or not path[path.size() - 1].is_equal_approx(destination):
			return INF
	else:
		if _astar == null or _astar.get_point_count() == 0:
			return INF
		var start_id: int = _astar.get_closest_point(from)
		var end_id: int = _astar.get_closest_point(to)
		if start_id < 0 or end_id < 0:
			return INF
		path = _astar.get_point_path(start_id, end_id)
		if path.is_empty():
			return INF
	var distance: float = from.distance_to(path[0])
	for index in range(1, path.size()):
		distance += path[index - 1].distance_to(path[index])
	return distance + path[path.size() - 1].distance_to(to)

func loudness_at(source: Vector3, listener: Vector3, loudness: float, falloff: float = 20.0) -> float:
	if loudness <= 0.0 or falloff <= 0.0:
		return 0.0
	var distance: float = path_distance(source, listener)
	return loudness * clampf(1.0 - distance / (falloff * loudness), 0.0, 1.0)

func apply_to(perception: Node, source: Vector3, loudness: float) -> void:
	if not is_instance_valid(perception) or not perception.has_method("hear"):
		return
	var listener: Node3D = perception as Node3D
	if listener == null:
		listener = perception.get_parent() as Node3D
	if listener == null:
		return
	var effective_loudness: float = loudness_at(source, listener.global_position, loudness)
	if effective_loudness > 0.0:
		perception.call("hear", source, effective_loudness)

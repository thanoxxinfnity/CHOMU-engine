extends Node3D
class_name ChomuClipmapTerrain
## CPU clipmaps; positions and heightmap pixels use terrain-local X/Z units.
## Assign configuration before adding to the tree. Virtual texturing is not included.

@export var heightmap: Image
@export var height_scale: float = 1.0
@export_range(1, 12) var levels: int = 4
@export_range(4, 256) var grid: int = 32
@export var base_spacing: float = 1.0
@export_range(3, 257) var collision_size: int = 33

var level_meshes: Array[MeshInstance3D] = []
var level_rebuilds: Array[int] = []
var rebuild_count: int = 0
var collision_rebuild_count: int = 0
var collision_body: StaticBody3D
var _collision_node: CollisionShape3D
var _centers: Array[Vector2] = []
var _collision_center: Vector2
var _has_collision: bool = false


func _ready() -> void:
	update_center(Vector3.ZERO)


## Image origin is (0, 0); samples outside the image clamp to its edges.
func height_at(x: float, z: float) -> float:
	if heightmap == null or heightmap.is_empty():
		return 0.0
	var px: float = clampf(x, 0.0, float(heightmap.get_width() - 1))
	var pz: float = clampf(z, 0.0, float(heightmap.get_height() - 1))
	var ix: int = int(floor(px))
	var iz: int = int(floor(pz))
	var nx: int = mini(ix + 1, heightmap.get_width() - 1)
	var nz: int = mini(iz + 1, heightmap.get_height() - 1)
	var top: float = lerpf(heightmap.get_pixel(ix, iz).r, heightmap.get_pixel(nx, iz).r, px - float(ix))
	var bottom: float = lerpf(heightmap.get_pixel(ix, nz).r, heightmap.get_pixel(nx, nz).r, px - float(ix))
	return lerpf(top, bottom, pz - float(iz)) * height_scale


## Call with a terrain-local position, e.g. to_local(camera.global_position).
## Each level only rebuilds when its own nearest snapped cell changes.
func update_center(pos: Vector3) -> void:
	var count: int = maxi(levels, 1)
	while level_meshes.size() < count:
		var instance: MeshInstance3D = MeshInstance3D.new()
		instance.name = "ClipmapLevel%d" % level_meshes.size()
		add_child(instance)
		level_meshes.append(instance)
		level_rebuilds.append(0)
		_centers.append(Vector2.ZERO)
	var spacing: float = maxf(base_spacing, 0.001)
	for level_index in count:
		var center: Vector2 = Vector2(snappedf(pos.x, spacing), snappedf(pos.z, spacing))
		if level_rebuilds[level_index] == 0 or center != _centers[level_index]:
			_centers[level_index] = center
			level_meshes[level_index].mesh = _build_mesh(center, spacing, level_index)
			level_rebuilds[level_index] += 1
			rebuild_count += 1
		spacing *= 2.0
	var cell_spacing: float = maxf(base_spacing, 0.001)
	var cell_center: Vector2 = Vector2(snappedf(pos.x, cell_spacing), snappedf(pos.z, cell_spacing))
	if not _has_collision or cell_center != _collision_center:
		_refresh_collision(cell_center, cell_spacing)


func _build_mesh(center: Vector2, spacing: float, level_index: int) -> ArrayMesh:
	var side: int = maxi(grid, 4)
	var half_extent: float = float(side - 1) * spacing * 0.5
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	# Outer levels omit the center, with a one-cell overlap to cover
	# independent snapping of the finer level without rebuilding neighbors.
	var inner_low: int = int(side / 4.0) + 1
	var inner_high: int = side - 1 - inner_low
	for row in side:
		for column in side:
			var x: float = center.x - half_extent + float(column) * spacing
			var z: float = center.y - half_extent + float(row) * spacing
			vertices.append(Vector3(x, height_at(x, z), z))
			var dx: float = height_at(x + spacing, z) - height_at(x - spacing, z)
			var dz: float = height_at(x, z + spacing) - height_at(x, z - spacing)
			normals.append(Vector3(-dx, 2.0 * spacing, -dz).normalized())
	for row in side - 1:
		for column in side - 1:
			if level_index > 0 and column >= inner_low and column < inner_high and row >= inner_low and row < inner_high:
				continue
			var a: int = row * side + column
			indices.append_array(PackedInt32Array([a, a + 1, a + side, a + 1, a + side + 1, a + side]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _refresh_collision(center: Vector2, spacing: float) -> void:
	if collision_body == null:
		collision_body = StaticBody3D.new()
		collision_body.name = "TerrainCollision"
		add_child(collision_body)
		_collision_node = CollisionShape3D.new()
		collision_body.add_child(_collision_node)
	var sample_count: int = maxi(collision_size, 3) | 1
	var half: float = float(sample_count - 1) * 0.5
	var heights: PackedFloat32Array = PackedFloat32Array()
	for row in sample_count:
		for column in sample_count:
			heights.append(height_at(center.x + (float(column) - half) * spacing, center.y + (float(row) - half) * spacing))
	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = sample_count
	shape.map_depth = sample_count
	shape.map_data = heights
	collision_body.position = Vector3(center.x, 0.0, center.y)
	_collision_node.scale = Vector3(spacing, 1.0, spacing)
	_collision_node.shape = shape
	_collision_center = center
	_has_collision = true
	collision_rebuild_count += 1

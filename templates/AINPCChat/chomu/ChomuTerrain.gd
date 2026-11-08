class_name ChomuTerrain
extends StaticBody3D
## Pure-GDScript heightmap terrain (no native addon needed):
## noise-generated heights, HeightMapShape3D collision, 3-layer blend shader,
## plus runtime sculpt (raise/lower/smooth) and paint (dirt/rock) brushes.
## Use it directly, or as the fallback when the Terrain3D addon is unavailable.

@export var size := 128.0            # world size in metres (square, centred on origin)
@export var resolution := 128        # quads per side
@export var height_scale := 14.0
@export var noise_seed := 1337
@export var flat_radius := 0.0       # keep a flat area around the origin (metres)
@export var material: ShaderMaterial

var heights := PackedFloat32Array()
var paint := PackedColorArray()      # R = dirt, G = rock
var mesh_instance := MeshInstance3D.new()
var _shape := HeightMapShape3D.new()
var _col := CollisionShape3D.new()
var _dirty := false

func _ready() -> void:
	collision_layer = 1
	if heights.is_empty():
		generate()
	add_child(mesh_instance)
	_col.shape = _shape
	add_child(_col)
	rebuild()

func generate() -> void:
	var n := FastNoiseLite.new()
	n.seed = noise_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.008
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 5
	var ridge := FastNoiseLite.new()
	ridge.seed = noise_seed + 7
	ridge.frequency = 0.004
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var v := resolution + 1
	heights.resize(v * v)
	paint.resize(v * v)
	var step := size / resolution
	for z in v:
		for x in v:
			var wx := -size * 0.5 + x * step
			var wz := -size * 0.5 + z * step
			var h := n.get_noise_2d(wx, wz) * 0.6 + maxf(ridge.get_noise_2d(wx, wz), 0.0) * 0.9
			var edge := clampf((Vector2(wx, wz).length() - size * 0.38) / (size * 0.12), 0.0, 1.0)
			h += edge * edge * 1.2  # hills around the border
			if flat_radius > 0.0:
				var f := clampf((Vector2(wx, wz).length() - flat_radius) / (flat_radius * 0.8), 0.0, 1.0)
				h *= f * f * (3.0 - 2.0 * f)
			heights[z * v + x] = h * height_scale
			paint[z * v + x] = Color(0, 0, 0, 1)

func height_at(wx: float, wz: float) -> float:
	var v := resolution + 1
	var step := size / resolution
	var fx := clampf((wx + size * 0.5) / step, 0.0, resolution - 0.001)
	var fz := clampf((wz + size * 0.5) / step, 0.0, resolution - 0.001)
	var x := int(fx)
	var z := int(fz)
	var tx := fx - x
	var tz := fz - z
	var h00 := heights[z * v + x]
	var h10 := heights[z * v + x + 1]
	var h01 := heights[(z + 1) * v + x]
	var h11 := heights[(z + 1) * v + x + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz) + global_position.y

func normal_at(wx: float, wz: float) -> Vector3:
	var e := size / resolution
	return Vector3(height_at(wx - e, wz) - height_at(wx + e, wz), 2.0 * e, height_at(wx, wz - e) - height_at(wx, wz + e)).normalized()

func rebuild() -> void:
	var v := resolution + 1
	var step := size / resolution
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	verts.resize(v * v)
	norms.resize(v * v)
	uvs.resize(v * v)
	cols.resize(v * v)
	for z in v:
		for x in v:
			var i := z * v + x
			verts[i] = Vector3(-size * 0.5 + x * step, heights[i], -size * 0.5 + z * step)
			var hl := heights[z * v + maxi(x - 1, 0)]
			var hr := heights[z * v + mini(x + 1, resolution)]
			var hd := heights[maxi(z - 1, 0) * v + x]
			var hu := heights[mini(z + 1, resolution) * v + x]
			norms[i] = Vector3(hl - hr, 2.0 * step, hd - hu).normalized()
			uvs[i] = Vector2(float(x) / resolution, float(z) / resolution)
			cols[i] = paint[i]
	var idx := PackedInt32Array()
	idx.resize(resolution * resolution * 6)
	var k := 0
	for z in resolution:
		for x in resolution:
			var a := z * v + x
			var b := a + 1
			var c := a + v
			var d := c + 1
			idx[k] = a; idx[k + 1] = b; idx[k + 2] = c
			idx[k + 3] = b; idx[k + 4] = d; idx[k + 5] = c
			k += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if material:
		am.surface_set_material(0, material)
	mesh_instance.mesh = am
	# collision: HeightMapShape3D is centred and spaced 1 unit apart -> scale the shape node
	_shape.map_width = v
	_shape.map_depth = v
	_shape.map_data = heights
	_col.scale = Vector3(step, 1.0, step)
	_dirty = false

## Brushes ----------------------------------------------------------------
## mode: "raise", "lower", "smooth", "dirt", "rock", "grass"
func brush(world_pos: Vector3, radius: float, strength: float, mode: String) -> void:
	var v := resolution + 1
	var step := size / resolution
	var cx := (world_pos.x - global_position.x + size * 0.5) / step
	var cz := (world_pos.z - global_position.z + size * 0.5) / step
	var r := radius / step
	for z in range(maxi(int(cz - r), 0), mini(int(cz + r) + 1, v)):
		for x in range(maxi(int(cx - r), 0), mini(int(cx + r) + 1, v)):
			var d := Vector2(x - cx, z - cz).length() / r
			if d > 1.0:
				continue
			var w := (1.0 - d * d) * strength
			var i := z * v + x
			match mode:
				"raise":
					heights[i] += w
				"lower":
					heights[i] -= w
				"smooth":
					var avg := (heights[z * v + maxi(x - 1, 0)] + heights[z * v + mini(x + 1, resolution)] +
						heights[maxi(z - 1, 0) * v + x] + heights[mini(z + 1, resolution) * v + x]) * 0.25
					heights[i] = lerpf(heights[i], avg, clampf(w, 0, 1))
				"dirt", "rock", "grass":
					var c := paint[i]
					if mode == "dirt":
						c.r = clampf(c.r + w, 0, 1)
						c.g = clampf(c.g - w, 0, 1)
					elif mode == "rock":
						c.g = clampf(c.g + w, 0, 1)
					else:
						c.r = clampf(c.r - w, 0, 1)
						c.g = clampf(c.g - w, 0, 1)
					paint[i] = c
	_dirty = true

func _process(_d: float) -> void:
	if _dirty:
		rebuild()

## Build the blend material from three Poly Haven sets (paths without suffix).
static func make_material(grass: String, dirt: String, rock: String, uv_scale := 0.18) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://chomu/TerrainBlend.gdshader")
	for pair in [["grass", grass], ["dirt", dirt], ["rock", rock]]:
		for sfx in [["_albedo", "_diff.jpg"], ["_normal", "_nor.jpg"], ["_arm", "_arm.jpg"]]:
			if ResourceLoader.exists(pair[1] + sfx[1]):
				m.set_shader_parameter(pair[0] + sfx[0], load(pair[1] + sfx[1]))
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	nt.noise = fn
	m.set_shader_parameter("breakup", nt)
	m.set_shader_parameter("uv_scale", uv_scale)
	return m

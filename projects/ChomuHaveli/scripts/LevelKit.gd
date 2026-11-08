class_name LevelKit
extends RefCounted
## Builds static level geometry from boxes / arch panels.
## Visual meshes are merged per (material, chunk) to keep draw calls low,
## collision is one BoxShape3D per box on a StaticBody3D per (chunk, surface).

const CHUNK := 10.0

var root: Node3D
var mats := {}             # name -> Material
var tiles := {}            # name -> tile size (m)
var _builders := {}        # key -> SurfaceTool
var _builder_mat := {}     # key -> mat name
var _bodies := {}          # key -> StaticBody3D
var occluder_parent: Node3D
var box_count := 0
var shape_count := 0
## list of AABBs of solid boxes (used by the collision test)
var solids: Array[AABB] = []

func _init(p_root: Node3D) -> void:
	root = p_root
	occluder_parent = Node3D.new()
	occluder_parent.name = "Occluders"
	root.add_child(occluder_parent)

func add_material(name: String, m: Material, tile: float) -> void:
	mats[name] = m
	tiles[name] = tile

func _chunk_key(p: Vector3) -> String:
	return "%d_%d_%d" % [floori(p.x / CHUNK), floori(p.y / 3.6), floori(p.z / CHUNK)]

func _st(mat: String, center: Vector3) -> SurfaceTool:
	var key := mat + "|" + _chunk_key(center)
	if not _builders.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_builders[key] = st
		_builder_mat[key] = mat
	return _builders[key]

func _body(center: Vector3, surface: String, layer: int) -> StaticBody3D:
	var key := "%s|%s|%d" % [_chunk_key(center), surface, layer]
	if not _bodies.has(key):
		var b := StaticBody3D.new()
		b.name = "Static_" + key.replace("|", "_")
		b.collision_layer = layer
		b.collision_mask = 0
		b.set_meta("surface", surface)
		root.add_child(b)
		_bodies[key] = b
	return _bodies[key]

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, tile: float, uvmode: int) -> void:
	# uvmode: 0 = use x/y (normal z), 1 = z/y (normal x), 2 = x/z (normal y)
	var vs := [a, b, c, a, c, d]
	for v in vs:
		var uv: Vector2
		match uvmode:
			0: uv = Vector2(v.x, -v.y)
			1: uv = Vector2(v.z, -v.y)
			_: uv = Vector2(v.x, v.z)
		st.set_normal(n)
		st.set_uv(uv / tile)
		st.add_vertex(v)

## Axis aligned box. collide=false for pure decoration.
func box(center: Vector3, size: Vector3, mat: String, collide := true, surface := "stone",
		layer := 1, occlude := false, visual := true) -> void:
	box_count += 1
	var h := size * 0.5
	var mn := center - h
	var mx := center + h
	if visual:
		var st := _st(mat, center)
		var t: float = tiles.get(mat, 2.0)
		# +X
		_quad(st, Vector3(mx.x, mn.y, mx.z), Vector3(mx.x, mx.y, mx.z), Vector3(mx.x, mx.y, mn.z), Vector3(mx.x, mn.y, mn.z), Vector3.RIGHT, t, 1)
		# -X
		_quad(st, Vector3(mn.x, mn.y, mn.z), Vector3(mn.x, mx.y, mn.z), Vector3(mn.x, mx.y, mx.z), Vector3(mn.x, mn.y, mx.z), Vector3.LEFT, t, 1)
		# +Y
		_quad(st, Vector3(mn.x, mx.y, mn.z), Vector3(mx.x, mx.y, mn.z), Vector3(mx.x, mx.y, mx.z), Vector3(mn.x, mx.y, mx.z), Vector3.UP, t, 2)
		# -Y
		_quad(st, Vector3(mn.x, mn.y, mx.z), Vector3(mx.x, mn.y, mx.z), Vector3(mx.x, mn.y, mn.z), Vector3(mn.x, mn.y, mn.z), Vector3.DOWN, t, 2)
		# +Z
		_quad(st, Vector3(mn.x, mn.y, mx.z), Vector3(mn.x, mx.y, mx.z), Vector3(mx.x, mx.y, mx.z), Vector3(mx.x, mn.y, mx.z), Vector3.BACK, t, 0)
		# -Z
		_quad(st, Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mx.y, mn.z), Vector3(mn.x, mx.y, mn.z), Vector3(mn.x, mn.y, mn.z), Vector3.FORWARD, t, 0)
	if collide:
		var b := _body(center, surface, layer)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.position = center
		b.add_child(cs)
		shape_count += 1
		if layer & 1:
			solids.append(AABB(mn, size))
	if occlude and size.y > 2.0 and maxf(size.x, size.z) > 2.0:
		var oi := OccluderInstance3D.new()
		var bo := BoxOccluder3D.new()
		bo.size = size * Vector3(0.98, 0.98, 0.98)
		oi.occluder = bo
		oi.position = center
		occluder_parent.add_child(oi)

## Rotated collision-only box (ramps for stairs).
func ramp(xf: Transform3D, size: Vector3, surface := "wood") -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	b.set_meta("surface", surface)
	b.transform = xf
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	root.add_child(b)
	shape_count += 1

## Wall along X (axis=0, at z = line) or along Z (axis=1, at x = line) from a0 to a1.
## openings: Array of Dictionaries {c: center along axis, w: width, h: height, arch: bool}
func wall(axis: int, line: float, a0: float, a1: float, y0: float, y1: float, thick: float,
		mat: String, openings: Array = [], surface := "stone") -> void:
	var ops := openings.duplicate()
	ops.sort_custom(func(p, q): return p.c < q.c)
	var cur := a0
	for o in ops:
		var s: float = o.c - o.w * 0.5
		var e: float = o.c + o.w * 0.5
		if s > cur + 0.01:
			_wall_seg(axis, line, cur, s, y0, y1, thick, mat, surface)
		var top: float = y0 + o.h
		var arch: bool = o.get("arch", false)
		var spring: float = top - o.w * 0.5 if arch else top
		if top < y1 - 0.01:
			_wall_seg(axis, line, s, e, top, y1, thick, mat, surface)
		if arch and spring < top:
			arch_panel(axis, line, o.c, o.w, spring, top, thick, mat)
			# collision for the arch shoulders (above head height)
			_wall_seg(axis, line, s, e, spring, top, thick, mat, surface, false)
		cur = e
	if a1 > cur + 0.01:
		_wall_seg(axis, line, cur, a1, y0, y1, thick, mat, surface)

func _wall_seg(axis: int, line: float, s: float, e: float, y0: float, y1: float, thick: float,
		mat: String, surface: String, visual := true) -> void:
	var len := e - s
	var mid := (s + e) * 0.5
	var c: Vector3
	var sz: Vector3
	if axis == 0:
		c = Vector3(mid, (y0 + y1) * 0.5, line)
		sz = Vector3(len, y1 - y0, thick)
	else:
		c = Vector3(line, (y0 + y1) * 0.5, mid)
		sz = Vector3(thick, y1 - y0, len)
	box(c, sz, mat, true, surface, 1, visual, visual)

## Flat panel filling the space between a semicircular arch and its bounding rectangle.
func arch_panel(axis: int, line: float, c: float, w: float, spring: float, top: float,
		thick: float, mat: String, segs := 10) -> void:
	var r := w * 0.5
	var st := _st(mat, Vector3(c if axis == 0 else line, spring, line if axis == 0 else c))
	var t: float = tiles.get(mat, 2.0)
	var ht := thick * 0.5
	var rise := top - spring
	for i in segs:
		var a0 := PI * float(i) / segs
		var a1 := PI * float(i + 1) / segs
		var p0 := Vector2(c + cos(a0) * r, spring + sin(a0) * rise)
		var p1 := Vector2(c + cos(a1) * r, spring + sin(a1) * rise)
		for side in [-1.0, 1.0]:
			var off: float = line + ht * side
			var n := (Vector3(0, 0, side) if axis == 0 else Vector3(side, 0, 0))
			var A := _ap(axis, p0.x, p0.y, off)
			var B := _ap(axis, p0.x, top, off)
			var C := _ap(axis, p1.x, top, off)
			var D := _ap(axis, p1.x, p1.y, off)
			if (side > 0) != (axis == 0):
				_quad(st, A, B, C, D, n, t, 0 if axis == 0 else 1)
			else:
				_quad(st, D, C, B, A, n, t, 0 if axis == 0 else 1)
		# intrados (underside of the arch)
		var E := _ap(axis, p0.x, p0.y, line - ht)
		var F := _ap(axis, p0.x, p0.y, line + ht)
		var G := _ap(axis, p1.x, p1.y, line + ht)
		var H := _ap(axis, p1.x, p1.y, line - ht)
		var mida := (a0 + a1) * 0.5
		var nn := Vector3(-cos(mida), -sin(mida), 0) if axis == 0 else Vector3(0, -sin(mida), -cos(mida))
		if axis == 0:
			_quad(st, E, H, G, F, nn, t, 2)
		else:
			_quad(st, E, F, G, H, nn, t, 2)

func _ap(axis: int, along: float, y: float, off: float) -> Vector3:
	return Vector3(along, y, off) if axis == 0 else Vector3(off, y, along)

## Turns all accumulated geometry into MeshInstance3D nodes.
func commit() -> int:
	var n := 0
	for key in _builders:
		var st: SurfaceTool = _builders[key]
		st.generate_tangents()
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mats.get(_builder_mat[key])
		mi.name = "Geo_" + String(key).replace("|", "_")
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		root.add_child(mi)
		n += 1
	_builders.clear()
	return n

extends RefCounted
class_name ChomuWindGrid

## CPU wind and analytic water approximation (F-57 Partial; no GPU field or FFT).
## Samples outside the grid clamp to its edge. Impulses are sampled separately.
var _size: int
var _cell_size: float
var _origin: Vector3
var _grid: Array[Vector3] = []
var _impulses: Array[Dictionary] = []
var _noise := FastNoiseLite.new()
var _time := 0.0
var _current_slice := 0
var _base_wind := Vector3(2.0, 0.0, 0.5)

func _init(p_size: int = 16, p_cell: float = 2.0, p_origin: Vector3 = Vector3.ZERO) -> void:
	_size = maxi(p_size, 1)
	_cell_size = maxf(p_cell, 0.001)
	_origin = p_origin
	_noise.seed = randi()
	_noise.frequency = 0.1
	_grid.resize(_size * _size * _size)
	for z in range(_size):
		_update_slice(z)

func _get_index(x: int, y: int, z: int) -> int:
	return x + y * _size + z * _size * _size

func _update_slice(z: int) -> void:
	for y in range(_size):
		for x in range(_size):
			var p := _origin + Vector3(x, y, z) * _cell_size
			p += Vector3(_time, 0.0, _time * 0.7)
			# Central differences of a scalar potential N: curl(Vector3(N, N, N)).
			var dx := _noise.get_noise_3dv(p + Vector3.RIGHT) - _noise.get_noise_3dv(p - Vector3.RIGHT)
			var dy := _noise.get_noise_3dv(p + Vector3.UP) - _noise.get_noise_3dv(p - Vector3.UP)
			var dz := _noise.get_noise_3dv(p + Vector3.BACK) - _noise.get_noise_3dv(p - Vector3.BACK)
			_grid[_get_index(x, y, z)] = _base_wind + Vector3(dy - dz, dz - dx, dx - dy) * 2.0

## Advances time and refreshes exactly one z-slice, wrapping after _size calls.
func step(dt: float) -> void:
	var elapsed := maxf(dt, 0.0)
	_time += elapsed
	_update_slice(_current_slice)
	_current_slice = (_current_slice + 1) % _size
	for i in range(_impulses.size() - 1, -1, -1):
		var impulse: Dictionary = _impulses[i]
		impulse["life"] = maxf(float(impulse["life"]) - elapsed, 0.0)
		if float(impulse["life"]) <= 0.0:
			_impulses.remove_at(i)

func sample(pos: Vector3) -> Vector3:
	var local := (pos - _origin) / _cell_size
	local = local.clamp(Vector3.ZERO, Vector3.ONE * float(_size - 1))
	var x0 := int(floor(local.x))
	var y0 := int(floor(local.y))
	var z0 := int(floor(local.z))
	var x1 := mini(x0 + 1, _size - 1)
	var y1 := mini(y0 + 1, _size - 1)
	var z1 := mini(z0 + 1, _size - 1)
	var tx := local.x - float(x0)
	var ty := local.y - float(y0)
	var tz := local.z - float(z0)
	var a := _grid[_get_index(x0, y0, z0)].lerp(_grid[_get_index(x1, y0, z0)], tx)
	var b := _grid[_get_index(x0, y1, z0)].lerp(_grid[_get_index(x1, y1, z0)], tx)
	var c := _grid[_get_index(x0, y0, z1)].lerp(_grid[_get_index(x1, y0, z1)], tx)
	var d := _grid[_get_index(x0, y1, z1)].lerp(_grid[_get_index(x1, y1, z1)], tx)
	var wind := a.lerp(b, ty).lerp(c.lerp(d, ty), tz)
	for impulse in _impulses:
		var center: Vector3 = impulse["pos"]
		var radius: float = impulse["radius"]
		var velocity: Vector3 = impulse["vel"]
		var falloff := maxf(1.0 - pos.distance_to(center) / radius, 0.0)
		wind += velocity * falloff * float(impulse["life"]) / float(impulse["duration"])
	return wind

## Linear spatial falloff and linear temporal decay; invalid extents are ignored.
func add_impulse(pos: Vector3, vel: Vector3, radius: float, duration: float = 2.0) -> void:
	if radius <= 0.0 or duration <= 0.0:
		return
	_impulses.append({"pos": pos, "vel": vel, "radius": radius, "life": duration, "duration": duration})

## Displacement from the rest position (x, 0, z), using deep-water dispersion.
## Each wave contains dir: Vector2, amp, wavelength, and optional steepness.
static func gerstner(x: float, z: float, t: float, waves: Array) -> Vector3:
	var displacement := Vector3.ZERO
	for wave: Dictionary in waves:
		var wavelength: float = wave.get("wavelength", 0.0)
		if wavelength <= 0.0:
			continue
		var direction: Vector2 = wave.get("dir", Vector2.RIGHT)
		direction = direction.normalized()
		var amplitude: float = wave.get("amp", 0.0)
		var steepness: float = wave.get("steepness", 0.0)
		var k := TAU / wavelength
		var phase := k * direction.dot(Vector2(x, z)) - sqrt(9.81 * k) * t
		var horizontal := steepness * amplitude * cos(phase)
		displacement += Vector3(direction.x * horizontal, amplitude * sin(phase), direction.y * horizontal)
	return displacement

static func gerstner_height(x: float, z: float, t: float, waves: Array) -> float:
	return gerstner(x, z, t, waves).y

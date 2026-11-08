class_name GhostVisual
extends RefCounted
## Procedural "chudail": tall pale figure in a torn white saree, long black hair over the face,
## long thin arms and feet turned backwards. Everything is primitive meshes + one shader.

const CLOTH_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
uniform vec4 tint : source_color = vec4(0.78, 0.76, 0.70, 1.0);
uniform float alpha = 0.93;
uniform float wave = 1.0;
uniform float glow = 0.08;
varying float vy;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
void vertex(){
	vy = VERTEX.y;
	float low = clamp(0.4 - VERTEX.y, 0.0, 1.2);
	VERTEX.x += sin(TIME * 2.3 + VERTEX.y * 6.0 + VERTEX.z * 4.0) * 0.05 * low * wave;
	VERTEX.z += cos(TIME * 1.7 + VERTEX.y * 5.0 + VERTEX.x * 3.0) * 0.05 * low * wave;
}
void fragment(){
	float n = hash(floor(UV * vec2(90.0, 70.0)));
	float tear = step(0.12, n + clamp((vy + 0.62) * 4.0, 0.0, 1.0));
	vec3 dirt = tint.rgb * (0.8 + 0.2 * sin(UV.y * 60.0 + UV.x * 7.0)) * mix(0.55, 1.0, clamp(vy + 1.0, 0.0, 1.0));
	ALBEDO = dirt;
	ROUGHNESS = 0.95;
	EMISSION = tint.rgb * glow;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	EMISSION += vec3(0.6, 0.7, 0.8) * rim * glow * 2.5;
	ALPHA = alpha * tear;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
}
"""

static func _mat(c: Color, rough := 0.8, emis := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emis > 0.0:
		m.emission_enabled = true
		m.emission = c * emis
	return m

static func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

## Returns a Node3D whose origin is at the feet. Named children: Head, ArmL, ArmR, Face.
static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "GhostVisual"
	var cloth := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = CLOTH_SHADER
	cloth.shader = sh
	var skin := _mat(Color(0.62, 0.64, 0.6), 0.6, 0.12)
	var hair := _mat(Color(0.015, 0.012, 0.012), 0.45)
	# saree body
	var body := CylinderMesh.new()
	body.top_radius = 0.16
	body.bottom_radius = 0.46
	body.height = 1.5
	body.radial_segments = 14
	body.rings = 8
	_mi(root, body, cloth, Vector3(0, 0.8, 0))
	# torso / shoulders
	var torso := CapsuleMesh.new()
	torso.radius = 0.15
	torso.height = 0.62
	_mi(root, torso, cloth, Vector3(0, 1.43, 0), Vector3.ZERO, Vector3(1.35, 1, 0.9))
	# pallu (cloth over shoulder)
	var pallu := BoxMesh.new()
	pallu.size = Vector3(0.12, 0.9, 0.3)
	_mi(root, pallu, cloth, Vector3(-0.17, 1.2, 0.02), Vector3(0, 0, 12))
	# neck + head
	var neck := CylinderMesh.new()
	neck.top_radius = 0.045
	neck.bottom_radius = 0.055
	neck.height = 0.16
	_mi(root, neck, skin, Vector3(0, 1.77, 0))
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.9, 0)
	root.add_child(head)
	var skull := SphereMesh.new()
	skull.radius = 0.115
	skull.height = 0.27
	_mi(head, skull, skin, Vector3.ZERO)
	# face decal
	var face := MeshInstance3D.new()
	face.name = "Face"
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.29)
	face.mesh = q
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = load("res://assets/tex/ghost_face.png")
	fm.albedo_color = Color(0.8, 0.8, 0.8)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	fm.alpha_scissor_threshold = 0.4
	fm.emission_enabled = true
	fm.emission_texture = fm.albedo_texture
	fm.emission = Color(0.12, 0.12, 0.12)
	fm.roughness = 0.7
	face.material_override = fm
	face.position = Vector3(0, -0.01, -0.122)
	face.rotation_degrees = Vector3(0, 180, 0)
	head.add_child(face)
	# hair: back sheet + side sheets + strands in front of the face
	var hb := BoxMesh.new()
	hb.size = Vector3(0.3, 1.05, 0.05)
	_mi(head, hb, hair, Vector3(0, -0.38, 0.1), Vector3(-6, 0, 0))
	var hs := BoxMesh.new()
	hs.size = Vector3(0.04, 0.95, 0.2)
	_mi(head, hs, hair, Vector3(0.13, -0.36, 0.0), Vector3(0, 0, -4))
	_mi(head, hs, hair, Vector3(-0.13, -0.36, 0.0), Vector3(0, 0, 4))
	var top := SphereMesh.new()
	top.radius = 0.13
	top.height = 0.17
	_mi(head, top, hair, Vector3(0, 0.06, 0.01))
	var strand := BoxMesh.new()
	strand.size = Vector3(0.035, 0.75, 0.012)
	for x in [-0.085, 0.09]:
		_mi(head, strand, hair, Vector3(x, -0.3, -0.13), Vector3(randf_range(-6, 6), 0, randf_range(-5, 5)))
	# glowing eyes - the first thing you see in the dark
	var eye_m := StandardMaterial3D.new()
	eye_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_m.albedo_color = Color(1.0, 0.85, 0.75)
	var eye := SphereMesh.new()
	eye.radius = 0.011
	eye.height = 0.022
	for ex in [-0.042, 0.042]:
		var e := _mi(head, eye, eye_m, Vector3(ex, 0.03, -0.128))
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.name = "Eye"
	# arms (pivot at shoulder)
	var arm_mesh := CylinderMesh.new()
	arm_mesh.top_radius = 0.032
	arm_mesh.bottom_radius = 0.022
	arm_mesh.height = 0.92
	var finger := BoxMesh.new()
	finger.size = Vector3(0.01, 0.17, 0.01)
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(0.24 * side, 1.62, 0)
		root.add_child(arm)
		_mi(arm, arm_mesh, skin, Vector3(0, -0.46, 0))
		for i in 4:
			_mi(arm, finger, skin, Vector3((i - 1.5) * 0.016, -0.98, 0), Vector3(randf_range(-10, 10), 0, 0))
	# backwards feet peeking under the hem
	var foot := BoxMesh.new()
	foot.size = Vector3(0.08, 0.05, 0.2)
	_mi(root, foot, skin, Vector3(0.1, 0.03, 0.08))
	_mi(root, foot, skin, Vector3(-0.1, 0.03, 0.09), Vector3(0, -8, 0))
	root.scale = Vector3(1.0, 1.08, 1.0)
	return root

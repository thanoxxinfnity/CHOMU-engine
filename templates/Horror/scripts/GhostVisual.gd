class_name GhostVisual
extends RefCounted
## Procedural "chudail": tall pale figure in a torn white saree, long black hair over the face,
## long thin arms and feet turned backwards. Everything is primitive meshes + one shader.

## v1.4 realism pass: layered procedural materials (no extra textures, works on all renderers).
## Cloth: woven muslin with fold shading, grime rising from the hem, rust/blood stains, ragged torn hem,
## light bleeding through (backlight) and a cold rim. Skin: waxy, bluish, mottled with veins.
## Hair: wet black strands with a tight sheen.
const NOISE := """
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float vnoise(vec2 p){ vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y); }
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++){ v += a * vnoise(p); p *= 2.03; a *= 0.5; } return v; }
"""

const CLOTH_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
uniform vec4 tint : source_color = vec4(0.74, 0.72, 0.66, 1.0);
uniform vec4 grime : source_color = vec4(0.22, 0.19, 0.15, 1.0);
uniform vec4 stain : source_color = vec4(0.28, 0.06, 0.04, 1.0);
uniform float alpha = 0.95;
uniform float wave = 1.0;
uniform float glow = 0.05;
varying float vy;
varying vec3 lp;
//NOISE
void vertex(){
	vy = VERTEX.y;
	lp = VERTEX;
	float low = clamp(0.4 - VERTEX.y, 0.0, 1.2);
	VERTEX.x += sin(TIME * 2.3 + VERTEX.y * 6.0 + VERTEX.z * 4.0) * 0.05 * low * wave;
	VERTEX.z += cos(TIME * 1.7 + VERTEX.y * 5.0 + VERTEX.x * 3.0) * 0.05 * low * wave;
}
void fragment(){
	vec2 uv = UV * vec2(3.0, 2.0);
	// weave + vertical folds
	// fine weave, faded out with distance (fwidth) so it never aliases into moire
	float wf = clamp(1.0 - fwidth(UV.x * 300.0) * 2.0, 0.0, 1.0);
	float weave = mix(0.5, 0.5 + 0.5 * sin(UV.x * 300.0) * sin(UV.y * 240.0), wf);
	float folds = fbm(vec2(UV.x * 14.0, UV.y * 2.0 + vy));
	float dirt = fbm(uv * 6.0 + 3.1);
	float hem = clamp(1.0 - (vy + 0.75) * 1.4, 0.0, 1.0);
	vec3 col = tint.rgb * mix(0.62, 1.05, folds) * (0.94 + 0.06 * weave);
	col = mix(col, grime.rgb, clamp(hem * 0.85 + (dirt - 0.55) * 1.4, 0.0, 0.9));
	float st = smoothstep(0.66, 0.74, fbm(uv * 3.0 + 11.7));
	col = mix(col, stain.rgb, st * 0.8);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	NORMAL_MAP = normalize(vec3(0.5 + (folds - 0.5) * 0.6, 0.5 + (weave - 0.5) * 0.15, 1.0));
	BACKLIGHT = tint.rgb * 0.45;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = tint.rgb * glow + vec3(0.55, 0.66, 0.8) * rim * glow * 3.0;
	// ragged, torn hem and moth holes
	float n = fbm(UV * vec2(40.0, 24.0));
	float tear = step(0.32, n + clamp((vy + 0.62) * 4.0, 0.0, 1.0)) * step(0.18, fbm(uv * 9.0 + 5.0) + 0.1);
	ALPHA = alpha * tear;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
}
"""

const SKIN_SHADER := """
shader_type spatial;
uniform vec4 base : source_color = vec4(0.58, 0.6, 0.58, 1.0);
uniform vec4 vein : source_color = vec4(0.18, 0.22, 0.32, 1.0);
uniform vec4 bruise : source_color = vec4(0.32, 0.26, 0.3, 1.0);
uniform float glow = 0.06;
//NOISE
void fragment(){
	vec2 uv = UV * vec2(4.0, 6.0);
	float m = fbm(uv * 3.0);
	vec3 col = base.rgb * mix(0.82, 1.08, m);
	col = mix(col, bruise.rgb, smoothstep(0.62, 0.8, fbm(uv * 1.3 + 4.0)) * 0.6);
	float v = 1.0 - smoothstep(0.0, 0.035, abs(fbm(uv * 2.2 + 7.0) - 0.5));
	col = mix(col, vein.rgb, v * 0.55);
	ALBEDO = col;
	ROUGHNESS = mix(0.35, 0.6, m);   // waxy, slightly wet
	SPECULAR = 0.6;
	BACKLIGHT = vec3(0.25, 0.2, 0.2);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	EMISSION = base.rgb * glow + vec3(0.5, 0.6, 0.75) * rim * 0.12;
}
"""

const HAIR_SHADER := """
shader_type spatial;
render_mode cull_disabled;
//NOISE
void fragment(){
	float strand = vnoise(vec2(UV.x * 160.0, UV.y * 3.0));
	float clump = vnoise(vec2(UV.x * 18.0, UV.y * 1.5));
	ALBEDO = vec3(0.012, 0.010, 0.010) + vec3(0.03, 0.025, 0.022) * strand;
	ROUGHNESS = mix(0.22, 0.5, clump);
	SPECULAR = 0.7;
	NORMAL_MAP = normalize(vec3(0.5 + (strand - 0.5) * 0.8, 0.5, 1.0));
}
"""

static func _shader(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code.replace("//NOISE", NOISE)
	m.shader = sh
	return m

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
	var cloth := _shader(CLOTH_SHADER)
	var skin := _shader(SKIN_SHADER)
	var hair := _shader(HAIR_SHADER)
	# saree body
	var body := CylinderMesh.new()
	body.top_radius = 0.16
	body.bottom_radius = 0.46
	body.height = 1.5
	body.radial_segments = 40
	body.rings = 28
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

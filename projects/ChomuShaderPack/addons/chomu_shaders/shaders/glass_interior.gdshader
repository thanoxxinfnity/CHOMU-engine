// CHoMU Window Glass with fake interior (interior mapping). Put on a QuadMesh / building face.
// Each window cell shows a 3D-looking room with random wall colour and lights on/off,
// window frame, and glossy glass reflection on top. No extra geometry needed.
// Renderer: all (Forward+, Mobile, Compatibility).
shader_type spatial;

uniform vec2 windows = vec2(4.0, 3.0);           // window cells across U and V
uniform float room_depth : hint_range(0.2, 3.0) = 1.0;
uniform float frame_width : hint_range(0.0, 0.3) = 0.08;
uniform vec4 frame_color : source_color = vec4(0.12, 0.12, 0.13, 1.0);
uniform vec4 wall_color_a : source_color = vec4(0.85, 0.78, 0.65, 1.0);
uniform vec4 wall_color_b : source_color = vec4(0.55, 0.65, 0.75, 1.0);
uniform vec4 floor_color : source_color = vec4(0.35, 0.25, 0.18, 1.0);
uniform vec4 light_color : source_color = vec4(1.0, 0.82, 0.55, 1.0);
uniform float lights_on : hint_range(0.0, 1.0) = 0.5;  // fraction of rooms lit
uniform float interior_brightness : hint_range(0.0, 4.0) = 1.0; // raise at night
uniform float glass_roughness : hint_range(0.0, 1.0) = 0.05;
uniform float curtain_chance : hint_range(0.0, 1.0) = 0.3;

varying vec3 tan_view;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 v = wp - INV_VIEW_MATRIX[3].xyz;
	vec3 t = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);
	vec3 b = normalize((MODEL_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tan_view = vec3(dot(v, t), dot(v, b), dot(v, n));
}

void fragment() {
	vec2 g = UV * windows;
	vec2 id = floor(g);
	vec2 c = fract(g);
	float h = hash(id);
	// frame
	vec2 fr = step(vec2(frame_width), c) * step(c, vec2(1.0 - frame_width));
	float glass = fr.x * fr.y;

	vec3 d = normalize(tan_view);
	d.z = min(d.z, -0.001);
	vec3 o = vec3(c * 2.0 - 1.0, 0.0);
	vec3 inv = 1.0 / d;
	float tx = (sign(d.x) - o.x) * inv.x;
	float ty = (sign(d.y) - o.y) * inv.y;
	float tz = (-2.0 * room_depth - o.z) * inv.z;
	float tmin = min(min(tx, ty), tz);
	vec3 hit = o + d * tmin;
	vec3 wall = mix(wall_color_a.rgb, wall_color_b.rgb, hash(id + 3.7));
	vec3 room;
	if (tmin == tz) {
		room = wall * 0.8; // back wall
	} else if (tmin == ty) {
		room = (d.y > 0.0) ? floor_color.rgb : vec3(0.9); // floor / ceiling (UV v grows downwards)
	} else {
		room = wall * 0.65; // side walls
	}
	float depth_shade = 1.0 - clamp(-hit.z / (2.0 * room_depth), 0.0, 1.0) * 0.5;
	float lit = step(1.0 - lights_on, hash(id + 11.1));
	vec3 interior = room * depth_shade * mix(vec3(0.08), light_color.rgb, lit);
	if (hash(id + 5.3) < curtain_chance) {
		float cur = step(0.55, abs(c.x - 0.5) * 2.0);
		interior = mix(interior, wall_color_b.rgb * 0.4 * (lit + 0.2), cur);
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(frame_color.rgb, vec3(0.02), glass);
	METALLIC = mix(0.6, 0.0, glass);
	ROUGHNESS = mix(0.5, glass_roughness, glass);
	SPECULAR = 0.5;
	EMISSION = interior * interior_brightness * glass * (1.0 - fres * 0.7);
}

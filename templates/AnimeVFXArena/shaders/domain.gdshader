// Sphere field ("domain") interior: dark void, swirling luminous rings, starfield and
// a bright rim where the sphere meets the world. Seen from inside (cull_front).
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec3 void_color : source_color = vec3(0.01, 0.0, 0.03);
uniform vec3 ring_color : source_color = vec3(1.0, 0.55, 0.05);
uniform vec3 star_color : source_color = vec3(0.7, 0.85, 1.0);
uniform float intensity = 3.0;
uniform float open = 1.0;     // 0..1 reveal
varying vec3 dir;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() { dir = normalize(VERTEX); }
void fragment() {
	vec2 sph = vec2(atan(dir.z, dir.x) / 6.2831 + 0.5, acos(clamp(dir.y, -1.0, 1.0)) / 3.1416);
	float rings = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float r = sin((sph.y * (10.0 + fi * 6.0) + sph.x * (2.0 + fi)) * 6.2831 - TIME * (0.6 + fi * 0.35));
		rings += smoothstep(0.96, 1.0, r) * (1.0 - fi * 0.2);
	}
	vec2 sg = sph * vec2(420.0, 220.0);
	float s = hash(floor(sg));
	float stars = step(0.996, s) * (0.5 + 0.5 * sin(TIME * 3.0 + s * 60.0));
	float horizon = exp(-pow((dir.y + 0.02) * 9.0, 2.0));
	vec3 c = void_color + ring_color * rings * intensity + star_color * stars * 2.0 + ring_color * horizon * 1.5;
	float reveal = smoothstep(open * 1.2 - 0.2, open * 1.2, 1.0 - (dir.y * 0.5 + 0.5));
	ALBEDO = c;
	if (open < 0.999 && (1.0 - (dir.y * 0.5 + 0.5)) > open * 1.2) discard;
}

// Blue energy orb: layered fresnel shell with swirling noise bands and a white-hot core.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
uniform vec3 core_color : source_color = vec3(0.85, 0.95, 1.0);
uniform vec3 edge_color : source_color = vec3(0.1, 0.45, 1.0);
uniform float intensity = 4.0;
uniform float swirl_speed = 3.0;
varying vec3 lp;
float hash(vec3 p) { return fract(sin(dot(p, vec3(17.1, 113.7, 271.9))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
void vertex() { lp = VERTEX; }
void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float a = atan(lp.z, lp.x) + TIME * swirl_speed + lp.y * 4.0;
	float bands = noise(vec3(cos(a) * 2.0, lp.y * 6.0 - TIME * 2.0, sin(a) * 2.0) * 2.5);
	float core = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 6.0);
	vec3 c = mix(edge_color, core_color, core) * (0.4 + bands * 0.9) + edge_color * fres * 2.0;
	ALBEDO = c * intensity;
	ALPHA = clamp(fres * 1.5 + core + bands * 0.3, 0.0, 1.0);
}

// Wind-swept grass tufts (MultiMesh). UV.y: 0 = tip, 1 = root.
// 1.5.1: colours sampled from the Leafy Grass photoscan, lush/dry patches + per-tuft jitter, distance fade to the
// ground colour so the tufts blend into the terrain texture instead of reading as separate spikes.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform vec3 root_color : source_color = vec3(0.13, 0.16, 0.06);
uniform vec3 tip_color : source_color = vec3(0.42, 0.52, 0.2);
uniform vec3 dry_color : source_color = vec3(0.6, 0.55, 0.3);
uniform float wind_strength = 0.12;
uniform vec2 wind_dir = vec2(1.0, 0.4);
varying float h;
varying vec3 wp;
varying float jitter;
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x), mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}
void vertex() {
	h = 1.0 - UV.y;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	jitter = hash12(origin.xz * 3.7);
	float gust = sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.2) * 0.6 + sin(TIME * 3.1 + wp.x * 1.3) * 0.25;
	VERTEX.xz += normalize(wind_dir) * gust * wind_strength * h * h;
	NORMAL = mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.8);
}
void fragment() {
	float patch = vnoise(wp.xz * 0.09);
	vec3 tip = mix(tip_color, dry_color, smoothstep(0.35, 0.85, patch) * 0.7);
	tip *= mix(0.8, 1.12, jitter);
	vec3 col = mix(root_color, tip, smoothstep(0.0, 0.9, h));
	ALBEDO = col;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.18, 0.24, 0.08) * h;
	AO = mix(0.45, 1.0, h);
	AO_LIGHT_AFFECT = 0.5;
}

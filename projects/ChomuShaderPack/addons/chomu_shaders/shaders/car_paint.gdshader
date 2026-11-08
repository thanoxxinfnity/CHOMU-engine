// CHoMU Car Paint - metallic base + sparkling flakes + clearcoat.
// Renderer: Forward+ and Mobile (full clearcoat). Compatibility: clearcoat is ignored,
// flakes + metallic still work -> acceptable fallback, no change needed.
shader_type spatial;
render_mode cull_back;

uniform vec4 paint_color : source_color = vec4(0.62, 0.02, 0.04, 1.0);
uniform vec4 flip_color : source_color = vec4(0.25, 0.0, 0.05, 1.0); // colour at grazing angles
uniform float metallic : hint_range(0.0, 1.0) = 0.6;
uniform float base_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 1.0;
uniform float clearcoat_gloss : hint_range(0.0, 1.0) = 0.95;
uniform float flake_scale = 900.0;
uniform float flake_density : hint_range(0.0, 1.0) = 0.5;
uniform float flake_strength : hint_range(0.0, 1.0) = 0.35;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;

varying vec3 obj_pos;

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec3 col = mix(paint_color.rgb, flip_color.rgb, fres);
	vec3 cell = floor(obj_pos * flake_scale);
	vec3 h = hash33(cell);
	float flake = step(1.0 - flake_density * 0.5, h.x);
	vec3 fn = normalize(h - 0.5);
	NORMAL = normalize(mix(NORMAL, NORMAL + fn * 0.6, flake * flake_strength));
	ALBEDO = mix(col, col * 1.6 + 0.05, flake * flake_strength);
	ALBEDO = mix(ALBEDO, vec3(0.35, 0.3, 0.25), dirt * 0.6);
	METALLIC = mix(metallic, 1.0, flake * flake_strength);
	ROUGHNESS = mix(base_roughness, 0.8, dirt);
	CLEARCOAT = clearcoat_amount * (1.0 - dirt);
	CLEARCOAT_ROUGHNESS = 1.0 - clearcoat_gloss;
}

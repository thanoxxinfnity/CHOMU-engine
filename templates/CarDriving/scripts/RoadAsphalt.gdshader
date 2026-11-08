// CHoMU Car Driving - road surface (MIT, own work).
// Poly Haven asphalt (diff / nor_gl / arm) + painted road markings + wet patches.
// UV.x runs 0..1 across the road, UV.y = metres along the track / road_width.
// Works on Forward+, Mobile and Compatibility; on Forward+ the glossy wet patches
// are picked up by SSR (screen-space reflections).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float road_width = 12.0;
uniform float tile_m = 4.0;              // asphalt texture repeat in metres
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
uniform vec3 paint_color : source_color = vec3(0.86, 0.86, 0.82);
uniform vec3 tint : source_color = vec3(0.82, 0.82, 0.84);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return vnoise(p) * 0.55 + vnoise(p * 2.03) * 0.3 + vnoise(p * 4.1) * 0.15; }

// soft-edged band between a and b (in metres), anti-aliased with fwidth
float band(float x, float a, float b) {
	float w = max(fwidth(x), 0.004);
	return smoothstep(a - w, a + w, x) * (1.0 - smoothstep(b - w, b + w, x));
}

void fragment() {
	vec2 m = vec2((UV.x - 0.5) * road_width, UV.y * road_width);   // metres: x across, y along
	vec2 tuv = m / tile_m;
	vec3 base = texture(albedo_tex, tuv).rgb * tint;
	vec3 arm = texture(arm_tex, tuv).rgb;
	vec3 nrm = texture(normal_tex, tuv).rgb;
	float rough = arm.g;
	float ao = arm.r;

	// ---- road markings: solid edge lines + dashed centre line, worn by the aggregate
	float ax = abs(m.x);
	float edge = band(ax, road_width * 0.5 - 0.55, road_width * 0.5 - 0.3);
	float dash = band(ax, 0.0, 0.08) * step(fract(m.y / 9.0), 0.4);
	float lum = dot(base, vec3(0.333));
	float wear = smoothstep(0.18, 0.5, fbm(m * 3.0) * 0.6 + lum * 1.2);
	float paint = clamp(edge + dash, 0.0, 1.0) * wear;
	// tyre-darkened racing line in the middle of each lane
	float rubber = (1.0 - smoothstep(0.6, 2.2, abs(ax - road_width * 0.25))) * 0.25 * fbm(m * vec2(0.6, 0.05));

	vec3 col = base * (1.0 - rubber);
	col = mix(col, paint_color, paint);
	rough = mix(rough, 0.55, paint);
	nrm = mix(nrm, vec3(0.5, 0.5, 1.0), paint * 0.7);

	// ---- wetness: damp everywhere, puddles in low-frequency patches and near the edges
	float patches = smoothstep(0.42, 0.68, fbm(m * 0.08 + 7.3) + smoothstep(road_width * 0.32, road_width * 0.5, ax) * 0.25);
	float damp = wetness * 0.55;
	float puddle = wetness * patches;
	float wet = max(damp, puddle);
	col *= mix(1.0, 0.55, wet * (1.0 - paint * 0.5));          // wet asphalt darkens
	rough = mix(rough, 0.32, damp);
	rough = mix(rough, 0.03, puddle);                            // standing water is a mirror
	nrm = mix(nrm, vec3(0.5, 0.5, 1.0), puddle * 0.9);           // water fills the texture

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	METALLIC = 0.0;
	SPECULAR = mix(0.5, 0.65, wet);
	AO = ao;
	AO_LIGHT_AFFECT = 0.2;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.0;
}

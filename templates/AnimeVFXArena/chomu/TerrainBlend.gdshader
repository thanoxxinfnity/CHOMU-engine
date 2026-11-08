// CHoMU terrain blend v2 (1.5.1): 3 photoscanned PBR layers (grass / dirt / rock) mixed by painted
// vertex colour (R = dirt, G = rock), slope, height-aware edges and a noise breakup.
// Realism pass: noise-driven anti-tiling (no constant 50/50 smear), large-scale colour variation
// (dry / lush patches), distance-based detail fade so far hills don't show a repeating pattern.
// Works on Forward+, Mobile and Compatibility renderers (9-12 texture samples).
shader_type spatial;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D breakup : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float uv_scale = 0.18;
uniform float rock_slope = 0.32;
uniform float noise_dirt = 0.25;
uniform vec3 grass_tint : source_color = vec3(1.0);
// 1.5.1 realism controls
uniform vec3 dry_tint : source_color = vec3(1.08, 0.98, 0.78);
uniform vec3 lush_tint : source_color = vec3(0.82, 0.92, 0.74);
uniform float macro_strength = 0.6;
uniform float detail_fade_start = 35.0;
uniform float detail_fade_end = 140.0;
uniform float normal_strength = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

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
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float far = smoothstep(detail_fade_start, detail_fade_end, dist);
	vec2 uv = wpos.xz * uv_scale;
	// second, rotated + larger sample; picked by a noise mask (hides the tile grid without smearing)
	vec2 uv2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * uv * 0.37 + vec2(0.23, 0.71);
	float n = texture(breakup, wpos.xz * 0.012).r;
	float m1 = vnoise(wpos.xz * 0.045);
	float m2 = vnoise(wpos.xz * 0.011 + 17.0);
	float pick = clamp(smoothstep(0.35, 0.65, m1) + far * 0.6, 0.0, 1.0);
	float slope = 1.0 - wnrm.y;
	float w_rock = clamp(max(smoothstep(rock_slope, rock_slope + 0.12, slope), COLOR.g), 0.0, 1.0);
	float w_dirt = clamp(max(COLOR.r, smoothstep(1.0 - noise_dirt, 1.0 - noise_dirt + 0.08, n)), 0.0, 1.0) * (1.0 - w_rock);

	vec3 ga1 = texture(grass_albedo, uv).rgb;
	vec3 ga2 = texture(grass_albedo, uv2).rgb;
	vec3 ga = mix(ga1, ga2, pick) * grass_tint;
	vec3 da = texture(dirt_albedo, uv * 1.3).rgb;
	vec3 ra = texture(rock_albedo, uv * 0.6).rgb;
	vec3 gn = mix(texture(grass_normal, uv).rgb, texture(grass_normal, uv2).rgb, pick);
	vec3 dn = texture(dirt_normal, uv * 1.3).rgb;
	vec3 rn = texture(rock_normal, uv * 0.6).rgb;
	vec3 gm = texture(grass_arm, uv).rgb;
	vec3 dm = texture(dirt_arm, uv * 1.3).rgb;
	vec3 rm = texture(rock_arm, uv * 0.6).rgb;

	// height-aware dirt edge: dirt shows first where the grass texture is dark (gaps between blades)
	float gh = dot(ga1, vec3(0.333));
	w_dirt = clamp(w_dirt + (0.5 - gh) * 0.6 * w_dirt * (1.0 - w_dirt) * 4.0, 0.0, 1.0);
	float w_grass = clamp(1.0 - w_rock - w_dirt, 0.0, 1.0);

	// large-scale colour variation: dry and lush patches, slightly darker far away (aerial depth)
	vec3 macro = mix(lush_tint, dry_tint, m2);
	ga *= mix(vec3(1.0), macro, macro_strength);
	da *= mix(vec3(1.0), mix(vec3(0.92), vec3(1.06), m1), macro_strength);

	ALBEDO = ga * w_grass + da * w_dirt + ra * w_rock;
	vec3 nrm = gn * w_grass + dn * w_dirt + rn * w_rock;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), nrm, (1.0 - far * 0.6));
	NORMAL_MAP_DEPTH = normal_strength;
	vec3 arm = gm * w_grass + dm * w_dirt + rm * w_rock;
	AO = arm.r;
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = clamp(arm.g + far * 0.08, 0.0, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.35;
}

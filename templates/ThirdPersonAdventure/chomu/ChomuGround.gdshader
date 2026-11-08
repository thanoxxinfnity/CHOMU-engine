// CHoMU ground v1 (1.5.1): one photoscanned PBR layer (+ optional second layer in patches) for big flat
// grounds (yards, fields, verges). Noise-driven anti-tiling, large-scale colour variation and distance
// detail fade so a 900 m plane does not show a repeating tile. Forward+, Mobile and Compatibility.
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool use_layer2 = false;
uniform sampler2D albedo2_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal2_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm2_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float uv_scale = 0.12;
uniform float uv2_scale = 0.2;
uniform float layer2_amount = 0.3;   // 0..1 coverage of the second layer
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 tint_a : source_color = vec3(0.86, 0.92, 0.78);
uniform vec3 tint_b : source_color = vec3(1.08, 1.0, 0.84);
uniform float macro_strength = 0.55;
uniform float normal_strength = 1.0;
uniform float detail_fade_start = 30.0;
uniform float detail_fade_end = 160.0;
uniform float roughness_offset = 0.0;

varying vec3 wpos;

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
}

void fragment() {
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float far = smoothstep(detail_fade_start, detail_fade_end, dist);
	vec2 uv = wpos.xz * uv_scale;
	vec2 uvb = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * uv * 0.33 + vec2(0.37, 0.11);
	float m1 = vnoise(wpos.xz * 0.05);
	float m2 = vnoise(wpos.xz * 0.012 + 31.0);
	float pick = clamp(smoothstep(0.35, 0.65, m1) + far * 0.6, 0.0, 1.0);
	vec3 a = mix(texture(albedo_tex, uv).rgb, texture(albedo_tex, uvb).rgb, pick);
	vec3 nm = mix(texture(normal_tex, uv).rgb, texture(normal_tex, uvb).rgb, pick);
	vec3 arm = mix(texture(arm_tex, uv).rgb, texture(arm_tex, uvb).rgb, pick);
	a *= tint * mix(vec3(1.0), mix(tint_a, tint_b, m2), macro_strength);
	if (use_layer2) {
		float pn = vnoise(wpos.xz * 0.03 + 7.0) * 0.7 + vnoise(wpos.xz * 0.13) * 0.3;
		float w2 = smoothstep(1.0 - layer2_amount - 0.06, 1.0 - layer2_amount + 0.06, pn);
		vec2 uv2 = wpos.xz * uv2_scale;
		a = mix(a, texture(albedo2_tex, uv2).rgb * mix(vec3(0.94), vec3(1.05), m1), w2);
		nm = mix(nm, texture(normal2_tex, uv2).rgb, w2);
		arm = mix(arm, texture(arm2_tex, uv2).rgb, w2);
	}
	ALBEDO = a;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), nm, 1.0 - far * 0.6);
	NORMAL_MAP_DEPTH = normal_strength;
	AO = arm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = clamp(arm.g + roughness_offset + far * 0.06, 0.0, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.4;
}

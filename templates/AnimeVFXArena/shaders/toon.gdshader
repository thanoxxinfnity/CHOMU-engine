// Cel / toon shading: 3 hard light bands, coloured shadow, rim light, specular dot.
// Optional gradient map (ramp_mix > 0): texture luminance -> ramp_dark..ramp_light, for flat anime colours.
shader_type spatial;
render_mode diffuse_toon, specular_toon;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// 1.5.1 polish: optional photoscanned grain (Poly Haven Rock Surface, greyscale) so stone reads as stone, not flat paint
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 6.0;
uniform float detail_strength = 0.0;
uniform bool detail_world = false;
varying vec3 wpos_t;
varying vec3 wnrm_t;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 shadow_color : source_color = vec3(0.36, 0.46, 0.72);
uniform vec3 rim_color : source_color = vec3(0.6, 0.85, 1.0);
uniform float rim_amount = 0.72;
uniform float bands = 3.0;
uniform float emission_boost = 0.0;
uniform float specular_amount = 0.4;
uniform float ramp_mix = 0.0;
uniform vec3 ramp_dark : source_color = vec3(0.05, 0.12, 0.35);
uniform vec3 ramp_light : source_color = vec3(0.95, 0.97, 1.0);
uniform float ramp_gain = 1.6;
void vertex() {
	wpos_t = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm_t = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec4 t = texture(albedo_tex, UV) * tint;
	if (detail_strength > 0.0) {
		vec2 duv = detail_world ? (abs(wnrm_t.y) > 0.5 ? wpos_t.xz : vec2(wpos_t.x + wpos_t.z, wpos_t.y)) / detail_scale : UV * detail_scale;
		float g = texture(detail_tex, duv).r;
		// soft-quantised grain keeps the anime read (2 tones) while adding real stone breakup
		float gq = mix(g, floor(g * 4.0 + 0.5) / 4.0, 0.5);
		t.rgb *= mix(1.0, 0.55 + gq * 0.9, detail_strength);
	}
	float lum = clamp(dot(t.rgb, vec3(0.299, 0.587, 0.114)) * ramp_gain, 0.0, 1.0);
	vec3 ramp = mix(ramp_dark, ramp_light, smoothstep(0.08, 0.92, lum));
	t.rgb = mix(t.rgb, ramp * tint.rgb, ramp_mix);
	ALBEDO = t.rgb;
	EMISSION = t.rgb * emission_boost;
	ROUGHNESS = 0.6;
}
void light() {
	float ndl = dot(NORMAL, LIGHT);
	float l = clamp(ndl * 0.5 + 0.5, 0.0, 1.0) * ATTENUATION;
	float q = floor(l * bands + 0.35) / bands;
	q = clamp(q, 0.0, 1.0);
	vec3 shade = mix(shadow_color, vec3(1.0), q);
	DIFFUSE_LIGHT += ALBEDO * shade * LIGHT_COLOR / PI * 1.6;
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	rim = smoothstep(rim_amount - 0.02, rim_amount + 0.02, rim * pow(max(ndl, 0.0) + 0.3, 0.4));
	DIFFUSE_LIGHT += rim * rim_color * LIGHT_COLOR / PI * 0.8;
	vec3 h = normalize(LIGHT + VIEW);
	float spec = step(0.985, dot(NORMAL, h)) * ATTENUATION;
	SPECULAR_LIGHT += spec * LIGHT_COLOR * specular_amount;
}

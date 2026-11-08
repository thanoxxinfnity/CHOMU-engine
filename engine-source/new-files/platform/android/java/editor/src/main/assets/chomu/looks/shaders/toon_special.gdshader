// CHoMU "Special Grade Anime" cel shader (CHoMU Engine 1.3).
// Hard two-tone cel shading with a coloured shadow band, a bright highlight band, crisp anime specular,
// a strong fresnel rim light (lit-side biased, like cursed-energy edge glow) and an optional emissive glow
// that feeds the bloom. Pair with toon_outline.gdshader as next_pass for the ink outline.
// Renderer: Forward+, Mobile and Compatibility (custom light() works everywhere; no screen/depth reads).
shader_type spatial;
render_mode cull_back;

uniform vec4 albedo : source_color = vec4(1.0, 0.86, 0.8, 1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform float texture_blur : hint_range(0.0, 8.0) = 2.5;   // flattens painted textures into anime colour areas
uniform float texture_detail : hint_range(0.0, 1.0) = 0.7;

group_uniforms cel;
uniform vec4 shade_color : source_color = vec4(0.38, 0.32, 0.6, 1.0); // colour of the shadow band (not grey!)
uniform float shade_threshold : hint_range(0.0, 1.0) = 0.42;
uniform float shade_softness : hint_range(0.0, 0.2) = 0.012;
uniform float highlight_threshold : hint_range(0.0, 1.0) = 0.86;
uniform float highlight_boost : hint_range(0.0, 1.0) = 0.1;
group_uniforms;

group_uniforms rim;
uniform vec4 rim_color : source_color = vec4(0.62, 0.86, 1.0, 1.0);
uniform float rim_strength : hint_range(0.0, 4.0) = 1.7;
uniform float rim_width : hint_range(0.0, 1.0) = 0.3;
uniform float rim_light_bias : hint_range(0.0, 1.0) = 0.65; // 1 = rim only on the lit side
uniform float ambient_rim : hint_range(0.0, 1.0) = 0.15;    // faint rim even in shadow
group_uniforms;

group_uniforms specular;
uniform float specular_size : hint_range(0.0, 1.0) = 0.22;
uniform float specular_strength : hint_range(0.0, 4.0) = 1.3;
group_uniforms;

group_uniforms glow;
uniform vec4 glow_color : source_color = vec4(0.45, 0.65, 1.0, 1.0);
uniform float glow_energy : hint_range(0.0, 8.0) = 0.0; // >0: self-lit (eyes, cursed energy, VFX) -> blooms
group_uniforms;

float rim_mask(vec3 n, vec3 v) {
	float f = 1.0 - clamp(dot(n, v), 0.0, 1.0);
	return smoothstep(1.0 - rim_width, 1.0 - rim_width + 0.025, f);
}

void fragment() {
	vec3 base = albedo.rgb;
	if (use_texture) {
		vec3 avg = textureLod(albedo_texture, vec2(0.5), 10.0).rgb;
		base *= mix(avg, textureLod(albedo_texture, UV, texture_blur).rgb, texture_detail);
	}
	ALBEDO = base;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	EMISSION = glow_color.rgb * glow_energy + rim_color.rgb * rim_mask(NORMAL, VIEW) * ambient_rim * rim_strength * 0.25;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Shadow is thresholded separately from N.L so soft shadow edges / acne don't smear the cel bands.
	float shadow = smoothstep(0.35, 0.65, ATTENUATION);
	float band = smoothstep(shade_threshold - shade_softness, shade_threshold + shade_softness, ndl) * shadow;
	float hi = smoothstep(highlight_threshold - shade_softness, highlight_threshold + shade_softness, ndl) * shadow;
	vec3 tone = mix(shade_color.rgb, vec3(1.0), band) + vec3(highlight_boost * hi);
	// diffuse_light is multiplied by ALBEDO by the engine afterwards.
	DIFFUSE_LIGHT += tone * LIGHT_COLOR / 3.14159;
	vec3 h = normalize(LIGHT + VIEW);
	float spec = step(1.0 - specular_size * 0.12, dot(NORMAL, h)) * band;
	SPECULAR_LIGHT += spec * specular_strength * LIGHT_COLOR / 3.14159;
	float side = mix(1.0, band, rim_light_bias);
	SPECULAR_LIGHT += rim_mask(NORMAL, VIEW) * side * rim_strength * rim_color.rgb * LIGHT_COLOR / 3.14159;
}

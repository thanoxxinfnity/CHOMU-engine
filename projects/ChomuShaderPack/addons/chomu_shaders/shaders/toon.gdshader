// CHoMU Toon / Cel shader (Anime look). Stepped light bands + rim + hard specular.
// Renderer: Forward+, Mobile, Compatibility (custom light() works everywhere).
// Pair with toon_outline.gdshader as next_pass for the black anime outline.
shader_type spatial;
render_mode cull_back;

uniform vec4 albedo : source_color = vec4(1.0, 0.85, 0.8, 1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform float texture_blur : hint_range(0.0, 8.0) = 5.0; // higher = flatter anime colours
uniform float texture_detail : hint_range(0.0, 1.0) = 0.4; // 0 = flat colour, 1 = full texture
uniform bool use_triplanar = false;  // sample the texture in world space (for UV-less buildings)
uniform float triplanar_scale = 0.33; // repeats per metre when use_triplanar is on
uniform vec4 shade_color : source_color = vec4(0.55, 0.45, 0.7, 1.0); // tint of the shadow band
uniform int bands : hint_range(1, 5) = 2;
uniform float band_softness : hint_range(0.0, 0.2) = 0.02;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.6;
uniform float rim_width : hint_range(0.0, 1.0) = 0.35;
uniform vec4 rim_color : source_color = vec4(1.0);
uniform float specular_size : hint_range(0.0, 1.0) = 0.15;
uniform float specular_strength : hint_range(0.0, 2.0) = 0.6;

varying vec3 v_wpos;
varying vec3 v_wnrm;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = albedo.rgb;
	if (use_texture) {
		if (use_triplanar) {
			vec3 bw = pow(abs(v_wnrm), vec3(4.0));
			bw /= (bw.x + bw.y + bw.z + 1e-4);
			vec3 p = v_wpos * triplanar_scale;
			vec3 t = textureLod(albedo_texture, p.zy, texture_blur).rgb * bw.x
				+ textureLod(albedo_texture, p.xz, texture_blur).rgb * bw.y
				+ textureLod(albedo_texture, p.xy, texture_blur).rgb * bw.z;
			vec3 avg = textureLod(albedo_texture, vec2(0.5), 10.0).rgb;
			base *= mix(avg, t, texture_detail);
		} else {
			vec3 avg = textureLod(albedo_texture, vec2(0.5), 10.0).rgb;
			base *= mix(avg, textureLod(albedo_texture, UV, texture_blur).rgb, texture_detail);
		}
	}
	ALBEDO = base;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = clamp(ndl * ATTENUATION, 0.0, 1.0);
	float stepped = 0.0;
	float n = float(bands);
	for (int i = 1; i <= 5; i++) {
		if (i > bands) break;
		float th = float(i) / (n + 1.0);
		stepped += smoothstep(th - band_softness, th + band_softness, lit) / n;
	}
	vec3 shade = mix(shade_color.rgb, vec3(1.0), stepped);
	DIFFUSE_LIGHT += ALBEDO * shade * LIGHT_COLOR / 3.14159;
	vec3 h = normalize(LIGHT + VIEW);
	float spec = step(1.0 - specular_size * 0.2, dot(NORMAL, h)) * stepped;
	SPECULAR_LIGHT += spec * specular_strength * LIGHT_COLOR / 3.14159;
	float rim = (1.0 - dot(NORMAL, VIEW));
	rim = smoothstep(1.0 - rim_width, 1.0 - rim_width + 0.02, rim) * stepped;
	SPECULAR_LIGHT += rim * rim_strength * rim_color.rgb * LIGHT_COLOR / 3.14159;
}

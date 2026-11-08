// CHoMU Triplanar PBR - no UVs needed, perfect for box/blockout buildings and terrain.
// Albedo + normal + roughness + AO projected on world X/Y/Z and blended.
// Renderer: all. Mobile tip: 9 texture reads per map set; use 1k textures on phones.
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float scale = 0.33;              // repeats per metre
uniform float blend_sharpness : hint_range(1.0, 32.0) = 6.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_mul : hint_range(0.0, 2.0) = 1.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 unpack_n(vec3 c) { return c * 2.0 - 1.0; }

void fragment() {
	vec3 bw = pow(abs(wnrm), vec3(blend_sharpness));
	bw /= (bw.x + bw.y + bw.z);
	vec2 ux = wpos.zy * scale;
	vec2 uy = wpos.xz * scale;
	vec2 uz = wpos.xy * scale;

	vec3 alb = texture(albedo_tex, ux).rgb * bw.x + texture(albedo_tex, uy).rgb * bw.y + texture(albedo_tex, uz).rgb * bw.z;
	float rough = texture(roughness_tex, ux).g * bw.x + texture(roughness_tex, uy).g * bw.y + texture(roughness_tex, uz).g * bw.z;
	float ao = texture(ao_tex, ux).r * bw.x + texture(ao_tex, uy).r * bw.y + texture(ao_tex, uz).r * bw.z;

	// whiteout-blended triplanar normals -> world space
	vec3 tx = unpack_n(texture(normal_tex, ux).rgb); tx.xy *= normal_strength;
	vec3 ty = unpack_n(texture(normal_tex, uy).rgb); ty.xy *= normal_strength;
	vec3 tz = unpack_n(texture(normal_tex, uz).rgb); tz.xy *= normal_strength;
	vec3 an = abs(wnrm);
	tx = vec3(tx.xy + wnrm.zy, an.x * tx.z);
	ty = vec3(ty.xy + wnrm.xz, an.y * ty.z);
	tz = vec3(tz.xy + wnrm.xy, an.z * tz.z);
	vec3 n = normalize(tx.zyx * bw.x + ty.xzy * bw.y + tz.xyz * bw.z);

	ALBEDO = alb * tint.rgb;
	ROUGHNESS = clamp(rough * roughness_mul, 0.0, 1.0);
	METALLIC = metallic;
	AO = mix(1.0, ao, ao_strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}

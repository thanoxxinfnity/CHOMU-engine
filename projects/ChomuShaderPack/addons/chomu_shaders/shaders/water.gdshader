// CHoMU Water (Forward+ / Mobile). Gerstner-ish waves, depth colour, refraction, edge foam.
// Uses hint_depth_texture + hint_screen_texture. For Compatibility or very low-end phones use
// water_mobile.gdshader (no screen/depth reads).
shader_type spatial;
render_mode cull_back, depth_draw_always;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec4 shallow_color : source_color = vec4(0.12, 0.45, 0.5, 1.0);
uniform vec4 deep_color : source_color = vec4(0.02, 0.09, 0.16, 1.0);
uniform float depth_fade = 2.5;
uniform float wave_height = 0.06;
uniform float wave_speed = 1.0;
uniform float wave_scale = 0.6;
uniform float refraction : hint_range(0.0, 0.1) = 0.03;
uniform float foam_width = 0.35;
uniform vec4 foam_color : source_color = vec4(0.9, 0.95, 1.0, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.04;

varying vec3 wpos;

vec3 wave_n(vec2 p, float t) {
	float a = sin(p.x * 1.3 + t) + sin(p.y * 1.7 - t * 1.2) * 0.8 + sin((p.x + p.y) * 2.9 + t * 1.7) * 0.4 + sin((p.x - p.y) * 5.3 - t * 2.3) * 0.2;
	float dx = cos(p.x * 1.3 + t) * 1.3 + cos((p.x + p.y) * 2.9 + t * 1.7) * 1.16 + cos((p.x - p.y) * 5.3 - t * 2.3) * 1.06;
	float dy = cos(p.y * 1.7 - t * 1.2) * 1.36 + cos((p.x + p.y) * 2.9 + t * 1.7) * 1.16 - cos((p.x - p.y) * 5.3 - t * 2.3) * 1.06;
	return vec3(dx, dy, a);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += wave_n(wpos.xz * wave_scale, TIME * wave_speed).z * wave_height;
}

void fragment() {
	vec3 w = wave_n(wpos.xz * wave_scale * 3.0, TIME * wave_speed * 1.5);
	vec3 n_world = normalize(vec3(-w.x * wave_height * 2.0, 1.0, -w.y * wave_height * 2.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	vec4 vpos = INV_PROJECTION_MATRIX * ndc;
	float scene_depth = -vpos.z / vpos.w;
	float water_depth = clamp((scene_depth - (-VERTEX.z)), 0.0, 100.0);
	float t = clamp(water_depth / depth_fade, 0.0, 1.0);

	vec2 ruv = SCREEN_UV + n_world.xz * refraction * t;
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;
	vec3 water = mix(shallow_color.rgb, deep_color.rgb, t);
	float foam = 1.0 - smoothstep(0.0, foam_width, water_depth);
	vec3 col = mix(refr * water * 1.6, water, t * 0.8);
	col = mix(col, foam_color.rgb, foam * 0.8);
	ALBEDO = col;
	ROUGHNESS = roughness;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}

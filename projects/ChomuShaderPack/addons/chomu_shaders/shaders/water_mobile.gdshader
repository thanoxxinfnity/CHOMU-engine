// CHoMU Water - mobile/Compatibility fallback. No screen or depth texture reads:
// vertex waves + analytic normals + fresnel colour. Cheap on any phone.
shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_opaque;

uniform vec4 shallow_color : source_color = vec4(0.1, 0.42, 0.48, 0.85);
uniform vec4 deep_color : source_color = vec4(0.02, 0.1, 0.18, 0.95);
uniform float wave_height = 0.05;
uniform float wave_speed = 1.0;
uniform float wave_scale = 0.6;
uniform float roughness : hint_range(0.0, 1.0) = 0.05;

varying vec3 wpos;

vec3 wave_n(vec2 p, float t) {
	float a = sin(p.x * 1.3 + t) + sin(p.y * 1.7 - t * 1.2) * 0.8 + sin((p.x + p.y) * 2.9 + t * 1.7) * 0.4;
	float dx = cos(p.x * 1.3 + t) * 1.3 + cos((p.x + p.y) * 2.9 + t * 1.7) * 1.16;
	float dy = cos(p.y * 1.7 - t * 1.2) * 1.36 + cos((p.x + p.y) * 2.9 + t * 1.7) * 1.16;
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
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec4 c = mix(deep_color, shallow_color, fres);
	ALBEDO = c.rgb;
	ALPHA = mix(c.a, 1.0, fres);
	ROUGHNESS = roughness;
	SPECULAR = 0.6;
}

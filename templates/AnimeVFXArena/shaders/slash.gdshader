// Red crescent slash: bright leading edge, dark-red body, noisy tail that dissolves over life.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec3 hot : source_color = vec3(1.0, 0.85, 0.75);
uniform vec3 body : source_color = vec3(1.0, 0.08, 0.05);
uniform float life = 0.0;      // 0..1
uniform float intensity = 7.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	// UV.x along the arc, UV.y across (0 outer edge, 1 inner)
	float edge = smoothstep(0.0, 0.08, UV.y) * (1.0 - smoothstep(0.08, 1.0, UV.y));
	float sweep = smoothstep(life * 1.4 - 0.4, life * 1.4, UV.x);   // reveal along the arc
	float fade = 1.0 - smoothstep(0.55, 1.0, life);
	float n = hash(floor(vec2(UV.x * 60.0, UV.y * 8.0)) + floor(life * 20.0));
	float tail = step(n, 1.0 - UV.y * 0.9);
	vec3 c = mix(body, hot, pow(1.0 - UV.y, 6.0));
	ALBEDO = c * intensity;
	ALPHA = clamp(edge * sweep * fade * tail * 1.6, 0.0, 1.0);
}

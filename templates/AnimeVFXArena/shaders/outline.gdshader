// Inverted-hull outline (use as next_pass). Width scales with distance a little.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec4 outline_color : source_color = vec4(0.03, 0.02, 0.06, 1.0);
uniform float width = 0.012;
void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 off = normalize((PROJECTION_MATRIX * vec4(n, 0.0)).xy);
	clip.xy += off * width * clip.w * 0.5;
	POSITION = clip;
}
void fragment() { ALBEDO = outline_color.rgb; }

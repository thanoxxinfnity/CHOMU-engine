// CHoMU Toon outline (inverted hull). Use as next_pass of toon.gdshader (or any material).
// Renderer: all (Forward+, Mobile, Compatibility). Needs smooth normals for clean lines.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;

uniform vec4 outline_color : source_color = vec4(0.06, 0.04, 0.08, 1.0);
uniform float outline_width : hint_range(0.0, 0.2) = 0.045;  // metres (object space)
uniform bool grow_with_distance = true; // keeps lines visible far away

void vertex() {
	float w = outline_width;
	if (grow_with_distance) {
		float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		w *= clamp(d / 10.0, 1.0, 2.5);
	}
	if (dot(NORMAL, NORMAL) > 1e-6) {
		VERTEX += normalize(NORMAL) * w;
	}
}

void fragment() {
	ALBEDO = outline_color.rgb;
}

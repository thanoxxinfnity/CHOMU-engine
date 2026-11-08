// CHoMU Post FX - full-screen look shader (canvas_item on a ColorRect that covers the screen).
// Works on Forward+, Mobile and Compatibility renderers.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

group_uniforms grading;
uniform float exposure : hint_range(0.0, 4.0) = 1.0;
uniform float contrast : hint_range(0.0, 3.0) = 1.0;
uniform float saturation : hint_range(0.0, 3.0) = 1.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 lift : source_color = vec3(0.0);        // added to shadows
uniform vec3 gain : source_color = vec3(1.0);        // multiplies highlights
uniform float gamma : hint_range(0.2, 3.0) = 1.0;
group_uniforms;

group_uniforms lens;
uniform float vignette : hint_range(0.0, 2.0) = 0.0;
uniform float vignette_softness : hint_range(0.05, 1.5) = 0.6;
uniform vec3 vignette_color : source_color = vec3(0.0);
uniform float chromatic_aberration : hint_range(0.0, 0.02) = 0.0;
uniform float grain : hint_range(0.0, 0.5) = 0.0;
uniform float letterbox : hint_range(0.0, 0.25) = 0.0; // cinematic bars (fraction of height)
group_uniforms;

group_uniforms stylize;
uniform float pixel_size : hint_range(0.0, 16.0) = 0.0;   // 0 = off (Retro)
uniform float posterize_levels : hint_range(0.0, 32.0) = 0.0; // 0 = off
uniform float edge_strength : hint_range(0.0, 4.0) = 0.0; // anime outline from colour edges
uniform float edge_threshold : hint_range(0.0, 1.0) = 0.15;
uniform vec3 edge_color : source_color = vec3(0.05, 0.03, 0.08);
uniform float scanlines : hint_range(0.0, 1.0) = 0.0;
uniform float flicker : hint_range(0.0, 0.3) = 0.0;       // horror light flicker
group_uniforms;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	if (pixel_size >= 1.0) {
		vec2 cell = px * pixel_size;
		uv = (floor(uv / cell) + 0.5) * cell;
	}
	vec3 col;
	if (chromatic_aberration > 0.0) {
		vec2 dir = (uv - 0.5) * chromatic_aberration;
		col.r = textureLod(screen_tex, uv + dir, 0.0).r;
		col.g = textureLod(screen_tex, uv, 0.0).g;
		col.b = textureLod(screen_tex, uv - dir, 0.0).b;
	} else {
		col = textureLod(screen_tex, uv, 0.0).rgb;
	}
	if (edge_strength > 0.0) {
		float l = luma(textureLod(screen_tex, uv + vec2(-px.x, 0.0), 0.0).rgb);
		float r = luma(textureLod(screen_tex, uv + vec2(px.x, 0.0), 0.0).rgb);
		float u = luma(textureLod(screen_tex, uv + vec2(0.0, -px.y), 0.0).rgb);
		float d = luma(textureLod(screen_tex, uv + vec2(0.0, px.y), 0.0).rgb);
		float e = length(vec2(r - l, d - u));
		float m = smoothstep(edge_threshold, edge_threshold + 0.1, e) * clamp(edge_strength, 0.0, 1.0);
		col = mix(col, edge_color, m);
	}
	// grading
	col *= exposure * tint;
	col = col * gain + lift * (1.0 - col);
	col = pow(max(col, vec3(0.0)), vec3(1.0 / gamma));
	float y = luma(col);
	col = mix(vec3(y), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	if (posterize_levels >= 2.0) {
		col = floor(col * posterize_levels + 0.5) / posterize_levels;
	}
	if (scanlines > 0.0) {
		col *= 1.0 - scanlines * 0.5 * (0.5 + 0.5 * sin(FRAGCOORD.y * 3.14159));
	}
	if (grain > 0.0) {
		float n = hash12(FRAGCOORD.xy + fract(TIME * 13.7) * 1000.0) - 0.5;
		col += n * grain;
	}
	if (flicker > 0.0) {
		float f = hash12(vec2(floor(TIME * 12.0), 7.0));
		col *= 1.0 - flicker * step(0.85, f);
	}
	if (vignette > 0.0) {
		vec2 q = SCREEN_UV - 0.5;
		q.x *= px.y / px.x; // aspect correct
		float e = mix(4.0, 1.5, clamp(vignette_softness / 1.5, 0.0, 1.0));
		float v = 1.0 - clamp(pow(length(q) / 0.95, e) * vignette, 0.0, 1.0);
		col = mix(vignette_color, col, v);
	}
	if (letterbox > 0.0) {
		col *= step(letterbox, SCREEN_UV.y) * step(SCREEN_UV.y, 1.0 - letterbox);
	}
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}

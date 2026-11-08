// CHoMU Wet Road - PBR asphalt with procedural puddles, wetness and rain ripples.
// Reflections come from the sky / ReflectionProbe everywhere; Forward+ adds SSR
// (enable Environment.ssr_enabled - the Realistic/Night presets do it) for true puddle mirrors.
// Renderer: Forward+ (best), Mobile (sky/probe reflections), Compatibility (ok).
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float uv_scale = 0.25;                  // texture repeats per metre
uniform bool world_uv = true;                    // use world XZ (tiles seamlessly across road pieces)
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.6;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.45;
uniform float puddle_scale = 0.12;
uniform float puddle_edge : hint_range(0.01, 0.3) = 0.08;
uniform float rain_ripples : hint_range(0.0, 1.0) = 0.5;
uniform vec4 puddle_tint : source_color = vec4(0.55, 0.58, 0.62, 1.0);

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

vec2 ripple(vec2 p, float t) {
	vec2 cell = floor(p); vec2 f = fract(p) - 0.5;
	float h = hash(cell);
	float life = fract(t * 0.8 + h);
	float r = length(f);
	float ring = sin((r - life * 0.5) * 60.0) * smoothstep(0.5, 0.0, r) * (1.0 - life) * step(r, life * 0.5);
	return normalize(f + 0.0001) * ring;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_uv ? wpos.xz * uv_scale : UV;
	vec3 alb = texture(albedo_tex, uv).rgb * tint.rgb;
	float rough = texture(roughness_tex, uv).g;
	vec3 nmap = texture(normal_tex, uv).rgb;

	float n = fbm(wpos.xz * puddle_scale);
	float puddle = smoothstep(1.0 - puddle_amount - puddle_edge, 1.0 - puddle_amount + puddle_edge, n);
	puddle *= step(0.001, puddle_amount);

	// wet = darker + glossier, puddles = flat mirror
	alb *= mix(1.0, 0.55, wetness);
	alb = mix(alb, alb * puddle_tint.rgb, puddle);
	rough = mix(rough, rough * 0.35, wetness);
	rough = mix(rough, 0.02, puddle);

	vec2 rp = ripple(wpos.xz * 3.0, TIME) * rain_ripples * puddle;
	vec3 flat_n = vec3(0.5, 0.5, 1.0);
	nmap = mix(nmap, flat_n, puddle * 0.9);
	nmap.xy += rp * 0.25;

	ALBEDO = alb;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.5, 0.6, puddle);
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - puddle * 0.8);
}

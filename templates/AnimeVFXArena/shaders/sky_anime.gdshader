// Anime sky: painted blue -> teal -> warm-white gradient, orange sun glow, hard-edged white cumulus.
shader_type sky;
uniform vec3 top : source_color = vec3(0.08, 0.22, 0.62);
uniform vec3 mid : source_color = vec3(0.32, 0.72, 0.88);
uniform vec3 horizon : source_color = vec3(1.0, 0.82, 0.55);
uniform vec3 ground : source_color = vec3(0.22, 0.3, 0.42);
uniform vec3 sun_dir = vec3(0.3, 0.14, -1.0);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
void sky() {
	float h = EYEDIR.y;
	vec3 c = mix(horizon, mid, smoothstep(0.0, 0.22, h));
	c = mix(c, top, smoothstep(0.18, 0.8, h));
	if (h < 0.0) c = mix(horizon * 0.7, ground, smoothstep(0.0, -0.3, h));
	float s = max(dot(EYEDIR, normalize(sun_dir)), 0.0);
	c += vec3(1.0, 0.65, 0.3) * (pow(s, 600.0) * 8.0 + pow(s, 8.0) * 0.45);
	if (h > 0.0) {
		vec2 p = EYEDIR.xz / (h + 0.15) * 1.3 + vec2(TIME * 0.01, 0.0);
		float n = noise(p * 1.5) * 0.6 + noise(p * 3.1) * 0.3 + noise(p * 6.3) * 0.1;
		float cl = smoothstep(0.55, 0.6, n);                // hard anime edge
		vec3 cc = mix(vec3(0.72, 0.84, 0.98), vec3(1.0, 0.98, 0.94), smoothstep(0.6, 0.8, n)); // blue-grey underside -> white
		c = mix(c, cc, cl * smoothstep(0.0, 0.2, h) * 0.9);
	}
	COLOR = c;
}

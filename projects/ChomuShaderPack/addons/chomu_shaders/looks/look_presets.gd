@tool
class_name ChomuLookPresets
extends RefCounted
## All CHoMU look presets in one table. Each preset:
##   desc       : one-line description shown in the browser
##   support    : "all" | "forward_plus" -> renderer badge. Every preset has a mobile fallback.
##   sky        : {"hdri": path} or {"procedural": {...}}
##   env        : Environment property -> value (applied with set(), unknown keys are ignored)
##   forward    : extra Environment props used ONLY on Forward+ (SSAO, SSR, volumetric fog...)
##   mobile     : props that REPLACE env values on Mobile / Compatibility (fallback tuning)
##   sun        : DirectionalLight3D settings
##   post       : post_fx.gdshader uniforms ({} = post FX off, saves battery)
##   toon       : true -> convert scene materials to toon + outline

const HDRI_DIR := "res://addons/chomu_shaders/assets/hdri/"
const DEFAULT_LOOK := "Realistic"

const CATEGORIES := ["All", "Realistic", "Time of day", "Weather", "Mood", "Stylized"]
const CATEGORY := {"Realistic": "Realistic", "Sunset": "Time of day", "Night": "Time of day", "Rainy": "Weather",
	"Horror": "Mood", "Cinematic": "Mood", "Anime": "Stylized", "Retro": "Stylized",
	"Foggy": "Weather", "Noir": "Mood"}

## Live tweak sliders: [key, label, min, max, step, target, property]
## target: "env" = Environment property, "sky" = sky material energy, "post" = post_fx uniform.
const TWEAKS := [
	["exposure", "Exposure", 0.2, 3.0, 0.05, "env", "tonemap_exposure"],
	["bloom", "Bloom", 0.0, 2.0, 0.05, "env", "glow_intensity"],
	["fog", "Fog", 0.0, 0.1, 0.001, "env", "fog_density"],
	["sky", "Sky light", 0.0, 3.0, 0.05, "sky", "energy_multiplier"],
	["saturation", "Saturation", 0.0, 2.0, 0.05, "post", "saturation"],
	["contrast", "Contrast", 0.5, 1.8, 0.02, "post", "contrast"],
	["vignette", "Vignette", 0.0, 2.0, 0.05, "post", "vignette"],
	["grain", "Film grain", 0.0, 0.3, 0.01, "post", "grain"],
]

## Bundled skies are 1k to keep the pack light (Realistic's clear sky is 2k for a crisp background).
## Grab 2k/4k versions any time from the Poly Haven tab.
const HDRI_RES := {"kloofendal_48d_partly_cloudy_puresky": "2k"}

static func hdri(id: String) -> String:
	return HDRI_DIR + id + "_" + HDRI_RES.get(id, "1k") + ".hdr"

static func order() -> PackedStringArray:
	return PackedStringArray(["Realistic", "Sunset", "Night", "Rainy", "Foggy", "Horror", "Anime", "Cinematic", "Noir", "Retro"])

static func all() -> Dictionary:
	return {
		"Realistic": {
			"desc": "Clear day, real HDRI sky, AgX tonemap, soft bloom, SSAO + SSR on Forward+.",
			"support": "all",
			"swatch": [Color(0.45, 0.62, 0.85), Color(0.75, 0.72, 0.62)],
			"sky": {"hdri": hdri("kloofendal_48d_partly_cloudy_puresky"), "energy": 1.0},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_AGX, "tonemap_exposure": 1.0,
				"glow_enabled": true, "glow_intensity": 0.3, "glow_bloom": 0.03, "glow_strength": 0.9,
				"fog_enabled": true, "fog_light_color": Color(0.7, 0.78, 0.9), "fog_density": 0.0015,
				"fog_aerial_perspective": 0.6, "fog_sky_affect": 0.2,
				"ambient_light_sky_contribution": 1.0, "ambient_light_energy": 1.0,
			},
			"forward": {"ssao_enabled": true, "ssao_radius": 1.2, "ssao_intensity": 1.6, "ssr_enabled": true, "ssr_max_steps": 48},
			"mobile": {"ambient_light_energy": 1.15},
			"sun": {"color": Color(1.0, 0.96, 0.9), "energy": 1.3, "rot": Vector3(-50, -35, 0), "shadows": true},
			"post": {"vignette": 0.45, "vignette_softness": 0.9},
		},
		"Sunset": {
			"desc": "Golden hour: warm low sun, orange haze, strong bloom.",
			"support": "all",
			"swatch": [Color(0.98, 0.55, 0.25), Color(0.35, 0.2, 0.35)],
			"sky": {"hdri": hdri("venice_sunset"), "energy": 1.0},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_FILMIC, "tonemap_exposure": 1.1,
				"glow_enabled": true, "glow_intensity": 0.7, "glow_bloom": 0.1, "glow_hdr_threshold": 0.9,
				"fog_enabled": true, "fog_light_color": Color(0.95, 0.6, 0.35), "fog_density": 0.006,
				"fog_sun_scatter": 0.4, "fog_aerial_perspective": 0.4, "fog_sky_affect": 0.15,
				"ambient_light_energy": 0.9,
			},
			"forward": {"ssao_enabled": true, "ssr_enabled": true},
			"mobile": {"fog_density": 0.008},
			"sun": {"color": Color(1.0, 0.62, 0.32), "energy": 1.8, "rot": Vector3(-9, 60, 0), "shadows": true},
			"post": {"tint": Color(1.05, 0.97, 0.88), "saturation": 1.15, "contrast": 1.05, "vignette": 0.8},
		},
		"Night": {
			"desc": "Moonlit night, blue ambient, city lights bloom, wet reflections.",
			"support": "all",
			"swatch": [Color(0.05, 0.08, 0.2), Color(0.95, 0.75, 0.4)],
			"sky": {"hdri": hdri("moonlit_golf"), "energy": 0.6},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_ACES, "tonemap_exposure": 1.3,
				"glow_enabled": true, "glow_intensity": 1.0, "glow_bloom": 0.15, "glow_hdr_threshold": 0.8,
				"fog_enabled": true, "fog_light_color": Color(0.08, 0.1, 0.2), "fog_density": 0.01,
				"ambient_light_source": Environment.AMBIENT_SOURCE_COLOR,
				"ambient_light_color": Color(0.25, 0.3, 0.55), "ambient_light_energy": 0.35,
			},
			"forward": {"ssr_enabled": true, "ssao_enabled": true},
			"mobile": {"ambient_light_energy": 0.45},
			"sun": {"color": Color(0.6, 0.7, 1.0), "energy": 0.18, "rot": Vector3(-35, 140, 0), "shadows": true},
			"post": {"tint": Color(0.9, 0.95, 1.1), "saturation": 0.85, "vignette": 1.0, "grain": 0.03},
		},
		"Rainy": {
			"desc": "Overcast, flat light, grey-blue grade - pairs with the wet road shader.",
			"support": "all",
			"swatch": [Color(0.55, 0.58, 0.62), Color(0.2, 0.22, 0.25)],
			"sky": {"hdri": hdri("overcast_soil_puresky"), "energy": 0.8},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_AGX, "tonemap_exposure": 1.05,
				"glow_enabled": true, "glow_intensity": 0.25,
				"fog_enabled": true, "fog_light_color": Color(0.6, 0.64, 0.7), "fog_density": 0.012, "fog_sky_affect": 0.5,
			},
			"forward": {"ssr_enabled": true, "ssao_enabled": true},
			"mobile": {},
			"sun": {"color": Color(0.85, 0.9, 1.0), "energy": 0.35, "rot": Vector3(-65, 20, 0), "shadows": false},
			"post": {"saturation": 0.8, "tint": Color(0.95, 0.98, 1.05), "contrast": 1.05, "vignette": 0.6},
		},
		"Horror": {
			"desc": "Desaturated green-blue, heavy fog, vignette, film grain, flicker.",
			"support": "all",
			"swatch": [Color(0.2, 0.28, 0.25), Color(0.02, 0.03, 0.03)],
			"sky": {"hdri": hdri("misty_pines"), "energy": 0.35},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_FILMIC, "tonemap_exposure": 1.0,
				"glow_enabled": true, "glow_intensity": 0.4,
				"fog_enabled": true, "fog_light_color": Color(0.32, 0.38, 0.36), "fog_density": 0.03, "fog_sky_affect": 0.9,
				"ambient_light_energy": 0.7,
			},
			"forward": {"volumetric_fog_enabled": true, "volumetric_fog_density": 0.03,
				"volumetric_fog_albedo": Color(0.6, 0.7, 0.65), "ssao_enabled": true, "ssao_intensity": 3.0},
			"mobile": {"fog_density": 0.04},
			"sun": {"color": Color(0.7, 0.85, 0.8), "energy": 0.3, "rot": Vector3(-20, -120, 0), "shadows": true},
			"post": {"saturation": 0.35, "tint": Color(0.85, 1.0, 0.92), "lift": Color(0.0, 0.03, 0.04),
				"contrast": 1.15, "vignette": 1.3, "vignette_softness": 0.7, "grain": 0.1,
				"chromatic_aberration": 0.004, "flicker": 0.15},
		},
		"Foggy": {
			"desc": "Thick cool morning fog, soft shadowless light, distant objects fade out.",
			"support": "all",
			"swatch": [Color(0.72, 0.76, 0.8), Color(0.4, 0.45, 0.48)],
			"sky": {"hdri": hdri("misty_pines"), "energy": 0.9},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_AGX, "tonemap_exposure": 1.1,
				"glow_enabled": true, "glow_intensity": 0.3, "glow_bloom": 0.08,
				"fog_enabled": true, "fog_light_color": Color(0.72, 0.76, 0.8), "fog_light_energy": 1.0,
				"fog_density": 0.028, "fog_sky_affect": 0.8, "fog_aerial_perspective": 0.0,
				"ambient_light_energy": 1.1,
			},
			"forward": {"volumetric_fog_enabled": true, "volumetric_fog_density": 0.02,
				"volumetric_fog_albedo": Color(0.85, 0.88, 0.9), "ssao_enabled": true},
			"mobile": {"fog_density": 0.032},
			"sun": {"color": Color(0.9, 0.93, 1.0), "energy": 0.45, "rot": Vector3(-55, 30, 0), "shadows": false},
			"post": {"saturation": 0.75, "contrast": 0.95, "lift": Color(0.03, 0.035, 0.04), "vignette": 0.5},
		},
		"Noir": {
			"desc": "Black & white film noir: hard contrast, deep shadows, grain and vignette.",
			"support": "all",
			"swatch": [Color(0.9, 0.9, 0.9), Color(0.05, 0.05, 0.05)],
			"sky": {"hdri": hdri("wide_street_01"), "energy": 0.7},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_FILMIC, "tonemap_exposure": 1.0,
				"glow_enabled": true, "glow_intensity": 0.6, "glow_bloom": 0.1, "glow_hdr_threshold": 0.9,
				"fog_enabled": true, "fog_light_color": Color(0.5, 0.5, 0.5), "fog_density": 0.006,
				"ambient_light_energy": 0.5,
			},
			"forward": {"ssao_enabled": true, "ssao_intensity": 2.5, "ssr_enabled": true},
			"mobile": {"ambient_light_energy": 0.6},
			"sun": {"color": Color(1.0, 1.0, 1.0), "energy": 1.6, "rot": Vector3(-28, 110, 0), "shadows": true},
			"post": {"saturation": 0.0, "contrast": 1.35, "vignette": 1.2, "vignette_softness": 0.7, "grain": 0.07},
		},
		"Anime": {
			"desc": "Toon/cel shading + black outlines, bright saturated sky (scene materials auto-converted).",
			"support": "all",
			"swatch": [Color(0.35, 0.65, 1.0), Color(1.0, 0.8, 0.85)],
			"sky": {"procedural": {"sky_top_color": Color(0.2, 0.5, 1.0), "sky_horizon_color": Color(0.7, 0.88, 1.0),
				"ground_horizon_color": Color(0.7, 0.85, 0.95), "ground_bottom_color": Color(0.35, 0.45, 0.4)}, "energy": 1.0},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_LINEAR, "tonemap_exposure": 1.0,
				"glow_enabled": true, "glow_intensity": 0.35, "glow_bloom": 0.05,
				"fog_enabled": true, "fog_light_color": Color(0.75, 0.88, 1.0), "fog_density": 0.003, "fog_sky_affect": 0.0,
				"ambient_light_source": Environment.AMBIENT_SOURCE_COLOR,
				"ambient_light_color": Color(0.75, 0.8, 0.95), "ambient_light_energy": 0.6,
			},
			"forward": {},
			"mobile": {},
			"sun": {"color": Color(1.0, 0.97, 0.92), "energy": 1.2, "rot": Vector3(-45, -40, 0), "shadows": true},
			"post": {"saturation": 1.3, "contrast": 1.05, "edge_strength": 0.6, "edge_threshold": 0.45},
			"toon": true,
		},
		"Cinematic": {
			"desc": "Teal-orange film grade, letterbox bars, light grain and lens fringing.",
			"support": "all",
			"swatch": [Color(0.1, 0.35, 0.4), Color(0.95, 0.6, 0.35)],
			"sky": {"hdri": hdri("wide_street_01"), "energy": 1.0},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_AGX, "tonemap_exposure": 0.95,
				"glow_enabled": true, "glow_intensity": 0.5, "glow_bloom": 0.06,
				"fog_enabled": true, "fog_light_color": Color(0.6, 0.65, 0.7), "fog_density": 0.004, "fog_aerial_perspective": 0.5,
			},
			"forward": {"ssao_enabled": true, "ssr_enabled": true},
			"mobile": {},
			"sun": {"color": Color(1.0, 0.85, 0.7), "energy": 1.4, "rot": Vector3(-25, 45, 0), "shadows": true},
			"post": {"lift": Color(0.0, 0.03, 0.05), "gain": Color(1.06, 0.98, 0.9), "saturation": 1.1, "contrast": 1.12,
				"letterbox": 0.1, "vignette": 0.9, "grain": 0.04, "chromatic_aberration": 0.0015},
		},
		"Retro": {
			"desc": "Pixelated 90s console look: big pixels, few colours, scanlines.",
			"support": "all",
			"swatch": [Color(0.55, 0.3, 0.6), Color(1.0, 0.6, 0.3)],
			"sky": {"procedural": {"sky_top_color": Color(0.3, 0.2, 0.55), "sky_horizon_color": Color(1.0, 0.55, 0.4),
				"ground_horizon_color": Color(0.6, 0.4, 0.4), "ground_bottom_color": Color(0.15, 0.1, 0.15)}, "energy": 1.0},
			"env": {
				"tonemap_mode": Environment.TONE_MAPPER_LINEAR, "tonemap_exposure": 1.0,
				"glow_enabled": false,
				"fog_enabled": true, "fog_light_color": Color(0.8, 0.5, 0.5), "fog_density": 0.01,
				"ambient_light_energy": 0.8,
			},
			"forward": {},
			"mobile": {},
			"sun": {"color": Color(1.0, 0.8, 0.6), "energy": 1.1, "rot": Vector3(-30, 70, 0), "shadows": false},
			"post": {"pixel_size": 3.0, "posterize_levels": 8.0, "scanlines": 0.3, "saturation": 1.25},
		},
	}

## Default values of every post_fx.gdshader uniform (applied before a preset's own values).
static func post_defaults() -> Dictionary:
	return {
		"exposure": 1.0, "contrast": 1.0, "saturation": 1.0, "tint": Color(1, 1, 1), "lift": Color(0, 0, 0),
		"gain": Color(1, 1, 1), "gamma": 1.0, "vignette": 0.0, "vignette_softness": 0.6, "vignette_color": Color(0, 0, 0),
		"chromatic_aberration": 0.0, "grain": 0.0, "letterbox": 0.0, "pixel_size": 0.0, "posterize_levels": 0.0,
		"edge_strength": 0.0, "edge_threshold": 0.15, "edge_color": Color(0.05, 0.03, 0.08), "scanlines": 0.0, "flicker": 0.0,
	}

## Builds a fresh Environment for a preset. renderer: "forward_plus" | "mobile" | "gl_compatibility".
static func build_environment(look: String, renderer: String = "forward_plus") -> Environment:
	var p: Dictionary = all().get(look, {})
	if p.is_empty():
		return null
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if renderer == "forward_plus" else Sky.RADIANCE_SIZE_64
	var sd: Dictionary = p.get("sky", {})
	if sd.has("hdri") and ResourceLoader.exists(sd["hdri"]):
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = load(sd["hdri"])
		pm.energy_multiplier = sd.get("energy", 1.0)
		sky.sky_material = pm
	else:
		var proc := ProceduralSkyMaterial.new()
		for k in sd.get("procedural", {}):
			proc.set(k, sd["procedural"][k])
		proc.energy_multiplier = sd.get("energy", 1.0)
		sky.sky_material = proc
	env.sky = sky
	for k in p.get("env", {}):
		env.set(k, p["env"][k])
	if renderer == "forward_plus":
		for k in p.get("forward", {}):
			env.set(k, p["forward"][k])
	else:
		for k in p.get("mobile", {}):
			env.set(k, p["mobile"][k])
	return env

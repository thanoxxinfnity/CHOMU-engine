@tool
extends RefCounted
## CHoMU Loading Screen - the Project Settings it reads (Project > Project Settings > Chomu > Loading Screen).
## Every value can also be overridden per-scene in the Inspector of loading_screen.tscn.

const PREFIX := "chomu/loading_screen/"

static func list() -> Array:
	return [
			# name, type, hint, hint_string, default
		["target_scene", TYPE_STRING, PROPERTY_HINT_FILE, "*.tscn,*.scn", ""],
		["extra_preload", TYPE_PACKED_STRING_ARRAY, PROPERTY_HINT_NONE, "", PackedStringArray()],
		["min_display_time", TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,10,0.1,suffix:s", 1.5],
		["fade_from_boot_splash", TYPE_BOOL, PROPERTY_HINT_NONE, "", true],
		["fade_time", TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,3,0.05,suffix:s", 0.45],
		["background_color", TYPE_COLOR, PROPERTY_HINT_NONE, "", Color(0.06, 0.07, 0.09)],
		["background_image", TYPE_STRING, PROPERTY_HINT_FILE, "*.png,*.jpg,*.jpeg,*.webp,*.svg", ""],
		["background_dim", TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,1,0.05", 0.35],
		["logo_image", TYPE_STRING, PROPERTY_HINT_FILE, "*.png,*.jpg,*.jpeg,*.webp,*.svg", ""],
		["title", TYPE_STRING, PROPERTY_HINT_NONE, "", ""],
		["tips", TYPE_PACKED_STRING_ARRAY, PROPERTY_HINT_NONE, "", PackedStringArray()],
		["tip_interval", TYPE_FLOAT, PROPERTY_HINT_RANGE, "1,30,0.5,suffix:s", 4.0],
		["accent_color", TYPE_COLOR, PROPERTY_HINT_NONE, "", Color(1.0, 0.62, 0.1)],
		["bar_background_color", TYPE_COLOR, PROPERTY_HINT_NONE, "", Color(1, 1, 1, 0.12)],
		["text_color", TYPE_COLOR, PROPERTY_HINT_NONE, "", Color(1, 1, 1, 0.85)],
		["loading_text", TYPE_STRING, PROPERTY_HINT_NONE, "", "Loading... %d%%"],
		["use_sub_threads", TYPE_BOOL, PROPERTY_HINT_NONE, "", true],
	]


static func register() -> void:
	for s in list():
		var key: String = PREFIX + s[0]
		if not ProjectSettings.has_setting(key):
			ProjectSettings.set_setting(key, s[4])
		ProjectSettings.set_initial_value(key, s[4])
		ProjectSettings.add_property_info({"name": key, "type": s[1], "hint": s[2], "hint_string": s[3]})
		ProjectSettings.set_as_basic(key, true)


static func get_value(name: String, fallback = null):
	var key := PREFIX + name
	if ProjectSettings.has_setting(key):
		return ProjectSettings.get_setting(key)
	for s in list():
		if s[0] == name:
			return s[4]
	return fallback

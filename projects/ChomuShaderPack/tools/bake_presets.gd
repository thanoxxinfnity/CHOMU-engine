extends SceneTree
## Bakes every look preset into addons/chomu_shaders/looks/presets/<look>.tres (Forward+ version)
## and <look>_mobile.tres (Mobile/Compatibility fallback).
## Run: godot --headless --path . --script res://tools/bake_presets.gd
func _init() -> void:
	var dir := "res://addons/chomu_shaders/looks/presets/"
	for look in ChomuLookPresets.order():
		for variant in [["", "forward_plus"], ["_mobile", "mobile"]]:
			var env := ChomuLookPresets.build_environment(look, variant[1])
			var path: String = dir + look.to_lower() + variant[0] + ".tres"
			var err := ResourceSaver.save(env, path)
			print("baked ", path, " err=", err)
	quit()

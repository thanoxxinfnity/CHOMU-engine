@tool
extends EditorPlugin
## CHoMU Loading Screen editor plugin.
## - Adds Project Settings under "chomu/loading_screen/*".
## - Project > Tools > "CHoMU: Use Loading Screen as Main Scene" makes the loader the main scene and
##   points it at your current main scene (one tap setup).

const Settings := preload("res://addons/chomu_loading_screen/settings.gd")
const LOADER_SCENE := "res://addons/chomu_loading_screen/loading_screen.tscn"
const MENU_USE := "CHoMU: Use Loading Screen as Main Scene"
const MENU_RESTORE := "CHoMU: Restore Original Main Scene"


func _enter_tree() -> void:
	Settings.register()
	ProjectSettings.save()
	add_tool_menu_item(MENU_USE, _use_loader)
	add_tool_menu_item(MENU_RESTORE, _restore)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_USE)
	remove_tool_menu_item(MENU_RESTORE)


func _use_loader() -> void:
	var main := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if main.begins_with("uid://"):
		main = ResourceUID.get_id_path(ResourceUID.text_to_id(main))
	if main != LOADER_SCENE and main != "":
		ProjectSettings.set_setting(Settings.PREFIX + "target_scene", main)
	if str(Settings.get_value("target_scene")) == "":
		push_warning("CHoMU Loading Screen: set Project Settings > chomu/loading_screen/target_scene to the scene to load.")
	ProjectSettings.set_setting("application/run/main_scene", LOADER_SCENE)
	ProjectSettings.save()
	print("CHoMU Loading Screen: main scene -> ", LOADER_SCENE, " (loads ", Settings.get_value("target_scene"), ")")


func _restore() -> void:
	var target := str(Settings.get_value("target_scene"))
	if target != "":
		ProjectSettings.set_setting("application/run/main_scene", target)
		ProjectSettings.save()
		print("CHoMU Loading Screen: main scene restored to ", target)

@tool
extends EditorPlugin
## CHoMU Shader Pack editor plugin:
##  - registers the ChomuLooks autoload (apply_look / open_browser / open_polyhaven) for games
##  - adds the "CHoMU Assets" side dock (Poly Haven / Shaders / Looks tabs)
##  - adds a "Browse Shaders" toolbar button that opens the big CHoMU browser in its own window
##    (touch-friendly: large cards and sliders, works in the Android editor too)
##  - Project > Tools > "CHoMU: Browse Shaders" / "CHoMU: Poly Haven Assets" menu items

const AUTOLOAD_NAME := "ChomuLooks"
const AUTOLOAD_PATH := "res://addons/chomu_shaders/looks/chomu_looks.gd"
const DOCK_SCRIPT := preload("res://addons/chomu_shaders/editor/assets_dock.gd")
const TAB_LOOKS := 0
const TAB_SHADERS := 1
const TAB_POLYHAVEN := 2

var dock: Control
var toolbar_btn: Button
var window: Window
var window_dock: Control

func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)

func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)

func _enter_tree() -> void:
	dock = DOCK_SCRIPT.new()
	dock.name = "CHoMU Assets"
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)

	toolbar_btn = Button.new()
	toolbar_btn.text = "Browse Shaders"
	toolbar_btn.tooltip_text = "Open the CHoMU Looks & Shaders browser (presets, Poly Haven assets)"
	toolbar_btn.add_theme_color_override("font_color", ChomuTheme.ACCENT)
	toolbar_btn.add_theme_color_override("font_hover_color", ChomuTheme.ACCENT2)
	toolbar_btn.flat = true
	toolbar_btn.pressed.connect(open_browser.bind(TAB_LOOKS))
	add_control_to_container(CONTAINER_TOOLBAR, toolbar_btn)

	add_tool_menu_item("CHoMU: Browse Shaders", open_browser.bind(TAB_LOOKS))
	add_tool_menu_item("CHoMU: Poly Haven Assets", open_browser.bind(TAB_POLYHAVEN))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chomu-editor-shots="):
			_editor_shots.call_deferred(a.substr(21))

func _exit_tree() -> void:
	remove_tool_menu_item("CHoMU: Browse Shaders")
	remove_tool_menu_item("CHoMU: Poly Haven Assets")
	if toolbar_btn:
		remove_control_from_container(CONTAINER_TOOLBAR, toolbar_btn)
		toolbar_btn.queue_free()
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
	if window:
		window.queue_free()

## Opens (or focuses) the big CHoMU browser window on the given tab.
func open_browser(tab := TAB_LOOKS) -> void:
	if window == null:
		window = Window.new()
		window.title = "CHoMU Shaders - Looks, Shaders & Poly Haven"
		window.min_size = Vector2i(420, 520)
		window.wrap_controls = false
		window.transient = true
		window.exclusive = false
		window.close_requested.connect(func(): window.hide())
		window.theme = ChomuTheme.get_theme()
		var bg := Panel.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		var sb := StyleBoxFlat.new()
		sb.bg_color = ChomuTheme.BG
		bg.add_theme_stylebox_override("panel", sb)
		window.add_child(bg)
		window_dock = DOCK_SCRIPT.new()
		window_dock.name = "CHoMUBrowser"
		window_dock.set_anchors_preset(Control.PRESET_FULL_RECT)
		window.add_child(window_dock)
		EditorInterface.get_base_control().add_child(window)
	var base := EditorInterface.get_base_control()
	var scr: Vector2 = base.get_viewport_rect().size if base else Vector2(1280, 800)
	var want := Vector2i(int(min(scr.x * 0.86, 1400.0)), int(min(scr.y * 0.86, 900.0)))
	window.popup_centered(want)
	if window_dock.get("tabs"):
		window_dock.tabs.current_tab = tab

## Verification helper: godot -e --path . -- --chomu-editor-shots=/abs/dir  (saves PNGs, then quits)
func _editor_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	OS.low_processor_usage_mode = false  # editor only redraws on events otherwise; keep frames flowing
	var tree := EditorInterface.get_base_control().get_tree()
	EditorInterface.open_scene_from_path("res://demo/demo_street.tscn")
	for i in 40:
		await tree.process_frame
	await tree.create_timer(2.0).timeout
	await _save_vp(EditorInterface.get_base_control().get_viewport(), dir + "/editor_full.png")
	for spec in [[TAB_LOOKS, "editor_browse_shaders_looks"], [TAB_SHADERS, "editor_browse_shaders_catalog"], [TAB_POLYHAVEN, "editor_browse_shaders_polyhaven"]]:
		open_browser(spec[0])
		for i in 20:
			await tree.process_frame
		await tree.create_timer(8.0 if spec[0] == TAB_POLYHAVEN else 1.5).timeout
		await _save_vp(window, dir + "/" + spec[1] + ".png")
	print("[chomu editor shots] done -> ", dir)
	tree.quit()

func _save_vp(vp: Viewport, path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	if img:
		img.save_png(path)
		print("[chomu editor shots] ", path, " ", img.get_size())

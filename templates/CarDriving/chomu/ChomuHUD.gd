class_name ChomuHUD
extends CanvasLayer
## Shared HUD frame: CHoMU brand chip, pause button + pause menu (resume,
## graphics quality, restart), toast messages and a centre crosshair option.
## Templates add their own widgets to `root`.

signal quality_changed(q: int)

var title := "CHoMU"
var show_crosshair := false
var root: Control
var _toast: Label
var _toast_t := 0.0
var _pause_panel: PanelContainer
var _q_btn: Button

func _init(t := "CHoMU") -> void:
	title = t

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Chomu.theme()
	add_child(root)
	# brand chip
	var chip := PanelContainer.new()
	chip.position = Vector2(16, 14)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	chip.add_child(hb)
	var dot := ColorRect.new()
	dot.color = Chomu.ORANGE
	dot.custom_minimum_size = Vector2(10, 22)
	hb.add_child(dot)
	var l := Chomu.label("CHoMU  |  " + title, 18, Chomu.TEXT, false)
	hb.add_child(l)
	root.add_child(chip)
	# crosshair
	if show_crosshair:
		var ch := Control.new()
		ch.set_anchors_preset(Control.PRESET_CENTER)
		ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ch.draw.connect(func():
			ch.draw_arc(Vector2.ZERO, 9, 0, TAU, 32, Color(1, 1, 1, 0.8), 2.0, true)
			ch.draw_circle(Vector2.ZERO, 2.0, Chomu.ORANGE))
		root.add_child(ch)
	# pause button
	var pb := Button.new()
	pb.text = "II"
	pb.custom_minimum_size = Vector2(64, 56)
	pb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pb.position = Vector2(-80, 14)
	pb.pressed.connect(toggle_pause)
	pb.focus_mode = Control.FOCUS_NONE
	root.add_child(pb)
	# toast
	_toast = Chomu.label("", 26, Chomu.TEXT)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.position = Vector2(-400, 90)
	_toast.size = Vector2(800, 40)
	root.add_child(_toast)
	_build_pause()

func _build_pause() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.custom_minimum_size = Vector2(420, 0)
	_pause_panel.position = Vector2(-210, -170)
	_pause_panel.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_pause_panel.add_child(vb)
	var t := Chomu.label("PAUSED", 34, Chomu.ORANGE, false)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var rn := {"forward_plus": "Forward+", "mobile": "Mobile", "gl_compatibility": "Compatibility"}
	var r := Chomu.label("Renderer: " + str(rn.get(Chomu.renderer(), Chomu.renderer())), 18, Chomu.TEXT, false)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(r)
	vb.add_child(_btn("Resume", toggle_pause))
	_q_btn = _btn("Graphics: " + Chomu.quality_name(), _cycle_quality)
	vb.add_child(_q_btn)
	vb.add_child(_btn("Restart", func():
		get_tree().paused = false
		get_tree().reload_current_scene()))
	root.add_child(_pause_panel)

func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 58)
	b.pressed.connect(cb)
	return b

func _cycle_quality() -> void:
	Chomu.set_quality((Chomu.quality + 1) % 4)
	_q_btn.text = "Graphics: " + Chomu.quality_name()
	quality_changed.emit(Chomu.quality)

func toggle_pause() -> void:
	var p := not get_tree().paused
	get_tree().paused = p
	_pause_panel.visible = p
	if not Chomu.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if p else Input.MOUSE_MODE_CAPTURED

func toast(text: String, secs := 2.5) -> void:
	_toast.text = text
	_toast_t = secs
	_toast.modulate.a = 1.0

func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t < 0.5:
			_toast.modulate.a = max(_toast_t / 0.5, 0.0)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle_pause()

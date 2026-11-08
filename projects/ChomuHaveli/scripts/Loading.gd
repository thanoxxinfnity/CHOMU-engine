extends Control
## Loading screen with tips; loads the level threaded, waits at least a few seconds.

const TIPS := [
	"Torch ki battery kam hai - zarurat ho tabhi jalao.",
	"Bhaagne ki awaaz woh sun leti hai. Jhuk kar (CROUCH) chalo.",
	"Almirah mein chhup sakte ho - par uske saamne chhupoge toh woh dekh legi.",
	"Uske pair ulte hain... agar dikh jaayein, toh bhaago.",
	"Torch jalti ho toh woh tumhe door se dekh leti hai.",
	"Dil ki dhadkan tez ho rahi hai? Matlab woh paas hai.",
	"Andhere mein dimaag kaanpne lagta hai. Diye ki roshni mein khade raho.",
	"Sirf 3 baar akhand diye ke saamne praarthna (save) kar sakte ho. Soch samajh kar.",
	"Woh almariyan bhi kholti hai. Usne tumhe chhupte dekha toh bachna mushkil hai.",
	"Chitthiyan dhyaan se padho. Tijori ka code unhi mein hai.",
	"Har adhyay ke saath woh aur gussa hoti hai.",
]
var bar: ProgressBar
var tip: Label
var _t := 0.0
var _tip_t := 0.0
var _requested := false

func _ready() -> void:
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not (get_parent() is Control):
		size = get_viewport_rect().size
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/ui/chomu_wordmark.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.set_anchors_preset(Control.PRESET_CENTER)
	logo.position = Vector2(-150, -300)
	logo.size = Vector2(300, 100)
	logo.modulate = Color(1, 1, 1, 0.55)
	add_child(logo)
	var t := UI.title_label("Haveli mein pravesh...", 72)
	t.set_anchors_preset(Control.PRESET_CENTER)
	t.position = Vector2(-500, -150)
	t.size = Vector2(1000, 110)
	add_child(t)
	var th := UI.label("- SALAAH -", 22, Color(0.75, 0.15, 0.1))
	th.add_theme_font_override("font", UI.font("bold"))
	th.set_anchors_preset(Control.PRESET_CENTER)
	th.position = Vector2(-200, 30)
	th.size = Vector2(400, 30)
	add_child(th)
	tip = UI.label(TIPS[randi() % TIPS.size()], 30, Color(0.88, 0.8, 0.72))
	tip.set_anchors_preset(Control.PRESET_CENTER)
	tip.position = Vector2(-560, 80)
	tip.size = Vector2(1120, 80)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(tip)
	bar = ProgressBar.new()
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.position = Vector2(-300, -100)
	bar.size = Vector2(600, 8)
	bar.show_percentage = false
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.6, 0.05, 0.03)
	bar.add_theme_stylebox_override("fill", fg)
	add_child(bar)
	ResourceLoader.load_threaded_request(Game.LEVEL_SCENE)
	_requested = true

func _process(delta: float) -> void:
	_t += delta
	_tip_t += delta
	if _tip_t > 3.5:
		_tip_t = 0.0
		tip.text = TIPS[randi() % TIPS.size()]
	var prog := []
	var st := ResourceLoader.load_threaded_get_status(Game.LEVEL_SCENE, prog)
	var p: float = prog[0] if prog.size() > 0 else 0.0
	bar.value = minf(p, _t / 2.5) * 100.0
	if st == ResourceLoader.THREAD_LOAD_LOADED and _t > 2.5:
		var ps: PackedScene = ResourceLoader.load_threaded_get(Game.LEVEL_SCENE)
		set_process(false)
		Game.change_scene(ps, 0.6, 1.2)
	elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		get_tree().change_scene_to_file(Game.LEVEL_SCENE)

@tool
class_name ChomuPolyHavenBrowser
extends Control
## "Poly Haven Assets" browser - touch friendly, works in-game (Android/desktop) AND inside the
## editor dock (editor_mode = true). Lists ALL HDRIs / textures / models from api.polyhaven.com
## with categories, search, thumbnails and 1k/2k/4k download. Also shows the bundled offline set.
## In-game it applies the asset itself: HDRI -> WorldEnvironment sky, texture -> material on
## target mesh (or a preview sphere), model -> spawned in front of the camera.
## In the editor it only emits asset_ready(result); the dock does import + apply.

signal asset_ready(result: Dictionary)
signal closed

const PAGE := 30
const TYPES := [["hdris", "HDRIs"], ["textures", "Textures"], ["models", "Models"]]
const RESOLUTIONS := ["1k", "2k", "4k"]
const BUNDLED_JSON := "res://addons/chomu_shaders/assets/bundled.json"

@export var editor_mode := false
@export var show_close := true
## In-game: mesh that receives downloaded textures (else the first node in group "chomu_ph_target",
## else a preview sphere is spawned in front of the camera).
@export var target_mesh: MeshInstance3D
## Where downloads go. Empty = auto (user://polyhaven_cache/ in game, res://assets/polyhaven/ in editor).
@export var download_root := ""

var client: ChomuPolyHavenClient
var _type := "hdris"
var _all: Array = []        # [[id, data], ...] sorted
var _filtered: Array = []
var _shown := 0
var _selected := ""
var _selected_data := {}
var _offline := false
var _busy := false
var _load_token := 0

var _type_btns := {}
var _cat: OptionButton
var _search: LineEdit
var _res: OptionButton
var _grid: GridContainer
var _scroll: ScrollContainer
var _more: Button
var _status: Label
var _detail_name: Label
var _detail_meta: Label
var _detail_thumb: TextureRect
var _get_btn: Button
var _offline_btn: Button

func _ready() -> void:
	if get_child_count() > 0 and has_node("Root"):
		return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	client = ChomuPolyHavenClient.new()
	add_child(client)
	client.progress.connect(func(t): _status.text = t)
	_build_ui()
	resized.connect(_update_columns)
	_select_type("hdris")

func _root_dir() -> String:
	if download_root != "":
		return download_root
	return "res://assets/polyhaven/" if editor_mode else "user://polyhaven_cache/"

# ------------------------------------------------------------------ UI

var _body: BoxContainer
var _side: Control
var _progress: ProgressBar
var _detail_tags: Label

func _big(b: Control, h := 52) -> Control:
	b.custom_minimum_size.y = max(52, h)
	return b

func _build_ui() -> void:
	theme = ChomuTheme.get_theme()
	var bg := Panel.new()
	bg.name = "Root"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + s, 14)
	bg.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)

	# header + Poly Haven credit
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(ChomuTheme.brand("Poly Haven Assets"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var credit := ChomuTheme.chip("Powered by Poly Haven  |  CC0", ChomuTheme.GOOD)
	credit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(credit)
	if show_close and not editor_mode:
		var close := Button.new()
		close.text = "Close"
		_big(close)
		close.pressed.connect(func():
			visible = false
			closed.emit())
		head.add_child(close)

	# type tabs + offline toggle
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	for t in TYPES:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_big(b, 56)
		b.pressed.connect(_select_type.bind(t[0]))
		tabs.add_child(b)
		_type_btns[t[0]] = b
	_offline_btn = Button.new()
	_offline_btn.text = "Bundled (offline)"
	_offline_btn.toggle_mode = true
	_big(_offline_btn, 56)
	_offline_btn.toggled.connect(func(on):
		_offline = on
		_select_type(_type))
	tabs.add_child(_offline_btn)

	# filters
	var f := HBoxContainer.new()
	f.add_theme_constant_override("separation", 8)
	v.add_child(f)
	_search = LineEdit.new()
	_search.placeholder_text = "Search Poly Haven (asphalt, night, brick...)"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_big(_search)
	_search.text_changed.connect(func(_t): _apply_filter())
	f.add_child(_search)
	_cat = OptionButton.new()
	_cat.custom_minimum_size.x = 190
	_cat.fit_to_longest_item = false
	_big(_cat)
	_cat.item_selected.connect(func(_i): _load_list())
	f.add_child(_cat)

	# body: grid + detail panel
	_body = BoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 14)
	v.add_child(_body)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_stretch_ratio = 1.8
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(_scroll)
	var gv := VBoxContainer.new()
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(gv)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	gv.add_child(_grid)
	_more = Button.new()
	_more.text = "Load more"
	_big(_more, 56)
	_more.pressed.connect(_show_more)
	gv.add_child(_more)

	var pc := PanelContainer.new()
	pc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side = pc
	_body.add_child(pc)
	var d := VBoxContainer.new()
	d.add_theme_constant_override("separation", 8)
	pc.add_child(d)
	_detail_thumb = TextureRect.new()
	_detail_thumb.custom_minimum_size = Vector2(240, 170)
	_detail_thumb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	d.add_child(_detail_thumb)
	_detail_name = Label.new()
	_detail_name.text = "Tap an asset"
	_detail_name.add_theme_font_size_override("font_size", 24)
	_detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_child(_detail_name)
	_detail_meta = ChomuTheme.muted("", 15)
	_detail_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_child(_detail_meta)
	_detail_tags = ChomuTheme.muted("", 13)
	_detail_tags.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_child(_detail_tags)
	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 8)
	d.add_child(rr)
	var rl := Label.new()
	rl.text = "Resolution"
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rr.add_child(rl)
	_res = OptionButton.new()
	for r in RESOLUTIONS:
		_res.add_item(r)
	_res.select(0)
	_res.item_selected.connect(func(_i): _refresh_get_text())
	_big(_res)
	rr.add_child(_res)
	_get_btn = Button.new()
	_get_btn.text = "Download & Apply"
	_get_btn.disabled = true
	_big(_get_btn, 62)
	_get_btn.add_theme_font_size_override("font_size", 20)
	_get_btn.add_theme_stylebox_override("normal", ChomuTheme.box(ChomuTheme.ACCENT, 12))
	_get_btn.add_theme_stylebox_override("hover", ChomuTheme.box(ChomuTheme.ACCENT.lightened(0.1), 12))
	_get_btn.add_theme_stylebox_override("pressed", ChomuTheme.box(ChomuTheme.ACCENT2, 12))
	_get_btn.pressed.connect(_on_get)
	d.add_child(_get_btn)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size.y = 22
	_progress.show_percentage = false
	_progress.visible = false
	d.add_child(_progress)
	client.progress_value.connect(func(a, b):
		_progress.visible = a < b
		_progress.max_value = b
		_progress.value = a)
	_status = ChomuTheme.muted("", 14)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", ChomuTheme.GOOD)
	d.add_child(_status)

func _update_columns() -> void:
	if _grid == null:
		return
	var wide := size.x >= 900.0
	_body.vertical = not wide
	_side.custom_minimum_size = Vector2(340, 0) if wide else Vector2(0, 430)
	var gw := size.x - (380.0 if wide else 40.0)
	_grid.columns = clampi(int(gw / 180.0), 2, 8)

func _refresh_get_text() -> void:
	if _get_btn:
		_get_btn.text = "Apply (bundled)" if _offline else "Download %s & Apply" % RESOLUTIONS[_res.selected]

# ------------------------------------------------------------------ data

func _select_type(t: String) -> void:
	_type = t
	for k in _type_btns:
		_type_btns[k].button_pressed = (k == t)
	_update_columns()
	_cat.clear()
	_cat.add_item("all")
	if _offline:
		_cat.disabled = true
		_load_list()
		return
	_cat.disabled = false
	_status.text = "Loading categories..."
	var token := _load_token + 1
	_load_token = token
	var cats := await client.get_categories(t)
	if token != _load_token:
		return
	var names := cats.keys()
	names.sort_custom(func(a, b): return int(cats[a]) > int(cats[b]))
	for c in names:
		if c != "all":
			_cat.add_item(str(c))
	_load_list()

func _load_list() -> void:
	_load_token += 1
	var token := _load_token
	_all.clear()
	if _offline:
		var bundled = JSON.parse_string(FileAccess.get_file_as_string(BUNDLED_JSON)) if FileAccess.file_exists(BUNDLED_JSON) else []
		for a in bundled:
			if a.get("type", "") == _type:
				_all.append([a["id"], a])
		_status.text = "%d bundled %s (offline, inside the addon)" % [_all.size(), _type]
		_apply_filter()
		return
	var cat := _cat.get_item_text(_cat.selected) if _cat.selected >= 0 else "all"
	_status.text = "Loading %s from Poly Haven..." % _type
	var data := await client.get_assets(_type, cat)
	if token != _load_token:
		return
	if data.is_empty():
		_status.text = "Could not reach Poly Haven (offline?). Try 'Bundled (offline)'."
	for id in data:
		_all.append([id, data[id]])
	_all.sort_custom(func(a, b): return int(a[1].get("download_count", 0)) > int(b[1].get("download_count", 0)))
	if not data.is_empty():
		_status.text = "%d %s on Poly Haven" % [_all.size(), _type]
	_apply_filter()

func _apply_filter() -> void:
	var q := _search.text.strip_edges().to_lower()
	_filtered.clear()
	for a in _all:
		if q == "":
			_filtered.append(a)
			continue
		var d: Dictionary = a[1]
		var hay := (str(a[0]) + " " + str(d.get("name", "")) + " " + " ".join(PackedStringArray(d.get("tags", []))) + " " + " ".join(PackedStringArray(d.get("categories", [])))).to_lower()
		if q in hay:
			_filtered.append(a)
	for c in _grid.get_children():
		c.queue_free()
	_shown = 0
	_show_more()

func _show_more() -> void:
	var token := _load_token
	var end := mini(_shown + PAGE, _filtered.size())
	for i in range(_shown, end):
		_grid.add_child(_make_card(_filtered[i][0], _filtered[i][1], token))
	_shown = end
	_more.visible = _shown < _filtered.size()

func _make_card(id: String, d: Dictionary, token: int) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(168, 196)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = "%s\nby %s\nCC0" % [d.get("name", id), _authors(d)]
	b.add_theme_stylebox_override("normal", ChomuTheme.box(ChomuTheme.CARD, 14, ChomuTheme.LINE, 1, 6))
	b.add_theme_stylebox_override("hover", ChomuTheme.box(ChomuTheme.CARD_HOVER, 14, ChomuTheme.LINE, 1, 6))
	b.add_theme_stylebox_override("pressed", ChomuTheme.box(ChomuTheme.CARD_HOVER, 14, ChomuTheme.ACCENT, 3, 6))
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 7)
	b.add_child(m)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(vb)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(150, 128)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tr)
	var l := Label.new()
	l.text = str(d.get("name", id))
	l.clip_text = true
	l.add_theme_font_size_override("font_size", 16)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(l)
	var a := ChomuTheme.muted(_authors(d), 12)
	a.clip_text = true
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(a)
	b.pressed.connect(_on_card.bind(id, d, tr))
	_load_thumb(id, d, tr, token)
	return b

func _load_thumb(id: String, d: Dictionary, tr: TextureRect, token: int) -> void:
	var tex: Texture2D
	if d.has("thumb_res"):
		tex = ChomuAssetApply.load_texture(d["thumb_res"], false)
	else:
		tex = await client.get_thumbnail(id, str(d.get("thumbnail_url", "")))
	if token == _load_token and is_instance_valid(tr):
		tr.texture = tex

func _on_card(id: String, d: Dictionary, tr: TextureRect) -> void:
	_selected = id
	_selected_data = d
	_detail_name.text = str(d.get("name", id))
	_detail_meta.text = "by %s\nLicense: CC0 (free, no credit needed)\npolyhaven.com/a/%s" % [_authors(d), id]
	_detail_tags.text = ", ".join(PackedStringArray(d.get("tags", []))) if d.has("tags") else str(d.get("role", ""))
	_detail_thumb.texture = tr.texture
	_get_btn.disabled = _busy
	_refresh_get_text()

func _authors(d: Dictionary) -> String:
	var a = d.get("authors", {})
	if a is Dictionary:
		return ", ".join(PackedStringArray(a.keys()))
	return str(a)

# ------------------------------------------------------------------ download + apply

func _on_get() -> void:
	if _selected == "" or _busy:
		return
	_busy = true
	_get_btn.disabled = true
	var result: Dictionary
	if _offline:
		result = _bundled_result(_selected, _selected_data)
	else:
		result = await client.download_asset(_type, _selected, RESOLUTIONS[_res.selected], _root_dir())
	_busy = false
	_get_btn.disabled = false
	if not result.get("ok", false):
		_status.text = "Failed: " + str(result.get("error", "unknown error"))
		return
	result["name"] = result.get("name", _selected_data.get("name", _selected))
	result["authors"] = result.get("authors", _selected_data.get("authors", {}))
	asset_ready.emit(result)
	if not editor_mode:
		apply_in_game(result)

func _bundled_result(id: String, d: Dictionary) -> Dictionary:
	var r := {"ok": true, "type": d.get("type", _type), "id": id, "dir": d.get("dir", ""), "files": [], "main": d.get("main", ""), "maps": {}, "bundled": true}
	if r.type == "textures":
		r.maps = ChomuAssetApply.bundled_maps(id)
	return r

## Applies a download result in the running game.
func apply_in_game(r: Dictionary) -> void:
	var looks := get_node_or_null("/root/ChomuLooks")
	match str(r.get("type", "")):
		"hdris":
			var tex := ChomuAssetApply.load_texture(r["main"], false)
			if tex == null:
				_status.text = "Could not load HDRI " + str(r["main"])
				return
			if looks:
				looks.set_sky_texture(tex)
			_status.text = "Sky set to %s (CC0, Poly Haven)" % r.get("name", r.id)
		"textures":
			var mat := ChomuAssetApply.make_material(r.get("maps", {}))
			var mesh := _get_target_mesh()
			ChomuAssetApply.apply_to_mesh(mesh, mat)
			_status.text = "Material %s applied to %s" % [r.get("name", r.id), mesh.name]
		"models":
			var node := ChomuAssetApply.load_model(r["main"])
			if node == null:
				_status.text = "Could not load model"
				return
			var scene := get_tree().current_scene
			scene.add_child(node)
			var cam := get_viewport().get_camera_3d()
			if cam:
				var fwd := -cam.global_transform.basis.z
				fwd.y = 0.0
				node.global_position = cam.global_position + fwd.normalized() * 4.0
				node.global_position.y = 0.0
			_status.text = "Model %s added to scene" % r.get("name", r.id)

func _get_target_mesh() -> MeshInstance3D:
	if is_instance_valid(target_mesh):
		return target_mesh
	var g := get_tree().get_first_node_in_group("chomu_ph_target")
	if g is MeshInstance3D:
		return g
	var m := MeshInstance3D.new()
	m.name = "PolyHavenPreview"
	var s := SphereMesh.new()
	s.radius = 0.8
	s.height = 1.6
	m.mesh = s
	m.add_to_group("chomu_ph_target")
	get_tree().current_scene.add_child(m)
	var cam := get_viewport().get_camera_3d()
	if cam:
		m.global_position = cam.global_position - cam.global_transform.basis.z * 3.0
	target_mesh = m
	return m

@tool
class_name ChomuCompareView
extends Control
## Before/After wipe preview. Drag (finger or mouse) to move the split line.

@export var before: Texture2D:
	set(v):
		before = v
		queue_redraw()
@export var after: Texture2D:
	set(v):
		after = v
		queue_redraw()
@export_range(0.0, 1.0) var split := 0.5:
	set(v):
		split = clampf(v, 0.0, 1.0)
		queue_redraw()

func _init() -> void:
	custom_minimum_size = Vector2(320, 180)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		split = e.position.x / maxf(1.0, size.x)
		accept_event()
	elif e is InputEventMouseButton and e.pressed:
		split = e.position.x / maxf(1.0, size.x)
		accept_event()
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		split = e.position.x / maxf(1.0, size.x)
		accept_event()

func _cover_src(tex: Texture2D) -> Rect2:
	# region of the texture that "covers" our rect (keeps aspect)
	var ts := tex.get_size()
	var ar := size.x / maxf(1.0, size.y)
	var tar := ts.x / maxf(1.0, ts.y)
	if tar > ar:
		var w := ts.y * ar
		return Rect2((ts.x - w) * 0.5, 0, w, ts.y)
	var h := ts.x / ar
	return Rect2(0, (ts.y - h) * 0.5, ts.x, h)

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, ChomuTheme.CARD)
	var sx := size.x * split
	if before:
		var src := _cover_src(before)
		var part := Rect2(src.position, Vector2(src.size.x * split, src.size.y))
		draw_texture_rect_region(before, Rect2(0, 0, sx, size.y), part)
	if after:
		var src2 := _cover_src(after)
		var part2 := Rect2(src2.position + Vector2(src2.size.x * split, 0), Vector2(src2.size.x * (1.0 - split), src2.size.y))
		draw_texture_rect_region(after, Rect2(sx, 0, size.x - sx, size.y), part2)
	draw_line(Vector2(sx, 0), Vector2(sx, size.y), Color.WHITE, 3.0)
	draw_circle(Vector2(sx, size.y * 0.5), 14.0, ChomuTheme.ACCENT)
	draw_circle(Vector2(sx, size.y * 0.5), 6.0, Color.WHITE)
	var f := get_theme_default_font()
	_tag(f, "BEFORE", Vector2(10, 10), false)
	_tag(f, "AFTER", Vector2(size.x - 10, 10), true)

func _tag(f: Font, text: String, pos: Vector2, right: bool) -> void:
	var fs := 14
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 16
	var p := pos - Vector2(w if right else 0.0, 0)
	draw_rect(Rect2(p, Vector2(w, 24)), Color(0, 0, 0, 0.55))
	draw_string(f, p + Vector2(8, 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)

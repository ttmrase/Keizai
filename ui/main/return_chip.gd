class_name ReturnChip
extends Button

## 「‹ 年代記へ戻る」— the way back to where the reader was before they followed
## something. It is a strip of its own above the screen rather than a chip laid
## over it, so it covers nothing and nothing covers it, and the whole strip
## answers a finger.

var place := "":
	set(value):
		place = value
		queue_redraw()


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	flat = true
	text = ""
	custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	visible = false
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, empty)


func _draw() -> void:
	var font := get_theme_default_font()
	var words := "‹  %sへ戻る" % place
	var room := size.x - 60.0
	var width := minf(room, font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1,
		Palette.FONT_BODY).x)
	var box := StyleBoxFlat.new()
	var down := get_draw_mode() in [DRAW_PRESSED, DRAW_HOVER_PRESSED]
	box.bg_color = Color(Palette.ACCENT, 0.3 if down else 0.13)
	box.border_color = Color(Palette.ACCENT, 0.6)
	box.set_border_width_all(1)
	box.set_corner_radius_all(22)
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PANEL)
	draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), Palette.LINE, 1.0)
	draw_style_box(box, Rect2(10, (size.y - 44) * 0.5, width + 36, 44))
	draw_string(font, Vector2(28, size.y * 0.5 + 7), words, HORIZONTAL_ALIGNMENT_LEFT, room,
		Palette.FONT_BODY, Palette.ACCENT)

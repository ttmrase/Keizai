class_name Chip
extends Button

## A short word in a pill, with a mark before it: a lever of a prophecy, somebody
## a dial feeds. Drawn low enough to sit in a line of text and touched as tall as
## a finger needs.

const DRAWN_HEIGHT := 40.0
const PAD := 13.0

var word := "":
	set(value):
		word = value
		_measure()
var glyph: StringName = &"":
	set(value):
		glyph = value
		_measure()
var colour := Palette.ACCENT:
	set(value):
		colour = value
		queue_redraw()
## Filled rather than outlined.
var lit := false:
	set(value):
		lit = value
		queue_redraw()


## With `answers` false it is only a label: it takes no touch and no more room
## than is drawn.
static func make(text_shown: String, tint: Color, mark: StringName = &"", answers := true) -> Chip:
	var chip := Chip.new()
	chip.flat = true
	chip.focus_mode = Control.FOCUS_NONE
	chip.colour = tint
	chip.glyph = mark
	chip.word = text_shown
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not answers:
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.custom_minimum_size.y = Palette.TOUCH_MIN if answers else DRAWN_HEIGHT
	return chip


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_THEME_CHANGED:
		_measure()


func _measure() -> void:
	var words := get_theme_default_font().get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1,
		Palette.FONT_CAPTION).x
	custom_minimum_size.x = ceilf(words + PAD * 2.0 + (24.0 if glyph != &"" else 0.0))
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(1, (size.y - DRAWN_HEIGHT) * 0.5 + 1, size.x - 2, DRAWN_HEIGHT - 2)
	var box := StyleBoxFlat.new()
	var pressed_now := button_pressed or get_draw_mode() == DRAW_PRESSED
	box.bg_color = Color(colour, 0.85) if lit else Palette.BG.lerp(colour, 0.4 if pressed_now else 0.14)
	box.border_color = Color(colour, 0.75)
	box.set_border_width_all(1)
	box.set_corner_radius_all(int(rect.size.y * 0.5))
	draw_style_box(box, rect)
	var ink := Palette.INK if lit else colour.lerp(Palette.TEXT, 0.55)
	var x := PAD
	if glyph != &"":
		Glyph.draw(self, glyph, Vector2(PAD + 8.0, rect.get_center().y), 20, ink)
		x += 24.0
	draw_string(get_theme_default_font(), Vector2(x, rect.get_center().y + 6.0), word,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, ink)

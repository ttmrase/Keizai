class_name HeadButton
extends Button

## The round button at the head of every sheet and at the end of the map's line: a
## mark in a disc, touched by more than is drawn. `close`, `up` and `down` are
## strokes; anything else is a glyph.

const ROUND := 24.0

var mark: StringName = &"close":
	set(value):
		mark = value
		queue_redraw()
var tint := Palette.TEXT:
	set(value):
		tint = value
		queue_redraw()
var fill := Palette.PANEL_RAISED:
	set(value):
		fill = value
		queue_redraw()
## A line round the disc, for one that lies on a picture rather than on a sheet.
var edge := Color(0, 0, 0, 0):
	set(value):
		edge = value
		queue_redraw()
## How many it stands for, in the corner; and whether there is something unread.
var count := 0:
	set(value):
		count = value
		queue_redraw()
var dot := false:
	set(value):
		dot = value
		queue_redraw()


static func make(shown: StringName, called: String) -> HeadButton:
	var button := HeadButton.new()
	button.mark = shown
	# (A node may not be given an empty name; one made only to be looked at has none.)
	if called != "":
		button.name = called
	button.tooltip_text = called
	return button


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())


func _draw() -> void:
	var middle := size * 0.5
	var pressed_now := get_draw_mode() in [DRAW_PRESSED, DRAW_HOVER_PRESSED]
	draw_circle(middle, ROUND, fill.lightened(0.14 if pressed_now else 0.0), true, -1.0, true)
	if edge.a > 0.0:
		draw_arc(middle, ROUND, 0, TAU, 40, edge, 1.5, true)
	match mark:
		&"close":
			draw_line(middle + Vector2(-8, -8), middle + Vector2(8, 8), tint, 2.6, true)
			draw_line(middle + Vector2(8, -8), middle + Vector2(-8, 8), tint, 2.6, true)
		&"up", &"down":
			var up := -1.0 if mark == &"up" else 1.0
			draw_polyline(PackedVector2Array([middle + Vector2(-9, -4.5 * up), middle + Vector2(0, 4.5 * up),
				middle + Vector2(9, -4.5 * up)]), tint, 2.6, true)
		_:
			Glyph.draw(self, mark, middle, 27, tint, 1.2)
	if count > 1:
		var words := str(count)
		var font := get_theme_default_font()
		var wide := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x
		var at := middle + Vector2(15, 14)
		draw_circle(at, 11.0, Color(0.06, 0.05, 0.04, 0.96), true, -1.0, true)
		draw_string(font, at + Vector2(-wide * 0.5, 6), words, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, tint)
	if dot:
		draw_circle(middle + Vector2(18, -17), 6.0, Palette.ACCENT, true, -1.0, true)

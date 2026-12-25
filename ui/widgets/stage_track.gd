class_name StageTrack
extends Control

## How far along something is that goes by stages: a mark for each on one line,
## those that are past filled, the one it stands at ringed, the rest hollow.

var stages: Array[String] = []
var at := 0
var colour := Palette.ACCENT


static func make(names: Array[String], standing_at: int, tint: Color) -> StageTrack:
	var track := StageTrack.new()
	track.stages = names
	track.at = standing_at
	track.colour = tint
	track.custom_minimum_size = Vector2(0, 48)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return track


func _draw() -> void:
	var font := get_theme_default_font()
	var step := size.x / float(stages.size())
	var y := 13.0
	for i in stages.size():
		var x := step * (float(i) + 0.5)
		if i > 0:
			draw_line(Vector2(x - step + 13.0, y), Vector2(x - 13.0, y),
				colour if i <= at else Palette.LINE.lightened(0.15), 3.0)
		if i <= at:
			draw_circle(Vector2(x, y), 7.0, colour, true, -1.0, true)
		else:
			draw_arc(Vector2(x, y), 6.5, 0.0, TAU, 24, Palette.LINE.lightened(0.3), 2.0, true)
		if i == at:
			draw_arc(Vector2(x, y), 11.0, 0.0, TAU, 32, colour.lightened(0.3), 2.0, true)
		var wide := font.get_string_size(stages[i], HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x
		draw_string(font, Vector2(x - wide * 0.5, 43.0), stages[i], HORIZONTAL_ALIGNMENT_LEFT, -1,
			Palette.FONT_CAPTION, Palette.TEXT if i == at else Palette.TEXT_MUTED)

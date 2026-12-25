class_name StatCard
extends Button

## One number the world is measured by: what it is now, and which way it has been
## going for a century. Pressed, it becomes the graph under the 年表.

const HEIGHT := 92.0

var words := "":
	set(value):
		words = value
		queue_redraw()
var amount := "":
	set(value):
		amount = value
		queue_redraw()
var glyph: StringName = &""
var ink := Palette.ACCENT
var line: Sparkline


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	toggle_mode = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, HEIGHT)
	line = Sparkline.new()
	add_child(line)
	resized.connect(_place)


## `least_span` is the smallest change worth showing as one: the line is scaled
## to its own range, but never to a narrower one than this.
func show_series(values: PackedFloat32Array, least_span: float) -> void:
	line.colour = ink
	line.min_span = least_span
	line.values = values


func choose(active: bool) -> void:
	set_pressed_no_signal(active)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Palette.PANEL_RAISED if active else Palette.PANEL
		box.border_color = Palette.ACCENT if active else Palette.LINE
		box.set_border_width_all(2 if active else 1)
		box.set_corner_radius_all(8)
		add_theme_stylebox_override(state, box)
	queue_redraw()


func _place() -> void:
	line.position = Vector2(8, HEIGHT - 34)
	line.size = Vector2(maxf(0.0, size.x - 16), 26)


func _draw() -> void:
	var font := get_theme_default_font()
	Glyph.draw(self, glyph, Vector2(17, 17), 18, ink)
	draw_string(font, Vector2(30, 23), words, HORIZONTAL_ALIGNMENT_LEFT, size.x - 32, Palette.FONT_CAPTION,
		Palette.TEXT if button_pressed else Palette.TEXT_MUTED)
	draw_string(font, Vector2(9, 48), amount, HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, Palette.FONT_TITLE - 2,
		Palette.TEXT)

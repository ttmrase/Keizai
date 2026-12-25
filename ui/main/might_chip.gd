class_name MightChip
extends Button

## The god's might and spoken prophecies, at a glance from any screen: the
## number to spend, and a pip for each prophecy waiting to come true. Tapping it
## goes to the god's panel.

## A real gain (a prophecy paying out, not the yearly trickle) lights the chip.
const GAIN_WORTH_SHOWING := 5.0
const DRAWN_HEIGHT := 50.0

var _last := -1.0
var _glow := 0.0


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(98, Palette.TOUCH_MIN)
	_last = Oracle.might
	set_process(false)
	Oracle.might_changed.connect(_on_might)
	Oracle.prophecies_changed.connect(queue_redraw)
	EventBus.world_reset.connect(queue_redraw)
	EventBus.game_loaded.connect(queue_redraw)


func _on_might(value: float) -> void:
	if _last >= 0.0 and value - _last >= GAIN_WORTH_SHOWING:
		_glow = 1.0
		set_process(true)
	_last = value
	queue_redraw()


func _process(delta: float) -> void:
	_glow = maxf(0.0, _glow - delta * 0.8)
	queue_redraw()
	if _glow <= 0.0:
		set_process(false)


func _draw() -> void:
	# Drawn shorter than the area that answers a finger.
	var rect := Rect2(2, (size.y - DRAWN_HEIGHT) * 0.5, size.x - 4, DRAWN_HEIGHT)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(Palette.ACCENT, (0.16 if button_pressed or is_hovered() else 0.1)
		+ 0.45 * _glow)
	box.shadow_color = Color(Palette.ACCENT, 0.5 * _glow)
	box.shadow_size = int(14.0 * _glow)
	box.border_color = Color(Palette.ACCENT, 0.55)
	box.set_border_width_all(1)
	box.set_corner_radius_all(int(rect.size.y * 0.5))
	draw_style_box(box, rect)
	Glyph.draw(self, &"sparkle", Vector2(rect.position.x + 20, rect.get_center().y - 6), 20,
		Palette.ACCENT)
	var font := get_theme_default_font()
	var value := "∞" if Oracle.free_mode() else "%d" % int(Oracle.might)
	draw_string(font, Vector2(rect.position.x + 34, rect.get_center().y + 2), value,
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 40, 22, Palette.ACCENT)
	# One pip per prophecy slot: lit while a prophecy is waiting, squared like a
	# seal if it is sworn; and strung together while the god is on a run of them.
	var y := rect.end.y - 11.0
	var middle := rect.get_center().x
	if Oracle.chain > 0:
		draw_line(Vector2(middle - 24, y), Vector2(middle + 24, y), Color(Palette.ACCENT, 0.55), 1.5)
	for i in Oracle.MAX_ACTIVE:
		var centre := Vector2(middle + (i - (Oracle.MAX_ACTIVE - 1) * 0.5) * 15, y)
		if i >= Oracle.prophecies.size():
			draw_circle(centre, 3.6, Palette.PANEL)
			draw_arc(centre, 3.6, 0, TAU, 12, Color(Palette.ACCENT, 0.55), 1.0)
		elif bool(Oracle.prophecies[i].get("sworn", false)):
			draw_rect(Rect2(centre - Vector2(4.5, 4.5), Vector2(9, 9)), ProphecyCard.OATH)
		else:
			draw_circle(centre, 4.2, Palette.ACCENT)

class_name SkipButton
extends Button

## 「次の転機まで」— run on to the next thing worth stopping for. A tap runs; a
## finger held down asks what to run to.

## Tapped: run on.
signal chosen
## Held: the reader wants to choose what to stop for.
signal held

const HOLD_SECONDS := 0.45
const WIDTH := 100

var _was_held := false
var _hold: Timer


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	flat = true
	text = ""
	custom_minimum_size = Vector2(WIDTH, Palette.TOUCH_MIN)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, empty)


func _ready() -> void:
	_hold = Timer.new()
	_hold.one_shot = true
	_hold.wait_time = HOLD_SECONDS
	_hold.timeout.connect(func():
		_was_held = true
		held.emit())
	add_child(_hold)
	EventBus.seek_changed.connect(func(_active: bool, _reason: String): queue_redraw())
	Oracle.prophecies_changed.connect(queue_redraw)
	Watchlist.changed.connect(queue_redraw)
	button_down.connect(func():
		_was_held = false
		_hold.start()
		queue_redraw())
	button_up.connect(func():
		_hold.stop()
		queue_redraw())
	pressed.connect(func():
		# The release that ends a long press is not a second request.
		if not _was_held:
			chosen.emit())


func _draw() -> void:
	var down := get_draw_mode() in [DRAW_PRESSED, DRAW_HOVER_PRESSED]
	var box := StyleBoxFlat.new()
	box.bg_color = Color(Palette.ACCENT, 0.34 if down else 0.14)
	box.border_color = Color(Palette.ACCENT, 0.6)
	box.set_border_width_all(1)
	box.set_corner_radius_all(12)
	draw_style_box(box, Rect2(Vector2(3, 5), size - Vector2(6, 9)))
	# Two arrows and the wall they run up to.
	var at := Vector2(size.x * 0.5, size.y * 0.36)
	Glyph.draw(self, &"play", at + Vector2(-9, 0), 18, Palette.ACCENT)
	Glyph.draw(self, &"play", at + Vector2(3, 0), 18, Palette.ACCENT)
	draw_rect(Rect2(at + Vector2(12, -8), Vector2(3, 16)), Palette.ACCENT)
	var font := get_theme_default_font()
	# What a tap would do now, which is not always what was chosen.
	var words: String = NewsFeed.seek_target_named(
		NewsFeed.seek_target_in_effect(UiSettings.seek_target()))["button"]
	var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x
	draw_string(font, Vector2((size.x - width) * 0.5, size.y * 0.8), words,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, Palette.ACCENT)

class_name WatchToggle
extends Button

## 「見守る」, wherever somebody or some house is the subject: an eye that opens
## when they are being followed. On the sheet of the dead it is a candle instead,
## and leads to their farewell.
##
## `WatchToggle.make(id)` is a button with words on it, for a row or a list of
## actions; `WatchToggle.head_mark()` is a round one for the head of a sheet, whose
## `subject` is set as the sheet changes. Either is not there at all for what can
## be neither watched nor remembered.

const ROUND := 24.0

var subject: StringName = &"":
	set(value):
		subject = value
		_sync()
var _round := false
var _farewell := {}


static func make(id: StringName) -> WatchToggle:
	var toggle := WatchToggle.new()
	toggle.subject = id
	return toggle


static func head_mark() -> WatchToggle:
	var toggle := WatchToggle.new()
	toggle._round = true
	toggle.custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
	toggle.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for state: String in ["normal", "hover", "pressed", "focus"]:
		toggle.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	toggle._sync()
	return toggle


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	pressed.connect(_on_pressed)


func _ready() -> void:
	Watchlist.changed.connect(_sync)
	_sync()


func _sync() -> void:
	_farewell = {} if Watchlist.can_watch(subject) else Farewells.of_subject(subject)
	visible = Watchlist.can_watch(subject) or not _farewell.is_empty()
	if _round:
		tooltip_text = _words()
		queue_redraw()
		return
	Palette.style_action(self, false)
	var on := Watchlist.is_watched(subject)
	text = _words()
	icon = null
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		add_theme_color_override(state, Watching.COLOUR if on else Palette.TEXT)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var box := get_theme_stylebox(state) as StyleBoxFlat
		box.content_margin_left = 52
		if on:
			box.border_color = Color(Watching.COLOUR, 0.6)
			box.set_border_width_all(1)
	queue_redraw()


func _words() -> String:
	if not _farewell.is_empty():
		return "別れを読み返す"
	return "見守っている" if Watchlist.is_watched(subject) else "見守る"


func _draw() -> void:
	var on := Watchlist.is_watched(subject)
	var mark := &"candle" if not _farewell.is_empty() else &"eye"
	if not _round:
		Glyph.draw(self, mark, Vector2(30, size.y * 0.5), 26, Watching.COLOUR if on else Palette.TEXT)
		return
	var middle := size * 0.5
	draw_circle(middle, ROUND, Watching.COLOUR if on
		else Palette.PANEL_RAISED.lightened(0.12 if button_pressed else 0.0), true, -1.0, true)
	Glyph.draw(self, mark, middle, 27, Palette.INK if on else Palette.TEXT, 1.2)


func _on_pressed() -> void:
	if not _farewell.is_empty():
		FarewellSheet.open(FarewellSheet.host_of(self), _farewell)
	elif Watchlist.is_watched(subject):
		Watchlist.unwatch(subject)
	elif not Watchlist.watch(subject):
		WatchSheet.open(FarewellSheet.host_of(self), &"watched", subject)

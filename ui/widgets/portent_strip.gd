class_name PortentStrip
extends PanelContainer

## One line of what is brewing, over the map: the most pressing portents in
## turn, each a tap away from where it can be watched.
##
## The map is the screen the game opens on and returns to, and by itself it only
## says who holds what. This is what gives it a pulse: the prophecy that has
## eleven years left, the capital about to be taken, the old king. It is also
## where a new god is told the one thing worth doing first.
##
## A tap goes to what was showing when the finger came down; a swipe sideways
## turns to the next or the one before; the count at the end opens them all.

signal chosen(item: Dictionary)
signal list_requested

## How many of the most pressing are shown in turn, and for how long each.
const SHOWN := 4
const TURN_SECONDS := 7.0
## Somebody who has just touched it is reading it.
const HELD_SECONDS := 10.0
const SWIPE := 48.0
## What stands between the parts of what is said under a portent.
const BETWEEN := "　・　"

var _items: Array[Dictionary] = []
var _index := 0
var _since := 0.0
var _icon: GlyphIcon
var _label: Label
var _title: Label
var _sub: Label
var _count: Label
var _count_box: Control
var _pressed_at := Vector2(-1, -1)
var _pressed_item: Dictionary = {}
var _turning: Tween
var _box: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_box = StyleBoxFlat.new()
	_box.bg_color = Color(0.06, 0.05, 0.04, 0.86)
	_box.border_color = Color(Palette.ACCENT, 0.5)
	_box.border_width_left = 4
	_box.set_corner_radius_all(12)
	_box.content_margin_left = 12
	_box.content_margin_right = 12
	_box.content_margin_top = 7
	_box.content_margin_bottom = 7
	_box.shadow_color = Color(0, 0, 0, 0.35)
	_box.shadow_size = 6
	add_theme_stylebox_override("panel", _box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_icon = GlyphIcon.make(&"sparkle", Palette.ACCENT, 30)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", -2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(head)
	_label = _line(Palette.FONT_CAPTION, Palette.ACCENT)
	# The kind of portent is one short word and is never cut short.
	_label.clip_text = false
	_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	head.add_child(_label)
	_title = _line(Palette.FONT_BODY + 1, Palette.TEXT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_sub = _line(Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	words.add_child(_sub)
	_sub.resized.connect(_say_under)
	# "2/4", and that there is more behind it.
	_count_box = HBoxContainer.new()
	_count_box.custom_minimum_size = Vector2(60, 0)
	(_count_box as HBoxContainer).alignment = BoxContainer.ALIGNMENT_END
	_count_box.add_theme_constant_override("separation", 5)
	_count_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_count_box)
	_count = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_box.add_child(_count)
	var arrow := GlyphIcon.make(&"onward", Palette.TEXT_MUTED, 16)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count_box.add_child(arrow)
	custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)

	gui_input.connect(_on_input)
	# It tells of years left and of conditions met: read again as each year turns, when
	# the clock stops, and when it comes back into sight, so that it says what the
	# god's own book says. A card can stop the clock in the middle of a season.
	EventBus.tick_advanced.connect(func(tick: int):
		if tick % SimConfig.TICKS_PER_YEAR == 0:
			_refresh_if_seen())
	EventBus.speed_changed.connect(func(scale: float):
		if scale <= 0.0:
			_refresh_if_seen.call_deferred())
	visibility_changed.connect(_refresh_if_seen)
	EventBus.world_reset.connect(refresh)
	EventBus.game_loaded.connect(refresh)
	Oracle.prophecies_changed.connect(refresh)
	refresh()


func _line(font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Reads the world again. Whatever was being shown stays if it is still on the
## list, so the strip does not jump every time the list is re-read.
func refresh() -> void:
	var showing: String = _items[_index]["title"] if _index < _items.size() else ""
	_items = Portents.current(SimClock.current_tick).slice(0, SHOWN)
	_index = 0
	for i in _items.size():
		if _items[i]["title"] == showing:
			_index = i
	_show()


func _refresh_if_seen() -> void:
	if is_visible_in_tree():
		refresh()


## Finishes a turn that is under way and holds what is showing for a while: for
## whoever wants a picture of it.
func hold_still() -> void:
	if _turning != null:
		_turning.kill()
	_show()
	modulate.a = 1.0
	_since = TURN_SECONDS - HELD_SECONDS


func _process(delta: float) -> void:
	if _items.size() <= 1 or not is_visible_in_tree() or _pressed_at.x >= 0.0:
		return
	_since += delta
	if _since < TURN_SECONDS:
		return
	_turn(1)


func _turn(by: int) -> void:
	if _items.size() <= 1:
		return
	_since = 0.0
	_index = posmod(_index + by, _items.size())
	if _turning != null:
		_turning.kill()
	_turning = create_tween()
	_turning.tween_property(self, "modulate:a", 0.0, 0.12)
	_turning.tween_callback(_show)
	_turning.tween_property(self, "modulate:a", 1.0, 0.18)


func _show() -> void:
	if _items.is_empty():
		return
	var item: Dictionary = _items[_index]
	var colour: Color = item["colour"]
	_icon.glyph = item["glyph"]
	_icon.colour = colour
	_label.text = item["label"]
	_label.add_theme_color_override("font_color", colour.lightened(0.1))
	_title.text = item["title"]
	_say_under()
	_box.border_color = Color(colour, 0.8)
	_count.text = "%d/%d" % [_index + 1, _items.size()] if _items.size() > 1 else ""


## What there is to say under it. Where it is too long for the line, how much time is
## left — which comes last — is said first, so that it is not what is cut off.
func _say_under() -> void:
	if _index >= _items.size():
		return
	var words := String(_items[_index]["sub"])
	var parts := words.split(BETWEEN)
	if parts.size() > 1 and parts[parts.size() - 1].begins_with("あと") and _sub.get_theme_default_font() \
			.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x > _sub.size.x:
		words = BETWEEN.join([parts[parts.size() - 1]] + Array(parts.slice(0, parts.size() - 1)))
	_sub.text = words


func _on_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		_pressed_at = event.global_position
		# What is meant is what was being read, whatever turns up meanwhile.
		_pressed_item = _items[_index] if _index < _items.size() else {}
		return
	if _pressed_at.x < 0.0:
		return
	var moved: Vector2 = event.global_position - _pressed_at
	_pressed_at = Vector2(-1, -1)
	if absf(moved.x) >= SWIPE and absf(moved.x) > absf(moved.y) * 1.5:
		_turn(-1 if moved.x > 0.0 else 1)
	elif moved.length() <= Touch.SLOP:
		if _items.size() > 1 and _count_box.get_global_rect().grow(8).has_point(event.global_position):
			list_requested.emit()
		elif not _pressed_item.is_empty():
			chosen.emit(_pressed_item)
	# Left alone for a while after it has been touched.
	_since = TURN_SECONDS - HELD_SECONDS


## Everything that is brewing, one under another, most pressing first.
func open_list(host: Control) -> Sheet:
	var sheet := Sheet.open(host, "兆し", "いま起きそうなこと。差し迫ったものほど上。")
	sheet.keep_low(0.3)
	for item in Portents.current(SimClock.current_tick):
		sheet.body.add_child(_list_row(item, sheet))
	return sheet


func _list_row(item: Dictionary, sheet: Sheet) -> Control:
	var colour: Color = item["colour"]
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size = Vector2(0, 84)
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED
	box.border_color = Color(colour, 0.8)
	box.border_width_left = 4
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var icon := GlyphIcon.make(item["glyph"], colour, 32)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	for entry: Array in [["%s　%s" % [item["label"], item["title"]], Palette.FONT_BODY, Palette.TEXT],
			[item["sub"], Palette.FONT_CAPTION, Palette.TEXT_MUTED]]:
		var line := Palette.label(entry[0], entry[1], entry[2])
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(line)
	card.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(card, event):
			sheet.close()
			chosen.emit(item))
	return card

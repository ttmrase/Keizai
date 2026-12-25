class_name WatchStrip
extends HBoxContainer

## Those the reader is watching, across the top of the map: a face or arms, a
## name, and in two or three characters how they are — how old the head is, that
## two are left, that a quarrel is on. A tap goes to them. Whoever is gone stays,
## greyed, and a tap on them opens their farewell, until they are seen off.
##
## At the end is the way to the rest: the list itself, the news and 追憶. With
## nobody on the list that is all there is of the strip.

signal reveal_requested(focus: Dictionary)
## It has become taller or gone: whatever is laid out around it should look again.
signal height_changed

const STATE_COLOURS := [Palette.TEXT_MUTED, Color("e08a72"), Palette.TEXT_DIM]
const ALONE_WIDTH := 128.0
const CHIP_WIDTH := 150.0
## The way to the rest, when there is a row of them before it.
const MORE_WIDTH := 54.0
## Of a chip: its edges, and between the face and the words.
const PAD := 5
const GAP := 4

var _shown: Array[StringName] = []
var _chips: Array[Dictionary] = []       # {id, chip, face, name, state}
var _more: Button


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)
	alignment = BoxContainer.ALIGNMENT_END


func _ready() -> void:
	_more = Button.new()
	_more.focus_mode = Control.FOCUS_NONE
	_more.text = ""
	for state: String in ["normal", "hover", "pressed", "focus"]:
		_more.add_theme_stylebox_override(state, MapLegend.slim(state == "pressed"))
	_more.draw.connect(_draw_more)
	_more.pressed.connect(func():
		WatchSheet.open(FarewellSheet.host_of(self), &"memory" if not Watchlist.unread.is_empty() else &"watched"))
	add_child(_more)
	Watchlist.changed.connect(refresh)
	EventBus.world_reset.connect(refresh)
	EventBus.game_loaded.connect(refresh)
	EventBus.tick_advanced.connect(func(_tick: int):
		if is_visible_in_tree():
			refresh())
	visibility_changed.connect(func():
		if is_visible_in_tree():
			refresh())
	_rebuild()
	refresh()


## Whether anybody is on it: it takes a row of its own only then.
func is_long() -> bool:
	return not _shown.is_empty()


## What it says is looked up every season, but a chip is only made again when
## somebody comes or goes: one remade under a finger never hears it lift.
func refresh() -> void:
	var ids: Array[StringName] = []
	for entry in Watchlist.entries:
		ids.append(entry["id"])
	if ids != _shown:
		var was_long := is_long()
		_shown = ids
		_rebuild()
		if was_long != is_long():
			height_changed.emit()
	for chip in _chips:
		var state := Watching.state_of(chip["id"])
		var name := Watching.short_name_of(chip["id"])
		if state == chip["was"] and name == chip["called"]:
			continue
		chip["was"] = state
		chip["called"] = name
		(chip["state"] as Label).text = state[0]
		(chip["state"] as Label).add_theme_color_override("font_color", STATE_COLOURS[state[1]])
		_name_chip(chip)
		(chip["name"] as Label).add_theme_color_override("font_color",
			Palette.TEXT_MUTED if state[1] == Watching.GONE else Palette.TEXT)
		(chip["face"] as Control).modulate.a = 0.5 if state[1] == Watching.GONE else 1.0
		(chip["face"] as Control).queue_redraw()
	_more.queue_redraw()


func _rebuild() -> void:
	for chip in _chips:
		remove_child(chip["chip"])
		(chip["chip"] as Control).queue_free()
	_chips.clear()
	for id in _shown:
		var chip := _make_chip(id)
		_chips.append(chip)
		add_child(chip["chip"])
		# Five share the row; fewer are no wider than they need to be.
		(chip["chip"] as Control).custom_minimum_size.x = 0.0 if _shown.size() >= Watchlist.MAX else CHIP_WIDTH
		(chip["chip"] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL \
			if _shown.size() >= Watchlist.MAX else Control.SIZE_FILL
	alignment = BoxContainer.ALIGNMENT_BEGIN if is_long() else BoxContainer.ALIGNMENT_END
	move_child(_more, -1)
	_more.custom_minimum_size = Vector2(MORE_WIDTH if is_long() else ALONE_WIDTH, Palette.TOUCH_MIN)


func _make_chip(id: StringName) -> Dictionary:
	var chip := PanelContainer.new()
	chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	var style := MapLegend.slim(false, Color(Watching.COLOUR, 0.5))
	style.content_margin_left = PAD
	style.content_margin_right = PAD
	chip.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	var face := FarewellSheet.picture_of(id, 30 if _shown.size() >= Watchlist.MAX else 38)
	row.add_child(face)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", -5)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	var lines: Array[Label] = []
	for i in 2:
		var label := Palette.label("", Palette.FONT_CAPTION, Palette.TEXT)
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(label)
		lines.append(label)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(chip, event):
			_follow(id))
	var out := {"id": id, "chip": chip, "face": face, "name": lines[0], "state": lines[1], "was": [], "called": ""}
	lines[0].resized.connect(func(): _name_chip(out))
	return out


## The name, whole if there is room. A house gives up its 家 first, and then the
## place it is told apart by; what still does not fit says that it goes on.
static func _name_chip(chip: Dictionary) -> void:
	var label: Label = chip["name"]
	label.text = fitted(chip["called"], label.size.x, label)


static func fitted(name: String, room: float, label: Label) -> String:
	var shorter: Array[String] = [name, name.trim_suffix("家"), name.get_slice("の", name.get_slice_count("の") - 1),
		name.get_slice("の", name.get_slice_count("の") - 1).trim_suffix("家")]
	for words in shorter:
		if label.get_theme_font("font").get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1,
				label.get_theme_font_size("font_size")).x <= room:
			return words
	return shorter.back()


func _follow(id: StringName) -> void:
	var farewell := Farewells.of_subject(id) if Watchlist.has_ended(id) else {}
	if farewell.is_empty():
		reveal_requested.emit(FarewellSheet.focus_of(id))
	else:
		FarewellSheet.open(FarewellSheet.host_of(self), farewell)


func _draw_more() -> void:
	var middle := _more.size * 0.5
	if is_long():
		Glyph.draw(_more, &"eye", middle, 28, Watching.COLOUR)
	else:
		Glyph.draw(_more, &"eye", Vector2(30, middle.y), 26, Watching.COLOUR)
		_more.draw_string(get_theme_default_font(), Vector2(52, middle.y + 6), "見守る",
			HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_BODY, Palette.TEXT)
	if not Watchlist.unread.is_empty():
		_more.draw_circle(Vector2(_more.size.x - 13, 17), 6.0, Palette.ACCENT, true, -1.0, true)

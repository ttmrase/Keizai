class_name MapLegend
extends ScrollContainer

## What the colours on the map mean, in one row along the sea at the foot of it.
##
## An entry that stands for something can be tapped: once lights its regions and
## dims the rest, and again goes to it. The row slides sideways when there is
## more than fits, and is not there at all when it would say nothing.

## Which key is lit, or empty for none.
signal lit(key: StringName)
signal followed(key: StringName)

var _row: HBoxContainer
var _signature := ""
var _lit: StringName = &""


func _init() -> void:
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 8)
	add_child(_row)


## `entries`: {key, label, colour, house (its arms instead of a swatch), leads}.
## Made again only when it would say something else: it is asked every season,
## and a button remade under a finger never hears the finger lift.
func show_entries(entries: Array[Dictionary], lit_key: StringName) -> void:
	visible = not entries.is_empty()
	var signature := "%s|%s" % [lit_key, entries]
	if signature == _signature:
		return
	_signature = signature
	_lit = lit_key
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()
	for entry in entries:
		_row.add_child(_pill(entry))


func _pill(entry: Dictionary) -> Control:
	var key: StringName = entry.get("key", &"")
	var chosen := key != &"" and key == _lit
	var pill := PanelContainer.new()
	pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	pill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pill.add_theme_stylebox_override("panel", slim(chosen))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(row)
	if entry.has("house"):
		# A family is known by its arms, here as on the map.
		var arms := CrestIcon.make(entry["house"], 24)
		arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(arms)
	else:
		var swatch := ColorRect.new()
		swatch.color = entry["colour"]
		swatch.custom_minimum_size = Vector2(18, 18)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
	var label := Palette.label(entry["label"], Palette.FONT_CAPTION + 1,
		Palette.ACCENT if chosen else Palette.TEXT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	if chosen and bool(entry.get("leads", false)):
		var arrow := GlyphIcon.make(&"onward", Palette.ACCENT, 14)
		arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(arrow)
	if key == &"":
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return pill
	pill.mouse_filter = Control.MOUSE_FILTER_PASS
	pill.gui_input.connect(func(event: InputEvent):
		if not Touch.tapped(pill, event):
			return
		if not chosen:
			lit.emit(key)
		elif bool(entry.get("leads", false)):
			followed.emit(key)
		else:
			lit.emit(&""))
	return pill


## A pill drawn slimmer than the 64 units it is touched by: the border that
## makes up the difference is clear.
static func slim(chosen: bool, edge := Color(1, 1, 1, 0.14)) -> StyleBox:
	var box := SlimBox.new()
	box.fill = Color(0.06, 0.05, 0.04, 0.88)
	box.edge = Palette.ACCENT if chosen else edge
	box.content_margin_left = 14
	box.content_margin_right = 14
	return box

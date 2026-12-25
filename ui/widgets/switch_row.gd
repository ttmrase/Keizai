class_name SwitchRow
extends PanelContainer

## One setting: its name, what it does, and a switch that is plainly on or off.
## The whole row answers a tap, not only the switch at its end.

signal toggled(on: bool)

var on := false:
	set(value):
		on = value
		if _switch != null:
			_switch.queue_redraw()
## A switch that cannot be thrown just now; say() tells why.
var locked := false:
	set(value):
		locked = value
		if _switch != null:
			_switch.modulate.a = 0.4 if value else 1.0
var _switch: Control
var _note: Label


static func make(title: String, note: String, at_first: bool) -> SwitchRow:
	var row := SwitchRow.new()
	row.on = at_first
	row.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	row.custom_minimum_size.y = Palette.TOUCH_MIN
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 16)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(words)
	for entry: Array in [[title, Palette.FONT_BODY + 1, Palette.TEXT], [note, Palette.FONT_CAPTION, Palette.TEXT_MUTED]]:
		var label := Palette.label(entry[0], entry[1], entry[2])
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(label)
		row._note = label
	row._switch = Control.new()
	row._switch.custom_minimum_size = Vector2(66, 36)
	row._switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row._switch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row._switch.draw.connect(row._draw_switch)
	line.add_child(row._switch)
	row.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(row, event) and not row.locked:
			row.on = not row.on
			row.toggled.emit(row.on))
	return row


func say(note: String) -> void:
	_note.text = note


func _draw_switch() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.ACCENT if on else Palette.BG
	box.border_color = Palette.ACCENT if on else Palette.TEXT_MUTED
	box.set_border_width_all(2)
	box.set_corner_radius_all(18)
	_switch.draw_style_box(box, Rect2(Vector2.ZERO, _switch.size))
	_switch.draw_circle(Vector2(_switch.size.x - 18.0 if on else 18.0, _switch.size.y * 0.5), 11.0,
		Palette.INK if on else Palette.TEXT_MUTED, true, -1.0, true)

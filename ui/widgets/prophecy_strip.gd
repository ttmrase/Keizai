class_name ProphecyStrip
extends PanelContainer

## The prophecies that are running, a line each, held at the top of the pages with
## the dials and the calamities on them: what the hand on the lever is for. A tap
## goes to the prophecies themselves.

signal pressed

const LINE := 36.0

var _rows: VBoxContainer


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = Palette.TOUCH_MIN
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL
	box.border_color = Color(Palette.ACCENT, 0.5)
	box.border_width_bottom = 2
	box.set_corner_radius_all(10)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	add_theme_stylebox_override("panel", box)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 0)
	_rows.alignment = BoxContainer.ALIGNMENT_CENTER
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rows)
	gui_input.connect(func(event: InputEvent):
		if Touch.tapped(self, event):
			pressed.emit())


func sync() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if Oracle.prophecies.is_empty():
		_rows.add_child(_line(&"sun", Palette.ACCENT, "まだ未来を告げていない", "神託を下す ›", Palette.ACCENT))
	for p: Dictionary in Oracle.prophecies:
		_rows.add_child(line_for(p))


static func line_for(p: Dictionary) -> Control:
	var tick := SimClock.current_tick
	var kind_look := ProphecyCard.look(p)
	var near := ProphecyBook.closeness(p, tick)
	var left := ProphecyBook.years_left(p, tick)
	var reading := "あと%d年" % left
	if near >= 0.0:
		reading = "近さ %d%%%s　%s" % [int(near * 100.0), ProphecyCard.trend(p, near), reading]
	else:
		var glance := ProphecyBook.glance(p, tick)
		if not glance.is_empty():
			reading = "%s　%s" % [glance, reading]
	return _line(kind_look[1], kind_look[2], ProphecyBook.headline(p), reading,
		Palette.DANGER.lightened(0.25) if left <= Oracle.PRESSING_YEARS else (kind_look[2] as Color).lightened(0.25),
		bool(p.get("sworn", false)))


static func _line(glyph: StringName, colour: Color, text: String, reading: String, ink: Color,
		sworn := false) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = LINE
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := GlyphIcon.make(glyph, colour, 22)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	if sworn:
		row.add_child(ProphecyCard.seal(22))
	var words := Palette.label(text, Palette.FONT_CAPTION, Palette.TEXT)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.clip_text = true
	words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(words)
	row.add_child(Palette.label(reading, Palette.FONT_CAPTION, ink))
	return row

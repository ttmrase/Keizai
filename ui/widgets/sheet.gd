class_name Sheet
extends Control

## A sheet that rises from the bottom over whatever screen opened it, with a
## title, a scrolling body and a way out. Tapping the dimmed screen behind it
## closes it too, as a phone reader expects.

signal closed

## Every sheet that is open and not on its way out, so that the back button can
## find the one on top without each screen having to say it has one.
const GROUP := &"open_sheets"

var body: VBoxContainer
var _panel: PanelContainer
var _rows: VBoxContainer
var _scroll: ScrollContainer


## `margins` (left, top, right, bottom) is for a host that runs under the
## phone's bars: the dimming covers all of it, the sheet itself stays clear.
static func open(host: Control, title: String, subtitle: String = "",
		margins: Vector4 = Vector4.ZERO) -> Sheet:
	var sheet := Sheet.new()
	host.add_child(sheet)
	sheet._build(title, subtitle, margins)
	return sheet


func _build(title: String, subtitle: String, margins: Vector4) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(GROUP)
	var veil := ColorRect.new()
	veil.color = Color(0.02, 0.015, 0.01, 0.7)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(veil, event):
			close())
	add_child(veil)

	_panel = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.085, 0.075, 0.06, 0.99)
	box.border_color = Color(Palette.ACCENT, 0.45)
	box.border_width_top = 3
	box.corner_radius_top_left = 18
	box.corner_radius_top_right = 18
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 16
	box.content_margin_bottom = 14
	box.shadow_color = Color(0, 0, 0, 0.6)
	box.shadow_size = 20
	_panel.add_theme_stylebox_override("panel", box)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.anchor_top = 0.12
	add_child(_panel)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	_panel.add_child(rows)
	_rows = rows
	var head := HBoxContainer.new()
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", Palette.FONT_HEAD)
	heading.add_theme_color_override("font_color", Palette.ACCENT)
	# A name somebody typed can be as long as the field for it: it is cut short
	# rather than pushing the way out off the screen.
	heading.clip_text = true
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(heading)
	if not subtitle.is_empty():
		var sub := Label.new()
		sub.text = subtitle
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
		sub.add_theme_color_override("font_color", Palette.TEXT_MUTED)
		words.add_child(sub)
	head.add_child(words)
	var close_button := HeadButton.make(&"close", "閉じる")
	close_button.pressed.connect(close)
	head.add_child(close_button)
	rows.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(scroll)
	_scroll = scroll
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	# Clear of the scroll bar, which otherwise lies over the ends of the lines.
	var clear_of_bar := MarginContainer.new()
	clear_of_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_of_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	clear_of_bar.add_theme_constant_override("margin_right", 10)
	scroll.add_child(clear_of_bar)
	clear_of_bar.add_child(body)

	# Rises into place: offsets rather than position, so the motion does not
	# depend on whether layout has happened yet.
	_panel.offset_left = margins.x
	_panel.offset_right = -margins.z
	_panel.offset_top = margins.y + 60.0
	_panel.offset_bottom = 60.0 - margins.w
	modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(self, "modulate:a", 1.0, 0.18)
	tween.tween_property(_panel, "offset_top", margins.y, 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "offset_bottom", -margins.w, 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Puts something between the title and the scrolling body, where it stays put.
func pin(control: Control) -> void:
	_rows.add_child(control)
	_rows.move_child(control, _scroll.get_index())


## For a sheet with little to say: rises only so far, leaving `share` of the
## screen above it.
func keep_low(share: float) -> void:
	_panel.anchor_top = share


func scroll_to_top() -> void:
	_scroll.scroll_vertical = 0


## How far down its body is, and back to there once a new one has been laid out.
func scrolled() -> int:
	return _scroll.scroll_vertical


func scroll_to(at: int) -> void:
	_scroll.scroll_vertical = 0
	if at > 0:
		for i in 2:
			await get_tree().process_frame
		if is_instance_valid(_scroll):
			_scroll.scroll_vertical = at


func clear() -> void:
	for child in body.get_children():
		child.queue_free()


func close() -> void:
	if not is_in_group(GROUP):
		return
	remove_from_group(GROUP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.15)
	tween.tween_callback(func():
		closed.emit()
		queue_free())

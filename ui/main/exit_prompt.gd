class_name ExitPrompt
extends CanvasLayer

## 「終了しますか」— the last thing the back button reaches.
##
## A layer of its own rather than a sheet, because it has to stand over the
## title as well as over the shell, and the shell is hidden under the title.

signal answered(leave: bool)


## `saves` says whether leaving keeps the world as it stands; there is nothing
## to keep from the title, where no time has passed.
static func open(host: Node, saves: bool) -> ExitPrompt:
	var prompt := ExitPrompt.new()
	prompt.layer = 40
	host.add_child(prompt)
	prompt._build(saves)
	return prompt


func _build(saves: bool) -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.02, 0.015, 0.01, 0.78)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(veil, event):
			answer(false))
	add_child(veil)

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(centre)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.085, 0.075, 0.06, 0.99)
	box.border_color = Color(Palette.ACCENT, 0.5)
	box.set_border_width_all(1)
	box.border_width_top = 4
	box.set_corner_radius_all(14)
	box.set_content_margin_all(24)
	card.add_theme_stylebox_override("panel", box)
	centre.add_child(card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	card.add_child(rows)
	var title := Palette.label("終了しますか", Palette.FONT_HEAD, Palette.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(title)
	if saves:
		var note := Palette.label("いまの世界は保存され、次に開いたとき、この季節から続く。",
			Palette.FONT_BODY, Palette.TEXT_MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rows.add_child(note)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	for entry: Array in [["終了する", true, false], ["世界を見続ける" if saves else "とどまる", false, true]]:
		var button := Button.new()
		button.text = entry[0]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Palette.style_action(button, entry[2])
		button.pressed.connect(answer.bind(entry[1]))
		buttons.add_child(button)
	rows.add_child(buttons)


func answer(leave: bool) -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	answered.emit(leave)

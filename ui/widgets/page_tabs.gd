class_name PageTabs
extends HBoxContainer

## The row of chips at the head of a sheet that turns its pages: one look and one
## height for it on every sheet that has pages.

signal picked(index: int)

var at := -1:
	set(value):
		at = value
		for i in get_child_count():
			Palette.style_chip(get_child(i), i == at)


static func make(titles: Array[String]) -> PageTabs:
	var out := PageTabs.new()
	out.add_theme_constant_override("separation", 8)
	for i in titles.size():
		var chip := Button.new()
		chip.text = titles[i]
		chip.toggle_mode = true
		chip.focus_mode = Control.FOCUS_NONE
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		chip.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		chip.pressed.connect(func() -> void: out.picked.emit(i))
		out.add_child(chip)
	return out

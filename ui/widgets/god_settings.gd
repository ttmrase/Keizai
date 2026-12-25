class_name GodSettings
extends PanelContainer

## The reader's settings, and the two ways out of the world being watched. What
## belongs to the window or to main is only asked for here.

signal rules_changed
signal display_changed
## request_shelf or request_new_world, for whoever owns the worlds.
signal asked(what: StringName)

const FREE_NOTE := "災厄を神威なしで下せる。一つの地へ下すものは、それでも合わせて二つまで。賭けるものがなくなるので、神託を誓うことはできない。"
const FREE_WAITS := "誓った神託が決するまでは外せない。賭けたものが、賭けでなくなってしまう。"

var _margins: VBoxContainer
var _free: SwitchRow


func _init() -> void:
	add_theme_stylebox_override("panel", ProphecyCard.frame(Palette.TEXT_MUTED, 0.0, 0.4))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	add_child(rows)

	var pause := SwitchRow.make("大事件で時を止める", "政変や事件が起きたとき、読み終えるまで時を止める。",
		UiSettings.auto_pause())
	pause.toggled.connect(UiSettings.set_auto_pause)
	rows.add_child(pause)
	rows.add_child(_rule())
	_free = SwitchRow.make("神威の制約をなくす", FREE_NOTE, Oracle.free_mode())
	_free.toggled.connect(func(on: bool):
		Oracle.set_free_mode(on)
		sync()
		rules_changed.emit())
	rows.add_child(_free)
	rows.add_child(_rule())
	var bars := SwitchRow.make("全画面にする", "時計や操作ボタンの帯を隠す。", SafeArea.wants_fullscreen())
	bars.toggled.connect(func(on: bool):
		UiSettings.set_value("hide_system_bars", on)
		display_changed.emit())
	rows.add_child(bars)
	rows.add_child(_rule())

	# Wanted once on an odd phone and never again, so it is folded away.
	var fold := Button.new()
	fold.text = "画面の調整　▾"
	fold.flat = true
	fold.focus_mode = Control.FOCUS_NONE
	fold.alignment = HORIZONTAL_ALIGNMENT_LEFT
	fold.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	fold.add_theme_font_size_override("font_size", Palette.FONT_BODY + 1)
	fold.add_theme_color_override("font_color", Palette.TEXT)
	rows.add_child(fold)
	_margins = VBoxContainer.new()
	_margins.add_theme_constant_override("separation", 10)
	_margins.visible = SafeArea.nudge("margin_top") > 0 or SafeArea.nudge("margin_bottom") > 0
	_margins.add_child(_note("画面の端が隠れたり、押しにくい所があるときは余白を広げる。"))
	_margins.add_child(_nudge_row("上の余白", "margin_top"))
	_margins.add_child(_nudge_row("下の余白", "margin_bottom"))
	rows.add_child(_margins)
	fold.pressed.connect(func():
		_margins.visible = not _margins.visible
		fold.text = "画面の調整　%s" % ("▴" if _margins.visible else "▾"))
	if _margins.visible:
		fold.text = "画面の調整　▴"
	rows.add_child(_rule())

	# Worlds are made and changed by main; these only ask.
	rows.add_child(_world_row("世界の棚", "見てきた世界を並べておく棚。いまの世界もここに残り、いつでも戻れる。", &"request_shelf"))
	rows.add_child(_world_row("新しい世界を興す", "世界の符号（KZ1- で始まる文字）を入れれば、誰かと同じ始まりから興せる。", &"request_new_world"))


## What a prophecy spoken or settled changes here.
func sync() -> void:
	_free.on = Oracle.free_mode()
	_free.locked = Oracle.oath_running()
	_free.say(FREE_WAITS if _free.locked else FREE_NOTE)


func _world_row(title: String, note: String, what: StringName) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var button := WorldShelf.make_button(title, false)
	button.pressed.connect(func(): asked.emit(what))
	box.add_child(button)
	box.add_child(_note(note))
	return box


static func _note(text: String) -> Label:
	return ProphecyCard._wrapped(text, Palette.FONT_CAPTION, Palette.TEXT_MUTED)


static func _rule() -> Control:
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size = Vector2(0, 1)
	return rule


## A margin the reader can widen by hand, for a phone whose bars or corners
## reach further in than it admits.
func _nudge_row(title: String, key: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Palette.label(title, Palette.FONT_BODY + 1, Palette.TEXT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value := Palette.label("", Palette.FONT_BODY + 1, Palette.ACCENT)
	value.custom_minimum_size = Vector2(56, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var refresh_value := func(): value.text = "+%d" % SafeArea.nudge(key)
	refresh_value.call()
	for entry: Array in [["－", -SafeArea.NUDGE_STEP], ["＋", SafeArea.NUDGE_STEP]]:
		var button := Button.new()
		button.text = entry[0]
		Palette.style_action(button, false)
		button.custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
		var by: int = entry[1]
		button.pressed.connect(func():
			SafeArea.set_nudge(key, SafeArea.nudge(key) + by)
			refresh_value.call()
			display_changed.emit())
		row.add_child(button)
		if by < 0:
			row.add_child(value)
	return row

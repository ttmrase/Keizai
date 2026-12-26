class_name WorldShelf
extends VBoxContainer

## 世界の棚: every world the player keeps, the one played last first. A tap on
## one goes back to it; the button at its corner opens what else can be done with
## it — a new name, or letting it go, which is asked twice.
##
## It only lists and asks. Opening, renaming and deleting are main's to do; it is
## told what became of them by `refresh()`.

signal world_chosen(slot: int)
signal rename_requested(slot: int, new_name: String)
signal delete_requested(slot: int)
signal new_world_requested

enum Asking { NOTHING, ACTIONS, NAME, DELETE }

var sheet: Sheet
var _asking_slot := -1
var _asking := Asking.NOTHING
## The world on its way in, while the game reads it.
var _opening := -1


static func open(host: Control, margins: Vector4 = Vector4.ZERO) -> WorldShelf:
	var shelf := WorldShelf.new()
	shelf.sheet = Sheet.open(host, "世界の棚",
		"%dつまで置ける。世界を移るとき、いまの世界は棚に戻る。" % SaveManager.SHELF_SLOTS, margins)
	shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shelf.add_theme_constant_override("separation", 12)
	shelf.sheet.body.add_child(shelf)
	shelf.refresh()
	return shelf


func refresh() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var worlds := SaveManager.shelf()
	if worlds.is_empty():
		add_child(_words("まだ、ひとつの世界もない。", 18, Palette.TEXT_MUTED))
	for entry in worlds:
		# Alone at the top while it is being named, clear of the keyboard.
		if _asking != Asking.NAME or _asking_slot == int(entry["slot"]):
			add_child(_card(entry))
	if _asking == Asking.NAME:
		return
	var fresh := make_button("新しい世界を興す", false)
	fresh.disabled = _opening != -1
	fresh.pressed.connect(func(): new_world_requested.emit())
	add_child(fresh)


## Says that a world is being opened, and takes no more taps meanwhile; with
## NO_SLOT, that it no longer is.
func show_opening(slot: int) -> void:
	_opening = slot
	_ask(-1, Asking.NOTHING)


func _ask(slot: int, what: Asking) -> void:
	_asking_slot = slot
	_asking = what
	refresh()


func _card(entry: Dictionary) -> Control:
	var slot: int = entry["slot"]
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", card_style(
		Palette.ACCENT if entry["current"] else Color(1, 1, 1, 0.12),
		entry["current"]))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	card.add_child(rows)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	rows.add_child(top)
	top.add_child(describe(entry))
	var more := make_button("…" if _asking_slot != slot else "たたむ", false)
	more.name = "More"
	more.custom_minimum_size = Vector2(76, 64)
	more.size_flags_horizontal = Control.SIZE_SHRINK_END
	more.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if _asking_slot == slot:
		more.add_theme_font_size_override("font_size", 18)
	more.pressed.connect(func():
		if _asking_slot == slot:
			_ask(-1, Asking.NOTHING)
		else:
			_ask(slot, Asking.ACTIONS))
	top.add_child(more)
	if _opening != -1:
		more.disabled = true
		if slot == _opening:
			rows.add_child(_words("開いている…", 18, Palette.ACCENT))
		return card

	if _asking_slot == slot:
		rows.add_child(_question(entry))
	else:
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.gui_input.connect(func(event: InputEvent):
			if Touch.tapped(card, event):
				world_chosen.emit(slot))
		# The words over the card let the finger through to it.
		_let_through(top.get_child(0))
		rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card


func _question(entry: Dictionary) -> Control:
	var slot: int = entry["slot"]
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	match _asking:
		Asking.ACTIONS:
			if entry["state"] == "ok":
				var rename := make_button("名を改める", false)
				rename.pressed.connect(_ask.bind(slot, Asking.NAME))
				buttons.add_child(rename)
			var remove := make_button("この世界を消す", false, Palette.DANGER)
			remove.pressed.connect(_ask.bind(slot, Asking.DELETE))
			buttons.add_child(remove)
		Asking.NAME:
			var field := make_field("名を消すと、最初の町の名で呼ばれる")
			field.max_length = SimConfig.MAX_NAME_LENGTH
			field.text = entry["name"]
			rows.add_child(field)
			var apply := func(_text := ""):
				_asking = Asking.NOTHING
				_asking_slot = -1
				rename_requested.emit(slot, field.text)
			field.text_submitted.connect(apply)
			var no := make_button("やめる", false)
			no.pressed.connect(_ask.bind(-1, Asking.NOTHING))
			buttons.add_child(no)
			var yes := make_button("この名にする", true)
			yes.pressed.connect(apply)
			buttons.add_child(yes)
		Asking.DELETE:
			rows.add_child(_words("「%s」の%d年の歴史と年代記は失われ、二度と戻らない。"
				% [entry["title"], entry["year"]], 18, Palette.TEXT))
			var no := make_button("やめる", false)
			no.pressed.connect(_ask.bind(-1, Asking.NOTHING))
			buttons.add_child(no)
			var yes := make_button("消す", true, Palette.DANGER)
			yes.pressed.connect(func():
				_asking = Asking.NOTHING
				_asking_slot = -1
				delete_requested.emit(slot))
			buttons.add_child(yes)
	rows.add_child(buttons)
	return rows


static func _let_through(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_let_through(child)


# ------------------------------------------------- shared with the new-world sheet

## What a world is, in a few lines: its name, how far it has come and under what
## government, how many live there, and when it was last seen.
static func describe(entry: Dictionary) -> Control:
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = entry["title"]
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Palette.ACCENT)
	head.add_child(title)
	if entry["current"]:
		var now := _words("いまの世界", 16, Palette.ACCENT)
		now.autowrap_mode = TextServer.AUTOWRAP_OFF
		head.add_child(now)
	words.add_child(head)
	match String(entry["state"]):
		"unreadable":
			words.add_child(_words("記録が壊れていて読めない。もう一度触れれば読み直す。", 18,
				Palette.DANGER.lightened(0.25)))
		"too_new":
			words.add_child(_words("新しい版のゲームで記された世界。この版では開けない。", 18,
				Palette.DANGER.lightened(0.25)))
	var realm := "%d年" % entry["year"]
	if not String(entry["form"]).is_empty():
		realm += "　%s" % entry["form"]
	if int(entry["houses"]) >= 0:
		realm += "　・　%d家　人口 %s" % [entry["houses"], grouped(int(entry["population"]))]
	words.add_child(_words(realm, 18, Palette.TEXT))
	words.add_child(_words("最後に見たのは %s" % last_seen(int(entry["saved_at"])), 16,
		Palette.TEXT_MUTED))
	words.add_child(_words("広さ %s・始まり %s　%s" % [WorldCode.SIZE_LABELS.get(entry["size"], "中"),
		WorldCode.START_LABELS.get(entry["start"], "ふつう"), entry["code"]], 16, Palette.TEXT_MUTED))
	return words


## 「今日」「昨日」, or the date, by the phone's own clock.
static func last_seen(unix: int, now: int = -1) -> String:
	if unix <= 0:
		return "分からない"
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var shift := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var day := floori(float(unix + shift) / 86400.0)
	var today := floori(float(now + shift) / 86400.0)
	var when := Time.get_datetime_dict_from_unix_time(unix + shift)
	if day == today:
		return "今日 %d:%02d" % [when["hour"], when["minute"]]
	if day == today - 1:
		return "昨日"
	if when["year"] == Time.get_datetime_dict_from_unix_time(now + shift)["year"]:
		return "%d月%d日" % [when["month"], when["day"]]
	return "%d年%d月%d日" % [when["year"], when["month"], when["day"]]


static func grouped(number: int) -> String:
	var digits := str(absi(number))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(-3)
	return ("-" if number < 0 else "") + digits + out


static func card_style(edge: Color, strong: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED if strong else Palette.PANEL
	box.border_color = edge
	box.set_border_width_all(1)
	box.border_width_left = 4
	box.set_corner_radius_all(12)
	box.content_margin_left = 16
	box.content_margin_right = 12
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


static func make_button(text: String, primary: bool, colour: Color = Palette.ACCENT) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 64)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 20)
	var plain := colour if colour == Palette.ACCENT else colour.lightened(0.3)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		box.set_corner_radius_all(12)
		box.border_color = Color(colour, 0.7)
		box.set_border_width_all(0 if primary else 1)
		box.bg_color = colour if primary else Color(0.08, 0.07, 0.05, 0.85)
		if state == "pressed":
			box.bg_color = box.bg_color.lightened(0.15)
		elif state == "disabled":
			box.bg_color = Palette.PANEL_RAISED
			box.border_color = Palette.LINE
		button.add_theme_stylebox_override(state, box)
	var ink := plain
	if primary:
		ink = Palette.INK if colour == Palette.ACCENT else Color.WHITE
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", Palette.TEXT_MUTED)
	return button


static func make_field(hint: String) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.custom_minimum_size = Vector2(0, 64)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 20)
	field.add_theme_color_override("font_color", Palette.TEXT)
	field.add_theme_color_override("font_placeholder_color", Palette.TEXT_MUTED)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.045, 0.035)
	box.border_color = Palette.LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(10)
	box.content_margin_left = 14
	box.content_margin_right = 14
	field.add_theme_stylebox_override("normal", box)
	var lit := box.duplicate() as StyleBoxFlat
	lit.border_color = Palette.ACCENT
	field.add_theme_stylebox_override("focus", lit)
	return field


static func _words(text: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	return label

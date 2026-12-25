extends Control

## Everything the player can actually do. Four dials that shape what the world
## provides, and a set of one-off calamities and blessings.
##
## Note what is not here: no way to name a ruler, back a faction, or force a
## split. Whatever the society does with any of this, it decides on its own.
##
## What *is* here is the other half of that bargain: each dial says who in the
## world it currently feeds, read off the same profiles the simulation scores
## power with. A god who can only change the weather should at least be able to
## see whose harvest it is.
##
## And above them, the reason to touch any of it: 神託. The god foretells what
## the world will do, then steers toward it with the same dials and calamities;
## a prophecy that comes true pays out in might, and calamities cost might.

## Asks the shell to open the family tree on whoever a prophecy names.
signal reveal_requested(id: StringName)

const DIALS := [
	{"label": "鉱石", "glyph": &"gem", "colour": Color("8c95a6"),
		"get": "ore_supply_rate", "set": "set_ore_supply_rate", "max": 3.0,
		"world": &"global_ore", "hint": "採れる鉱石の量。",
		"words": ["枯渇", "乏しい", "平年", "豊か", "溢れる"], "bands": [0.05, 0.6, 1.4, 2.2]},
	{"label": "木材", "glyph": &"pine", "colour": Color("4f8a52"),
		"get": "wood_supply_rate", "set": "set_wood_supply_rate", "max": 3.0,
		"world": &"global_wood", "hint": "森の恵み。",
		"words": ["禿山", "乏しい", "平年", "豊か", "溢れる"], "bands": [0.05, 0.6, 1.4, 2.2]},
	{"label": "収穫", "glyph": &"wheat", "colour": Color("c8a64a"),
		"get": "harvest_rate_modifier", "set": "set_harvest_modifier", "max": 2.0,
		"world": &"global_harvest_modifier", "hint": "実りの豊かさ。凶作は飢えと不満を招く。",
		"words": ["大飢饉", "凶作", "平年", "豊作", "大豊作"], "bands": [0.05, 0.6, 1.3, 1.7]},
	{"label": "魔物", "glyph": &"claw", "colour": Color("b8503f"),
		"get": "monster_spawn_rate", "set": "set_monster_spawn_rate", "max": 3.0,
		"world": &"global_monster_threat_level", "hint": "魔物の湧く勢い。",
		"words": ["静穏", "まばら", "並", "多い", "跋扈"], "bands": [0.05, 0.6, 1.4, 2.2]},
]

## What each calamity does, in the words a chronicler would use. Read from what
## the definitions actually change, not what their names suggest.
const EFFECT_LINES := {
	&"drought": "実りが枯れ、飢えと不満が広がる",
	&"plague": "人が死に、家が絶えかねない",
	&"wildfire": "森が焼け、木材と実りが失われる",
	&"monster_incursion": "魔物が溢れ、武を頼む者が台頭する",
	&"bountiful_harvest": "実りが溢れ、飢えが遠のく",
	&"mineral_strike": "鉱脈が開け、職人と商人が潤う",
	&"blessed_grove": "森が茂り、木材が満ちる",
}

## How long a calamity card waits for the second tap that confirms it.
const ARM_SECONDS := 3.0

@onready var _rows: VBoxContainer = $Scroll/Rows

var _sliders: Array[HSlider] = []
var _values: Array[Label] = []
var _gainers: Array[Label] = []
var _cards: Dictionary = {}
var _armed: StringName = &""
var _armed_left := 0.0
var _might_value: Label
var _might_bar: ProgressBar
var _might_note: Label
var _oracle_box: VBoxContainer
var _feats_label: Label
var _sheet: Sheet
var _sections: Dictionary = {}
var _jump: HBoxContainer
@onready var _scroll: ScrollContainer = $Scroll


func _ready() -> void:
	for child in _rows.get_children():
		child.queue_free()
	_rows.add_theme_constant_override("separation", 12)
	_build_jump_bar()
	_build_header()
	_rows.add_child(_might_card())
	_rows.add_child(_section("神託", "未来を告げ、理と災厄で世をそちらへ導く。成就すれば神威が満ちる"))
	_oracle_box = VBoxContainer.new()
	_oracle_box.add_theme_constant_override("separation", 10)
	_rows.add_child(_oracle_box)
	_rows.add_child(_section("世界の理", "つまみを左右になぞって動かす。上げ下げすると、誰かが力を得る"))
	for i in DIALS.size():
		_rows.add_child(_dial_card(i))
	_rows.add_child(_section("災厄と恵み", "世界全体に及ぶ。一つの地だけに下すなら、地図でその地を選ぶ"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	for definition in GodPowerAPI.available_disasters():
		grid.add_child(_calamity_card(definition))
	_rows.add_child(grid)
	_rows.add_child(_section("史録", ""))
	_rows.add_child(_feats_card())
	_rows.add_child(_section("設定", ""))
	_rows.add_child(_settings_card())
	var note := Label.new()
	note.text = "神が触れられるのは世界だけであり、人の営みではない。誰が王となり、どの組織が興り、どこで袂を分かつかは、すべて人の側が決める。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 14)
	note.add_theme_color_override("font_color", Palette.TEXT_DIM)
	_rows.add_child(note)

	EventBus.game_loaded.connect(_sync)
	EventBus.world_reset.connect(_sync)
	EventBus.power_recalculated.connect(func(_t): if is_visible_in_tree(): _sync())
	Oracle.might_changed.connect(func(_v): _sync_might())
	Oracle.prophecies_changed.connect(func(): if is_visible_in_tree(): _sync_oracle())
	Oracle.feat_unlocked.connect(func(_f): _sync_feats())
	_sync()


func on_shown() -> void:
	_sync()


func _process(delta: float) -> void:
	if _armed == &"":
		return
	_armed_left -= delta
	if _armed_left <= 0.0:
		_disarm()


# ------------------------------------------------------------------ layout

func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.add_child(GlyphIcon.make(&"sun", Palette.ACCENT, 52))
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", -2)
	var title := Label.new()
	title.text = "神の御業"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Palette.ACCENT)
	words.add_child(title)
	var sub := Label.new()
	sub.text = "四つの理と七つの災厄、そして神託。それが神の持つすべて。"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	words.add_child(sub)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	_rows.add_child(row)


## The panel is long — might, prophecies, four dials, seven calamities, the
## record, the settings — so its parts are one tap away from the top, wherever
## the reader has scrolled to.
func _build_jump_bar() -> void:
	_jump = HBoxContainer.new()
	_jump.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_jump.offset_left = 12
	_jump.offset_right = -12
	_jump.offset_top = 8
	_jump.offset_bottom = 48
	_jump.add_theme_constant_override("separation", 6)
	add_child(_jump)
	_scroll.offset_top = 56
	for title in ["神託", "世界の理", "災厄と恵み", "設定"]:
		var pill := Button.new()
		pill.text = title
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, 38)
		pill.add_theme_font_size_override("font_size", 15)
		Palette.style_pill(pill, false)
		pill.pressed.connect(_jump_to.bind(title))
		_jump.add_child(pill)
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v): _sync_jump_bar())
	# The sections only know where they are once the panel has been laid out.
	_rows.sort_children.connect(_sync_jump_bar, CONNECT_DEFERRED)


func _jump_to(title: String) -> void:
	var section: Control = _sections.get(title)
	if section == null:
		return
	var target := maxf(0.0, section.position.y - 4.0)
	create_tween().tween_property(_scroll, "scroll_vertical", int(target), 0.25) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Lights the pill for the part of the panel the reader is now in.
func _sync_jump_bar() -> void:
	if _jump == null or _jump.get_child_count() == 0:
		return
	var at := float(_scroll.scroll_vertical) + _scroll.size.y * 0.3
	var current: String = (_jump.get_child(0) as Button).text
	for i in _jump.get_child_count():
		var pill: Button = _jump.get_child(i)
		var section: Control = _sections.get(pill.text)
		if section != null and section.position.y > 0.0 and section.position.y <= at:
			current = pill.text
	for i in _jump.get_child_count():
		var pill: Button = _jump.get_child(i)
		Palette.style_pill(pill, pill.text == current)
		pill.button_pressed = false


func _section(title: String, note: String) -> Control:
	var box := VBoxContainer.new()
	_sections[title] = box
	box.add_theme_constant_override("separation", 0)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	box.add_child(spacer)
	var head := Label.new()
	head.text = title
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", Palette.TEXT)
	box.add_child(head)
	if not note.is_empty():
		var sub := Label.new()
		sub.text = note
		sub.add_theme_font_size_override("font_size", 13)
		sub.add_theme_color_override("font_color", Palette.TEXT_DIM)
		box.add_child(sub)
	return box


static func _card_style(accent: Color, lit := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED if not lit else Palette.PANEL_RAISED.lerp(accent, 0.18)
	box.border_color = accent if lit else Color(accent, 0.35)
	box.border_width_left = 4
	box.border_width_top = 1 if not lit else 2
	box.border_width_right = 1 if not lit else 2
	box.border_width_bottom = 1 if not lit else 2
	box.set_corner_radius_all(12)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


# ------------------------------------------------------------------- might

func _might_card() -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _card_style(Palette.ACCENT))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	card.add_child(rows)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(GlyphIcon.make(&"sparkle", Palette.ACCENT, 28))
	var label := Label.new()
	label.text = "神威"
	label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_color", Palette.TEXT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(label)
	_might_value = Label.new()
	_might_value.add_theme_font_size_override("font_size", 26)
	_might_value.add_theme_color_override("font_color", Palette.ACCENT)
	head.add_child(_might_value)
	rows.add_child(head)
	_might_bar = ProgressBar.new()
	_might_bar.show_percentage = false
	_might_bar.custom_minimum_size = Vector2(0, 8)
	_might_bar.max_value = Oracle.MAX_MIGHT
	var back := StyleBoxFlat.new()
	back.bg_color = Palette.BG
	back.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Palette.ACCENT
	fill.set_corner_radius_all(4)
	_might_bar.add_theme_stylebox_override("background", back)
	_might_bar.add_theme_stylebox_override("fill", fill)
	rows.add_child(_might_bar)
	_might_note = Label.new()
	_might_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_might_note.add_theme_font_size_override("font_size", 13)
	_might_note.add_theme_color_override("font_color", Palette.TEXT_DIM)
	rows.add_child(_might_note)
	return card


func _sync_might() -> void:
	if _might_value == null:
		return
	if Oracle.free_mode():
		_might_value.text = "∞"
		_might_bar.value = Oracle.MAX_MIGHT
		_might_note.text = "制約なし：災厄に神威はいらない（設定で戻せる）"
	else:
		_might_value.text = "%d / %d" % [int(Oracle.might), int(Oracle.MAX_MIGHT)]
		_might_bar.value = Oracle.might
		_might_note.text = "年に%dずつ満ちる。神託が成就すれば大きく満ちる。災厄を下すと費える。" \
			% int(Oracle.MIGHT_PER_YEAR)
	for id in _cards:
		_sync_card(id)


# ---------------------------------------------------------------- prophecy

func _sync_oracle() -> void:
	if _oracle_box == null:
		return
	for child in _oracle_box.get_children():
		child.queue_free()
	var tick := SimClock.current_tick
	for p in Oracle.prophecies:
		_oracle_box.add_child(ProphecyCard.build(p, tick, "active", Callable(), _follow))
	if Oracle.prophecies.size() < Oracle.MAX_ACTIVE:
		var speak := Button.new()
		speak.text = "神託を下す　（%d / %d）" % [Oracle.prophecies.size(), Oracle.MAX_ACTIVE]
		speak.focus_mode = Control.FOCUS_NONE
		speak.custom_minimum_size = Vector2(0, 58)
		speak.add_theme_font_size_override("font_size", 19)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(Palette.ACCENT, 0.14)
		box.border_color = Palette.ACCENT
		box.set_border_width_all(1)
		box.set_corner_radius_all(12)
		for state in ["normal", "hover", "pressed", "focus"]:
			speak.add_theme_stylebox_override(state, box)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			speak.add_theme_color_override(state, Palette.ACCENT)
		speak.pressed.connect(_open_offers)
		_oracle_box.add_child(speak)
	# The last few settled, so the outcome of a prophecy can still be read after
	# the news of it has gone.
	if not Oracle.record.is_empty():
		var hits := Oracle.fulfilled_count()
		var tally := Label.new()
		tally.text = "この世界での神託　成就 %d　・　外れ %d" % [hits, Oracle.record.size() - hits]
		tally.add_theme_font_size_override("font_size", 14)
		tally.add_theme_color_override("font_color", Palette.TEXT_MUTED)
		_oracle_box.add_child(tally)
	var settled := Oracle.record.slice(maxi(0, Oracle.record.size() - 2))
	settled.reverse()
	for p in settled:
		_oracle_box.add_child(ProphecyCard.build(p, tick, "past"))


func _open_offers() -> void:
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.close()
	_sheet = Sheet.open(self, "神託を下す",
		"どれか一つを告げる。告げた未来へ、理と災厄で世を導く。外れても失うものはない。")
	_fill_offers()


func _fill_offers() -> void:
	if _sheet == null or not is_instance_valid(_sheet):
		return
	_sheet.clear()
	var tick := SimClock.current_tick
	var offers := Oracle.current_offers()
	for i in offers.size():
		_sheet.body.add_child(ProphecyCard.build(offers[i], tick, "offer",
			_declare.bind(i), _follow))
	if offers.is_empty():
		var none := Label.new()
		none.text = "いまの世に告げられる未来は見当たらない。時を進めてまた来よう。"
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.add_theme_color_override("font_color", Palette.TEXT_DIM)
		_sheet.body.add_child(none)
	var reroll := Button.new()
	var price := 0 if Oracle.free_mode() else int(Oracle.REROLL_COST)
	reroll.text = "別の未来を見る　（神威 %d）" % price
	reroll.focus_mode = Control.FOCUS_NONE
	reroll.custom_minimum_size = Vector2(0, 50)
	reroll.add_theme_font_size_override("font_size", 16)
	reroll.disabled = Oracle.might < float(price)
	reroll.pressed.connect(func():
		if Oracle.reroll():
			_fill_offers())
	_sheet.body.add_child(reroll)


func _declare(index: int) -> void:
	if Oracle.declare(index) and _sheet != null and is_instance_valid(_sheet):
		_sheet.close()
	_sync_oracle()


func _follow(id: StringName) -> void:
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.close()
	reveal_requested.emit(id)


# ------------------------------------------------------------------- feats

func _feats_card() -> Control:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 64)
	button.add_theme_stylebox_override("normal", _card_style(Palette.ACCENT_SOFT))
	button.add_theme_stylebox_override("hover", _card_style(Palette.ACCENT_SOFT))
	button.add_theme_stylebox_override("pressed", _card_style(Palette.ACCENT, true))
	button.add_theme_stylebox_override("focus", _card_style(Palette.ACCENT_SOFT))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 16
	row.offset_right = -16
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	var icon := GlyphIcon.make(&"scroll", Palette.ACCENT, 30)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	_feats_label = Label.new()
	_feats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feats_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feats_label.size_flags_vertical = Control.SIZE_FILL
	_feats_label.add_theme_font_size_override("font_size", 17)
	_feats_label.add_theme_color_override("font_color", Palette.TEXT)
	_feats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_feats_label)
	button.pressed.connect(func(): _sheet = FeatsSheet.open(self))
	return button


func _sync_feats() -> void:
	if _feats_label != null:
		_feats_label.text = "これまでに見届けたもの　%d / %d" % [Oracle.unlocked_count(), Feats.ALL.size()]


# ------------------------------------------------------------------- dials

func _dial_card(index: int) -> Control:
	var dial: Dictionary = DIALS[index]
	var colour: Color = dial["colour"]
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _card_style(colour))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	card.add_child(rows)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(GlyphIcon.make(dial["glyph"], colour, 36))
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := Label.new()
	name_label.text = dial["label"]
	name_label.add_theme_font_size_override("font_size", 21)
	name_label.add_theme_color_override("font_color", Palette.TEXT)
	names.add_child(name_label)
	var hint := Label.new()
	hint.text = dial["hint"]
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Palette.TEXT_DIM)
	names.add_child(hint)
	head.add_child(names)
	var value := Label.new()
	value.add_theme_font_size_override("font_size", 18)
	value.add_theme_color_override("font_color", colour.lightened(0.25))
	head.add_child(value)
	_values.append(value)
	rows.add_child(head)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = dial["max"]
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(0, 40)
	_style_slider(slider, colour)
	slider.value_changed.connect(_on_dial_changed.bind(index))
	DialGrip.attach(slider)
	rows.add_child(slider)
	_sliders.append(slider)

	var gainers := Label.new()
	gainers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gainers.add_theme_font_size_override("font_size", 14)
	gainers.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	rows.add_child(gainers)
	_gainers.append(gainers)
	return card


func _style_slider(slider: HSlider, colour: Color) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Palette.BG
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := StyleBoxFlat.new()
	fill.bg_color = colour
	fill.set_corner_radius_all(4)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := _knob(colour.lightened(0.35))
	slider.add_theme_icon_override("grabber", knob)
	slider.add_theme_icon_override("grabber_highlight", knob)


## A round grabber, drawn into a texture once rather than shipped as an image.
static func _knob(colour: Color) -> Texture2D:
	var side := 28
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	var centre := Vector2(side, side) * 0.5
	for y in side:
		for x in side:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(centre)
			var a := clampf(side * 0.5 - d, 0.0, 1.0)
			var ring := clampf(side * 0.5 - 3.0 - d, 0.0, 1.0)
			var c := colour if ring > 0.0 else Palette.INK
			image.set_pixel(x, y, Color(c, a))
	return ImageTexture.create_from_image(image)


func _on_dial_changed(value: float, index: int) -> void:
	GodPowerAPI.call(DIALS[index]["set"], value)
	_values[index].text = _reading(index, value)


## The dial as a word. Measured against 1.0, which is an ordinary year, not
## against the top of the slider — "half way along" for a dial that runs to three
## is a good year, not a lean one.
func _reading(index: int, value: float) -> String:
	var words: Array = DIALS[index]["words"]
	var bands: Array = DIALS[index]["bands"]
	var at := words.size() - 1
	for i in bands.size():
		if value < float(bands[i]):
			at = i
			break
	return "%s　×%.2f" % [words[at], value]


## Whoever in the world is fed by this dial right now, read off the same driver
## tables power is scored with: those whose power rises with it, and those whose
## power rises when it falls.
func _who_gains(world_var: StringName) -> Dictionary:
	var up: Array[String] = []
	var down: Array[String] = []
	for org in GameState.active_organizations():
		var profile := ContentRegistry.get_power_profile(org.archetype_id)
		if profile == null:
			continue
		for driver in profile.drivers:
			if driver.world_var_path != world_var or driver.weight <= 0.0:
				continue
			if driver.invert:
				down.append(org.display_name)
			else:
				up.append(org.display_name)
			break
	return {"up": up, "down": down}


func _sync() -> void:
	_sync_jump_bar()
	_sync_might()
	_sync_oracle()
	_sync_feats()
	for i in _sliders.size():
		var current: float = GodPowerAPI.get_dial(DIALS[i]["get"])
		_sliders[i].set_value_no_signal(current)
		_values[i].text = _reading(i, current)
		var gains := _who_gains(DIALS[i]["world"])
		var parts: Array[String] = []
		if not gains["up"].is_empty():
			parts.append("上げると　%s" % "・".join(gains["up"].slice(0, 3)))
		if not gains["down"].is_empty():
			parts.append("下げると　%s" % "・".join(gains["down"].slice(0, 3)))
		_gainers[i].text = "\n".join(parts) if not parts.is_empty() \
			else "いまこれに頼る組織はない"
	for id in _cards:
		_sync_card(id)


# -------------------------------------------------------------- calamities

func _calamity_card(definition: DisasterDefinition) -> Control:
	var tint: Color = Palette.GOOD if definition.is_benevolent else Palette.DANGER
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 132)
	card.add_theme_stylebox_override("panel", _card_style(tint))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(rows)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(GlyphIcon.make(Glyph.DISASTER_GLYPHS.get(definition.definition_id, &"sun"),
		tint, 34))
	var name_label := Label.new()
	name_label.text = definition.display_name
	name_label.add_theme_font_size_override("font_size", 19)
	name_label.add_theme_color_override("font_color", Palette.TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	rows.add_child(head)

	var effect := Label.new()
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effect.add_theme_font_size_override("font_size", 13)
	effect.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(effect)

	var status := Label.new()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", tint.lightened(0.2))
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(status)

	var cost := Label.new()
	cost.add_theme_font_size_override("font_size", 13)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(cost)

	card.gui_input.connect(_on_card_input.bind(card, definition))
	_cards[definition.definition_id] = {"card": card, "effect": effect, "status": status,
		"cost": cost, "definition": definition, "tint": tint}
	_sync_card(definition.definition_id)
	return card


func _sync_card(id: StringName) -> void:
	var entry: Dictionary = _cards[id]
	var definition: DisasterDefinition = entry["definition"]
	var armed := _armed == id
	(entry["card"] as PanelContainer).add_theme_stylebox_override("panel",
		_card_style(entry["tint"], armed))
	(entry["effect"] as Label).text = "もう一度押すと下る" if armed \
		else EFFECT_LINES.get(id, "")
	var remaining := _remaining(id)
	(entry["status"] as Label).text = "進行中　あと%d季" % remaining if remaining > 0 \
		else "%d季にわたる" % definition.duration_ticks
	var price := Oracle.cost_of(id)
	var affordable := Oracle.can_afford(id)
	var cost: Label = entry["cost"]
	cost.text = "神威 %d" % price if price > 0 else "神威 —"
	if not affordable:
		cost.text += "　足りない"
	cost.add_theme_color_override("font_color", Palette.ACCENT if affordable else Palette.TEXT_DIM)
	(entry["card"] as Control).modulate = Color.WHITE if affordable or armed else Color(1, 1, 1, 0.55)


func _remaining(id: StringName) -> int:
	var left := 0
	for inst in GameState.world.active_disasters:
		if inst.definition_id == id and inst.target_settlement_id == &"":
			left = maxi(left, inst.start_tick + inst.duration_ticks - SimClock.current_tick)
	return left


## A tap, read once: a swipe across the cards on the way down the panel is not
## a request for a calamity.
func _on_card_input(event: InputEvent, card: Control, definition: DisasterDefinition) -> void:
	if not Touch.tapped(card, event):
		return
	var id := definition.definition_id
	if not Oracle.can_afford(id):
		_refuse(card)
		return
	if _armed != id:
		var previous := _armed
		_armed = id
		_armed_left = ARM_SECONDS
		if previous != &"":
			_sync_card(previous)
		_sync_card(id)
		return
	_disarm()
	if not Oracle.call_down(id):
		_refuse(card)
		return
	_flash(_cards[id]["card"])
	_sync_card(id)


## Too little might: the card shakes its head.
func _refuse(card: Control) -> void:
	var start := card.position.x
	var tween := card.create_tween()
	for offset in [-8.0, 8.0, -5.0, 5.0, 0.0]:
		tween.tween_property(card, "position:x", start + offset, 0.05)


func _disarm() -> void:
	var was := _armed
	_armed = &""
	if was != &"" and _cards.has(was):
		_sync_card(was)


func _flash(card: Control) -> void:
	var tween := card.create_tween()
	card.modulate = Color(1.8, 1.6, 1.2)
	tween.tween_property(card, "modulate", Color.WHITE, 0.45)


# ---------------------------------------------------------------- settings

func _settings_card() -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _card_style(Palette.TEXT_MUTED))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	card.add_child(rows)

	var pause := CheckButton.new()
	pause.text = "大事件で時を止める"
	pause.button_pressed = UiSettings.auto_pause()
	pause.focus_mode = Control.FOCUS_NONE
	pause.add_theme_font_size_override("font_size", 17)
	pause.toggled.connect(UiSettings.set_auto_pause)
	rows.add_child(pause)
	var pause_note := Label.new()
	pause_note.text = "政変や事件が起きたとき、読み終えるまで時を止める。"
	pause_note.add_theme_font_size_override("font_size", 13)
	pause_note.add_theme_color_override("font_color", Palette.TEXT_DIM)
	rows.add_child(pause_note)

	var free := CheckButton.new()
	free.text = "神威の制約をなくす"
	free.button_pressed = Oracle.free_mode()
	free.focus_mode = Control.FOCUS_NONE
	free.add_theme_font_size_override("font_size", 17)
	free.toggled.connect(func(on: bool):
		Oracle.set_free_mode(on)
		_sync())
	rows.add_child(free)
	var free_note := Label.new()
	free_note.text = "災厄を神威なしで下せるようにする。一つの地に下せるのは、やはり同時に二つまで。"
	free_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	free_note.add_theme_font_size_override("font_size", 13)
	free_note.add_theme_color_override("font_color", Palette.TEXT_DIM)
	rows.add_child(free_note)

	rows.add_child(_rule())
	var bars := CheckButton.new()
	bars.text = "全画面にする（時計やボタンの帯を隠す）"
	bars.button_pressed = SafeArea.wants_fullscreen()
	bars.focus_mode = Control.FOCUS_NONE
	bars.add_theme_font_size_override("font_size", 17)
	bars.toggled.connect(func(on: bool):
		UiSettings.set_value("hide_system_bars", on)
		_display_changed())
	rows.add_child(bars)
	rows.add_child(_nudge_row("上の余白", "margin_top"))
	rows.add_child(_nudge_row("下の余白", "margin_bottom"))
	var display_note := Label.new()
	display_note.text = "画面の端が隠れたり、押しにくい所があるときは余白を広げる。"
	display_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	display_note.add_theme_font_size_override("font_size", 13)
	display_note.add_theme_color_override("font_color", Palette.TEXT_DIM)
	rows.add_child(display_note)
	rows.add_child(_rule())

	# Worlds are made and changed by main; these only ask.
	var worlds := HBoxContainer.new()
	worlds.add_theme_constant_override("separation", 10)
	var shelf := WorldShelf.make_button("世界の棚", false)
	shelf.pressed.connect(_ask_shell.bind(&"request_shelf"))
	worlds.add_child(shelf)
	var new_world := WorldShelf.make_button("新しい世界を興す", false)
	new_world.pressed.connect(_ask_shell.bind(&"request_new_world"))
	worlds.add_child(new_world)
	rows.add_child(worlds)
	return card


func _rule() -> Control:
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.07)
	rule.custom_minimum_size = Vector2(0, 1)
	return rule


## A margin the reader can widen by hand, for a phone whose bars or corners
## reach further in than it admits.
func _nudge_row(title: String, key: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", Palette.TEXT)
	row.add_child(label)
	var value := Label.new()
	value.custom_minimum_size = Vector2(56, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 17)
	value.add_theme_color_override("font_color", Palette.ACCENT)
	var refresh_value := func(): value.text = "+%d" % SafeArea.nudge(key)
	refresh_value.call()
	var less := _step_button("－")
	less.pressed.connect(func():
		SafeArea.set_nudge(key, SafeArea.nudge(key) - SafeArea.NUDGE_STEP)
		refresh_value.call()
		_display_changed())
	var more := _step_button("＋")
	more.pressed.connect(func():
		SafeArea.set_nudge(key, SafeArea.nudge(key) + SafeArea.NUDGE_STEP)
		refresh_value.call()
		_display_changed())
	row.add_child(less)
	row.add_child(value)
	row.add_child(more)
	return row


func _step_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(56, 44)
	button.add_theme_font_size_override("font_size", 20)
	return button


## The arrangement of the screen belongs to main; the panel only says it changed.
func _display_changed() -> void:
	var shell := get_parent()
	while shell != null and not shell.has_method("notify_display_changed"):
		shell = shell.get_parent()
	if shell != null:
		shell.notify_display_changed()


## Asks for a world, or for the shelf, rather than reaching for either: they
## belong to main, not to a screen.
func _ask_shell(what: StringName) -> void:
	var shell := get_parent()
	while shell != null and not shell.has_method(what):
		shell = shell.get_parent()
	if shell != null:
		shell.call(what)

class_name DialCard
extends PanelContainer

## One of the four 理: what it is set to in words and in number, what the world
## holds of it now, and who grows strong when it is turned — read off the same
## profiles the simulation scores power with. A god who can only change the
## weather should at least be able to see whose harvest it is.

signal turned(value: float)
signal follow_requested(id: StringName)

const DIALS: Array[Dictionary] = [
	{"id": &"ore", "colour": Color("8c95a6"), "get": "ore_supply_rate", "set": "set_ore_supply_rate",
		"max": 3.0, "world": &"global_ore",
		"words": ["枯渇", "乏しい", "平年", "豊か", "溢れる"], "bands": [0.05, 0.6, 1.4, 2.2]},
	{"id": &"wood", "colour": Color("4f8a52"), "get": "wood_supply_rate", "set": "set_wood_supply_rate",
		"max": 3.0, "world": &"global_wood",
		"words": ["禿山", "乏しい", "平年", "豊か", "溢れる"], "bands": [0.05, 0.6, 1.4, 2.2]},
	{"id": &"harvest", "colour": Color("c8a64a"), "get": "harvest_rate_modifier", "set": "set_harvest_modifier",
		"max": 2.0, "world": &"global_harvest_modifier",
		"words": ["大飢饉", "凶作", "平年", "豊作", "大豊作"], "bands": [0.05, 0.6, 1.3, 1.7]},
	{"id": &"monster", "colour": Color("b8503f"), "get": "monster_spawn_rate", "set": "set_monster_spawn_rate",
		"max": 3.0, "world": &"global_monster_threat_level",
		"words": ["静穏", "まばら", "並", "多い", "跋扈"], "bands": [0.05, 0.6, 1.4, 2.2]},
]
## A press of － or ＋.
const STEP := 0.1
const NAMES_SHOWN := 3

var dial: Dictionary
var slider: HSlider
var value_label: Label
var _tags: HFlowContainer
var _now: Label
var _back: Chip
var _gains: VBoxContainer


static func make(index: int) -> DialCard:
	var card := DialCard.new()
	card.dial = DIALS[index]
	card._build()
	return card


## A picture of one, turned to a value the world is not at: for telling what a dial
## is, not for turning it.
static func picture(index: int, value: float) -> DialCard:
	var card := make(index)
	card.slider.set_value_no_signal(value)
	card._show_value(value)
	card._now.text = card._world_now()
	return card


func _build() -> void:
	var colour: Color = dial["colour"]
	add_theme_stylebox_override("panel", ProphecyCard.frame(colour, 0.0, 0.45))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	add_child(rows)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	rows.add_child(head)
	head.add_child(GlyphIcon.make(ProphecyCard.DIAL_GLYPHS[dial["id"]], colour.lightened(0.1), 38))
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(names)
	names.add_child(Palette.label(Levers.DIAL_NAMES[dial["id"]], Palette.FONT_TITLE, Palette.TEXT))
	_now = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	names.add_child(_now)
	_back = Chip.make("平年に戻す", Palette.TEXT_MUTED)
	_back.pressed.connect(func(): slider.value = DialGrip.ORDINARY)
	head.add_child(_back)
	value_label = Palette.label("", Palette.FONT_TITLE - 2, colour.lightened(0.35))
	head.add_child(value_label)

	_tags = HFlowContainer.new()
	_tags.add_theme_constant_override("h_separation", 8)
	_tags.add_theme_constant_override("v_separation", 4)
	rows.add_child(_tags)

	var track := HBoxContainer.new()
	track.add_theme_constant_override("separation", 10)
	rows.add_child(track)
	track.add_child(_step("－", -STEP))
	slider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = dial["max"]
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(colour)
	slider.value_changed.connect(func(value: float):
		_show_value(value)
		turned.emit(value))
	DialGrip.attach(slider)
	track.add_child(slider)
	track.add_child(_step("＋", STEP))

	_gains = VBoxContainer.new()
	_gains.add_theme_constant_override("separation", -8)
	rows.add_child(_gains)


func _step(text: String, by: float) -> Button:
	var button := Button.new()
	button.text = text
	Palette.style_action(button, false)
	button.custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_HEAD)
	# The card is of the raised panel's own colour, on which a plain button vanishes.
	for state: String in ["normal", "hover", "focus"]:
		(button.get_theme_stylebox(state) as StyleBoxFlat).bg_color = Palette.LINE
	button.pressed.connect(func(): slider.value += by)
	return button


## Brings the card up to the world as it is. `foretold` are the prophecies that
## are running: those this dial reaches are named on it, with which way to turn.
func sync(foretold: Array) -> void:
	var value := GodPowerAPI.get_dial(dial["get"])
	slider.set_value_no_signal(value)
	_show_value(value)
	_now.text = _world_now()
	tag(_tags, foretold, Levers.DIAL, dial["id"])
	for child in _gains.get_children():
		_gains.remove_child(child)
		child.queue_free()
	var gains := _who_gains()
	for way: Array in [["上げると力を増す", gains["up"]], ["下げると力を増す", gains["down"]]]:
		if not (way[1] as Array).is_empty():
			_gains.add_child(_names(way[0], way[1]))
	if _gains.get_child_count() == 0:
		_gains.add_child(Palette.label("いまこれに頼る組織はない", Palette.FONT_CAPTION, Palette.TEXT_MUTED))


func _show_value(value: float) -> void:
	value_label.text = "%s　×%.2f" % [word_for(value), value]
	_back.visible = absf(value - DialGrip.ORDINARY) > 0.001


## The dial as a word. Measured against 1.0, which is an ordinary year, not
## against the top of the slider — "half way along" for a dial that runs to three
## is a good year, not a lean one.
func word_for(value: float) -> String:
	var words: Array = dial["words"]
	var bands: Array = dial["bands"]
	for i in bands.size():
		if value < float(bands[i]):
			return words[i]
	return words.back()


## What the world has of it at this moment, which is not what the dial says: a
## store takes years to fill, and a drought eats a good harvest.
func _world_now() -> String:
	var world := GameState.world
	match dial["id"]:
		&"ore", &"wood":
			var store := world.global_ore if dial["id"] == &"ore" else world.global_wood
			return "いまの蓄え　%s" % ("尽きかけ" if store < 300.0 else ("少ない" if store < 1000.0
				else ("ほどほど" if store < 2000.0 else "多い")))
		&"harvest":
			var sent: Array[String] = []
			for inst in world.active_disasters:
				var def := ContentRegistry.get_disaster(inst.definition_id)
				if def != null and inst.target_settlement_id == &"" and def.effects.has("harvest") \
						and not sent.has(def.display_name):
					sent.append(def.display_name)
			return "いまの実り　×%.2f%s" % [world.global_harvest_modifier,
				"（%sのさなか）" % "・".join(sent) if not sent.is_empty() else ""]
	# The same gauge as the status bar and a town's sheet: what is sent, as well as
	# what the hunters have not yet held down.
	return "いまの脅威　%d%%" % int(Wilds.of_the_world(SimClock.current_tick) * 100.0)


## Whoever is fed by this dial right now: those whose power rises with it and
## those whose power rises when it falls, the ones it moves most first.
func _who_gains() -> Dictionary:
	var up: Array[Array] = []
	var down: Array[Array] = []
	for org in GameState.active_organizations():
		var profile := ContentRegistry.get_power_profile(org.archetype_id)
		if profile == null:
			continue
		for driver in profile.drivers:
			if driver.world_var_path == dial["world"] and driver.weight > 0.0:
				(down if driver.invert else up).append([driver.weight * maxf(1.0, org.power_score), org])
				break
	var out := {"up": [], "down": []}
	for way: Array in [["up", up], ["down", down]]:
		var list: Array[Array] = way[1]
		list.sort_custom(func(a: Array, b: Array) -> bool:
			return a[0] > b[0] if not is_equal_approx(a[0], b[0]) else String(a[1].org_id) < String(b[1].org_id))
		out[way[0]] = list.map(func(entry: Array) -> Organization: return entry[1])
	return out


func _names(title: String, orgs: Array) -> Control:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", -14)
	var label := Palette.label(title, Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	label.custom_minimum_size.y = Palette.TOUCH_MIN
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	for org: Organization in orgs.slice(0, NAMES_SHOWN):
		var chip := Chip.make(org.display_name, Palette.for_kind(org.kind))
		chip.pressed.connect(func(): follow_requested.emit(org.org_id))
		row.add_child(chip)
	if orgs.size() > NAMES_SHOWN:
		var more := Palette.label("ほか%d" % (orgs.size() - NAMES_SHOWN), Palette.FONT_CAPTION, Palette.TEXT_MUTED)
		more.custom_minimum_size.y = Palette.TOUCH_MIN
		more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(more)
	return row


## Marks a tool with the prophecies it would serve.
static func tag(into: Container, foretold: Array, kind: String, id: StringName) -> void:
	for child in into.get_children():
		into.remove_child(child)
		child.queue_free()
	for p: Dictionary in foretold:
		var lever := Levers.find(ProphecyBook.levers(p), kind, id)
		if lever.is_empty():
			continue
		var kind_look := ProphecyCard.look(p)
		into.add_child(Chip.make("神託・%s%s" % [kind_look[0],
			(" ▲" if int(lever["dir"]) > 0 else " ▼") if kind == Levers.DIAL else ""],
			kind_look[2], kind_look[1], false))
	into.visible = into.get_child_count() > 0


func _style_slider(colour: Color) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Palette.BG
	track.set_corner_radius_all(5)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill: StyleBoxFlat = track.duplicate()
	fill.bg_color = colour
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := _knob(colour.lightened(0.35))
	slider.add_theme_icon_override("grabber", knob)
	slider.add_theme_icon_override("grabber_highlight", knob)


## A round grabber, drawn into a texture once rather than shipped as an image.
static func _knob(colour: Color) -> Texture2D:
	var side := DialGrip.KNOB
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	var centre := Vector2(side, side) * 0.5
	for y in side:
		for x in side:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(centre)
			var a := clampf(side * 0.5 - d, 0.0, 1.0)
			var ring := clampf(side * 0.5 - 4.0 - d, 0.0, 1.0)
			image.set_pixel(x, y, Color(Palette.INK.lerp(colour, ring), a))
	return ImageTexture.create_from_image(image)

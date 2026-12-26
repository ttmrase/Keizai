class_name SagaSheet
extends RefCounted

## 因縁の一枚: everything that has passed between two houses, down one line from
## the first wrong to the last word, with the faces of whoever it was each time.
##
## `host` is the screen it rises over. If that screen can follow a name
## (`reveal_requested`), the houses and the people here can be tapped to.

const FACE := 52.0
const RAIL := 44.0


static func open(host: Control, house_a: StringName, house_b: StringName) -> Sheet:
	var saga := Sagas.between(house_a, house_b)
	var beats: Array[Dictionary] = saga["beats"]
	var sheet := Sheet.open(host, saga["title"] if saga["title"] != "" else "因縁",
		"丸の色は、その時に上手を取った家。人や家に触れると系譜へ、出来事に触れると年代記へ。" if not beats.is_empty() else "")
	sheet.body.add_theme_constant_override("separation", 0)
	var follow := func(id: Variant) -> void:
		if host.has_signal(&"reveal_requested"):
			host.emit_signal(&"reveal_requested", id)
			sheet.close()

	var houses := HBoxContainer.new()
	houses.add_theme_constant_override("separation", 10)
	for id: StringName in [saga["a"], saga["b"]]:
		if GameState.get_organization(id) != null:
			houses.add_child(_house_card(id, follow))
	sheet.body.add_child(houses)
	if beats.is_empty():
		sheet.body.add_child(_gap(16))
		sheet.body.add_child(_words("この二つの家のあいだに、記されるほどのことはまだ起きていない。",
			Palette.FONT_BODY, Palette.TEXT_MUTED))
		return sheet

	sheet.body.add_child(_gap(12))
	if saga["summary"] != "":
		sheet.body.add_child(_words(saga["summary"], Palette.FONT_BODY, Palette.TEXT))
	if saga["state"] != "" and saga["ending"] == "":
		sheet.body.add_child(_gap(6))
		sheet.body.add_child(_words(saga["state"], Palette.FONT_BODY, Palette.DANGER.lightened(0.25)))
	sheet.body.add_child(_gap(18))
	for i in beats.size():
		sheet.body.add_child(_beat_row(beats[i], i == 0, i == beats.size() - 1 and saga["ending"] == "",
			follow))
	if saga["ending"] != "":
		sheet.body.add_child(_ending_row(saga["ending"]))
	sheet.body.add_child(_gap(20))
	return sheet


## One of the two: its arms, what it is now, and who heads it.
static func _house_card(id: StringName, follow: Callable) -> Control:
	var house := GameState.get_organization(id)
	var head := GameState.get_current_leader(id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var crest := CrestIcon.make(id, FACE)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crest)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	words.add_child(_words(house.formal_name(), Palette.FONT_BODY, Heraldry.of_org(house).lightened(0.25)))
	words.add_child(_words("%sに断絶" % ChronicleText.year(house.dissolved_tick) if not house.is_active()
		else "%s　%s" % [HouseRank.title_of_house(house), head.given_name if head != null else "当主不在"],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	row.add_child(words)
	var card := _card(row, Heraldry.of_org(house), follow.bind(id))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


static func _beat_row(beat: Dictionary, first: bool, last: bool, follow: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var ahead := GameState.get_organization(beat["side"])
	row.add_child(Rail.make(beat["glyph"], Heraldry.of_org(ahead) if ahead != null
		else Palette.TEXT_MUTED, first, last))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	words.add_child(_entry(beat, follow))
	var people: Array[Dictionary] = beat["people"]
	if not people.is_empty():
		words.add_child(_gap(6))
		var faces := HBoxContainer.new()
		faces.add_theme_constant_override("separation", 8)
		for one in people:
			faces.add_child(_person_chip(one, beat["tick"], follow))
		words.add_child(faces)
	words.add_child(_gap(24))
	row.add_child(words)
	return row


## What happened, in words, which open the entry in the chronicle. It is kept apart
## from the faces under it: those lead to the people.
static func _entry(beat: Dictionary, follow: Callable) -> Control:
	var e: HistoryEvent = beat["event"]
	var entry := HBoxContainer.new()
	entry.add_theme_constant_override("separation", 6)
	entry.custom_minimum_size.y = Palette.TOUCH_MIN
	entry.mouse_filter = Control.MOUSE_FILTER_PASS
	entry.set_meta(&"leads_to", {"event": e.event_id})
	entry.gui_input.connect(func(event: InputEvent) -> void:
		if Touch.tapped(entry, event):
			follow.call({"tab": "chronicle", "event": e.event_id}))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_words("%s　%s" % [ChronicleText.year(beat["tick"]), beat["label"]],
		Palette.FONT_CAPTION if beat["name"] != "" else Palette.FONT_BODY,
		Palette.TEXT_MUTED if beat["name"] != "" else Palette.ACCENT))
	if beat["name"] != "":
		words.add_child(_words(beat["name"], Palette.FONT_TITLE, Palette.ACCENT))
	words.add_child(_words(beat["text"], Palette.FONT_BODY, Palette.TEXT))
	for child in words.get_children():
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.add_child(words)
	# Clear of the bar the sheet scrolls by, and in the colour of what can be followed.
	var arrow := MarginContainer.new()
	arrow.add_theme_constant_override("margin_right", 12)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := Palette.label("›", Palette.FONT_HEAD, Palette.ACCENT)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.add_child(mark)
	entry.add_child(arrow)
	return entry


## Somebody as they were then, and whose side they were on.
static func _person_chip(one: Dictionary, tick: int, follow: Callable) -> Control:
	var id: StringName = one["person"]
	var person := GameState.get_person(id)
	var house := GameState.get_organization(one["house"])
	var then := GameState.get_organization(one.get("of", one["house"]))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var face := PortraitIcon.make(id, FACE)
	var age := age_at(person, tick)
	face.at_age = age
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(face)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	words.add_child(_words(person.given_name, Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_words("%s　%d歳" % [then.short_name() if then != null else "", age],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	row.add_child(words)
	var card := _card(row, Heraldry.of_org(house) if house != null else Palette.LINE, follow.bind(id))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


## How old somebody was in a given season. NotableIndividual.age_years answers for
## the dead with the age they reached.
static func age_at(person: NotableIndividual, tick: int) -> int:
	return maxi(0, int((tick - person.birth_tick) / SimConfig.TICKS_PER_YEAR))


static func _ending_row(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(Rail.make(&"candle", Palette.TEXT_DIM, false, true))
	var words := _words(text, Palette.FONT_BODY, Palette.TEXT_MUTED)
	words.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	words.custom_minimum_size.y = RAIL
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(words)
	return row


## A raised panel with a coloured edge, tall enough for a finger.
static func _card(inside: Control, colour: Color, tapped: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = Palette.TOUCH_MIN
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED
	box.border_color = Color(colour, 0.8)
	box.border_width_left = 4
	box.set_corner_radius_all(10)
	box.content_margin_left = 10
	box.content_margin_right = 8
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", box)
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in inside.get_children():
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inside)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.gui_input.connect(func(event: InputEvent) -> void:
		if Touch.tapped(card, event):
			tapped.call())
	return card


static func _words(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	return gap


## The line down the side, and the mark on it for one thing that happened.
class Rail extends Control:
	var glyph: StringName
	var colour: Color
	var first := false
	var last := false

	static func make(what: StringName, tint: Color, is_first: bool, is_last: bool) -> Rail:
		var rail := Rail.new()
		rail.glyph = what
		rail.colour = tint
		rail.first = is_first
		rail.last = is_last
		rail.custom_minimum_size = Vector2(RAIL, RAIL)
		rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return rail

	func _draw() -> void:
		var centre := Vector2(size.x * 0.5, RAIL * 0.5)
		var top := centre.y if first else 0.0
		var bottom := centre.y if last else size.y
		draw_line(Vector2(centre.x, top), Vector2(centre.x, bottom), Palette.LINE.lightened(0.15), 3.0)
		draw_circle(centre, 19.0, colour.darkened(0.35))
		draw_arc(centre, 19.0, 0.0, TAU, 40, colour.lightened(0.15), 2.0, true)
		Glyph.draw(self, glyph, centre, 24.0, Palette.TEXT)

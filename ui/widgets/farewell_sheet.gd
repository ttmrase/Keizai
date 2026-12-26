class_name FarewellSheet
extends RefCounted

## A farewell on a card: the likeness of whoever is gone at the age they went (or
## the arms of a house), what they were called, their life, what the world was
## under them, and who came after. The news puts the same card on its banner that
## 追憶 opens as a sheet, so what was read once is found again as it was.

const LIKENESS := 108.0
const ROW := 68.0


## The whole card. `on_followed` is called with where whatever is tapped in it
## leads, as a focus: to somebody, or to the land a house left.
static func card(said: Dictionary, on_followed: Callable) -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	rows.add_child(_head(said))
	rows.add_child(rule(said["colour"]))
	if said["prose"] != "":
		var prose := _wrapped(said["prose"], Palette.FONT_BODY + 1, Palette.TEXT)
		prose.add_theme_constant_override("line_spacing", 7)
		rows.add_child(prose)
	if not (said["facts"] as Array).is_empty():
		var table := VBoxContainer.new()
		table.add_theme_constant_override("separation", 5)
		for fact: Array in said["facts"]:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 14)
			var label := Palette.label(fact[0], Palette.FONT_CAPTION + 1, Palette.TEXT_MUTED)
			label.custom_minimum_size.x = 76
			label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			line.add_child(label)
			line.add_child(_wrapped(fact[1], Palette.FONT_CAPTION + 1, Palette.TEXT))
			table.add_child(line)
		rows.add_child(table)
	if said["watched"] != "":
		rows.add_child(_said_aloud(said["watched"], &"eye", Watching.COLOUR))
	for one: Dictionary in said["after"]:
		var focus: Dictionary = one.get("focus", focus_of(one["id"]))
		var row := link(one["id"], one["caption"], one["text"], func(): on_followed.call(focus))
		row.set_meta(&"leads_to", focus)
		rows.add_child(row)
	# About whoever came next, so it stands with them.
	if said["note"] != "":
		rows.add_child(_said_aloud(said["note"], &"crown", Palette.ACCENT))
	return rows


static func _head(said: Dictionary) -> Control:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	if said["arms"] != &"":
		# A house's arms, and beside them whoever was the last to bear them.
		var arms := CrestIcon.make(said["arms"], 84)
		arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(arms)
	elif said["face"] != &"":
		head.add_child(Likeness.make(said["face"], LIKENESS, said["age"]))
	else:
		head.add_child(GlyphIcon.make(said["glyph"], said["colour"], 58))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	head.add_child(words)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	words.add_child(top)
	var colour: Color = said["colour"]
	var label := Palette.label(said["label"], Palette.FONT_CAPTION + 1, colour.lightened(0.2))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(label)
	if said["word"] != "":
		top.add_child(Chip.make(said["word"], colour.lightened(0.15), &"", false))
	if said["epithet"] != "":
		words.add_child(_wrapped("「%s」" % said["epithet"], Palette.FONT_TITLE, Palette.ACCENT))
	var name: String = said["title"]
	var note := ""
	# Where they came from is said after the name, not in letters as large.
	if name.contains("（"):
		note = name.substr(name.find("（"))
		name = name.left(name.find("（"))
	words.add_child(_wrapped(name, 30 if name.length() <= 13 else Palette.FONT_HEAD, Palette.TEXT))
	if note != "":
		words.add_child(_wrapped(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	words.add_child(_wrapped(said["span"], Palette.FONT_CAPTION, Palette.TEXT_MUTED.lightened(0.15)))
	return head


## Somebody or something that can be gone to: a face or arms, what they are here,
## and the name.
static func link(id: StringName, caption: String, text: String, tapped: Callable) -> Control:
	var row := panel_row(tapped)
	var line: HBoxContainer = row.get_child(0)
	line.add_child(picture_of(id, 52))
	line.add_child(two_lines(caption, text, Palette.TEXT))
	line.add_child(_arrow())
	return row


## A farewell in one line, under a larger one or in the list of them all.
static func line(farewell: Dictionary, tapped: Callable, with_year := false) -> Control:
	var short := Farewells.line_of(farewell)
	var row := panel_row(tapped)
	var parts: HBoxContainer = row.get_child(0)
	var subject: StringName = farewell["subject"]
	var p := GameState.get_person(subject)
	parts.add_child(Likeness.make(subject, 56, SagaSheet.age_at(p, farewell["tick"])) if p != null
		else picture_of(subject, 52))
	var words := "%s　%s" % [Farewells.LABELS[farewell["kind"]], short["text"]]
	if with_year:
		words = "%s　%s" % [ChronicleText.year(farewell["tick"]), short["text"]]
	parts.add_child(two_lines(words, short["title"], Palette.TEXT, (short["colour"] as Color).lightened(0.2)))
	if with_year and not Watchlist.kept_for(farewell["event"]).is_empty():
		parts.add_child(_small(&"eye", Watching.COLOUR))
	if Watchlist.unread.has(farewell["event"]):
		parts.add_child(Palette.label("未読", Palette.FONT_CAPTION, Palette.ACCENT))
	parts.add_child(_arrow())
	return row


static func picture_of(id: StringName, side: float) -> Control:
	var org := GameState.get_organization(id)
	var picture: Control
	if GameState.get_person(id) != null:
		picture = PortraitIcon.make(id, side)
	elif org != null and org.kind == Organization.OrgKind.HOUSE:
		picture = CrestIcon.make(id, side * 0.86)
	else:
		picture = GlyphIcon.make(DetailSheet.KIND_GLYPHS.get(org.kind if org != null else -1, &"people"),
			Heraldry.of_org(org) if org != null else Palette.TEXT_MUTED, side * 0.7)
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return picture


## A raised strip that answers a tap: its one child is the line to fill.
static func panel_row(tapped: Callable) -> PanelContainer:
	var row := PanelContainer.new()
	row.custom_minimum_size.y = ROW
	var box := StyleBoxFlat.new()
	box.bg_color = Color(Palette.PANEL_RAISED, 0.85)
	box.set_corner_radius_all(10)
	box.content_margin_left = 10
	box.content_margin_right = 12
	box.content_margin_top = 5
	box.content_margin_bottom = 5
	row.add_theme_stylebox_override("panel", box)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(row, event):
			row.accept_event()
			tapped.call())
	var parts := HBoxContainer.new()
	parts.add_theme_constant_override("separation", 12)
	parts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(parts)
	return row


static func two_lines(above: String, below: String, colour: Color,
		above_colour := Palette.TEXT_MUTED) -> Control:
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", -2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for entry: Array in [[above, Palette.FONT_CAPTION, above_colour], [below, Palette.FONT_BODY, colour]]:
		if entry[0] == "":
			continue
		var label := Palette.label(entry[0], entry[1], entry[2])
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(label)
	return words


static func _arrow() -> Control:
	var arrow := Palette.label("›", Palette.FONT_HEAD, Palette.TEXT_DIM.lightened(0.2))
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return arrow


static func _small(glyph: StringName, colour: Color) -> Control:
	var icon := GlyphIcon.make(glyph, colour, 22)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return icon


static func _said_aloud(text: String, glyph: StringName, colour: Color) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.add_child(_small(glyph, colour))
	line.add_child(_wrapped(text, Palette.FONT_BODY + 1, colour))
	return line


static func rule(colour: Color, strength := 0.4) -> Control:
	var out := ColorRect.new()
	out.color = Color(colour, strength)
	out.custom_minimum_size = Vector2(0, 1)
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return out


static func _wrapped(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


# ------------------------------------------------------------------- as a sheet

## Whatever a sheet opened from `from` should lie over: the shell, if it is in
## one, or else everything there is.
static func host_of(from: Control) -> Control:
	var host := from
	var walk: Node = from
	while walk != null:
		if walk is Control:
			host = walk
			if walk.has_method("reveal") and walk.has_method("show_tab"):
				break
		walk = walk.get_parent()
	return host


## Goes somewhere from a sheet, if whoever holds it can.
static func go(host: Control, focus: Dictionary) -> void:
	if is_instance_valid(host) and host.has_method("reveal"):
		host.call("reveal", focus)


static func focus_of(id: StringName) -> Dictionary:
	return {"tab": "lineage", "person" if GameState.get_person(id) != null else "org": id}


## `on_left` is called when the reader goes somewhere from it, for whoever has
## something under it to put away.
static func open(host: Control, farewell: Dictionary, on_left := Callable()) -> Sheet:
	var said := Farewells.read(farewell)
	if said.is_empty():
		return null
	Watchlist.mark_read(farewell["event"])
	var sheet := Sheet.open(host, "追憶")
	sheet.keep_low(0.26)
	var leave := func(focus: Dictionary):
		sheet.close()
		if on_left.is_valid():
			on_left.call()
		go(host, focus)
	sheet.body.add_child(card(said, leave))
	var answers := VBoxContainer.new()
	answers.add_theme_constant_override("separation", 10)
	sheet.body.add_child(answers)
	var see := Button.new()
	see.text = "系譜で見る"
	Palette.style_action(see, true)
	see.set_meta(&"leads_to", said["focus"])
	see.pressed.connect(func(): leave.call(said["focus"]))
	answers.add_child(see)
	var subject: StringName = farewell["subject"]
	var pass_on := pass_on_button(subject, said["heir"])
	if pass_on != null:
		pass_on.pressed.connect(sheet.close)
		answers.add_child(pass_on)
	if Watchlist.is_watched(subject) and Watchlist.has_ended(subject):
		var part := Button.new()
		part.text = "見送る（印を外す）"
		Palette.style_action(part, false)
		part.pressed.connect(func():
			Watchlist.unwatch(subject)
			sheet.close())
		answers.add_child(part)
	return sheet


## 「跡の〇〇を見守る」, for somebody who was being watched and is gone. Null where
## there is nobody, or nothing to pass on.
static func pass_on_button(subject: StringName, heir: StringName) -> Button:
	if heir == &"" or not Watchlist.is_watched(subject) or not Watchlist.has_ended(subject) \
			or not Watchlist.can_watch(heir) or Watchlist.is_watched(heir):
		return null
	var button := Button.new()
	button.text = "跡の%sを見守る" % Watching.short_name_of(heir)
	Palette.style_action(button, false)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, Watching.COLOUR)
	button.pressed.connect(func(): Watchlist.pass_on(subject, heir))
	return button


## Somebody as they were at the end: at the age they went, in full colour.
class Likeness extends Control:
	var person_id: StringName
	var age := -1

	static func make(id: StringName, side: float, at_age: int) -> Likeness:
		var out := Likeness.new()
		out.person_id = id
		out.age = at_age
		out.custom_minimum_size = Vector2(side, side)
		out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		out.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return out

	func _draw() -> void:
		var person := GameState.get_person(person_id)
		if person != null:
			Portrait.draw(self, person, size * 0.5, minf(size.x, size.y), false, age)

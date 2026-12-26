class_name ProphecyCard
extends RefCounted

## How a prophecy looks, wherever it is shown: offered, spoken, or settled.

const LOOKS := {
	ProphecyBook.HEGEMONY: ["覇権", &"bars", Color("d4a748")],
	ProphecyBook.THRONE: ["王座", &"crown", Color("b48fd0")],
	ProphecyBook.EXTINCTION: ["断絶", &"candle", Color("c85a4a")],
	ProphecyBook.NEW_FAITH: ["啓示", &"altar", Color("d0b48f")],
	ProphecyBook.BRANCH: ["分裂", &"split", Color("c8926f")],
	ProphecyBook.INCIDENT: ["破局", &"flame", Color("e0704a")],
	ProphecyBook.REGIME: ["政変", &"banner", Color("a78fd8")],
	ProphecyBook.FALL: ["興亡", &"keep", Color("9a86c8")],
	ProphecyBook.GROWTH: ["繁栄", &"people", Color("7ab87a")],
	ProphecyBook.DECLINE: ["衰亡", &"plague", Color("c85a6a")],
	ProphecyBook.LONGEVITY: ["長寿", &"sparkle", Color("8fc88a")],
	ProphecyBook.ASCENT: ["叙爵", &"seal", Color("d4a748")],
	ProphecyBook.REGENT: ["摂政", &"tower", Color("c08fc0")],
	ProphecyBook.HEIR: ["跡目", &"rings", Color("d0a07a")],
	ProphecyBook.QUARREL: ["政争", &"dagger", Color("d08078")],
	ProphecyBook.CREED: ["国是", &"scroll", Color("8fb0d8")],
	ProphecyBook.DOCTRINE_FADE: ["廃絶", &"drought", Color("a89a86")],
	ProphecyBook.HUNT: ["討伐", &"beast", Color("d8785a")],
	ProphecyBook.BUILD: ["普請", &"bridge", Color("9ab0c0")],
	ProphecyBook.HUNGER: ["飢饉", &"granary", Color("d0b060")],
}
const OATH := Color("e8905a")
const NO_NUMBER := "近さは測れない——起きるか、起きないか"


static func look(p: Dictionary) -> Array:
	return LOOKS.get(String(p["kind"]), ["神託", &"sun", Palette.ACCENT])


static func frame(colour: Color, warmth: float, edge: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED.lerp(colour, warmth)
	box.border_color = Color(colour, edge)
	box.set_border_width_all(1)
	box.border_width_left = 5
	box.set_corner_radius_all(12)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


# ------------------------------------------------------------------- spoken

## A prophecy that is running. A lever answers through `on_lever`, whoever it
## names through `on_follow`; without them those are only shown.
static func active(p: Dictionary, tick: int, on_lever: Callable = Callable(),
		on_follow: Callable = Callable()) -> PanelContainer:
	var colour: Color = look(p)[2]
	var sworn := bool(p.get("sworn", false))
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", frame(colour, 0.08, 0.8))
	var rows := _rows(card)
	var head := _head(p, colour)
	if sworn:
		head.add_child(seal(30))
	head.add_child(_right("神威 +%d" % Oracle.promised(p), Palette.ACCENT))
	rows.add_child(head)
	rows.add_child(_wrapped(p["text"], Palette.FONT_TITLE - 2, Palette.TEXT))
	if sworn:
		rows.add_child(_wrapped("誓い　神威 %d を賭けた　成就で +%d" % [int(p["stake"]), Oracle.promised(p)],
			Palette.FONT_CAPTION, OATH.lightened(0.15)))
	elif ProphecyBook.risks_the_run(p) and Oracle.chain > 0:
		rows.add_child(_wrapped("急ぎの神託　外れれば、連なり%dが途切れる" % Oracle.chain,
			Palette.FONT_CAPTION, OATH.lightened(0.15)))
	if Oracle.promised(p) > Oracle.room():
		rows.add_child(_wrapped("いま成就すれば、%dは器から溢れる" % (Oracle.promised(p) - Oracle.room()),
			Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	_where_it_stands(rows, p, tick, colour)
	# The race: how near the world stands, against the time that is left.
	var near := ProphecyBook.closeness(p, tick)
	if near >= 0.0:
		rows.add_child(_meter("近さ", near, colour, "%d%%%s" % [int(near * 100.0), trend(p, near)]))
	elif ProphecyBook.place_of(p) == null:
		rows.add_child(_wrapped(NO_NUMBER, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var left := ProphecyBook.years_left(p, tick)
	var span := maxf(1.0, float(int(p["deadline"]) - int(p["declared"])))
	var remains := clampf(float(int(p["deadline"]) - tick) / span, 0.0, 1.0)
	rows.add_child(_meter("時", remains, Palette.DANGER if remains < 0.2 else Palette.TEXT_MUTED,
		"あと%d年" % left))
	var levers := ProphecyBook.levers(p)
	if not levers.is_empty():
		rows.add_child(lever_row(levers, colour, on_lever))
	rows.add_child(_wrapped("手がかり　%s" % ProphecyBook.clue(p), Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var follow := _follow_button(p, on_follow)
	if follow != null:
		var foot := HBoxContainer.new()
		foot.alignment = BoxContainer.ALIGNMENT_END
		foot.add_child(follow)
		rows.add_child(foot)
	return card


## Which way the nearness has been going since about five years ago.
static func trend(p: Dictionary, near: float) -> String:
	var trail: Array = p.get("trail", [])
	if trail.size() < 3 or int(trail[-3]) < 0:
		return ""
	var moved := near * 100.0 - float(trail[-3])
	return " ▲" if moved >= 2.0 else (" ▼" if moved <= -2.0 else "")


# ------------------------------------------------------------------ offered

## A future on offer. Closed, it is what is needed to compare it with the others;
## `open`, it asks for how long and at what stake. `on_open` is the tap that opens
## it, `on_term` is given the term chosen, `on_speak` whether it is sworn.
static func offer(p: Dictionary, tick: int, open: bool, term: int, on_open: Callable,
		on_term: Callable, on_speak: Callable, on_follow: Callable = Callable()) -> PanelContainer:
	var colour: Color = look(p)[2]
	var said := ProphecyBook.with_term(p, term, tick)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", frame(colour, 0.1 if open else 0.03, 0.9 if open else 0.45))
	var rows := _rows(card)
	var head := _head(p, colour, "難しさ ")
	head.add_child(_right("%d年以内　神威 +%d" % [int(said["years"]), Oracle.promised(said)], Palette.ACCENT))
	rows.add_child(head)
	rows.add_child(_wrapped(said["text"], Palette.FONT_TITLE - 2, Palette.TEXT))
	_where_it_stands(rows, p, tick, colour)
	rows.add_child(lever_row(ProphecyBook.levers(p), colour, Callable(), Levers.reach(p)))
	if not open:
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.gui_input.connect(func(event: InputEvent):
			if Touch.tapped(card, event):
				on_open.call())
		return card

	rows.add_child(_wrapped("手がかり　%s" % ProphecyBook.clue(p), Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var follow := _follow_button(p, on_follow)
	if follow != null:
		var foot := HBoxContainer.new()
		foot.alignment = BoxContainer.ALIGNMENT_END
		foot.add_child(follow)
		rows.add_child(foot)
	rows.add_child(_rule(colour))
	var terms := ProphecyBook.terms(p, tick)
	if terms.size() > 1:
		var picks := HBoxContainer.new()
		picks.add_theme_constant_override("separation", 8)
		for id: int in [ProphecyBook.Term.QUICK, ProphecyBook.Term.PLAIN, ProphecyBook.Term.SLOW]:
			var there := terms.has(id)
			var kind: Dictionary = ProphecyBook.TERMS[id]
			var as_said := ProphecyBook.with_term(p, id, tick)
			var pill := Button.new()
			pill.toggle_mode = true
			pill.focus_mode = Control.FOCUS_NONE
			pill.disabled = not there
			pill.text = "%s　%d年\n+%d" % [kind["label"], int(as_said["years"]), Oracle.promised(as_said)] \
				if there else "%s\nまだ起きえない" % kind["label"]
			pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pill.custom_minimum_size = Vector2(0, 72)
			pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
			Palette.style_pill(pill, id == term)
			pill.pressed.connect(on_term.bind(id))
			picks.add_child(pill)
		rows.add_child(picks)
	else:
		rows.add_child(_wrapped("この未来の期限は、一つに決まっている。", Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var refused := Oracle.oath_refused(p, term)
	var stake := ProphecyBook.stake_of(said)
	var oath := said.duplicate()
	oath["sworn"] = true
	var answers := HBoxContainer.new()
	answers.add_theme_constant_override("separation", 10)
	var speak := Button.new()
	speak.text = "告げる"
	Palette.style_action(speak, true)
	speak.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speak.pressed.connect(on_speak.bind(false))
	answers.add_child(speak)
	if refused.is_empty():
		var swear := Button.new()
		swear.text = "誓う　神威%dを賭ける" % stake
		_style_oath(swear)
		swear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swear.size_flags_stretch_ratio = 1.7
		swear.pressed.connect(on_speak.bind(true))
		answers.add_child(swear)
	rows.add_child(answers)
	# What failing would cost: nothing for a plain word given time, the run for one
	# in a hurry, the stake as well under oath.
	var hurried := term == ProphecyBook.Term.QUICK
	var words := "急は賭けである。成る見込みは常の半ばか、それ以下%s。" % (
		"で、外れれば連なり%dが途切れる" % Oracle.chain if Oracle.chain > 0 else "である") if hurried \
		else "告げるだけなら、外れても失うものはない。"
	if refused.is_empty():
		var fits := Oracle.room() + stake
		words += "誓えば成就で +%d%s。賭けた%dは、成っても外れても戻らない。%s" % [Oracle.promised(oath),
			"（いま器に入るのは%dまで）" % fits if Oracle.promised(oath) > fits else "", stake,
			"外れれば連なりも途切れる。" if Oracle.chain > 0 and not hurried else ""]
	else:
		words += "%s。" % refused
	rows.add_child(_wrapped(words, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return card


# ------------------------------------------------------------------ settled

## A prophecy that is over, in as few lines as will do; a tap opens its story.
static func past(p: Dictionary, on_open: Callable = Callable()) -> PanelContainer:
	var fulfilled: bool = p["state"] == "fulfilled"
	var colour: Color = look(p)[2] if fulfilled else Palette.TEXT_MUTED
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", frame(colour, 0.05 if fulfilled else 0.0, 0.55))
	var rows := _rows(card)
	var head := _head(p, colour)
	if bool(p.get("sworn", false)):
		head.add_child(seal(26, fulfilled))
	head.add_child(_right("成就　+%d" % ProphecyTale.paid(p) if fulfilled else (
		"誓い破れる　−%d" % int(p["stake"]) if bool(p.get("sworn", false))
		else ("外れ　連なり%dが途切れる" % int(p["chain"]) if ProphecyTale.ended_the_run(p) else "外れ")),
		Palette.ACCENT if fulfilled else (Palette.DANGER.lightened(0.2) if bool(p.get("sworn", false)) or ProphecyTale.ended_the_run(p)
		else Palette.TEXT_MUTED)))
	rows.add_child(head)
	rows.add_child(_wrapped(ProphecyBook.headline(p), Palette.FONT_BODY,
		Palette.TEXT if fulfilled else Palette.TEXT_MUTED))
	var when := HBoxContainer.new()
	var years := _wrapped("%sに告げ、%sに%s" % [ChronicleText.year(int(p["declared"])),
		ChronicleText.year(int(p["resolved"])), "成就" if fulfilled else "潰えた"],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	years.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	when.add_child(years)
	if on_open.is_valid():
		when.add_child(Palette.label("余波を読む ›", Palette.FONT_CAPTION, Palette.ACCENT))
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.gui_input.connect(func(event: InputEvent):
			if Touch.tapped(card, event):
				on_open.call())
	rows.add_child(when)
	return card


# ------------------------------------------------------------------- pieces

static func _rows(card: PanelContainer) -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	card.add_child(rows)
	return rows


static func _head(p: Dictionary, colour: Color, before_stars := "") -> HBoxContainer:
	var kind_look := look(p)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(GlyphIcon.make(kind_look[1], colour, 28))
	head.add_child(Palette.label(kind_look[0], Palette.FONT_BODY, colour.lightened(0.15)))
	# How bold the prophecy is: the bolder, the more it pays.
	var bold := ProphecyBook.stars(p)
	var stars := Palette.label(before_stars + "★".repeat(bold) + "☆".repeat(3 - bold),
		Palette.FONT_CAPTION, colour.lightened(0.1))
	stars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(stars)
	return head


static func _right(text: String, colour: Color) -> Label:
	return Palette.label(text, Palette.FONT_BODY, colour)


static func _wrapped(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


static func _rule(colour: Color) -> Control:
	var rule := ColorRect.new()
	rule.color = Color(colour, 0.35)
	rule.custom_minimum_size = Vector2(0, 1)
	return rule


static func _where_it_stands(rows: VBoxContainer, p: Dictionary, tick: int, colour: Color) -> void:
	var where := ProphecyBook.progress(p, tick)
	if not where.is_empty():
		rows.add_child(_wrapped(where if where.begins_with("いま") else "いま　%s" % where,
			Palette.FONT_BODY - 1, colour.lightened(0.25)))


## The tools that reach a prophecy, or that none does. With `how_far` (a
## Levers.Reach) it is told in words first, for a choice being made.
static func lever_row(levers: Array[Dictionary], colour: Color, on_lever: Callable = Callable(),
		how_far := -1) -> Control:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 0 if on_lever.is_valid() else 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if how_far >= 0:
		var reach := Palette.label(Levers.REACH_WORDS[how_far], Palette.FONT_CAPTION,
			Palette.GOOD.lightened(0.1) if how_far == Levers.Reach.EASY else Palette.TEXT_MUTED)
		reach.custom_minimum_size.y = Chip.DRAWN_HEIGHT
		reach.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(reach)
	for lever in levers:
		var word := Levers.words(lever)
		if lever["kind"] == Levers.CALAMITY and not Oracle.free_mode():
			word += "　%d" % (Oracle.regional_cost_of(lever["id"]) if lever.has("place") else Oracle.cost_of(lever["id"]))
		var chip := Chip.make(word, colour, glyph_of(lever), on_lever.is_valid())
		if on_lever.is_valid():
			chip.pressed.connect(on_lever.bind(lever))
		row.add_child(chip)
	return row


const DIAL_GLYPHS := {&"ore": &"gem", &"wood": &"pine", &"harvest": &"wheat", &"monster": &"claw"}


static func glyph_of(lever: Dictionary) -> StringName:
	var id := StringName(lever["id"])
	return DIAL_GLYPHS.get(id, &"sun") if lever["kind"] == Levers.DIAL \
		else Glyph.DISASTER_GLYPHS.get(id, &"sun")


## The mark of an oath: a red seal with 誓 cut in it, grey once it is broken.
static func seal(side: float, whole := true) -> Control:
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(side, side)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(func():
		var box := StyleBoxFlat.new()
		box.bg_color = Color("a8432f") if whole else Palette.LINE
		box.set_corner_radius_all(5)
		mark.draw_style_box(box, Rect2(Vector2.ZERO, Vector2(side, side)))
		var font := mark.get_theme_default_font()
		var font_size := int(side * 0.66)
		mark.draw_string(font, Vector2(side * 0.17, side * 0.74), "誓", HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, Palette.TEXT if whole else Palette.TEXT_MUTED)
		if not whole:
			mark.draw_line(Vector2(side * 0.1, side * 0.9), Vector2(side * 0.9, side * 0.1), Palette.DANGER, 2.0, true))
	return mark


static func _style_oath(button: Button) -> void:
	Palette.style_action(button, false)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var box: StyleBoxFlat = button.get_theme_stylebox(state).duplicate()
		box.bg_color = Color("7a3222") if state != "pressed" else Color("5c2418")
		box.border_color = OATH
		box.set_border_width_all(1)
		button.add_theme_stylebox_override(state, box)


## Whether there is anything to open for whoever or whatever a prophecy names: a
## place on the map, the rest in the family tree.
static func can_follow(subject: StringName) -> bool:
	return GameState.get_person(subject) != null or GameState.get_organization(subject) != null \
		or Doctrines.get_doctrine(subject) != null or GameState.world.settlements.has(subject)


static func follow_words(subject: StringName) -> String:
	return "地図で見る" if GameState.world.settlements.has(subject) else "系譜で見る"


static func _follow_button(p: Dictionary, on_follow: Callable) -> Button:
	var subject := ProphecyBook.subject_of(p)
	if not on_follow.is_valid() or not can_follow(subject):
		return null
	var button := Button.new()
	button.text = follow_words(subject) + " ›"
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, Palette.ACCENT)
	button.pressed.connect(on_follow.bind(subject))
	return button


## One of the two bars of the race, its name before it and its reading after.
static func _meter(name: String, value: float, colour: Color, reading: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Palette.label(name, Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	label.custom_minimum_size = Vector2(36, 0)
	row.add_child(label)
	row.add_child(bar(value, colour, 9))
	var said := Palette.label(reading, Palette.FONT_CAPTION, colour.lightened(0.25))
	said.custom_minimum_size = Vector2(84, 0)
	said.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(said)
	return row


static func bar(value: float, colour: Color, thick: int) -> ProgressBar:
	var out := ProgressBar.new()
	out.show_percentage = false
	out.custom_minimum_size = Vector2(0, thick)
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.max_value = 1.0
	out.step = 0.001
	out.value = value
	var back := StyleBoxFlat.new()
	back.bg_color = Palette.BG
	back.set_corner_radius_all(thick / 2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(colour, 0.85)
	fill.set_corner_radius_all(thick / 2)
	out.add_theme_stylebox_override("background", back)
	out.add_theme_stylebox_override("fill", fill)
	return out

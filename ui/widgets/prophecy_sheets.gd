class_name ProphecySheets
extends RefCounted

## 預言書: every prophecy this world has seen settled, and the story of each —
## the year it was spoken, what the god turned and sent, what the world did
## meanwhile, and how it ended.

static func open_book(host: Control, on_follow: Callable = Callable()) -> Sheet:
	var kept := Oracle.fulfilled_count()
	var sheet := Sheet.open(host, "預言書", "成就 %d　・　外れ %d。触れれば、その神託の余波を読める。"
		% [kept, Oracle.record.size() - kept])
	for i in range(Oracle.record.size() - 1, -1, -1):
		var p: Dictionary = Oracle.record[i]
		sheet.body.add_child(ProphecyCard.past(p, func(): open_tale(host, p, on_follow)))
	if Oracle.record.is_empty():
		sheet.body.add_child(_words("この世界では、まだひとつの神託も決していない。", Palette.FONT_BODY, Palette.TEXT_MUTED))
	return sheet


static func open_tale(host: Control, p: Dictionary, on_follow: Callable = Callable()) -> Sheet:
	var fulfilled: bool = p["state"] == "fulfilled"
	var sworn := bool(p.get("sworn", false))
	var colour: Color = ProphecyCard.look(p)[2]
	var sheet := Sheet.open(host, "神託の余波", ProphecyTale.span(p))
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ProphecyCard.frame(
		Palette.ACCENT if fulfilled else Palette.DANGER if sworn else Palette.TEXT_MUTED, 0.1, 0.8))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	card.add_child(rows)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(GlyphIcon.make(ProphecyCard.look(p)[1], colour, 34))
	head.add_child(Palette.label(("誓いは果たされた" if sworn else "神託は成就した") if fulfilled
		else ("誓いは破れた" if sworn else "神託は外れた"), Palette.FONT_HEAD,
		Palette.ACCENT if fulfilled else (Palette.DANGER.lightened(0.2) if sworn else Palette.TEXT_MUTED)))
	if sworn:
		head.add_child(ProphecyCard.seal(32, fulfilled))
	rows.add_child(head)
	rows.add_child(_words(p["text"], Palette.FONT_TITLE - 2, Palette.TEXT))
	rows.add_child(_words(ProphecyTale.outcome(p), Palette.FONT_BODY,
		Palette.ACCENT if fulfilled else Palette.TEXT_MUTED))
	sheet.body.add_child(card)

	var trail := _nearness(p, colour)
	if trail != null:
		sheet.body.add_child(trail)

	var story := VBoxContainer.new()
	story.add_theme_constant_override("separation", 0)
	var told := ProphecyTale.lines(p)
	for i in told.size():
		story.add_child(_line(told[i], i == 0, i == told.size() - 1, fulfilled))
	sheet.body.add_child(story)
	if not p.has("acts"):
		sheet.body.add_child(_words("その間に神が何をしたかは、記されていない。", Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	elif (p["acts"] as Array).is_empty():
		sheet.body.add_child(_words("神は告げただけで、何にも触れなかった。", Palette.FONT_CAPTION, Palette.TEXT_MUTED))

	# To whoever it came true by: the new faith or branch if there is one.
	var subject := ProphecyBook.subject_of(p)
	var decided := HistoryLog.find_event(StringName(p.get("by_event", "")))
	if subject == &"" and decided != null:
		subject = NewsFeed.subject_of(decided)
	if subject != &"" and on_follow.is_valid() and (GameState.get_person(subject) != null
			or GameState.get_organization(subject) != null or Doctrines.get_doctrine(subject) != null):
		var follow := Button.new()
		follow.text = "系譜で見る"
		Palette.style_action(follow, false)
		follow.pressed.connect(on_follow.bind(subject))
		sheet.body.add_child(follow)
	return sheet


## How near the world came, from the day it was spoken to the end.
static func _nearness(p: Dictionary, colour: Color) -> Control:
	var trail: Array = (p.get("trail", []) as Array).filter(func(v: int) -> bool: return v >= 0)
	if trail.size() < 3:
		return null
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(Palette.label("近さの歩み", Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var line := Sparkline.new()
	line.colour = colour
	line.min_span = 40.0
	line.custom_minimum_size = Vector2(0, 46)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.values = PackedFloat32Array(trail)
	row.add_child(line)
	var last := 100 if p["state"] == "fulfilled" else int(trail.back())
	row.add_child(Palette.label("%d%% → %d%%" % [int(trail[0]), last], Palette.FONT_CAPTION, colour.lightened(0.2)))
	return row


const MARKS := {"spoken": &"sun", "world": &"scroll", "end": &"sparkle"}


static func _line(told: Dictionary, first: bool, last: bool, fulfilled: bool) -> Control:
	var kind: String = told["kind"]
	var gods := kind in [Levers.DIAL, Levers.CALAMITY, "spoken"]
	var colour := Palette.ACCENT if gods else Palette.TEXT_MUTED
	var glyph: StringName = MARKS.get(kind, &"")
	if kind == "end":
		colour = Palette.ACCENT if fulfilled else Palette.DANGER.lightened(0.15)
		glyph = &"sparkle" if fulfilled else &"candle"
	elif glyph == &"":
		glyph = ProphecyCard.glyph_of({"kind": kind, "id": told["id"]})
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var year := Palette.label(ChronicleText.year_short(int(told["tick"])), Palette.FONT_CAPTION, colour)
	year.custom_minimum_size = Vector2(74, 34)
	year.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	year.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	year.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(year)
	# The thread the story hangs on, with a mark where each thing happened.
	var thread := Control.new()
	thread.custom_minimum_size = Vector2(30, 34)
	thread.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thread.draw.connect(func():
		var x := thread.size.x * 0.5
		thread.draw_line(Vector2(x, 17.0 if first else 0.0), Vector2(x, 17.0 if last else thread.size.y),
			Color(Palette.TEXT_MUTED, 0.45), 2.0)
		thread.draw_circle(Vector2(x, 17.0), 14.0, Color(0.085, 0.075, 0.06))
		Glyph.draw(thread, glyph, Vector2(x, 17.0), 24.0, colour))
	row.add_child(thread)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.add_child(_words(told["text"], Palette.FONT_BODY,
		Palette.TEXT if gods or kind == "end" else Palette.TEXT.lerp(Palette.TEXT_MUTED, 0.45)))
	row.add_child(margin)
	return row


static func _words(text: String, font_size: int, colour: Color) -> Label:
	return ProphecyCard._wrapped(text, font_size, colour)

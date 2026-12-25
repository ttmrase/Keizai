class_name FeatsSheet
extends RefCounted

## 史録: everything this god has witnessed, across every world, and what is still
## waiting to be seen. The unseen ones come first — a list of what can happen is
## the best reason to go and make a world where it does — grouped by what they are
## about, and with how far along each count is.

static func open(host: Control, margins: Vector4 = Vector4.ZERO) -> Sheet:
	var total := Feats.ALL.size()
	var seen := Oracle.unlocked_count()
	var greats: Array = Oracle.remembered_greats()
	var sheet := Sheet.open(host, "史録", "どの世界で見届けたものも、ここに残る。", margins)
	sheet.pin(_rank(seen))
	var pills := HBoxContainer.new()
	pills.add_theme_constant_override("separation", 8)
	var pages: Array[Control] = [_feats(false), _feats(true), _greats(greats)]
	var titles: Array[String] = ["未見　%d" % (total - seen), "見届けた　%d" % seen, "偉人　%d" % greats.size()]
	for i in pages.size():
		sheet.body.add_child(pages[i])
		var pill := Button.new()
		pill.text = titles[i]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		pill.pressed.connect(_turn_to.bind(i, pages, pills, sheet))
		pills.add_child(pill)
	sheet.pin(pills)
	_turn_to(1 if seen == total else 0, pages, pills, sheet)
	return sheet


static func _turn_to(index: int, pages: Array[Control], pills: HBoxContainer, sheet: Sheet) -> void:
	for i in pages.size():
		pages[i].visible = i == index
		Palette.style_pill(pills.get_child(i), i == index)
	sheet.scroll_to_top()


## What this god is called, and how far it is to the next name.
static func _rank(seen: int) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ProphecyCard.frame(Palette.ACCENT, 0.08, 0.6))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	card.add_child(rows)
	var head := HBoxContainer.new()
	rows.add_child(head)
	var name := Palette.label(Feats.rank_name(seen), Palette.FONT_HEAD, Palette.ACCENT)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name)
	var left := Feats.to_next_rank(seen)
	head.add_child(Palette.label("あと%dで次の位" % left if left > 0 else "これより上の位はない",
		Palette.FONT_BODY, Palette.TEXT))
	rows.add_child(ProphecyCard.bar(Feats.rank_share(seen), Palette.ACCENT, 10))
	return card


static func _feats(unlocked: bool) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	for group in Feats.grouped():
		var rows: Array = group["feats"].filter(func(feat: Dictionary) -> bool:
			return Oracle.is_unlocked(feat["id"]) == unlocked)
		if rows.is_empty():
			continue
		page.add_child(Palette.label("%s　%d / %d" % [group["title"],
			rows.size() if unlocked else group["feats"].size() - rows.size(), group["feats"].size()],
			Palette.FONT_BODY, Palette.ACCENT))
		for feat: Dictionary in rows:
			page.add_child(_row(feat, unlocked))
	if page.get_child_count() == 0:
		page.add_child(ProphecyCard._wrapped("まだ何も見届けていない。時を進めれば、世のほうから起こる。" if unlocked
			else "世に起こりうることは、すべて見届けた。", Palette.FONT_BODY, Palette.TEXT_MUTED))
	return page


## The people every world's histories kept, newest first.
static func _greats(greats: Array) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	if greats.is_empty():
		page.add_child(ProphecyCard._wrapped("後の世に偉人と称えられた者は、まだいない。", Palette.FONT_BODY, Palette.TEXT_MUTED))
	for i in range(greats.size() - 1, -1, -1):
		var entry: Dictionary = greats[i]
		page.add_child(ProphecyCard._wrapped("%d年　%s「%s」（%s）" % [int(entry.get("year", 0)), entry.get("name", ""),
			entry.get("title", ""), Greatness.field_label(String(entry.get("field", "")))],
			Palette.FONT_BODY, Palette.TEXT))
	return page


static func _row(feat: Dictionary, unlocked: bool) -> Control:
	var colour := Palette.ACCENT if unlocked else Palette.TEXT_MUTED
	var card := PanelContainer.new()
	var box := ProphecyCard.frame(colour, 0.0, 0.6 if unlocked else 0.25)
	box.bg_color = Palette.PANEL_RAISED if unlocked else Palette.PANEL
	card.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	var icon := GlyphIcon.make(feat["glyph"], colour, 32)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	row.add_child(words)
	words.add_child(Palette.label(feat["title"], Palette.FONT_BODY + 1, Palette.TEXT))
	words.add_child(ProphecyCard._wrapped(feat["text"], Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	if unlocked:
		row.add_child(Palette.label("%d年" % int(Oracle.unlocked_on(feat["id"]).get("year", 0)),
			Palette.FONT_CAPTION, Palette.ACCENT))
	elif Feats.COUNTED.has(feat["id"]):
		var goal := int(Feats.COUNTED[feat["id"]])
		var come := mini(Oracle.progress_of(feat["id"]), goal)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		line.add_child(ProphecyCard.bar(float(come) / float(goal), Palette.ACCENT, 7))
		line.add_child(Palette.label("%d / %d%s" % [come, goal, "年" if feat["id"] in Feats.COUNTED_IN_YEARS else ""],
			Palette.FONT_CAPTION, Palette.TEXT))
		words.add_child(line)
	return card

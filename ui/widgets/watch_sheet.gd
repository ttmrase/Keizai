class_name WatchSheet
extends VBoxContainer

## What the reader keeps an eye on, in one sheet of three pages: the news as it
## came, whom they are watching (and who might be worth it), and 追憶 — every
## farewell this world has given, to be read again.

const PAGES := [
	{"id": &"news", "label": "知らせ"},
	{"id": &"watched", "label": "見守る者"},
	{"id": &"memory", "label": "追憶"},
]
const NEWS_KEPT := 40
## How far back the record is read for news from before this world was opened: a
## century or so.
const NEWS_READ := 1500
const AT_ONCE := 20
const KINDS := [[&"", "すべて"], [Farewells.REIGN, "国の長"], [Farewells.PERSON, "人"], [Farewells.HOUSE, "家"]]

## What can be asked of the clock when a ruler dies: Watching.rulers_choice, and in words.
const RULERS := [
	[null, "速さによる", "最も速く進めている間は止めず、下の一行で届く。押すと治世の総評が開く。"],
	[true, "いつも止める", "どの速さでも、治世の総評を読み終えるまで時を止める。"],
	[false, "止めない", "どの速さでも止めず、下の一行で届く。押すと治世の総評が開く。"],
]

var page: StringName = &""
var _sheet: Sheet
var _host: Control
var _pills: HBoxContainer
## Somebody the reader asked to watch when there was no room left.
var _wanted: StringName = &""
var _kind: StringName = &""
var _stale := false


static func open(host: Control, at: StringName, wanted: StringName = &"") -> WatchSheet:
	var content := WatchSheet.new()
	content._host = host
	content._wanted = wanted
	content._sheet = Sheet.open(host, "見聞")
	content._sheet.body.add_child(content)
	content._build_pills()
	content.show_page(at)
	return content


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)


func _ready() -> void:
	# A row is not to be pulled out from under the finger that pressed it.
	Watchlist.changed.connect(func():
		if not _stale:
			_stale = true
			_refresh.call_deferred())


func _refresh() -> void:
	_stale = false
	if is_inside_tree() and _sheet.is_in_group(Sheet.GROUP):
		show_page(page)


func _build_pills() -> void:
	_pills = HBoxContainer.new()
	_pills.add_theme_constant_override("separation", 8)
	for entry: Dictionary in PAGES:
		var pill := Button.new()
		pill.text = entry["label"]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		pill.pressed.connect(func(): show_page(entry["id"]))
		_pills.add_child(pill)
	_sheet.pin(_pills)


func show_page(id: StringName) -> void:
	if id != page:
		_sheet.scroll_to_top()
	page = id
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for i in PAGES.size():
		Palette.style_chip(_pills.get_child(i), PAGES[i]["id"] == page)
		if PAGES[i]["id"] == &"memory":
			(_pills.get_child(i) as Button).text = "追憶" if Watchlist.unread.is_empty() \
				else "追憶（未読%d）" % Watchlist.unread.size()
	match page:
		&"watched":
			_fill_watched()
		&"memory":
			_fill_memory()
		_:
			_fill_news()


func _leave(focus: Dictionary) -> void:
	_sheet.close()
	FarewellSheet.go(_host, focus)


func _note(text: String, colour := Palette.TEXT_MUTED, font_size := Palette.FONT_CAPTION) -> void:
	add_child(FarewellSheet._wrapped(text, font_size, colour))


# -------------------------------------------------------------------- the news

func _fill_news() -> void:
	var news := told_before()
	for item in news:
		add_child(_headline(item))
	if news.is_empty():
		_note("まだ語るべきことは起きていない。代替わり・戦・新しい教えがあれば、新しい順にここへ並ぶ。")


## The latest headlines, the newest first: those the news has given since this
## world was opened, as it gave them, and before those what the record would have
## made news.
func told_before() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var feed: NewsFeed = get_tree().get_first_node_in_group(NewsFeed.GROUP) if is_inside_tree() else null
	if feed != null:
		out.assign(feed.history)
	if out.size() < NEWS_KEPT and (feed == null or feed.heard_after != null):
		var last := HistoryLog.buffer.size() - 1
		while feed != null and last >= 0 and HistoryLog.buffer[last] != feed.heard_after:
			last -= 1
		var before: Array[Dictionary] = []
		var told := {}
		for i in range(maxi(0, last + 1 - NEWS_READ), last + 1):
			var e: HistoryEvent = HistoryLog.buffer[i]
			var item := Watching.mark(e, NewsFeed.classify(e), told)
			if int(item["weight"]) != NewsFeed.Weight.NONE:
				before.append(item)
		out = before.slice(maxi(0, before.size() - (NEWS_KEPT - out.size()))) + out
	out.reverse()
	return out


func _headline(item: Dictionary) -> Control:
	var farewell: Dictionary = item.get("farewell", item.get("remembered", {}))
	var row := FarewellSheet.panel_row(func():
		if farewell.is_empty():
			_leave(NewsFeed.focus_of(item))
		else:
			FarewellSheet.open(_host, farewell, _sheet.close))
	var parts: HBoxContainer = row.get_child(0)
	var face := NewsFeed.face_of(item)
	if face != &"":
		parts.add_child(FarewellSheet.picture_of(face, 48))
	else:
		var icon := GlyphIcon.make(item["glyph"], item["colour"], 30)
		icon.custom_minimum_size.x = 48
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		parts.add_child(icon)
	var name := String(item.get("name", ""))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parts.add_child(words)
	words.add_child(Palette.label("%s　%s%s" % [ChronicleText.year_label(item["year"]), item["label"],
		"　" + name if name != "" else ""], Palette.FONT_CAPTION, (item["colour"] as Color).lightened(0.15)))
	var text := FarewellSheet._wrapped(String(item["text"]).get_slice("\n", 0), Palette.FONT_BODY, Palette.TEXT)
	text.max_lines_visible = 2
	text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(text)
	if item.has("watched"):
		parts.add_child(FarewellSheet._small(&"eye", Watching.COLOUR))
	return row


# ----------------------------------------------------------------- the watched

func _fill_watched() -> void:
	if _wanted != &"" and Watchlist.can_watch(_wanted) and not Watchlist.is_watched(_wanted) \
			and Watchlist.is_full():
		_note("一度に見守れるのは五つまで。%sを見守るには、どれかの印を外す。" % Watching.short_name_of(_wanted),
			Palette.ACCENT, Palette.FONT_BODY)
	elif _wanted != &"":
		# Room has been made for whoever it was wanted for.
		var id := _wanted
		_wanted = &""
		Watchlist.watch(id)
	if Watchlist.entries.is_empty():
		_note("まだ誰も見守っていない。「系譜」で家か人を選び、開いた紙の頭にある目を押すと印が付く。その誕生・婚姻・代替わり・争いが見出しに届き、地図ではその治める地に輪が付く。",
			Palette.TEXT, Palette.FONT_BODY)
	for entry in Watchlist.entries:
		add_child(_watched_row(entry))
	var offers := Watching.offers()
	if offers.is_empty() and Watchlist.entries.is_empty():
		offers = _to_begin_with()
	if not offers.is_empty():
		add_child(_heading("いま見守るなら"))
		for offer in offers:
			add_child(_offer_row(offer))
	add_child(FarewellSheet.rule(Palette.TEXT, 0.12))
	var pause := SwitchRow.make("見守る者との別れで時を止める",
		"見守る人が没し、見守る家が絶えたとき、読み終えるまで時を止める。", Watching.pauses())
	pause.toggled.connect(Watching.set_pauses)
	add_child(pause)
	add_child(_rulers_choice())
	_note("見守っても、その者の助けにも妨げにもならない。届く知らせが変わるだけ。")


## When the clock stops for a ruler. Three answers, so three chips: what holds until the
## reader says otherwise goes by the speed, and can be gone back to.
func _rulers_choice() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(Palette.label("国の長が没したとき時を止める", Palette.FONT_BODY + 1, Palette.TEXT))
	var note := FarewellSheet._wrapped("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	var show_choice := func():
		for i in RULERS.size():
			var chip: Button = chips.get_child(i)
			chip.set_pressed_no_signal(RULERS[i][0] == Watching.rulers_choice())
			Palette.style_chip(chip, chip.button_pressed)
			if chip.button_pressed:
				note.text = RULERS[i][2]
	for entry: Array in RULERS:
		var chip := Button.new()
		chip.text = entry[1]
		chip.toggle_mode = true
		chip.focus_mode = Control.FOCUS_NONE
		chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		chip.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		chip.pressed.connect(func():
			Watching.set_pauses_for_rulers(entry[0])
			show_choice.call())
		chips.add_child(chip)
	show_choice.call()
	box.add_child(chips)
	box.add_child(note)
	return box


## In a world too young for anybody to stand out, whoever is at the head of it: there
## is always somebody to begin with.
static func _to_begin_with() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var realm := HouseRank.dominant_realm()
	var ruler := GameState.get_current_leader(realm.org_id) if realm != null else null
	if ruler != null:
		out.append({"id": ruler.person_id, "why": "いま、%sの%s" % [realm.formal_name(), realm.leadership_title]})
		if Watchlist.can_watch(ruler.house_org_id):
			out.append({"id": ruler.house_org_id, "why": "いま、国の長を出している家"})
	return out


func _heading(text: String) -> Control:
	var out := Palette.label(text, Palette.FONT_BODY, Palette.ACCENT_SOFT.lightened(0.35))
	out.custom_minimum_size.y = 44
	out.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return out


func _watched_row(entry: Dictionary) -> Control:
	var id: StringName = entry["id"]
	var state := Watching.state_of(id)
	var over: bool = Watchlist.has_ended(id)
	var farewell := Farewells.of_subject(id) if over else {}
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	box.add_child(line)
	var row := FarewellSheet.panel_row(func():
		if not farewell.is_empty():
			FarewellSheet.open(_host, farewell)
		else:
			_leave(FarewellSheet.focus_of(id)))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var parts: HBoxContainer = row.get_child(0)
	parts.add_child(FarewellSheet.picture_of(id, 52))
	parts.add_child(FarewellSheet.two_lines("%s　%sより見守る" % [state[0], ChronicleText.year(entry["since"])],
		_full_name(id), Palette.TEXT_MUTED if over else Palette.TEXT,
		WatchStrip.STATE_COLOURS[state[1]]))
	parts.add_child(FarewellSheet._arrow())
	line.add_child(row)
	var off := Button.new()
	off.text = "見送る" if over else "外す"
	Palette.style_action(off, false)
	off.custom_minimum_size.x = 92
	off.pressed.connect(func(): Watchlist.unwatch(id))
	line.add_child(off)
	var next := FarewellSheet.pass_on_button(id, Farewells.successor_of(id)) if over else null
	if next != null:
		box.add_child(next)
	return box


func _offer_row(offer: Dictionary) -> Control:
	var id: StringName = offer["id"]
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	var row := FarewellSheet.panel_row(func(): _leave(FarewellSheet.focus_of(id)))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var parts: HBoxContainer = row.get_child(0)
	parts.add_child(FarewellSheet.picture_of(id, 52))
	parts.add_child(FarewellSheet.two_lines(offer["why"], _full_name(id), Palette.TEXT))
	line.add_child(row)
	if Watchlist.is_full():
		return line
	var on := Button.new()
	on.text = "見守る"
	Palette.style_action(on, false)
	on.custom_minimum_size.x = 92
	on.pressed.connect(func(): Watchlist.watch(id))
	line.add_child(on)
	return line


static func _full_name(id: StringName) -> String:
	var person := GameState.get_person(id)
	if person != null:
		return person.full_name
	var org := GameState.get_organization(id)
	return org.formal_name() if org != null else ""


# --------------------------------------------------------------------- memory

func _fill_memory() -> void:
	var all := Farewells.all()
	var kinds := HBoxContainer.new()
	kinds.add_theme_constant_override("separation", 8)
	for kind: Array in KINDS:
		var pill := Button.new()
		pill.text = kind[1]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		Palette.style_chip(pill, _kind == kind[0])
		pill.pressed.connect(func():
			_kind = kind[0]
			show_page(&"memory"))
		kinds.add_child(pill)
	add_child(kinds)
	var chosen: Array[Dictionary] = all.filter(func(farewell: Dictionary) -> bool:
		return _kind == &"" or farewell["kind"] == _kind)
	if chosen.is_empty():
		_note("見送った者は、まだいない。国の長、偉人、名のある家、そして見守っていた者が去ると、ここに残る。", Palette.TEXT, Palette.FONT_BODY)
		return
	_add_farewells(chosen, 0)


func _add_farewells(all: Array[Dictionary], from: int) -> void:
	for farewell in all.slice(from, from + AT_ONCE):
		add_child(FarewellSheet.line(farewell, func(): FarewellSheet.open(_host, farewell), true))
	var left := all.size() - from - AT_ONCE
	if left <= 0:
		return
	var more := Button.new()
	more.text = "さらに遡る（あと%d）" % left
	Palette.style_action(more, false)
	more.pressed.connect(func():
		remove_child(more)
		more.queue_free()
		_add_farewells(all, from + AT_ONCE))
	add_child(more)

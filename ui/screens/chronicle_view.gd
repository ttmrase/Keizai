extends Control

## The chronicle: what happened, newest first. This is where the game is
## actually read.
##
## It opens on the turning points, a card each: a reader scrolling back through
## six centuries passes the hinges of them and nothing else. すべて is the whole
## record, with the births, marriages and deaths of each year folded into a line
## that opens; 年表 is the whole of history on one line of years; 時代 is the
## same record as a history book, in chapters. What goes on a page, and which
## lines belong together, is ChroniclePage's to say; this draws it.
##
## Anything naming somebody can be tapped to follow them, and every card can say
## what it came out of (CauseThread).

## Asks the shell to go to a person, an organization or a doctrine by its id, or
## anywhere at all by a focus (see ObservationShell.reveal).
signal reveal_requested(target: Variant)

const PAGE := 40

const MODES := [
	{"id": &"turning", "label": "転機"},
	{"id": &"all", "label": "すべて"},
	{"id": &"timeline", "label": "年表"},
	{"id": &"eras", "label": "時代"},
]

## Scrolled further than this, the reader is reading, and the page is not to be
## pulled from under them.
const READING_FROM := 40
## While time runs the top of the page is rewritten at most this often: laying out
## forty entries is the dearest thing this screen does.
const REFRESH_SECONDS := 1.0
## Lines of an affair shown on its card before the rest are folded away.
const MEMBERS := 3
## Years after a followed event that are shown above it.
const AFTERWARDS := 3

var _mode: StringName = &"turning"
var _kind: StringName = &""
var _shown := PAGE
## When set, only what happened to this family — or guild, or state — is shown. A
## chronicle of the whole world is the point of the screen and also the reason
## one family's story is impossible to follow in it.
var _org: StringName = &""
## When true, _org names the house a 氏 is named for, and everything that
## happened to any family of that 氏 is shown.
var _uji_mode := false
var _person: StringName = &""
## The seasons the page is kept to, or -1; and what they are called, if they
## have a name (a chapter of the history book).
var _from := -1
var _until := -1
var _span_name := ""
## The event somebody followed here, outlined where it stands.
var _lit: StringName = &""
## Folds that have been opened, by id.
var _open: Dictionary[String, bool] = {}
## event_id -> the control it is written on.
var _written: Dictionary[StringName, Control] = {}
## How much was on the record when the page was written (HistoryLog.total_recorded),
## or -1 if it was written for another world. Opening a fold or reading further
## back leaves the page standing at that moment.
var _as_of := -1
## Events recorded since then that belong on the page.
var _fresh := 0
## Something was recorded that _fresh has not been told of.
var _stale := true
var _since_refresh := 0.0
var _timeline: TimelinePanel
var _picker: Sheet
## The chapter to be seen to next on the page of 時代, downwards; -1 when all are as
## they should be.
var _next_chapter := -1
## Chapter -> its card on the page of 時代, and the chapter as it was written there.
var _chapter_cards: Dictionary[int, Control] = {}
var _on_card: Dictionary[int, Dictionary] = {}
## What stands there until the first of them can be written.
var _reading_back: Label

@onready var _modes: HBoxContainer = $Rows/Modes
@onready var _bar: HBoxContainer = $Rows/Bar
@onready var _follow_button: Button = $Rows/Bar/Follow
@onready var _kinds: HBoxContainer = $Rows/Bar/Kinds/Row
@onready var _span_button: Button = $Rows/Span
@onready var _list: VBoxContainer = $Rows/Scroll/List
@onready var _scroll: ScrollContainer = $Rows/Scroll
@onready var _news_pill: Button = $News


func _ready() -> void:
	for i in MODES.size():
		var button := Button.new()
		button.text = MODES[i]["label"]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", Palette.FONT_BODY + 1)
		button.pressed.connect(open_mode.bind(MODES[i]["id"]))
		_modes.add_child(button)
	for kind: Dictionary in ChroniclePage.KINDS:
		var chip := Button.new()
		chip.text = kind["label"]
		chip.toggle_mode = true
		chip.focus_mode = Control.FOCUS_NONE
		chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		chip.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		chip.pressed.connect(_on_kind.bind(kind["id"]))
		_kinds.add_child(chip)
	_follow_button.custom_minimum_size.y = Palette.TOUCH_MIN
	_follow_button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	_follow_button.pressed.connect(_on_follow_button)
	_span_button.custom_minimum_size.y = Palette.TOUCH_MIN
	_span_button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	_span_button.pressed.connect(_forget_span)
	Palette.style_action(_news_pill, true)
	_news_pill.pressed.connect(func():
		_scroll.scroll_vertical = 0
		if _until >= 0:
			_forget_span()
		else:
			_rebuild())
	EventBus.event_recorded.connect(_on_event_recorded)
	EventBus.tick_advanced.connect(_on_tick)
	EventBus.game_loaded.connect(_on_world_changed)
	EventBus.world_reset.connect(_on_world_changed)
	EventBus.seek_changed.connect(func(active: bool, _reason: String): if not active: _catch_up())
	_sync()
	_rebuild()


## Nothing that was being followed survives into a world where it never was.
func _on_world_changed() -> void:
	if GameState.get_organization(_org) == null:
		_org = &""
		_uji_mode = false
	if GameState.get_person(_person) == null:
		_person = &""
	_open.clear()
	_lit = &""
	_from = -1
	_until = -1
	_span_name = ""
	_shown = PAGE
	_as_of = -1
	_chapter_cards.clear()
	_next_chapter = -1
	_scroll.scroll_vertical = 0
	if _timeline != null:
		_timeline.start_over()
	_sync()
	_stale = true
	if is_visible_in_tree():
		_rebuild()


## Coming back to the page finds it where it was left. What has happened since is
## added if the top of it was in view, and announced above it if not.
func on_shown() -> void:
	_catch_up()


func _catch_up() -> void:
	if not is_visible_in_tree() or not _stale:
		return
	if _as_of < 0 or not _reading():
		_rebuild()
		return
	_stale = false
	_fresh = _count_fresh()
	_sync_news()


## How many events the page would take in if it were written now.
func _count_fresh() -> int:
	var query := _query()
	query.erase("until")
	var out := 0
	for i in range(ChroniclePage.place_after(_as_of), HistoryLog.buffer.size()):
		if ChroniclePage.matches(HistoryLog.buffer[i], query):
			out += 1
	return out


## The back button puts away what was picked out on the 年表.
func go_back(keep_record: bool = false) -> bool:
	if _mode == &"timeline" and not keep_record and not _timeline.canvas.chosen.is_empty():
		_timeline.choose({})
		return true
	return false


# ============================================================ where the page is

## Opens one of MODES.
func open_mode(id: StringName) -> void:
	_mode = id
	_shown = PAGE
	_lit = &""
	if id == &"turning" and _is_quiet(_kind):
		_kind = &""
	_sync()
	_rebuild()
	_scroll.scroll_vertical = 0


static func _is_quiet(kind_id: StringName) -> bool:
	return ChroniclePage.KINDS.any(func(k: Dictionary) -> bool: return k["id"] == kind_id and k.get("quiet", false))


func _on_kind(id: StringName) -> void:
	_kind = &"" if _kind == id else id
	_turn_the_page()


## Something about the page was asked to be different: it is read from the top.
func _turn_the_page() -> void:
	_shown = PAGE
	_lit = &""
	_sync()
	_rebuild()
	_scroll.scroll_vertical = 0


func _query() -> Dictionary:
	var out := {"turning": _mode == &"turning", "kind": _kind}
	if _person != &"":
		out["person"] = _person
	elif _org != &"":
		out["org"] = _org
		out["uji"] = _uji_mode
	if _from >= 0:
		out["from"] = _from
	if _until >= 0:
		out["until"] = _until
	return out


## Comes to one event, wherever it stands, or takes up following somebody (see
## ObservationShell.reveal). Also given back what `current_focus` said, which
## carries the mode it was said in.
func focus_on(focus: Dictionary) -> void:
	var mode := StringName(focus.get("mode", &""))
	if mode == &"timeline":
		open_mode(&"timeline")
		if focus.has("band"):
			_timeline.choose_event(focus["band"], StringName(focus.get("group", &"")))
		return
	var e := HistoryLog.find_event(StringName(focus.get("event", &"")))
	if e != null:
		_go_to(e)
		return
	var person := StringName(focus.get("person", &""))
	var org := StringName(focus.get("org", &""))
	if GameState.get_person(person) != null:
		follow_person(person, mode)
	elif GameState.get_organization(org) != null:
		follow_org(org, bool(focus.get("uji", false)), mode)
	elif mode != &"" and mode != _mode:
		open_mode(mode)


## What the page is about, for coming back to it. {} for the plain feed: the
## screen is kept as it was left, and needs no telling.
func current_focus() -> Dictionary:
	if _mode == &"timeline" and _timeline != null:
		var band := _timeline.canvas.chosen
		if band.is_empty():
			return {}
		var out := {"mode": _mode, "band": band["event"], "group": band["group"]}
		var subject: StringName = band["subject"]
		if band.has("war"):
			out["war"] = band["war"]
		elif GameState.get_person(subject) != null:
			out["person"] = subject
		elif Doctrines.get_doctrine(subject) != null:
			out["doctrine"] = subject
		elif subject != &"":
			out["org"] = subject
		else:
			out["event"] = band["event"]
		return out
	if _lit != &"":
		return {"mode": _mode, "event": _lit}
	if _person != &"":
		return {"mode": _mode, "person": _person}
	if _org != &"":
		return {"mode": _mode, "org": _org, "uji": _uji_mode}
	return {}


## Turns to the page an event is on, brings it into view and lights it up.
func _go_to(e: HistoryEvent) -> void:
	if _lit == e.event_id and _written.has(e.event_id) and _mode in [&"turning", &"all"]:
		_bring_into_view(_written[e.event_id])
		return
	if _mode != &"turning" or not ChroniclePage.is_turning(e):
		_mode = &"all"
	_kind = &""
	_from = -1
	_until = -1
	_span_name = ""
	if not ChroniclePage.matches(e, _query()):
		_org = &""
		_uji_mode = false
		_person = &""
		if Retainers.is_service_household_event(e):
			_kind = &"service"
	_lit = e.event_id
	_shown = PAGE
	_open_fold_of(e)
	# Within reach of the top it is shown in its place there; further back, the
	# page is opened at its year, with a little of what came after — or none of
	# it, where so much happened that it would fill the page. The year a page
	# opens with is always on it whole.
	var after := AFTERWARDS
	while after >= 0 and not ChroniclePage.tells_of(ChroniclePage.read(_query(), _shown)["rows"], e.event_id):
		_until = (ChronicleText.year_of(maxi(0, e.tick)) + after + 1) * SimConfig.TICKS_PER_YEAR - 1
		after -= 1
	_sync()
	_rebuild()
	if _written.has(e.event_id):
		_bring_into_view(_written[e.event_id])


## The fold an event would be put in is opened before the page is written.
func _open_fold_of(e: HistoryEvent) -> void:
	if e.tick < 0:
		_open["before"] = true
		return
	_open["year:%d" % ChronicleText.year_of(e.tick)] = true
	_open["chiefs:%d" % e.tick] = true
	var house := GameState.get_organization(e.subject_org_id)
	if house != null and e.tick == 0:
		_open["uji:%s" % house.uji_id] = true
	_open["season:%d" % e.tick] = true


func _bring_into_view(entry: Control) -> void:
	# The list has to be laid out before it knows where anything is.
	for i in 2:
		await get_tree().process_frame
	if not is_instance_valid(entry) or not _list.is_ancestor_of(entry):
		return
	var offset := entry.global_position.y - _list.global_position.y
	_scroll.scroll_vertical = int(maxf(0.0, offset - _scroll.size.y * 0.25))


# --------------------------------------------------------- one family's news

func follow_org(id: StringName, by_uji := false, mode: StringName = &"") -> void:
	var there := _org == id and _uji_mode == by_uji and _person == &"" and _mode in [&"turning", &"all"]
	if there and (mode == &"" or mode == _mode):
		return
	_org = id
	_uji_mode = by_uji
	_person = &""
	_follow_in(mode)


func follow_person(id: StringName, mode: StringName = &"") -> void:
	if _person == id and _mode in [&"turning", &"all"] and (mode == &"" or mode == _mode):
		return
	_person = id
	_org = &""
	_uji_mode = false
	_follow_in(mode)


## A single story is told whole unless the reader had it otherwise.
func _follow_in(mode: StringName) -> void:
	_mode = mode if mode in [&"turning", &"all"] else &"all"
	_kind = &""
	_from = -1
	_until = -1
	_turn_the_page()


func _on_follow_button() -> void:
	if _org == &"" and _person == &"":
		_open_picker()
		return
	_org = &""
	_person = &""
	_uji_mode = false
	_turn_the_page()


## Whose story to read: the 氏, the noble houses, those in service, and the ones
## that are gone.
func _open_picker() -> void:
	_picker = Sheet.open(self, "誰の歴史を読むか", "選んだ家の記事だけを、省かずに並べる。")
	var tabs := PageTabs.make(PICKER_PAGES)
	_picker.pin(tabs)
	tabs.picked.connect(_fill_picker.bind(tabs))
	_fill_picker(0, tabs)


## A page of turning points this short says what else will come to it.
const YOUNG_ROWS := 6
const PICKER_PAGES: Array[String] = ["貴族家", "氏", "側近家", "絶えた家"]


func _fill_picker(page: int, tabs: PageTabs) -> void:
	tabs.at = page
	_picker.clear()
	_picker.scroll_to_top()
	if page == 1:
		for uji_id in HouseNaming.all_uji():
			_pick(uji_id, true, HouseNaming.uji_label(uji_id),
				"現存%d家" % HouseNaming.houses_of_uji(uji_id, true).size())
		return
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE, page != 3).filter(
		func(h: Organization) -> bool: return (not h.is_active()) if page == 3 else h.is_noble() == (page == 0))
	if page == 3:
		houses.sort_custom(func(a: Organization, b: Organization) -> bool:
			return a.dissolved_tick > b.dissolved_tick if a.dissolved_tick != b.dissolved_tick \
				else String(a.org_id) < String(b.org_id))
	else:
		houses.sort_custom(func(a: Organization, b: Organization) -> bool:
			var pa := HouseRank.precedence(a)
			var pb := HouseRank.precedence(b)
			return pa > pb if not is_equal_approx(pa, pb) else String(a.org_id) < String(b.org_id))
	for house: Organization in houses:
		_pick(house.org_id, false, house.formal_name(), HouseRank.title_of_house(house) if page != 3
			else "%s〜%s" % [ChronicleText.year_short(house.founding_tick), ChronicleText.year_short(house.dissolved_tick)])
	if houses.is_empty():
		_picker.body.add_child(Palette.label("まだ一つもない。", Palette.FONT_BODY, Palette.TEXT_MUTED))


func _pick(id: StringName, by_uji: bool, name_: String, note: String) -> void:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	Palette.style_action(button, false)
	button.pressed.connect(_on_house_chosen.bind(id, by_uji))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	var crest := CrestIcon.make(id, 40)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crest)
	var words := Palette.label(name_, Palette.FONT_BODY + 1, Palette.TEXT)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	var aside := Palette.label(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	aside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(aside)
	button.add_child(row)
	_picker.body.add_child(button)


func _on_house_chosen(house_id: StringName, by_uji: bool = false) -> void:
	if is_instance_valid(_picker):
		_picker.close()
	follow_org(house_id, by_uji)


# ------------------------------------------------------------- a stretch of years

func _forget_span() -> void:
	_from = -1
	_until = -1
	_span_name = ""
	_turn_the_page()


## The turning points of one chapter of the history book.
func _read_chapter(chapter: Dictionary) -> void:
	_mode = &"turning"
	_kind = &""
	_org = &""
	_uji_mode = false
	_person = &""
	_from = int(chapter["start_year"]) * SimConfig.TICKS_PER_YEAR
	_until = int(chapter["end_year"]) * SimConfig.TICKS_PER_YEAR - 1
	_span_name = "第%d章「%s」" % [chapter["number"], chapter["title"]]
	_turn_the_page()


# ------------------------------------------------------------------- the head

func _sync() -> void:
	for i in MODES.size():
		Palette.style_chip(_modes.get_child(i), MODES[i]["id"] == _mode)
	var feed := _mode in [&"turning", &"all"]
	_bar.visible = feed
	_scroll.visible = _mode != &"timeline"
	if _timeline != null:
		_timeline.visible = _mode == &"timeline"
	for i in ChroniclePage.KINDS.size():
		var kind: Dictionary = ChroniclePage.KINDS[i]
		var chip: Button = _kinds.get_child(i)
		chip.visible = _mode == &"all" or not kind.get("quiet", false)
		Palette.style_chip(chip, kind["id"] == _kind)
	var followed := _followed_name()
	_follow_button.text = "家・氏で絞る ▾" if followed.is_empty() else "%s　✕" % followed
	Palette.style_chip(_follow_button, not followed.is_empty())
	_span_button.visible = feed and _until >= 0
	if _until >= 0:
		_span_button.text = "%s　%d〜%d年　✕" % [_span_name, ChronicleText.year_of(_from),
			ChronicleText.year_of(_until)] if not _span_name.is_empty() \
			else "%d年より前を開いている　最新へ戻る ✕" % (ChronicleText.year_of(_until) + 1)
		Palette.style_chip(_span_button, false)
		_span_button.add_theme_color_override("font_color", Palette.ACCENT)


func _followed_name() -> String:
	var person := GameState.get_person(_person)
	if person != null:
		return person.full_name
	var org := GameState.get_organization(_org)
	if org == null:
		return ""
	return HouseNaming.uji_label(org.org_id) if _uji_mode else org.formal_name()


# ================================================================ keeping up

func _reading() -> bool:
	return _mode in [&"turning", &"all"] and (_scroll.scroll_vertical > READING_FROM or _until >= 0)


func _on_event_recorded(e: HistoryEvent) -> void:
	if _mode == &"timeline" or _mode == &"eras":
		_stale = true
		return
	# While the clock runs ahead nobody is reading; it is all taken up at the end.
	if SimClock.seeking or not is_visible_in_tree():
		_stale = true
		return
	var query := _query()
	query.erase("until")
	if not ChroniclePage.matches(e, query):
		return
	_stale = true
	_fresh += 1


## Events arrive in bursts, and at four times speed all the time. The page is
## rewritten once a second at most, and never under somebody reading further
## down: they are told how much is new instead.
func _process(delta: float) -> void:
	if _next_chapter >= 0 and _mode == &"eras" and is_visible_in_tree():
		_add_chapters()
	_since_refresh += delta
	if _fresh == 0 or _since_refresh < REFRESH_SECONDS or not is_visible_in_tree():
		return
	_since_refresh = 0.0
	if _reading():
		_sync_news()
	else:
		_rebuild()


func _sync_news() -> void:
	_news_pill.visible = _fresh > 0 and _mode in [&"turning", &"all"]
	_news_pill.text = "新しい記事 %d件　↑" % _fresh


func _on_tick(tick: int) -> void:
	if not is_visible_in_tree() or SimClock.seeking:
		return
	# The history book reads the whole record, so it is only rewritten every ten
	# years; the 年表 moves on once a year.
	if _mode == &"eras" and tick % (10 * SimConfig.TICKS_PER_YEAR) == 0:
		_rebuild()
	elif _mode == &"timeline" and tick % SimConfig.TICKS_PER_YEAR == 0:
		_timeline.refresh()


# ================================================================== the page

## Writes the page. With `standing`, the same page again as of when it was
## written: what has happened since is left to be announced.
func _rebuild(standing := false) -> void:
	if not standing or _as_of < 0:
		_as_of = HistoryLog.total_recorded
		_stale = false
		_fresh = 0
	_since_refresh = 0.0
	_written.clear()
	_sync_news()
	# The history book is kept on the page while it is open: what is over in it
	# stands as it was written.
	if _mode == &"eras" and not _chapter_cards.is_empty():
		_next_chapter = EraBook.current_index()
		_add_chapters()
		return
	_chapter_cards.clear()
	_on_card.clear()
	_next_chapter = -1
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	match _mode:
		&"timeline":
			if _timeline == null:
				_timeline = TimelinePanel.new()
				_timeline.followed.connect(func(target: Variant): reveal_requested.emit(target))
				$Rows.add_child(_timeline)
			_timeline.refresh()
			return
		&"eras":
			_list.add_child(_book_card())
			_next_chapter = EraBook.current_index()
			_reading_back = Palette.label("年代記を読み返している……", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
			_list.add_child(_reading_back)
			_add_chapters()
			return

	var query := _query()
	query["as_of"] = _as_of
	var page := ChroniclePage.read(query, _shown)
	for row: Dictionary in page["rows"]:
		match row["row"]:
			"year":
				_list.add_child(_year_header(row["year"]))
			"card":
				_list.add_child(_card(row["event"], row["news"], row["members"]))
			"line":
				_list.add_child(_line(row["event"]))
			"fold":
				_list.add_child(_fold(row))
	if (page["rows"] as Array).is_empty():
		_list.add_child(_nothing_here())
	elif not page["more"] and _mode == &"turning" and _kind == &"" and _followed_name().is_empty() and _until < 0 \
			and (page["rows"] as Array).size() <= YOUNG_ROWS:
		_list.add_child(_what_will_come())
	if page["more"]:
		var more := Button.new()
		more.text = "さらに昔へ"
		Palette.style_action(more, false)
		more.pressed.connect(_on_more)
		_list.add_child(more)
	if _written.has(_lit):
		_light_up(_written[_lit])


func _on_more() -> void:
	var at := _scroll.scroll_vertical
	_shown += PAGE
	_rebuild(true)
	await get_tree().process_frame
	_scroll.scroll_vertical = at


## An empty page says what it was asked for, and offers the way out of it.
func _nothing_here() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	var of_what := "記事"
	for kind: Dictionary in ChroniclePage.KINDS:
		if kind["id"] == _kind:
			of_what = "「%s」の記事" % kind["label"]
	if _mode == &"turning":
		of_what = "転機と呼べる" + ("出来事" if _kind == &"" else of_what)
	var who := _followed_name()
	var text := Palette.label("%s%sは%sない。" % ["%sに、" % who if not who.is_empty() else "", of_what,
		"この時代には" if _until >= 0 else "まだ"], Palette.FONT_BODY, Palette.TEXT_MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)
	if _mode == &"turning" or _kind != &"":
		var out := Button.new()
		out.text = "すべての記事を見る"
		Palette.style_action(out, false)
		out.pressed.connect(func():
			_kind = &""
			open_mode(&"all"))
		box.add_child(out)
	return box


## In a world with next to no history, what will be here once there is some.
func _what_will_come() -> Control:
	var text := Palette.label("国の長の交代、戦、新しい信仰や思想、名家の断絶——後の世を変える出来事が、新しい順にここへ積もっていく。",
		Palette.FONT_BODY, Palette.TEXT_MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return text


func _year_header(year: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 34)
	var label := Palette.label("建国の前" if year < -9999 else ChronicleText.year_label(year), Palette.FONT_TITLE - 2,
		Palette.ACCENT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.size_flags_vertical = Control.SIZE_FILL
	row.add_child(label)
	var rule := ColorRect.new()
	rule.color = Color(Palette.ACCENT, 0.22)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rule)
	return row


## Marks what a tap leads to, and how: a panel that can be lit, with the event it
## is written for remembered so that it can be found.
func _entry(e: HistoryEvent, style: StyleBox, news: Dictionary) -> PanelContainer:
	var entry := PanelContainer.new()
	entry.add_theme_stylebox_override("panel", style)
	_written[e.event_id] = entry
	var subject := StringName(news.get("subject", &""))
	if subject == &"":
		subject = NewsFeed.subject_of(e)
	if subject != &"":
		entry.mouse_filter = Control.MOUSE_FILTER_PASS
		# The start of a war is about the war, not whoever led the country that split.
		var focus: Variant = subject
		if e.payload.get("war") is Dictionary:
			focus = {"tab": "incidents", "event": e.event_id, "war": StringName(String(e.payload["war"].get("war_id", "")))}
		entry.gui_input.connect(_on_entry_input.bind(entry, focus))
	return entry


## The entry somebody came here for, outlined.
func _light_up(entry: Control) -> void:
	var ring := Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(Palette.ACCENT, 0.1)
	box.border_color = Palette.ACCENT
	box.set_border_width_all(2)
	box.set_corner_radius_all(10)
	# A container lays its children inside its margins; the ring goes round them.
	var around := entry.get_theme_stylebox("panel")
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_expand_margin(side, around.get_margin(side))
	ring.add_theme_stylebox_override("panel", box)
	entry.add_child(ring)
	var tween := ring.create_tween()
	tween.tween_property(ring, "self_modulate:a", 0.45, 1.6).from(1.0).set_delay(0.6)


## One line for the ordinary business of a year.
func _line(e: HistoryEvent, small := false) -> Control:
	var look := _look_of(e)
	var plain := StyleBoxEmpty.new()
	plain.content_margin_top = 3
	plain.content_margin_bottom = 3
	var entry := _entry(e, plain, {})
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.add_child(row)
	var icon := GlyphIcon.make(look["glyph"], look["colour"], 20)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	icon.custom_minimum_size = Vector2(22, 26)
	row.add_child(icon)
	var text := Palette.label(e.description, Palette.FONT_CAPTION if small else Palette.FONT_BODY, look["ink"])
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)
	if NewsFeed.subject_of(e) != &"":
		row.add_child(_onward())
	return entry


## The small mark of a line that leads somewhere.
func _onward() -> Control:
	var mark := Palette.label("›", Palette.FONT_BODY, Palette.TEXT_DIM)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mark.custom_minimum_size = Vector2(12, 0)
	return mark


## Several quiet lines in the room of one, until they are asked for.
func _fold(row: Dictionary) -> Control:
	var id: String = row["id"]
	var open: bool = _open.get(id, false)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = "%s　%s" % [row["title"], "▴" if open else "▾"]
	button.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	button.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var face := StyleBoxFlat.new()
		face.bg_color = Color(1, 1, 1, 0.06 if state == "pressed" else 0.025)
		face.set_corner_radius_all(8)
		face.content_margin_left = 32
		face.expand_margin_top = -6
		face.expand_margin_bottom = -6
		button.add_theme_stylebox_override(state, face)
	var icon := GlyphIcon.make(row["glyph"], Palette.TEXT_DIM, 20)
	icon.position = Vector2(6, (Palette.TOUCH_MIN - 20) * 0.5)
	button.add_child(icon)
	button.pressed.connect(_toggle.bind(id))
	box.add_child(button)
	if open:
		var inside := MarginContainer.new()
		inside.add_theme_constant_override("margin_left", 14)
		var lines := VBoxContainer.new()
		lines.add_theme_constant_override("separation", 6)
		inside.add_child(lines)
		for e: HistoryEvent in row["events"]:
			lines.add_child(_line(e))
		box.add_child(inside)
	return box


## Opens or closes a fold where it stands.
func _toggle(id: String) -> void:
	_open[id] = not _open.get(id, false)
	var at := _scroll.scroll_vertical
	_rebuild(true)
	_scroll.scroll_vertical = at
	await get_tree().process_frame
	_scroll.scroll_vertical = at


## A card for what the news would have headlined: what kind of thing it was, the
## name it goes by if it was given one, the line itself, what came of it in the
## same season, and — for a turning point — the way back to what it came from.
func _card(e: HistoryEvent, news: Dictionary, members: Array) -> Control:
	var major: bool = int(news["weight"]) == NewsFeed.Weight.MAJOR
	var turning := ChroniclePage.is_turning(e)
	var colour: Color = news["colour"]
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL.lerp(colour, 0.12 if major else 0.04)
	box.border_color = Color(colour, 0.7 if major else 0.85)
	box.border_width_left = 5 if major else 4
	if major:
		box.border_width_top = 1
		box.border_width_right = 1
		box.border_width_bottom = 1
	box.set_corner_radius_all(10)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	var card := _entry(e, box, news)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(rows)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(top)
	var face := _face_for(e)
	if face != &"":
		var portrait := PortraitIcon.make(face, 60)
		portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		top.add_child(portrait)
	else:
		var icon := GlyphIcon.make(news["glyph"], colour, 38 if major else 30)
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		top.add_child(icon)

	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(words)
	var given_name: String = news["name"]
	if given_name.is_empty():
		words.add_child(Palette.label(news["label"], Palette.FONT_TITLE - 2 if major else Palette.FONT_CAPTION, colour))
	else:
		words.add_child(Palette.label(news["label"], Palette.FONT_CAPTION, colour))
		words.add_child(Palette.label(given_name, Palette.FONT_TITLE, Palette.TEXT))
	var text := Palette.label(e.description, Palette.FONT_BODY + (1 if major else 0), Palette.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(text)
	if not members.is_empty():
		rows.add_child(_what_came_of_it(e, members))
	if turning and CauseThread.has_any(e):
		card.add_child(_way_back(e, colour))
	return card


## Whose face goes on a card: a person's, where the card is about what somebody
## became, wrote or was — not where it is about a war or a house.
static func _face_for(e: HistoryEvent) -> StringName:
	var personal := e.event_type in [HistoryEvent.EventType.SUCCESSION, HistoryEvent.EventType.GREATNESS,
		HistoryEvent.EventType.DEATH] or e.event_type == HistoryEvent.EventType.DOCTRINE \
		and String(e.payload.get("action", "")) == "born"
	return e.subject_person_id if personal and GameState.get_person(e.subject_person_id) != null else &""


func _what_came_of_it(e: HistoryEvent, members: Array) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size = Vector2(0, 1)
	box.add_child(rule)
	var id := "season:%d" % e.tick
	var open: bool = _open.get(id, false) or members.size() <= MEMBERS + 1
	for member: HistoryEvent in members if open else members.slice(0, MEMBERS):
		box.add_child(_line(member, true))
	if not open:
		var more := Button.new()
		more.flat = true
		more.focus_mode = Control.FOCUS_NONE
		more.alignment = HORIZONTAL_ALIGNMENT_LEFT
		more.text = "ほか%d件 ▾" % (members.size() - MEMBERS)
		more.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		more.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
		more.add_theme_color_override("font_color", Palette.TEXT_MUTED)
		more.pressed.connect(_toggle.bind(id))
		box.add_child(more)
	return box


## In the corner of the card, level with what kind of thing it was. It is touched
## over more of the card than it is written on.
func _way_back(e: HistoryEvent, colour: Color) -> Control:
	var corner := Control.new()
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.text = "ここに至るまで ›"
	button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxEmpty.new()
		box.content_margin_bottom = Palette.TOUCH_MIN - 26
		button.add_theme_stylebox_override(state, box)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, colour.lightened(0.25))
	button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	button.offset_left = -180
	button.offset_top = -3
	button.offset_bottom = button.offset_top + Palette.TOUCH_MIN
	button.offset_right = 0
	button.pressed.connect(show_causes.bind(e))
	corner.add_child(button)
	return corner


## A tap, not the end of a scroll, follows the entry to whoever it names.
func _on_entry_input(event: InputEvent, entry: Control, subject: Variant) -> void:
	if Touch.tapped(entry, event):
		entry.accept_event()
		reveal_requested.emit(subject)


# ------------------------------------------------------------- ここに至るまで

## What led to an event, oldest first, down to the event itself; and everybody it
## names, each a way onward.
func show_causes(e: HistoryEvent) -> Sheet:
	var news := ChroniclePage.news_of(e)
	var title: String = news["name"] if not String(news["name"]).is_empty() else String(news.get("label", "出来事"))
	var sheet := Sheet.open(self, "ここに至るまで", "%s　%s" % [ChronicleText.year(e.tick), title])
	var links := CauseThread.of(e)
	if links.is_empty():
		var none := Palette.label("これより前の因縁は、記録に残っていない。", Palette.FONT_BODY, Palette.TEXT_MUTED)
		sheet.body.add_child(none)
	sheet.body.add_theme_constant_override("separation", 0)
	for link in links:
		sheet.body.add_child(_step(link["event"], link["why"], sheet, false))
	sheet.body.add_child(_step(e, title, sheet, true))
	var names := _named_in(e)
	if not names.is_empty():
		var head := Palette.label("この出来事に関わった者", Palette.FONT_BODY, Palette.ACCENT)
		head.custom_minimum_size = Vector2(0, 54)
		head.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		sheet.body.add_child(head)
		for id in names:
			sheet.body.add_child(_name_button(id, sheet))
	return sheet


## One step of the way: its year, what it was to the next, and its line; with a
## thread down the side that ends at the event it all led to.
func _step(e: HistoryEvent, why: String, sheet: Sheet, last: bool) -> Control:
	var news := ChroniclePage.news_of(e)
	var look := _look_of(e)
	var colour: Color = news.get("colour", look["colour"])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var thread := Control.new()
	thread.custom_minimum_size = Vector2(36, 0)
	thread.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thread.draw.connect(func():
		thread.draw_line(Vector2(18, 0), Vector2(18, 22.0 if last else thread.size.y), Color(Palette.ACCENT, 0.35), 2.0)
		thread.draw_circle(Vector2(18, 26), 17, Color(0.085, 0.075, 0.06))
		thread.draw_arc(Vector2(18, 26), 16, 0, TAU, 32, colour, 2.0, true)
		Glyph.draw(thread, news.get("glyph", look["glyph"]), Vector2(18, 26), 18, colour))
	row.add_child(thread)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var head := Palette.label("%s　%s" % [ChronicleText.year(e.tick), why], Palette.FONT_CAPTION,
		Palette.ACCENT if last else Palette.TEXT_MUTED)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(head)
	var text := Palette.label(e.description, Palette.FONT_BODY, Palette.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(text)
	var room := Control.new()
	room.custom_minimum_size = Vector2(0, 14)
	words.add_child(room)
	row.add_child(words)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	if not last:
		row.add_child(_onward())
		row.gui_input.connect(func(event: InputEvent):
			if Touch.tapped(row, event):
				sheet.close()
				reveal_requested.emit({"tab": "chronicle", "event": e.event_id}))
	return row


## Everybody and everything an event names that can be followed.
static func _named_in(e: HistoryEvent) -> Array[StringName]:
	var out: Array[StringName] = []
	var ids: Array = [e.subject_person_id, e.subject_org_id]
	ids.append_array(e.related_person_ids)
	for key: String in ["doctrine_id", "claimant_leader_id", "claimant_org_id", "loser_id", "previous_leader_id",
			"instigator", "instigator_person", "target", "target_person", "from_house_id", "house", "polity",
			"side_a", "side_b", "victim_person_id", "accused_house_id", "last_person", "left_person"]:
		ids.append(e.payload.get(key, ""))
	if e.payload.get("war") is Dictionary:
		ids.append(e.payload["war"].get("side_a", ""))
		ids.append(e.payload["war"].get("side_b", ""))
	for raw: Variant in ids:
		var id := StringName(str(raw))
		if id != &"" and not out.has(id) and (GameState.get_person(id) != null
				or GameState.get_organization(id) != null or Doctrines.get_doctrine(id) != null):
			out.append(id)
	return out


func _name_button(id: StringName, sheet: Sheet) -> Control:
	var button := Button.new()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	var person := GameState.get_person(id)
	var org := GameState.get_organization(id)
	var mark: Control
	if person != null:
		button.text = "%s%s" % [_INDENT, person.full_name]
		mark = PortraitIcon.make(id, 48)
	elif org != null:
		button.text = "%s%s" % [_INDENT, org.formal_name()]
		mark = CrestIcon.make(id, 48) if org.kind == Organization.OrgKind.HOUSE \
			else GlyphIcon.make(KIND_GLYPHS.get(org.kind, &"seal"), Palette.for_kind(org.kind), 30)
	else:
		button.text = "%s%s" % [_INDENT, Doctrines.get_doctrine(id).name]
		mark = GlyphIcon.make(&"scroll", Palette.RELIGION, 30)
	mark.position = Vector2(4, 8)
	mark.size = Vector2(48, 48)
	mark.custom_minimum_size = Vector2(48, 48)
	button.add_child(mark)
	button.pressed.connect(func():
		sheet.close()
		reveal_requested.emit(id))
	return button


const _INDENT := "　　　 "
const KIND_GLYPHS := {
	Organization.OrgKind.GUILD: &"seal",
	Organization.OrgKind.FACTION: &"people",
	Organization.OrgKind.POLITICAL_SYSTEM: &"crown",
	Organization.OrgKind.RELIGION: &"altar",
}


# ------------------------------------------------------------------- 時代

## The way into 世界の書: the whole of this, and more, as one book.
func _book_card() -> Control:
	var button := Button.new()
	Palette.style_action(button, true)
	button.text = "世界の書をひらく　›"
	button.pressed.connect(open_book)
	return button


func open_book() -> BookReader:
	return BookReader.open(self)


## Sees to the chapters of the page, the newest first and no more in a frame than there
## is time for: one that is not there yet, or not as it is told now, gets a card made,
## and the rest are left standing. EraBook hands out the same chapter for as long as
## there is nothing to change in it, so that is what a card is held against. One that
## has still to be written has a frame to itself, and its card comes in the next.
func _add_chapters() -> void:
	var until := Time.get_ticks_usec() + int(SimClock.FRAME_BUDGET_USEC * 0.7)
	# Nothing is written before the record has been read, a little a frame too.
	if not EraBook.make_ready(until):
		return
	if is_instance_valid(_reading_back):
		_list.remove_child(_reading_back)
		_reading_back.queue_free()
	_reading_back = null
	var added := 0
	while _next_chapter >= 0:
		# The one still being written is written anew with every season; put off to the
		# next frame it might never come.
		if not EraBook.is_written(_next_chapter) and _next_chapter != EraBook.current_index():
			if added == 0:
				EraBook.chapter(_next_chapter)
			return
		var chapter := EraBook.chapter(_next_chapter)
		if not _chapter_cards.has(_next_chapter) or not is_same(_on_card[_next_chapter], chapter):
			if added > 0 and Time.get_ticks_usec() >= until:
				return
			_put_chapter(_next_chapter, chapter)
			added += 1
		_next_chapter -= 1


## A chapter's card, in its place: under the way into the book and every later one.
func _put_chapter(index: int, chapter: Dictionary) -> void:
	if _chapter_cards.has(index):
		_list.remove_child(_chapter_cards[index])
		_chapter_cards[index].queue_free()
		_chapter_cards.erase(index)
	var later := _chapter_cards.keys().filter(func(other: int) -> bool: return other > index).size()
	var card := _chapter_card(chapter)
	_list.add_child(card)
	_list.move_child(card, 1 + later)
	_chapter_cards[index] = card
	_on_card[index] = chapter


## One chapter of the history book: its number and name, the years it covers, the
## story of it, and the moments that weighed most, each of which can be followed
## to whoever it names.
func _chapter_card(chapter: Dictionary) -> Control:
	var writing: bool = not chapter["complete"]
	var card := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED if writing else Palette.PANEL
	box.border_color = Color(Palette.ACCENT, 0.7 if writing else 0.3)
	box.border_width_top = 3
	box.border_width_left = 1
	box.border_width_right = 1
	box.border_width_bottom = 1
	box.set_corner_radius_all(12)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	card.add_child(rows)

	var head := HBoxContainer.new()
	var number := Palette.label("第%d章" % chapter["number"], Palette.FONT_CAPTION, Palette.ACCENT_SOFT.lightened(0.3))
	number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(number)
	head.add_child(Palette.label("%d〜%d年%s" % [chapter["start_year"], chapter["end_year"],
		"　執筆中" if writing else ""], Palette.FONT_CAPTION, Palette.ACCENT if writing else Palette.TEXT_MUTED))
	rows.add_child(head)
	rows.add_child(Palette.label(chapter["title"], Palette.FONT_HEAD, Palette.ACCENT))

	for paragraph: String in chapter["lines"]:
		var text := Palette.label("　%s" % paragraph, Palette.FONT_BODY, Palette.TEXT)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_theme_constant_override("line_spacing", 6)
		rows.add_child(text)

	var moments: Array = chapter["moments"]
	if not moments.is_empty():
		var rule := ColorRect.new()
		rule.color = Color(Palette.ACCENT, 0.18)
		rule.custom_minimum_size = Vector2(0, 1)
		rows.add_child(rule)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 0)
	rows.add_child(list)
	for e: HistoryEvent in moments:
		list.add_child(_moment(e))

	rows.add_child(Palette.label("生まれた者 %d　世を去った者 %d" % [chapter["births"], chapter["deaths"]],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var open := Button.new()
	open.text = "この時代の転機を読む　›"
	Palette.style_action(open, false)
	# The chapter being written is on a panel of the button's own colour.
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var face := open.get_theme_stylebox(state) as StyleBoxFlat
		face.border_color = Color(Palette.ACCENT, 0.45)
		face.set_border_width_all(1)
	open.pressed.connect(_read_chapter.bind(chapter))
	rows.add_child(open)
	return card


func _moment(e: HistoryEvent) -> Control:
	var news := ChroniclePage.news_of(e)
	var colour: Color = news.get("colour", Palette.TEXT_MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var icon := GlyphIcon.make(news.get("glyph", &"scroll"), colour, 18)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.custom_minimum_size = Vector2(20, 24)
	row.add_child(icon)
	var text := Palette.label("%s　%s" % [ChronicleText.year(e.tick), EraTale.brief(e)], Palette.FONT_CAPTION,
		Palette.TEXT_MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)
	# A thought is what its line is about, not whoever headed the state that took it up.
	var subject := StringName(e.payload.get("doctrine_id", "")) if e.event_type == HistoryEvent.EventType.DOCTRINE \
		else StringName(news.get("subject", NewsFeed.subject_of(e)))
	if subject != &"":
		# A war, a rupture or a quarrel at court is what its line is about, not whoever
		# ruled the country it came to or was behind it.
		var focus: Variant = subject
		if e.payload.get("battle") is Dictionary:
			focus = {"tab": "incidents", "event": e.event_id, "war": StringName(String(e.payload["war_id"]))}
		elif e.payload.get("war") is Dictionary:
			focus = {"tab": "incidents", "event": e.event_id, "war": StringName(String(e.payload["war"].get("war_id", "")))}
		elif e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED and e.payload.has("war_id"):
			focus = {"tab": "incidents", "event": e.event_id, "war": StringName(String(e.payload["war_id"]))}
		elif e.event_type == HistoryEvent.EventType.INCIDENT or (e.event_type == HistoryEvent.EventType.INTRIGUE
				and String(e.payload.get("action", "")) == "resolve" and String(e.payload.get("outcome", "")) != "faded"):
			focus = {"tab": "incidents", "event": e.event_id}
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.custom_minimum_size.y = Palette.TOUCH_MIN
		row.gui_input.connect(_on_entry_input.bind(row, focus))
		var on := Palette.label("›", Palette.FONT_BODY, Palette.TEXT_DIM)
		on.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(on)
	return row


# ------------------------------------------------------------------- marks

## The mark and the ink for an ordinary line. Births and marriages are the
## background hum of the world and are written a little softer than changes of
## hands.
func _look_of(e: HistoryEvent) -> Dictionary:
	match e.event_type:
		HistoryEvent.EventType.BIRTH:
			return {"glyph": &"sparkle", "colour": Palette.GOOD, "ink": Palette.TEXT_MUTED}
		HistoryEvent.EventType.MARRIAGE:
			return {"glyph": &"rings", "colour": Color("d0889a"), "ink": Palette.TEXT_MUTED}
		HistoryEvent.EventType.DEATH:
			# Somebody who held a seat is written in full ink; the rest of the dead
			# belong to the hum of the year.
			var person := GameState.get_person(e.subject_person_id)
			var seated := person != null and person.ever_held_office()
			return {"glyph": &"candle", "colour": Color(Palette.DANGER, 0.8 if seated else 0.5),
				"ink": Palette.TEXT if seated else Palette.TEXT_MUTED}
		HistoryEvent.EventType.SUCCESSION:
			return {"glyph": &"crown", "colour": Palette.POLITY, "ink": Palette.TEXT}
		HistoryEvent.EventType.POWER_TRANSFER:
			if e.payload.has("war_id"):
				return {"glyph": &"swords", "colour": Palette.DANGER, "ink": Palette.TEXT}
			return {"glyph": &"banner", "colour": Palette.POLITY, "ink": Palette.TEXT}
		HistoryEvent.EventType.SCHISM:
			return {"glyph": &"split", "colour": Palette.ACCENT, "ink": Palette.TEXT}
		HistoryEvent.EventType.FOUNDING:
			return {"glyph": &"seal", "colour": Palette.GUILD, "ink": Palette.TEXT}
		HistoryEvent.EventType.DISSOLVED:
			return {"glyph": &"banner", "colour": Palette.TEXT_MUTED, "ink": Palette.TEXT}
		HistoryEvent.EventType.INCIDENT:
			return {"glyph": &"flame", "colour": Palette.DANGER, "ink": Palette.TEXT}
		HistoryEvent.EventType.DISASTER_OCCURRED:
			return {"glyph": &"drought", "colour": Palette.HOUSE, "ink": Palette.TEXT}
		HistoryEvent.EventType.CONFLICT_DECLARED, HistoryEvent.EventType.CONFLICT_RESOLVED:
			return {"glyph": &"swords", "colour": Palette.DANGER, "ink": Palette.TEXT}
		HistoryEvent.EventType.GREATNESS:
			return {"glyph": &"laurel", "colour": Palette.ACCENT, "ink": Palette.TEXT}
		HistoryEvent.EventType.DEED:
			return Glyph.deed_look(e.payload).merged({"ink": Palette.TEXT})
		HistoryEvent.EventType.OFFICE:
			return {"glyph": &"seal", "colour": Palette.POLITY, "ink": Palette.TEXT_MUTED}
		HistoryEvent.EventType.DOCTRINE:
			var born := String(e.payload.get("action", "")) in ["born", "adopted"]
			return {"glyph": &"scroll", "colour": Palette.RELIGION if born else Palette.TEXT_DIM,
				"ink": Palette.TEXT if born else Palette.TEXT_MUTED}
		HistoryEvent.EventType.INTRIGUE:
			var decided := String(e.payload.get("outcome", "")) in ["won", "backfired"]
			return {"glyph": &"dagger", "colour": Palette.DANGER if decided else Palette.HOUSE,
				"ink": Palette.TEXT if decided else Palette.TEXT_MUTED}
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			# A house's rank moving is written as a shift in what it stands for.
			if e.payload.has("to_tier"):
				var risen: bool = int(e.payload["to_tier"]) > int(e.payload.get("from_tier", 0))
				return {"glyph": &"seal", "colour": Palette.ACCENT if risen else Palette.TEXT_DIM,
					"ink": Palette.TEXT}
			return {"glyph": &"scroll", "colour": Palette.RELIGION, "ink": Palette.TEXT}
	return {"glyph": &"scroll", "colour": Palette.TEXT_DIM, "ink": Palette.TEXT_MUTED}

extends Control

## The god's desk: everything the player can actually do, in four pages.
##
## Note what is not here: no way to name a ruler, back a faction, or force a
## split. Whatever the society does with any of this, it decides on its own.
##
## 神託 is the reason to touch any of it. The god foretells what the world will do,
## then steers toward it with the dials of 世界の理 and the calamities of 災厄と恵み;
## a prophecy that comes true pays out in might, and calamities cost might. So
## the prophecies that are running stay pinned over those two pages, the tools
## that would serve one say so, and a tap on a lever goes from the one to the
## other. The fourth page keeps what has been witnessed, and the settings.

## Asks the shell to open whoever or whatever a prophecy names: an id for the
## family tree, or a focus as ObservationShell.reveal takes it for a place.
signal reveal_requested(target: Variant)

const ORACLE := "神託"
const DIALS := "世界の理"
const CALAMITIES := "災厄と恵み"
const RECORDS := "史録と設定"
const PAGES := [ORACLE, DIALS, CALAMITIES, RECORDS]

## How long a calamity card waits for the second tap that confirms it.
const ARM_SECONDS := 5.0
const PILLS_BOTTOM := 8.0 + Palette.TOUCH_MIN

var page := ORACLE

var _pages: Dictionary = {}
var _pills: Dictionary = {}
## Where each page was left, so coming back to one is coming back to it.
var _left_at: Dictionary = {}
var _strip: ProphecyStrip
var _dials: Array[DialCard] = []
var _sliders: Array[HSlider] = []
var _cards: Dictionary = {}
var _armed: StringName = &""
var _armed_left := 0.0
var _oracle_box: VBoxContainer
var _feats_title: Label
var _feats_latest: Label
var _settings: GodSettings
var _sheet: Sheet
## The sheet of offers while it is up, what it shows, and whether that changed
## under the reader: the years go on while the god makes up its mind.
var _offers_sheet: Sheet
var _shown: Array = []
var _offers_moved := false
## The offer opened in the sheet, and the term chosen on it.
var _open_offer := -1
var _open_term := ProphecyBook.Term.PLAIN
## Something changed while a finger was down: the cards are not taken from under it.
var _stale := false

@onready var _scroll: ScrollContainer = $Scroll
@onready var _rows: VBoxContainer = $Scroll/Rows


func _ready() -> void:
	_build_pills()
	_strip = ProphecyStrip.new()
	_strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_strip.offset_left = 12
	_strip.offset_right = -12
	_strip.offset_top = PILLS_BOTTOM + 8
	_strip.pressed.connect(open_page.bind(ORACLE))
	_strip.resized.connect(_place_scroll)
	add_child(_strip)
	for title: String in PAGES:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_rows.add_child(box)
		_pages[title] = box
	_build_oracle(_pages[ORACLE])
	_build_dials(_pages[DIALS])
	_build_calamities(_pages[CALAMITIES])
	_build_records(_pages[RECORDS])

	EventBus.game_loaded.connect(_sync)
	EventBus.world_reset.connect(_sync)
	EventBus.power_recalculated.connect(func(_t): if is_visible_in_tree(): _sync())
	Oracle.might_changed.connect(func(_v): if is_visible_in_tree(): _sync_calamities())
	Oracle.prophecies_changed.connect(func(): if is_visible_in_tree(): _sync())
	Oracle.feat_unlocked.connect(func(_f): _sync_feats())
	open_page(ORACLE)


func on_shown() -> void:
	_sync()


## The shell's way of showing one thing: {"prophecy": id} opens its story.
func focus_on(focus: Dictionary) -> void:
	if not focus.has("prophecy"):
		return
	open_page(ORACLE)
	for p: Dictionary in Oracle.record:
		if int(p.get("id", -1)) == int(focus["prophecy"]):
			_open_tale(p)
			return


func _process(delta: float) -> void:
	if _stale and not _held():
		_sync()
	if _armed == &"":
		return
	_armed_left -= delta
	if _armed_left <= 0.0:
		_disarm()
		return
	(_cards[_armed]["card"] as CalamityCard).burn(_armed_left / ARM_SECONDS)


func _held() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


# ------------------------------------------------------------------- pages

func _build_pills() -> void:
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_TOP_WIDE)
	row.offset_left = 12
	row.offset_right = -12
	row.offset_top = 8
	row.offset_bottom = PILLS_BOTTOM
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	for title: String in PAGES:
		var pill := Button.new()
		pill.text = title
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		pill.pressed.connect(open_page.bind(title))
		row.add_child(pill)
		_pills[title] = pill


func open_page(title: String) -> void:
	if title != page:
		_left_at[page] = _scroll.scroll_vertical
		_disarm()
	page = title
	for name: String in PAGES:
		(_pages[name] as Control).visible = name == title
		Palette.style_chip(_pills[name], name == title)
	_strip.visible = title in [DIALS, CALAMITIES]
	_place_scroll()
	_sync()
	_scroll.set_deferred("scroll_vertical", int(_left_at.get(title, 0)))


func _place_scroll() -> void:
	_scroll.offset_top = PILLS_BOTTOM + 8.0 + (_strip.size.y + 8.0 if _strip.visible else 0.0)


## Only the page that is open is brought up to date; the others are when opened.
func _sync() -> void:
	if _held() and is_visible_in_tree():
		_stale = true
		return
	_stale = false
	if _strip.visible:
		_strip.sync()
	match page:
		ORACLE:
			_sync_oracle()
		DIALS:
			for card in _dials:
				card.sync(Oracle.prophecies)
		CALAMITIES:
			_sync_calamities()
		RECORDS:
			_sync_feats()
			_settings.sync()
	if is_instance_valid(_offers_sheet) and _offers_sheet.is_in_group(Sheet.GROUP):
		_refresh_offers()


static func _heading(title: String, note: String = "") -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(Palette.label(title, Palette.FONT_TITLE, Palette.TEXT))
	if not note.is_empty():
		box.add_child(ProphecyCard._wrapped(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return box


# ---------------------------------------------------------------- prophecy

func _build_oracle(into: VBoxContainer) -> void:
	into.add_child(MightRow.make(true))
	_oracle_box = VBoxContainer.new()
	_oracle_box.add_theme_constant_override("separation", 12)
	into.add_child(_oracle_box)


func _sync_oracle() -> void:
	for child in _oracle_box.get_children():
		_oracle_box.remove_child(child)
		child.queue_free()
	var tick := SimClock.current_tick
	if Oracle.chain > 0:
		_oracle_box.add_child(_chain_row())
	for p: Dictionary in Oracle.prophecies:
		_oracle_box.add_child(ProphecyCard.active(p, tick, _go_to_lever, _follow))
	if Oracle.prophecies.is_empty():
		_oracle_box.add_child(ProphecyCard._wrapped(
			"未来をひとつ告げ、理と災厄で世をそちらへ傾ける。成就すれば神威を授かる。",
			Palette.FONT_BODY, Palette.TEXT_MUTED))
	if Oracle.prophecies.size() < Oracle.MAX_ACTIVE:
		var speak := Button.new()
		speak.text = "神託を下す　（%d / %d）" % [Oracle.prophecies.size(), Oracle.MAX_ACTIVE]
		Palette.style_action(speak, Oracle.prophecies.is_empty())
		speak.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		speak.pressed.connect(_open_offers)
		_oracle_box.add_child(speak)
	if Oracle.record.is_empty():
		return
	# The last one settled, and the way to all of them.
	_oracle_box.add_child(_heading("預言書"))
	var last: Dictionary = Oracle.record.back()
	_oracle_box.add_child(ProphecyCard.past(last, _open_tale.bind(last)))
	var kept := Oracle.fulfilled_count()
	var book := Button.new()
	book.text = "すべて読む　（成就 %d・外れ %d）" % [kept, Oracle.record.size() - kept]
	Palette.style_action(book, false)
	book.pressed.connect(func(): _put_up(ProphecySheets.open_book(self, _follow)))
	_oracle_box.add_child(book)


## 連なり: beads on a string, as many as count toward the next reward.
func _chain_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var beads := Control.new()
	beads.custom_minimum_size = Vector2(24 * Oracle.CHAIN_COUNTS, 32)
	beads.draw.connect(func():
		var y := beads.size.y * 0.5
		beads.draw_line(Vector2(8, y), Vector2(beads.size.x - 8, y), Color(Palette.ACCENT, 0.5), 2.0)
		for i in Oracle.CHAIN_COUNTS:
			var at := Vector2(12 + 24 * i, y)
			beads.draw_circle(at, 8.0, Palette.ACCENT if i < Oracle.chain else Palette.BG, true, -1.0, true)
			beads.draw_arc(at, 8.0, 0, TAU, 24, Palette.ACCENT, 1.5, true))
	row.add_child(beads)
	var words := ProphecyCard._wrapped("連なり %d　次の成就は神威 %d%%増し。破られた誓いか、急いで外した神託が、これを断つ。"
		% [Oracle.chain, roundi(Oracle.chain_bonus() * 100.0)], Palette.FONT_CAPTION, Palette.TEXT)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(words)
	return row


func _put_up(sheet: Sheet) -> void:
	if is_instance_valid(_sheet):
		_sheet.close()
	_sheet = sheet


func _open_tale(p: Dictionary) -> void:
	_put_up(ProphecySheets.open_tale(self, p, _follow))


func _open_offers() -> void:
	_open_offer = -1
	_open_term = ProphecyBook.Term.PLAIN
	_offers_moved = false
	_put_up(Sheet.open(self, "神託を下す", "ひとつ選び、期限を決めて告げる。誓えば、賭けになる。"))
	_offers_sheet = _sheet
	_fill_offers()


## The same sheet as the world now stands. The offer that was open stays open if
## it is still there to be made.
func _refresh_offers() -> void:
	var opened: Dictionary = _shown[_open_offer] if _open_offer >= 0 and _open_offer < _shown.size() else {}
	var offers := Oracle.current_offers()
	if offers != _shown:
		_offers_moved = true
		_open_offer = offers.find(opened)
		if _open_offer < 0:
			_open_term = ProphecyBook.Term.PLAIN
	if _open_offer >= 0 and not ProphecyBook.terms(offers[_open_offer], SimClock.current_tick).has(_open_term):
		_open_term = ProphecyBook.Term.PLAIN
	_fill_offers()


func _fill_offers() -> void:
	if not is_instance_valid(_sheet):
		return
	_sheet.clear()
	var tick := SimClock.current_tick
	var offers := Oracle.current_offers()
	_shown = offers.duplicate()
	if _offers_moved:
		_sheet.body.add_child(ProphecyCard._wrapped("時が流れ、告げられる未来が改まった。",
			Palette.FONT_BODY, Palette.ACCENT))
	for i in offers.size():
		var open := i == _open_offer
		_sheet.body.add_child(ProphecyCard.offer(offers[i], tick, open,
			_open_term if open else ProphecyBook.Term.PLAIN,
			_choose.bind(i, ProphecyBook.Term.PLAIN), func(term: int): _choose(i, term), _speak.bind(offers[i]), _follow))
	if offers.is_empty():
		_sheet.body.add_child(ProphecyCard._wrapped("いまの世に告げられる未来は見当たらない。時を進めてまた来よう。",
			Palette.FONT_BODY, Palette.TEXT_MUTED))
	var reroll := Button.new()
	var price := 0 if Oracle.free_mode() else int(Oracle.REROLL_COST)
	reroll.text = "別の未来を見る　（神威 %d）" % price
	Palette.style_action(reroll, false)
	reroll.disabled = Oracle.might < float(price)
	reroll.pressed.connect(func():
		# The oracle says it has new ones, and the sheet is filled again; that the
		# god asked for them needs no telling.
		if Oracle.reroll():
			_offers_moved = false
			_open_offer = -1
			_fill_offers())
	_sheet.body.add_child(reroll)
	# What has been foretold already, so the next one is chosen beside it.
	if not Oracle.prophecies.is_empty():
		_sheet.body.add_child(Palette.label("いま告げている神託", Palette.FONT_CAPTION, Palette.TEXT_MUTED))
		for p: Dictionary in Oracle.prophecies:
			_sheet.body.add_child(ProphecyStrip.line_for(p))


func _choose(index: int, term: int) -> void:
	_open_offer = index
	_open_term = term
	_offers_moved = false
	_fill_offers()


func _speak(sworn: bool, offer: Dictionary) -> void:
	var sheet := _offers_sheet
	_offers_sheet = null
	if Oracle.declare(Oracle.offers.find(offer), sworn, _open_term):
		if is_instance_valid(sheet):
			sheet.close()
	else:
		_offers_sheet = sheet
	_sync()


func _follow(id: StringName) -> void:
	# A story opened over the book: neither stays behind when the reader goes.
	for node in get_children():
		if node is Sheet:
			(node as Sheet).close()
	if GameState.world.settlements.has(id):
		reveal_requested.emit({"tab": "map", "settlement": id})
	else:
		reveal_requested.emit(id)


## From a prophecy to the tool that would serve it.
func _go_to_lever(lever: Dictionary) -> void:
	# What is called down on one place is called from that place's own sheet.
	if lever.has("place"):
		_follow(lever["place"])
		return
	var card: Control
	if lever["kind"] == Levers.DIAL:
		open_page(DIALS)
		for dial in _dials:
			if dial.dial["id"] == lever["id"]:
				card = dial
	else:
		open_page(CALAMITIES)
		card = _cards.get(lever["id"], {}).get("card")
	if card == null:
		return
	# Once the page has been laid out.
	await get_tree().process_frame
	await get_tree().process_frame
	_scroll.ensure_control_visible(card)
	_flash(card)


# ------------------------------------------------------------------- dials

func _build_dials(into: VBoxContainer) -> void:
	into.add_child(ProphecyCard._wrapped("つまみを左右になぞるか、－＋で動かす。白い線が平年。",
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	for i in DialCard.DIALS.size():
		var card := DialCard.make(i)
		card.turned.connect(_on_dial_changed.bind(i))
		card.follow_requested.connect(_follow)
		into.add_child(card)
		_dials.append(card)
		_sliders.append(card.slider)


func _on_dial_changed(value: float, index: int) -> void:
	GodPowerAPI.call(DialCard.DIALS[index]["set"], value)


# -------------------------------------------------------------- calamities

func _build_calamities(into: VBoxContainer) -> void:
	into.add_child(MightRow.make(false))
	for good: bool in [true, false]:
		into.add_child(_heading("恵み" if good else "災厄",
			"札に触れ、もう一度押すと下る。世界全体に及ぶ。一つの地だけに下すなら、地図でその地を開く。" if good else ""))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		for definition in GodPowerAPI.available_disasters():
			if definition.is_benevolent == good:
				grid.add_child(_calamity_card(definition))
		into.add_child(grid)


func _calamity_card(definition: DisasterDefinition) -> Control:
	var card := CalamityCard.make(definition)
	card.gui_input.connect(_on_card_input.bind(card, definition))
	_cards[definition.definition_id] = {"card": card}
	return card


func _sync_calamities() -> void:
	if page != CALAMITIES:
		return
	for id: StringName in _cards:
		_sync_card(id)


func _sync_card(id: StringName) -> void:
	(_cards[id]["card"] as CalamityCard).sync(_armed == id, Oracle.prophecies)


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
		(card as CalamityCard).burn(1.0)
		return
	_disarm()
	if not Oracle.call_down(id):
		_refuse(card)
		return
	_flash(card)
	_sync_card(id)


## Too little might: the card shakes its head.
func _refuse(card: Control) -> void:
	var start := card.position.x
	var tween := card.create_tween()
	for offset: float in [-8.0, 8.0, -5.0, 5.0, 0.0]:
		tween.tween_property(card, "position:x", start + offset, 0.05)


func _disarm() -> void:
	var was := _armed
	_armed = &""
	if was != &"" and _cards.has(was):
		_sync_card(was)


func _flash(card: Control) -> void:
	var tween := card.create_tween()
	card.modulate = Color(1.8, 1.6, 1.2)
	tween.tween_property(card, "modulate", Color.WHITE, 0.6)


# --------------------------------------------------- the record, the settings

func _build_records(into: VBoxContainer) -> void:
	into.add_child(_heading("史録"))
	into.add_child(_feats_card())
	into.add_child(_heading("設定"))
	_settings = GodSettings.new()
	_settings.rules_changed.connect(_sync)
	_settings.display_changed.connect(_ask_shell.bind(&"notify_display_changed"))
	_settings.asked.connect(_ask_shell)
	into.add_child(_settings)
	into.add_child(ProphecyCard._wrapped("神が触れられるのは世界だけであり、人の営みではない。誰が王となり、どの組織が興り、どこで袂を分かつかは、すべて人の側が決める。",
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))


func _feats_card() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = Palette.TOUCH_MIN
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", ProphecyCard.frame(Palette.ACCENT, 0.0, 0.5))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	var icon := GlyphIcon.make(&"scroll", Palette.ACCENT, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	row.add_child(words)
	_feats_title = Palette.label("", Palette.FONT_BODY + 1, Palette.TEXT)
	words.add_child(_feats_title)
	_feats_latest = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	words.add_child(_feats_latest)
	row.add_child(Palette.label("›", Palette.FONT_HEAD, Palette.ACCENT))
	card.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(card, event):
			_put_up(FeatsSheet.open(self)))
	return card


func _sync_feats() -> void:
	var seen := Oracle.unlocked_count()
	_feats_title.text = "%s　——　見届けたもの %d / %d" % [Feats.rank_name(seen), seen, Feats.ALL.size()]
	var latest := Oracle.latest_feat()
	_feats_latest.text = "いちばん新しいのは「%s」" % latest["title"] if not latest.is_empty() \
		else "世に起きたことを見届けると、ここに残る。"


## Asks for a world, for the shelf, or for the screen to be laid out afresh,
## rather than reaching for any of them: they belong to main, not to a screen.
func _ask_shell(what: StringName) -> void:
	var shell := get_parent()
	while shell != null and not shell.has_method(what):
		shell = shell.get_parent()
	if shell != null:
		shell.call(what)

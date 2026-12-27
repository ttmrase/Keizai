extends Control

## The navigation shell: a status strip that is always visible, one screen at a
## time, and a bottom dock to move between them.
##
## Nothing in here writes simulation state. Screens read GameState and listen to
## EventBus; the only outward action available anywhere in the UI is through
## GodPowerAPI, on the god-power screen.

signal new_world_requested
## The reader wants to see the other worlds.
signal shelf_requested
## The reader changed how the screen is arranged (bars hidden, margins widened).
signal display_changed

const TABS := [
	{"id": "map", "label": "世界", "glyph": &"map", "scene": "res://ui/screens/WorldMapView.tscn"},
	{"id": "chronicle", "label": "年代記", "glyph": &"scroll", "scene": "res://ui/screens/ChronicleView.tscn"},
	{"id": "lineage", "label": "系譜", "glyph": &"tree", "scene": "res://ui/screens/LineageView.tscn"},
	{"id": "relations", "label": "関係", "glyph": &"web", "scene": "res://ui/screens/RelationsView.tscn"},
	{"id": "incidents", "label": "事件", "glyph": &"flame", "scene": "res://ui/screens/IncidentsView.tscn"},
	{"id": "power", "label": "勢力", "glyph": &"bars", "scene": "res://ui/screens/PowerDashboard.tscn"},
	{"id": "god", "label": "神の力", "glyph": &"sun", "scene": "res://ui/screens/GodPowerPanel.tscn"},
]

## A rupture this close is worth a mark on its tab.
const BADGE_PRESSURE := 0.75
## How many follows can be walked back. Nobody retraces more; a list that only
## grew would be a slow leak in a game left running.
const TRAIL_MAX := 12
## The keys of a focus that name a thing rather than a screen (see `reveal`).
const SUBJECT_KEYS: Array[String] = ["person", "org", "doctrine", "settlement", "war", "event"]
## Under the title, how long before the first page's scripts are read in, and from
## one page's to the next: the title has risen by then, and a tap on it is answered
## in between. No longer than that takes, because whoever goes straight on has only
## what was read by then.
const FIRST_PAGE_AFTER := 0.6
const NEXT_PAGE_AFTER := 0.1

var _screens: Dictionary = {}
var _current_id: String = ""
var _news: NewsFeed
var _fx: FxLayer
var _help: Sheet
var _seek: SeekOverlay
var _back_chip: ReturnChip
var _exit: ExitPrompt
## Where the reader was before each thing they followed, oldest first. Each is a
## focus as `reveal` takes it, or only `{tab}` when the screen could not say more.
var _trail: Array[Dictionary] = []
## What the last follow arrived at, while the reader is still looking at it.
var _arrived: Dictionary = {}
## Whether everything the pages are written from has been read, in this world.
var _record_read := false
## tab id -> its scene, once it has been read in, by a tap or before one.
var _read_in: Dictionary[String, PackedScene] = {}
var _next_page_in := FIRST_PAGE_AFTER

@onready var _root: Control = $Root
@onready var _status: Control = $Root/StatusBar
@onready var _screen_host: Control = $Root/ScreenHost
@onready var _news_bar: NewsBar = $Root/NewsBar
@onready var _dock: HBoxContainer = $Root/Dock


func _ready() -> void:
	# Every list on every screen lets a swipe reach its scroll, whichever control
	# the finger happened to land on. Screens are built later, as they are first
	# opened, so this watches for them rather than walking them now.
	if not get_tree().node_added.is_connected(Touch.let_swipes_through):
		get_tree().node_added.connect(Touch.let_swipes_through)
	_build_dock()
	_status.speed_changed.connect(_on_speed_changed)
	_status.oracle_requested.connect(func(): reveal({"tab": "god"}))
	_status.help_requested.connect(show_help)
	# Ruptures take the screen wherever the reader is; headlines go to the bar
	# above the dock, which covers nothing.
	_news = NewsFeed.new()
	_screen_host.add_child(_news)
	_news.follow_requested.connect(reveal)
	_news.headline.connect(_news_bar.push)
	_news_bar.followed.connect(_news.follow)
	_news_bar.history_requested.connect(func():
		WatchSheet.open(self, &"memory" if not Watchlist.unread.is_empty() else &"news"))
	_back_chip = ReturnChip.new()
	_root.add_child(_back_chip)
	_root.move_child(_back_chip, _screen_host.get_index())
	_back_chip.pressed.connect(step_back)
	_seek = SeekOverlay.new()
	add_child(_seek)
	_seek.target_chosen.connect(begin_seek)
	_news.passed.connect(_seek.show_headline)
	_news.seek_again.connect(begin_seek)
	_news_bar.skip_requested.connect(begin_seek)
	_news_bar.skip_options_requested.connect(show_seek_options)
	EventBus.seek_changed.connect(_on_seek_changed)
	EventBus.world_reset.connect(_forget_trail)
	EventBus.game_loaded.connect(_forget_trail)
	EventBus.world_reset.connect(_read_again)
	EventBus.game_loaded.connect(_read_again)
	_build_fx()
	show_tab("map")


## The moments worth a second of light: what the god foretold coming true, what
## the god called down landing, and the ruptures a history is remembered by.
func _build_fx() -> void:
	_fx = FxLayer.new()
	add_child(_fx)
	_fx.shake_target = _root
	Oracle.prophecy_resolved.connect(func(p: Dictionary):
		if p["state"] == "fulfilled":
			_fx.wash(Palette.ACCENT, 0.3, 1.0)
			_fx.burst(Palette.ACCENT, &"sun")
			_fx.rise("神威 +%d" % ProphecyTale.paid(p), Palette.ACCENT, _status.might_anchor()))
	Oracle.feat_unlocked.connect(func(_feat: Dictionary):
		if SimClock.seeking:
			return
		_fx.burst(Palette.ACCENT, &"scroll", _news_bar.global_position - global_position
			+ Vector2(32, NewsBar.HEIGHT * 0.5), 0.3))
	_news.chapter_closed.connect(func(chapter: Dictionary):
		if is_visible_in_tree() and not SimClock.seeking:
			_fx.caption("第%d章　%d〜%d年　閉幕" % [chapter["number"], chapter["start_year"],
				chapter["end_year"]], chapter["title"]))
	EventBus.world_reset.connect(func():
		if is_visible_in_tree():
			_fx.caption("0年", "新しい世界が興った"))
	_news.rupture.connect(func(item: Dictionary):
		if item.get("label", "") != "神託成就":
			_fx.wash(item["colour"], 0.38, 0.9)
			_fx.quake(0.4, 8.0))
	_news.farewell_shown.connect(func(_item: Dictionary):
		# Not over a sheet the card has come up behind.
		if get_tree().get_nodes_in_group(Sheet.GROUP).is_empty():
			_fx.hush())
	EventBus.event_recorded.connect(func(e: HistoryEvent):
		# Running ahead, the card at the end says what happened; a century of
		# washes and captions fired at once would say nothing.
		if SimClock.seeking:
			return
		# Somebody enters the histories: a light, their name across the screen,
		# and the clock left running.
		if e.event_type == HistoryEvent.EventType.GREATNESS and is_visible_in_tree():
			var who := GameState.get_person(e.subject_person_id)
			_fx.burst(Palette.ACCENT, &"laurel", Vector2(-1, -1), 0.7)
			_fx.caption("偉人　%s" % Greatness.field_label(String(e.payload.get("field", ""))),
				"%s「%s」" % [who.full_name if who != null else "", e.payload.get("title", "")])
			return
		if e.event_type != HistoryEvent.EventType.DISASTER_OCCURRED or not is_visible_in_tree():
			return
		var def := ContentRegistry.get_disaster(StringName(e.payload.get("definition_id", "")))
		if def == null:
			return
		var colour := Palette.GOOD if def.is_benevolent else Palette.DANGER
		# Laid on one place, it is that place's business: the map shows where, and
		# the whole sky does not turn for it.
		if e.payload.has("target_settlement_id"):
			_fx.wash(colour, 0.12, 0.6)
			return
		_fx.wash(colour, 0.3, 0.9)
		_fx.omen(Glyph.DISASTER_GLYPHS.get(def.definition_id, &"sun"), colour)
		if not def.is_benevolent:
			_fx.quake(0.3, 5.0))


## 「この画面の読み方」for whichever screen is open.
func show_help() -> void:
	if _help != null and is_instance_valid(_help) and _help.is_in_group(Sheet.GROUP):
		_help.close()
		return
	_help = HelpSheet.open(self, _current_id)
	move_child(_fx, get_child_count() - 1)


# ------------------------------------------------------- ready before it is asked

## A long world just opened has a third of a second of record behind it that no page
## has read, and each page a good part of a second of scripts; left to the first tap
## on a tab, both are a screen standing still. The record is read here a few
## milliseconds a frame, by the same readers the pages use, so nothing is known any
## differently for it; the scripts can only be read a page at a time, which is done
## where nobody is waiting on a frame.
func _process(delta: float) -> void:
	if not _record_read and not SimClock.seeking:
		var until := Time.get_ticks_usec() + int(SimClock.FRAME_BUDGET_USEC * 0.3)
		_record_read = EraBook.make_ready(until) and ChroniclePage.read_on(until)
	if not is_visible_in_tree():
		_read_a_page_in(delta)


func _read_again() -> void:
	_record_read = false


## Under the title, and not while it is being touched or has a sheet over it.
func _read_a_page_in(delta: float) -> void:
	if _read_in.size() == TABS.size() or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			or not get_tree().get_nodes_in_group(Sheet.GROUP).is_empty():
		return
	# The frame a page was read in is a long one, and is not the pause after it: a few
	# are drawn, and a tap that came meanwhile answered, before the next.
	_next_page_in -= minf(delta, NEXT_PAGE_AFTER * 0.25)
	if _next_page_in > 0.0:
		return
	_next_page_in = NEXT_PAGE_AFTER
	for tab: Dictionary in TABS:
		if not _read_in.has(tab["id"]):
			_scene_of(tab)
			return


func _scene_of(tab: Dictionary) -> PackedScene:
	if not _read_in.has(tab["id"]):
		_read_in[tab["id"]] = load(tab["scene"])
	return _read_in[tab["id"]]


func current_tab() -> String:
	return _current_id


func _build_dock() -> void:
	for tab in TABS:
		var button := DockButton.new()
		button.glyph = tab["glyph"]
		button.caption = tab["label"]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 68)
		button.pressed.connect(_on_dock.bind(tab["id"]))
		_dock.add_child(button)
	EventBus.power_recalculated.connect(_on_recalculated)
	Oracle.prophecies_changed.connect(_sync_oracle_badge)
	_sync_oracle_badge()


## The incidents tab carries a mark while any rupture stands close, so the
## pressure can be noticed from anywhere rather than only by going to look.
func _on_recalculated(tick: int) -> void:
	# The power screen's memory of who has been rising is kept here, where it
	# is fed whichever screen happens to be open.
	PowerHistory.sample(tick)
	# The marks on the dock cannot be seen while the clock runs ahead.
	if not SimClock.seeking:
		_sync_badges()


func _sync_badges() -> void:
	var close := _is_a_rupture_near()
	for i in TABS.size():
		if TABS[i]["id"] == "incidents":
			(_dock.get_child(i) as DockButton).badge = close
	_sync_oracle_badge()


## What is ripe but barred may stay so for decades, and marks nothing.
static func _is_a_rupture_near() -> bool:
	return Incidents.pressures().any(func(entry: Dictionary) -> bool:
		return float(entry["ready"]) >= BADGE_PRESSURE and entry["barred"] == "")


## The god's tab carries a gold mark while no future has been spoken: the one
## thing in the game that waits on the reader.
func _sync_oracle_badge() -> void:
	for i in TABS.size():
		if TABS[i]["id"] == "god":
			var button := _dock.get_child(i) as DockButton
			button.badge_colour = Palette.ACCENT
			button.badge = Oracle.prophecies.is_empty()


func show_tab(id: String) -> void:
	if id == _current_id:
		_sync_dock()
		return
	_current_id = id
	_close_screen_sheets()

	for child in _screen_host.get_children():
		child.visible = false

	if not _screens.has(id):
		for tab in TABS:
			if tab["id"] == id:
				var screen: Control = _scene_of(tab).instantiate()
				screen.set_anchors_preset(Control.PRESET_FULL_RECT)
				if screen.has_signal("reveal_requested"):
					screen.reveal_requested.connect(reveal)
				if screen.has_signal("tab_requested"):
					screen.tab_requested.connect(func(tab_id: String): reveal({"tab": tab_id}))
				_screen_host.add_child(screen)
				_screens[id] = screen
				break
	var active: Control = _screens.get(id)
	if active != null:
		active.visible = true
		if active.has_method("on_shown"):
			active.on_shown()
	if _news != null:
		_news.visible = true
		_screen_host.move_child(_news, _screen_host.get_child_count() - 1)
	_sync_dock()


# ------------------------------------------------- following, and coming back

## Goes to whatever a headline, a portent or a button names, and remembers where
## the reader was. `target` is a focus, or the bare id of a person, organization
## or doctrine, which is opened in the family tree.
##
## A focus is a Dictionary with a screen and any of the things a screen might
## show; every key is optional:
##   tab         String      an id out of TABS; "lineage" if it is missing
##   org         StringName  a house, guild, faction, state or faith
##   person      StringName
##   doctrine    StringName
##   settlement  StringName  a town on the map
##   event       StringName  the HistoryEvent it is about
##   war         StringName  a WarState's war_id
##   prophecy    int         a settled prophecy's id, for the god's own screen
##
## The screen gets it through two methods, neither of which it has to have:
##   focus_on(focus: Dictionary) -> void     show this. Called a frame after the
##       screen is shown, when it has its size. Keys it does not know, and ids
##       that no longer exist, are to be ignored rather than complained of.
##   current_focus() -> Dictionary           what it is showing now, in the same
##       keys (`tab` is filled in here), so that coming back restores it. {} if
##       nothing in particular.
## And one for the back button:
##   go_back(keep_record: bool) -> bool      close the topmost thing of its own
##       that is open (a list, a picker, a detail panel); false if there was
##       none. With `keep_record`, the record of what `current_focus` names is
##       what the reader followed something to, and is not to be closed: the
##       shell steps back from it instead. Anything lying over it still is.
func reveal(target: Variant) -> void:
	var focus := _as_focus(target)
	var from := _here()
	# From a screen to itself is only a step if it leads from one thing to
	# another; otherwise the way back would lead to where the reader stands.
	if focus["tab"] != _current_id or (_names_something(from) and _names_something(focus)
			and not _same_subject(from, focus)):
		_trail.append(from)
		if _trail.size() > TRAIL_MAX:
			_trail.pop_front()
	_arrived = focus
	await _go(focus)


## Back to where the last follow was made from. False if nothing was followed.
func step_back() -> bool:
	if _trail.is_empty():
		return false
	var focus: Dictionary = _trail.pop_back()
	_arrived = focus
	_go(focus)
	return true


func _go(focus: Dictionary) -> void:
	show_tab(focus["tab"])
	# Once the screen has changed: how the way back is named depends on whether
	# it leads off the screen now open.
	_sync_back_chip()
	if focus.size() <= 1:
		return
	# The screen is given a frame to take its size first, because it centres on
	# what it opens.
	await get_tree().process_frame
	var screen: Control = _screens.get(focus["tab"])
	if screen == null or _current_id != focus["tab"]:
		return
	# Not the sheets the screen opens for what it is being given now.
	var over := _screen_sheets()
	var before := _here()
	if screen.has_method("focus_on"):
		screen.focus_on(focus)
	elif screen.has_method("reveal"):
		var id := _who_or_what(focus)
		if id != &"":
			screen.reveal(id)
	if not _is_still_there(before, _here(), focus):
		for sheet in over:
			sheet.close()


func _as_focus(target: Variant) -> Dictionary:
	if target is Dictionary:
		var focus: Dictionary = (target as Dictionary).duplicate()
		if String(focus.get("tab", "")).is_empty():
			focus["tab"] = "lineage"
		return focus
	var id := StringName(target)
	var key := "org"
	if Doctrines.get_doctrine(id) != null:
		key = "doctrine"
	elif GameState.get_person(id) != null:
		key = "person"
	return {"tab": "lineage", key: id}


## Where the reader is standing, as a focus to come back to.
func _here() -> Dictionary:
	var out := {}
	var screen: Control = _screens.get(_current_id)
	if screen != null and screen.has_method("current_focus"):
		out = screen.current_focus()
	out["tab"] = _current_id
	return out


## The one id the family tree can open, for a screen that takes no focus.
static func _who_or_what(focus: Dictionary) -> StringName:
	for key: String in ["person", "org", "doctrine"]:
		if focus.has(key):
			return StringName(focus[key])
	return &""


static func _names_something(focus: Dictionary) -> bool:
	return SUBJECT_KEYS.any(func(key: String): return focus.has(key))


## Whether two focuses are about the same thing. A headline knows more of its
## event than a screen says of itself (the war, and also the battle and the
## town), so they are held against each other by the keys both have; with none in
## common they are about different things.
static func _same_subject(a: Dictionary, b: Dictionary) -> bool:
	var shared := false
	for key: String in SUBJECT_KEYS:
		if a.has(key) and b.has(key):
			if String(a[key]) != String(b[key]):
				return false
			shared = true
	return shared


## Whether following `focus` left a screen on what it was showing. Asked of the
## screen, before and after, because a headline may name only a battle or a house,
## and the town that comes to is the screen's to say; a screen that was on nothing
## in particular is on something else as soon as anything is named.
static func _is_still_there(before: Dictionary, after: Dictionary, focus: Dictionary) -> bool:
	if _names_something(before):
		return _same_subject(before, after)
	return not _names_something(after) and not _names_something(focus)


func _sync_back_chip() -> void:
	_back_chip.visible = not _trail.is_empty()
	if _trail.is_empty():
		return
	var to: Dictionary = _trail.back()
	# Back to another screen, its name says where; back to something else on this
	# one, that thing's does.
	var name_there := ""
	if to["tab"] == _current_id:
		var id := _who_or_what(to)
		var person := GameState.get_person(id)
		var org := GameState.get_organization(id)
		var doctrine := Doctrines.get_doctrine(id)
		if person != null:
			name_there = person.full_name
		elif org != null:
			name_there = org.short_name()
		elif doctrine != null:
			name_there = doctrine.name
		elif GameState.world.settlements.has(to.get("settlement", &"")):
			name_there = GameState.world.settlements[to["settlement"]].display_name
		else:
			name_there = "ひとつ前"
	if name_there.is_empty():
		for tab in TABS:
			if tab["id"] == to["tab"]:
				name_there = tab["label"]
	_back_chip.place = name_there


func _forget_trail() -> void:
	_trail.clear()
	_arrived = {}
	_sync_back_chip()


## Choosing a tab is setting out afresh, not following something, so there is
## nothing to come back to; and whatever sheet a screen had opened is put away with
## it, even if the tab is the one already open.
func _on_dock(id: String) -> void:
	_forget_trail()
	_close_screen_sheets()
	show_tab(id)


## A sheet a screen opened goes with the screen, by whichever way it is left: what it
## was about is not what the screen will be showing when it is next come to. A story
## that is to be there on the way back is said in `current_focus`, and opened again.
## The same where one thing on a screen leads to another on it (see `_go`).
func _close_screen_sheets() -> void:
	for sheet in _screen_sheets():
		sheet.close()


func _screen_sheets() -> Array[Sheet]:
	var out: Array[Sheet] = []
	for node in get_tree().get_nodes_in_group(Sheet.GROUP):
		if _screen_host.is_ancestor_of(node):
			out.append(node as Sheet)
	return out


# -------------------------------------------------------------- the back button

func _notification(what: int) -> void:
	# Deferred: the tree is being walked while this is delivered, and nothing
	# may be added to it until it has been.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		go_back.call_deferred()


## Escape is the back button of a keyboard.
func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		go_back()


## One press of the back button undoes one thing, the nearest first: whatever is
## open over the screen, then the last step the reader followed, then the screen
## itself for the map, and only from there is leaving asked about.
##
## It also answers for the title, which lies over this shell and has no way back
## of its own: there a sheet is closed, and otherwise leaving is asked about.
func go_back() -> void:
	if SimClock.seeking:
		SimClock.end_seek("cancelled")
		return
	# Meant for a seek that ended by itself a moment before.
	if _seek.settling():
		return
	if is_instance_valid(_exit) and not _exit.is_queued_for_deletion():
		_exit.answer(false)
		return
	if _close_sheet(false):
		return
	if not is_visible_in_tree():
		_ask_to_leave()
		return
	if _news.dismiss() or _close_sheet(true):
		return
	var screen: Control = _screens.get(_current_id)
	# The record a follow opened is closed by going back, not before it: one press
	# for one step. A list opened over it since is still the nearer thing.
	var untouched := not _trail.is_empty() and _same_subject(_here(), _arrived)
	if screen != null and screen.has_method("go_back") and screen.go_back(untouched):
		return
	if step_back():
		return
	if _current_id != "map":
		show_tab("map")
		return
	_ask_to_leave()


## Closes the sheet on top: one opened by a screen lies under a news card, one
## opened over the whole shell (or the title) above it.
func _close_sheet(in_screen: bool) -> bool:
	var top: Sheet = null
	for node in get_tree().get_nodes_in_group(Sheet.GROUP):
		var sheet := node as Sheet
		if sheet.is_visible_in_tree() and _screen_host.is_ancestor_of(sheet) == in_screen:
			top = sheet
	if top == null:
		return false
	top.close()
	return true


func _ask_to_leave() -> void:
	# Under the title no time has passed, and what is behind it may be a world
	# that only stands in for one that could not be read: leave the save alone.
	var saves := is_visible_in_tree() and SimClock.running
	_exit = ExitPrompt.open(self, saves)
	_exit.answered.connect(func(leave: bool):
		if not leave:
			return
		if saves:
			SaveManager.autosave()
		get_tree().quit())


# --------------------------------------------------------------- running ahead

## 「次の転機まで」. Without a target, the one the reader chose last.
func begin_seek(target: StringName = &"") -> void:
	if target != &"":
		UiSettings.set_seek_target(target)
	else:
		target = UiSettings.seek_target()
	target = NewsFeed.seek_target_in_effect(target)
	if SimClock.seeking:
		SimClock.seek_target = target
		_seek.sync_target()
		return
	SimClock.begin_seek(target)


## What to stop for, asked for by holding the button down.
func show_seek_options() -> void:
	var sheet := Sheet.open(self, "どこまで進めるか", "選ぶとすぐに進み始め、次からも同じ行き先になる。")
	sheet.keep_low(0.48)
	move_child(_fx, get_child_count() - 1)
	for target: Dictionary in NewsFeed.SEEK_TARGETS:
		sheet.body.add_child(_seek_option(target, sheet))


func _seek_option(target: Dictionary, sheet: Sheet) -> Control:
	var chosen: bool = target["id"] == UiSettings.seek_target()
	var idle := NewsFeed.seek_is_idle(target["id"])
	var card := Button.new()
	card.focus_mode = Control.FOCUS_NONE
	card.disabled = idle
	card.custom_minimum_size = Vector2(0, 116)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Palette.PANEL_RAISED if state != "pressed" else Palette.LINE
		box.border_color = Palette.ACCENT if chosen else Palette.LINE
		box.set_border_width_all(2 if chosen else 1)
		box.set_corner_radius_all(12)
		card.add_theme_stylebox_override(state, box)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 18
	row.offset_right = -18
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.modulate.a = 0.5 if idle else 1.0
	card.add_child(row)
	var icon := GlyphIcon.make(target["glyph"], Palette.ACCENT, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	words.add_child(Palette.label(target["label"], Palette.FONT_TITLE, Palette.TEXT))
	var hint := Palette.label(target.get("idle", "まだ未来を告げていない。神託を下すと選べる。") if idle else target["hint"],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(hint)
	for child: Control in words.get_children():
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.pressed.connect(func():
		sheet.close()
		begin_seek(target["id"]))
	return card


## The world is not drawn while it runs ahead: every screen here refreshes only
## while it can be seen, so hiding them is what keeps them from rebuilding for
## seasons nobody will look at. The open one is brought up to date at the end.
func _on_seek_changed(active: bool, reason: String) -> void:
	if active:
		for node in get_tree().get_nodes_in_group(Sheet.GROUP):
			if is_ancestor_of(node):
				(node as Sheet).close()
		_root.visible = false
		_seek.begin()
		return
	# Ended by the world rather than by a hand: one may be on its way.
	_seek.finish(reason in ["found", "limit"])
	_root.visible = true
	_sync_badges()
	var active_screen: Control = _screens.get(_current_id)
	if active_screen != null and active_screen.has_method("on_shown"):
		active_screen.on_shown()


func _sync_dock() -> void:
	for i in _dock.get_child_count():
		var button: DockButton = _dock.get_child(i)
		button.button_pressed = TABS[i]["id"] == _current_id
		button.active = button.button_pressed


func _on_speed_changed(scale: float) -> void:
	SimClock.set_time_scale(scale)


## Lets a screen ask for a fresh world without reaching into world generation
## itself — main.gd owns that.
func request_new_world() -> void:
	new_world_requested.emit()


## The same for the shelf of worlds.
func request_shelf() -> void:
	shelf_requested.emit()


## Lets the settings say the screen's arrangement changed; main.gd owns the
## window and the margins.
func notify_display_changed() -> void:
	display_changed.emit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BG)
	# The dock sits on its own panel, ruled off from the screen above it.
	var dock_top := _dock.position.y
	draw_rect(Rect2(Vector2(0, dock_top), Vector2(size.x, size.y - dock_top)), Palette.PANEL)
	draw_line(Vector2(0, dock_top), Vector2(size.x, dock_top), Palette.LINE, 1.0)

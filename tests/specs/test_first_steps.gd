extends Spec

## The first minutes, and the one voice of the whole: the title, the guide and the
## help as somebody meets them who has never seen the game, a world so young that
## nothing has happened in it, and the house rules every screen keeps — nothing too
## small to read or to touch, no number of the world written out in the help.

var _host: Node
var _shell: Control


func run() -> void:
	_letters_can_be_read()
	_no_number_is_written_out()


func run_in_tree(host: Node) -> void:
	_host = host
	ContentRegistry.ensure_loaded()
	WorldGenerator.generate(5005)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)
	await _the_guide()
	await _help_is_short()
	await _a_world_of_no_age()
	await _charts_begin_at_their_top()
	await _sheets_and_the_dock()
	await _a_still_map_stands_still()
	await _the_first_session()
	await _the_first_years_of_the_timeline()
	finish()


# --------------------------------------------------------------- the house rules

const SMALLEST := 16


## No size written out anywhere in the interface is below what can be read at arm's
## length; and what is dim is never words.
func _letters_can_be_read() -> void:
	var sizes := RegEx.create_from_string("font_size\\\"?\\s*[,=]\\s*(\\d+)")
	var called := RegEx.create_from_string("Palette\\.label\\([^\\n]*?,\\s*(\\d+)\\s*,")
	var dim := RegEx.create_from_string("(label\\([^\\n]*|font_color\\\",\\s*)Palette\\.TEXT_DIM\\b(?!\\.lightened)")
	# The size a string is drawn at comes after how it is aligned and how wide it may be.
	var drawn := RegEx.create_from_string("HORIZONTAL_ALIGNMENT_\\w+,\\s*[^,\\n]+,\\s*(\\d+)\\s*[,)]")
	var less := RegEx.create_from_string("\\b(FONT_CAPTION|FONT_BODY|FONT_TITLE|FONT_HEAD)\\s*-\\s*(\\d+)")
	var named := {"FONT_CAPTION": Palette.FONT_CAPTION, "FONT_BODY": Palette.FONT_BODY,
		"FONT_TITLE": Palette.FONT_TITLE, "FONT_HEAD": Palette.FONT_HEAD}
	for path in _files("res://ui"):
		var source := FileAccess.get_file_as_string(path)
		for found in less.search_all(source):
			var left := int(named[found.get_string(1)]) - int(found.get_string(2))
			check(left >= SMALLEST, "%s: letters of %s, which is %d" % [path, found.get_string(), left])
		for pattern: RegEx in [sizes, called, drawn]:
			for found in pattern.search_all(source):
				check(int(found.get_string(1)) >= SMALLEST, "%s: letters of %s" % [path, found.get_string(1)])
		for found in dim.search_all(source):
			# A › at the end of a row is a mark, not a word.
			check(found.get_string().contains("›"), "%s: words too dim to read: %s" % [path, found.get_string()])


## Whatever decides a number may change it: the help reads it from there. A limit in
## kanji is one too (「五つまで」); 一つずつ and 四つの理 are only words.
func _no_number_is_written_out() -> void:
	var digits := RegEx.create_from_string("[0-9０-９]|[半一二三四五六七八九十百千数]+(年|世紀|割|(つ|人|家|度|回|倍)まで)")
	# Everything in quotation marks with a word of Japanese in it.
	var written := RegEx.create_from_string("\"([^\"\\n]*[ぁ-んァ-ヶ一-龠][^\"\\n]*)\"")
	for path: String in ["res://ui/widgets/help_sheet.gd", "res://ui/main/guide.gd"]:
		var lines := written.search_all(FileAccess.get_file_as_string(path))
		check_gt(float(lines.size()), 5.0, "%s should have something to say" % path)
		for line in lines:
			check(digits.search(line.get_string(1)) == null, "%s: a number written out: %s" % [path, line.get_string(1)])


func _files(from: String) -> Array[String]:
	var out: Array[String] = []
	for name in DirAccess.get_files_at(from):
		if name.get_extension() in ["gd", "tscn"]:
			out.append(from.path_join(name))
	for name in DirAccess.get_directories_at(from):
		out.append_array(_files(from.path_join(name)))
	return out


# ------------------------------------------------------------------ the guide

func _the_guide() -> void:
	check(Guide.CARDS.size() <= 6, "no more cards than somebody will read")
	check_eq(Guide.cards_since(0).size(), Guide.CARDS.size(), "a newcomer is shown all of them")
	check(Guide.cards_since(Guide.VERSION).is_empty(), "somebody who has seen them, none")
	var back := Guide.cards_since(3).size()
	check(back > 0 and back < Guide.CARDS.size(), "and somebody back from the last version, what is new")

	var frame := _phone()
	var had: Variant = UiSettings.get_value("seen_intro", 0)
	UiSettings.set_value("seen_intro", 0)
	var title := TitleScreen.new()
	frame.add_child(title)
	await _frames(6)
	var news := _button_saying(title, "この版で加わったこと")
	check(news != null and news.size.y >= Palette.TOUCH_MIN, "the title should lead to what is new")
	news.pressed.emit()
	await _frames(3)
	check(not _host.get_tree().get_nodes_in_group(Sheet.GROUP).is_empty(), "in a sheet of its own")
	for sheet in _host.get_tree().get_nodes_in_group(Sheet.GROUP):
		(sheet as Sheet).close()
	title.enter()
	for i in Guide.CARDS.size():
		await _frames(4)
		var card: PanelContainer = title._guide_card
		var text := _text_of(card)
		check(text.contains(Guide.CARDS[i]["title"]), "card %d should be in its turn" % (i + 1))
		check(card.get_global_rect().position.y >= 0.0 and card.size.y < 900.0 and card.size.x <= 720.0,
			"card %d should fit a phone: %s" % [i + 1, card.size])
		var picture: Control = card.get_child(0).get_child(0)
		check_near(picture.size.y, Guide.PICTURE_HEIGHT, 1.0, "its picture should be as tall as the others'")
		check(picture.get_child(0).get_combined_minimum_size().x <= picture.size.x + 0.5, "and no wider than its frame")
		if Guide.CARDS[i]["picture"] == &"dials":
			check(_text_of(picture).contains("×1.40"), "the dial should say what it is turned to")
		var next := _button_saying(card, "次へ" if i < Guide.CARDS.size() - 1 else "始める")
		check(next != null and next.size.y >= Palette.TOUCH_MIN, "with a way on")
		next.pressed.emit()
	check(title._leaving, "after the last the title lifts")
	check_eq(int(UiSettings.get_value("seen_intro", 0)), Guide.VERSION, "and they are not shown again")

	UiSettings.set_value("seen_intro", 0)
	var again := TitleScreen.new()
	frame.add_child(again)
	await _frames(3)
	again.enter()
	await _frames(2)
	_button_saying(again._guide_card, "とばす").pressed.emit()
	check(again._leaving, "and whoever would rather play can go at once")
	UiSettings.set_value("seen_intro", had)
	frame.queue_free()
	await _frames(2)


func _help_is_short() -> void:
	var frame := _phone()
	for tab: String in ["map", "chronicle", "lineage", "relations", "incidents", "power", "god", "new"]:
		var sheet := HelpSheet.open(frame, tab) if tab != "new" else HelpSheet.open_news(frame)
		await _frames(4)
		var room := sheet._scroll.size.y
		check(sheet.body.size.y <= room * 2.0, "the help of %s is %d tall, on a page of %d" % [tab, sheet.body.size.y, room])
		check(not _text_of(sheet).contains("%"  + "d") and not _text_of(sheet).contains("%s"), "with every number in its place")
		sheet.close()
		await _frames(1)
	frame.queue_free()
	await _frames(2)


# --------------------------------------------------------------- a world of no age

## Every screen of a world in its first season says something, and says no word that
## is not Japanese.
func _a_world_of_no_age() -> void:
	WorldGenerator.generate(5005)
	SimClock.start(0)
	_shell = load("res://ui/main/ObservationShell.tscn").instantiate()
	_phone().add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(5)
	var latin := RegEx.create_from_string("[A-Za-z]{3,}")
	for tab: Dictionary in _shell.TABS:
		_shell._on_dock(tab["id"])
		await _frames(6)
		var text := _text_of(_shell._screens[tab["id"]])
		if tab["id"] == "relations":
			# The field is drawn, not written.
			check_gt(float(_shell._screens["relations"]._spots.size()), 8.0, "the families should be on the field")
			continue
		check_gt(float(text.length()), 20.0, "%s should say something in a world just made" % tab["label"])
		check(latin.search(text.replace("KZ1", "")) == null, "%s speaks Japanese: %s" % [tab["label"], latin.search(text)])
	_shell._on_dock("chronicle")
	var page: Control = _shell._screens["chronicle"]
	page.open_mode(&"turning")
	await _frames(2)
	check(_text_of(page).contains("積もっていく"), "the turning points should say what will come")
	page.open_mode(&"timeline")
	await _frames(3)
	check(page._timeline.is_visible_in_tree(), "the 年表 should open on a year with nothing in it")
	page.open_mode(&"eras")
	await _wait(0.5)
	check(page._next_chapter < 0, "and the first chapter be there")
	page.open_mode(&"turning")
	_shell._on_dock("map")
	await _frames(3)
	var map: Control = _shell._screens["map"]
	map._open_town(map._order[0], RegionSheet.Height.FULL)
	await _frames(3)
	check(_text_of(map._detail).contains("最初の年が巡ると"), "a town should say when its trade begins")
	map._close_detail()


## A young world's charts are wide and two rows deep: they open from the top, and what
## fits the screen is on it.
func _charts_begin_at_their_top() -> void:
	_shell._on_dock("lineage")
	await _frames(12)
	var tree: Control = _shell._screens["lineage"]
	var graph: LineageGraphView = tree._graph
	var view := Rect2(Vector2.ZERO, graph.size)
	var charts := {"first opened": func() -> void: pass, "組織": tree._show_institutions, "家": tree._show_houses,
		"人物": tree._show_all_people}
	for name: String in charts:
		(charts[name] as Callable).call()
		await _frames(4)
		var top := INF
		var seen := 0
		for id: StringName in graph._positions:
			var card := Rect2(graph.to_screen(graph._positions[id]), graph._card * graph.view_zoom)
			top = minf(top, card.position.y)
			seen += int(view.encloses(card))
		check(top >= 0.0 and top < view.size.y / 3.0, "%s: the first card is %d down a view of %d" % [name, top, view.size.y])
		if tree._mode == tree.Mode.INSTITUTIONS:
			check_eq(seen, graph._positions.size(), "%s: a chart that fits is all there" % name)


# ------------------------------------------------------- one way to put things away

## Every sheet has the same way out at the same corner, the back button puts it away,
## and choosing a tab does too.
func _sheets_and_the_dock() -> void:
	var god: Control = _shell._screens["god"]
	var chronicle: Control = _shell._screens["chronicle"]
	var map: Control = _shell._screens["map"]
	var openers := {
		"神の指": ["map", func() -> void:
			map._open_town(map._order[0])
			map._open_hand()],
		"兆し": ["map", func() -> void: map._portents.open_list(map)],
		"世界の書": ["chronicle", func() -> void: chronicle.open_book()],
		"誰の歴史を読むか": ["chronicle", func() -> void: chronicle._open_picker()],
		"神託を下す": ["god", func() -> void: god._open_offers()],
		"見聞": ["map", func() -> void: WatchSheet.open(_shell, &"watched")],
		"因縁": ["relations", func() -> void: SagaSheet.open(_shell._screens["relations"], _house(0), _house(1))],
	}
	for name: String in openers:
		for way: String in ["back", "dock"]:
			_shell._on_dock(openers[name][0])
			await _frames(3)
			(openers[name][1] as Callable).call()
			await _frames(3)
			var open := _host.get_tree().get_nodes_in_group(Sheet.GROUP)
			check_eq(open.size(), 1, "%s should open one sheet" % name)
			if open.is_empty():
				continue
			var sheet: Sheet = open[0]
			var shut: Array[Node] = sheet._rows.get_child(0).find_children("*", "HeadButton", true, false).filter(
				func(b: Node) -> bool: return b is HeadButton and b.mark == &"close")
			if shut.is_empty():
				for child in sheet._rows.get_child(0).get_children():
					if child is HeadButton and (child as HeadButton).mark == &"close":
						shut.append(child)
			check_eq(shut.size(), 1, "%s should have the one way out at its head" % name)
			if way == "back":
				_shell.go_back()
			elif not _shell._screen_host.is_ancestor_of(sheet):
				# Laid over the whole shell, it covers the dock: there is no choosing a tab.
				sheet.close()
			else:
				_shell._on_dock("power")
			check(_host.get_tree().get_nodes_in_group(Sheet.GROUP).is_empty(), "%s should be put away by %s" % [name, way])
			await _wait(0.25)
	_shell._on_dock("map")
	map._close_detail()


func _house(index: int) -> StringName:
	return GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[index].org_id


# ------------------------------------------------------------------ standing still

## With the clock stopped the flames of the map stand still, and nothing on it is drawn
## again; `tools/screenshot.gd --only=cost` counts the drawing itself, which there is
## none of without a screen.
func _a_still_map_stands_still() -> void:
	var map: Control = _shell._screens["map"]
	var s: SettlementState = GameState.world.settlements[map._order[0]]
	s.unrest = 0.9
	map._refresh()
	await _wait(0.4)
	var before: float = map._clock
	SimClock.set_time_scale(0.0)
	await _wait(0.4)
	check_eq(map._clock, before, "the flames should stand still with the world")
	check(map._has_flickering(), "though there is one")
	SimClock.running = false
	SimClock.set_time_scale(1.0)
	await _wait(0.4)
	check(map._clock > before, "and burn when it goes on")
	SimClock.set_time_scale(0.0)
	SimClock.running = true
	_shell.get_parent().queue_free()
	await _frames(2)


# ------------------------------------------------------------- the first session

## By hand, from a world just made: a town touched, somebody to follow found, a first
## prophecy sworn, and time let run until the news has something to say.
func _the_first_session() -> void:
	WorldGenerator.generate(5005)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)
	Oracle.set_free_mode(false)
	Watchlist.forget()
	_shell = load("res://ui/main/ObservationShell.tscn").instantiate()
	_phone().add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(6)
	var map: Control = _shell._screens["map"]
	map._on_tapped(GameState.world.settlements[map._order[0]].position * map.MAP_SIZE)
	await _frames(3)
	check(map._detail.visible, "the first touch should open a town")
	map._close_detail()

	# The eye at the end of the line, before anybody is watched, is no dead end.
	map._watch_badge.pressed.emit()
	await _frames(4)
	var sheets := _host.get_tree().get_nodes_in_group(Sheet.GROUP)
	check_eq(sheets.size(), 1, "the eye should open the sheet of the watched")
	check(_text_of(sheets[0]).contains("頭にある目を押す"), "which says where the eye is")
	var begin := _button_saying(sheets[0], "見守る")
	check(begin != null, "and has somebody to begin with")
	if begin != null:
		begin.pressed.emit()
		await _frames(3)
		check_eq(Watchlist.entries.size(), 1, "who is then watched")
	(sheets[0] as Sheet).close()
	await _wait(0.3)

	_shell._on_dock("god")
	var god: Control = _shell._screens["god"]
	god.open_page(god.ORACLE)
	god._open_offers()
	await _frames(4)
	Oracle.might = 60.0
	var sworn := false
	for offer: Dictionary in Oracle.offers.duplicate():
		if Oracle.oath_refused(offer, ProphecyBook.Term.PLAIN) == "":
			god._speak(true, offer)
			sworn = Oracle.prophecies.size() == 1
			break
	check(sworn, "a first prophecy can be sworn in the first season")
	await _wait(0.3)
	_shell._on_dock("map")
	await _the_line_says_what_the_book_says(map)
	var feed: NewsFeed = _host.get_tree().get_first_node_in_group(NewsFeed.GROUP)
	var seasons := 0
	while feed.history.is_empty() and seasons < 60 * SimConfig.TICKS_PER_YEAR:
		SimClock.advance_n_ticks_instant(1)
		seasons += 1
	check(not feed.history.is_empty(), "and within a lifetime there is a headline")
	_shell.get_parent().queue_free()
	Watchlist.forget()
	await _frames(2)


## With the clock stopped, the line over the map and the god's own card tell the same
## of a prophecy, whether the map was open meanwhile or not.
func _the_line_says_what_the_book_says(map: Control) -> void:
	SimClock.running = false
	for away: bool in [false, true, false]:
		if away:
			_shell._on_dock("power")
			await _frames(2)
		SimClock.set_time_scale(1.0)
		SimClock.advance_n_ticks_instant(9)
		SimClock.set_time_scale(0.0)
		if away:
			_shell._on_dock("map")
		await _frames(3)
		var fresh := Portents.current(SimClock.current_tick).slice(0, PortentStrip.SHOWN)
		var said := func(items: Array) -> Array: return items.map(func(i: Dictionary) -> Array: return [i["title"], i["sub"]])
		check_eq(said.call(map._portents._items), said.call(fresh), "the line should be up to date (map left: %s)" % away)
	SimClock.running = true


const TIMELINE_ON_A_PHONE := 997.0


## What the 年表 says of itself in the first years lies over nothing that is on it,
## however many rows a young world has.
func _the_first_years_of_the_timeline() -> void:
	for size: String in ["small", "medium", "large"]:
		var said := 0
		for world_seed: int in [6060, 5005]:
			WorldGenerator.generate(world_seed, {"size": size})
			SimClock.start(0)
			SimClock.set_time_scale(0.0)
			var frame := _phone()
			var panel := TimelinePanel.new()
			frame.add_child(panel)
			panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			await _frames(2)
			# As much as is left of a phone's screen between the bars, the modes and the dock.
			frame.size.y -= panel.canvas.size.y - TIMELINE_ON_A_PHONE
			await _frames(2)
			for year: int in [0, 1, 3, 5, 8]:
				SimClock.advance_n_ticks_instant(year * SimConfig.TICKS_PER_YEAR - SimClock.current_tick)
				panel.refresh()
				await _frames(3)
				var canvas := panel.canvas
				var lines := canvas._beginning()
				said += lines.size()
				for line in lines:
					var words: Rect2 = line[0]
					check(Rect2(Vector2(0, TimelineCanvas.RULER), Vector2(canvas.size.x, canvas._rows_space())).encloses(words),
						"%s, year %d: 「%s」 should be between the ruler and the graph" % [size, year, line[1]])
					for band in canvas.bands:
						check(not canvas._box_of(band).intersects(words), "%s world of seed %d, year %d: 「%s」 lies over %s"
							% [size, world_seed, year, line[1], band["title"]])
			frame.queue_free()
			await _frames(2)
		if size != "large":
			check_gt(float(said), 0.0, "a %s world should say what will come" % size)


# --------------------------------------------------------------------- helpers

func _phone() -> Control:
	var frame := Control.new()
	_host.add_child(frame)
	frame.size = Vector2(720, 1492)
	return frame


func _button_saying(node: Node, words: String) -> Button:
	for child in node.find_children("*", "Button", true, false):
		if (child as Button).text == words and not child.is_queued_for_deletion():
			return child
	return null


func _text_of(node: Node) -> String:
	var out := ""
	for child in node.find_children("*", "", true, false):
		if (child is Label or child is Button) and (child as Control).visible:
			out += String(child.get("text")) + "\n"
	return out


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame

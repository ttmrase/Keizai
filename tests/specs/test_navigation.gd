extends Spec

## Following something, and coming back from it.
##
## A headline, a portent, a name in the chronicle: each takes the reader to
## another screen, and each has to be a round trip. The back button of the phone
## undoes one thing at a time, nearest first, and only when there is nothing
## left to undo does it ask about leaving — it never just leaves.

var _host: Node
var _shell: Control


func run_in_tree(host: Node) -> void:
	_host = host
	ContentRegistry.ensure_loaded()
	SimTestHarness.fresh_world(77)
	SimTestHarness.advance(240)
	check(not bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)),
		"the engine should leave the back button to the game")

	_shell = load("res://ui/main/ObservationShell.tscn").instantiate()
	host.add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)

	await _follow_and_return()
	await _within_one_screen()
	await _a_list_over_a_followed_record()
	await _focus_reaches_the_screen()
	await _back_undoes_one_thing_at_a_time()
	await _a_sheet_goes_with_its_screen()
	await _leaving_is_asked_about()

	_shell.queue_free()
	await _frames(2)
	finish()


func _follow_and_return() -> void:
	check(not _shell._back_chip.visible, "there should be no way back before anything is followed")
	_shell._on_dock("chronicle")
	await _frames(3)
	var chronicle: Control = _shell._screens["chronicle"]
	chronicle.open_mode(&"all")
	await _frames(2)
	var scroll: ScrollContainer = chronicle.get_node("Rows/Scroll")
	scroll.scroll_vertical = 700
	await _frames(2)
	var at := scroll.scroll_vertical
	check_gt(float(at), 0.0, "the chronicle should be long enough to scroll")

	var somebody := _living_person()
	chronicle.reveal_requested.emit(somebody)
	await _frames(4)
	check_eq(_shell.current_tab(), "lineage", "following a name should open the tree")
	check_eq(_shell._screens["lineage"]._graph.selected_id, somebody, "on that person")
	check(_shell._back_chip.visible, "and show the way back")
	check_eq(_shell._back_chip.place, "年代記", "by name")

	_shell._back_chip.pressed.emit()
	await _frames(4)
	check_eq(_shell.current_tab(), "chronicle", "the way back should lead back")
	check(absi(scroll.scroll_vertical - at) <= 2, "to the same place on the page (%d, was %d)"
		% [scroll.scroll_vertical, at])
	check(not _shell._back_chip.visible, "and then be gone")

	# A headline is followed the same way, wherever it leads.
	_shell._news.follow({"tab": "incidents", "subject": &""})
	await _frames(3)
	check_eq(_shell.current_tab(), "incidents", "a headline should open its screen")
	check(_shell._back_chip.visible, "and be a round trip too")
	# Setting out by the dock is not following: there is nothing to go back to.
	_shell._on_dock("power")
	check(not _shell._back_chip.visible, "choosing a tab should forget the way back")
	_shell._on_dock("map")

	# Following to where one already stands is no journey.
	_shell.reveal({"tab": "map"})
	await _frames(2)
	check(not _shell._back_chip.visible, "going nowhere should leave no way back")

	# A new world has no places from the old one to return to.
	_shell.reveal({"tab": "god"})
	EventBus.game_loaded.emit()
	check(_shell._trail.is_empty() and not _shell._back_chip.visible,
		"another world should start with no trail")
	_shell._on_dock("map")

	for i in _shell.TRAIL_MAX + 9:
		_shell.reveal({"tab": "god" if i % 2 == 0 else "power"})
	check_eq(_shell._trail.size(), _shell.TRAIL_MAX, "the trail should not grow without end")
	await _frames(2)
	_shell._on_dock("map")


## Person to person inside the tree: back leads to the first of them.
func _within_one_screen() -> void:
	var first := _living_person()
	var second := _living_person(first)
	_shell.reveal(first)
	await _frames(4)
	_shell.reveal(second)
	await _frames(4)
	check_eq(_shell._trail.size(), 2, "following somebody from somebody should be a step")
	check_eq(_shell._back_chip.place, GameState.get_person(first).full_name,
		"and the way back should name who it leads to")
	_shell.go_back()
	await _frames(4)
	check_eq(_shell.current_tab(), "lineage", "back should stay in the tree")
	check_eq(_shell._screens["lineage"]._graph.selected_id, first, "on the first of them")
	_shell.go_back()
	await _frames(4)
	check_eq(_shell.current_tab(), "map", "and then to the map they were followed from")


## A list opened over the record somebody was followed to is nearer than the step
## that led there: back closes the list, and only then goes back.
func _a_list_over_a_followed_record() -> void:
	var tree: Control = _shell._screens["lineage"]
	var somebody := _living_person()
	var house: StringName = GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0].org_id
	for id: StringName in [somebody, house]:
		_shell._on_dock("chronicle")
		await _frames(3)
		_shell.reveal(id)
		await _frames(4)
		if id == somebody:
			tree._run_search(GameState.get_person(id).full_name)
		else:
			tree._open_uji_picker()
		check(tree._results.visible, "the list should open over the record")
		await _back()
		await _frames(3)
		check(not tree._results.visible, "back should close the list")
		check_eq(_shell.current_tab(), "lineage", "and stay in the tree")
		check(tree._detail.visible, "on the record")
		await _back()
		await _frames(3)
		check_eq(_shell.current_tab(), "chronicle", "and then take the step back")

	# From a record to another screen, the way back is named by the screen.
	_shell.reveal(somebody)
	await _frames(4)
	_shell.reveal({"tab": "god"})
	await _frames(3)
	check_eq(_shell._back_chip.place, "系譜", "a way back to another screen should be named by it")
	_shell._on_dock("map")
	await _frames(2)


## A screen that takes a focus is handed the whole of it.
func _focus_reaches_the_screen() -> void:
	var script := GDScript.new()
	script.source_code = "extends Control\nvar seen: Array = []\nfunc focus_on(focus: Dictionary) -> void:\n\tseen.append(focus)\nfunc current_focus() -> Dictionary:\n\treturn showing\nvar showing := {\"war\": &\"w1\"}\n"
	script.reload()
	var stand_in := Control.new()
	stand_in.set_script(script)
	_shell._screen_host.add_child(stand_in)
	var real: Control = _shell._screens.get("incidents")
	_shell._screens["incidents"] = stand_in
	_shell.reveal({"tab": "incidents", "war": &"w7", "event": &"e3"})
	await _frames(3)
	check_eq(stand_in.seen.size(), 1, "a screen that takes a focus should be given one, once")
	if not stand_in.seen.is_empty():
		check_eq(stand_in.seen[0].get("war"), &"w7", "with the war in it")
		check_eq(stand_in.seen[0].get("event"), &"e3", "and the event")
	_shell.reveal({"tab": "god"})
	check_eq(_shell._trail.back().get("war"), &"w1", "what it was showing should be remembered")
	_shell.step_back()
	await _frames(3)
	check_eq(stand_in.seen.back().get("war"), &"w1", "and handed back on return")
	await _steps_between_things_of_every_kind(stand_in)
	_shell._on_dock("map")
	_shell._screens.erase("incidents")
	if real != null:
		_shell._screens["incidents"] = real
	stand_in.queue_free()
	await _frames(2)

	# What a headline knows about its event travels with it.
	var war := HistoryEvent.new()
	war.event_type = HistoryEvent.EventType.CONFLICT_RESOLVED
	war.event_id = &"evt_9"
	war.payload = {"war_id": "war_2", "outcome": "loyal", "settlement_id": "s_1"}
	var focus := NewsFeed.focus_of(NewsFeed.classify(war))
	check_eq(focus["tab"], "incidents", "a war's headline should point at the incidents screen")
	check_eq(focus.get("war"), &"war_2", "at that war")
	check_eq(focus.get("event"), &"evt_9", "by that event")
	check_eq(focus.get("settlement"), &"s_1", "in that place")


## Not only people and houses: from a war to another war, or a town to another
## town, is a step on one screen like any other.
func _steps_between_things_of_every_kind(screen: Control) -> void:
	var town: StringName = GameState.world.settlements.keys()[0]
	for key: String in ["person", "org", "doctrine", "settlement", "war", "event"]:
		_shell._on_dock("incidents")
		await _frames(2)
		screen.showing = {key: town}
		# The headline knows more than the screen says of itself.
		_shell.reveal({"tab": "incidents", key: town, "extra": 1})
		await _frames(2)
		check(_shell._trail.is_empty(), "to the %s already shown is no step" % key)
		_shell.reveal({"tab": "incidents", key: &"another"})
		screen.showing = {key: &"another"}
		await _frames(2)
		check_eq(_shell._trail.size(), 1, "from one %s to another should be a step" % key)
		check(_shell._back_chip.visible, "with a way back")
		if key == "settlement":
			check_eq(_shell._back_chip.place, GameState.world.settlements[town].display_name,
				"named after the town")
		elif key == "war":
			check_eq(_shell._back_chip.place, "ひとつ前", "or as the one before, if it has no name")
		await _back()
		await _frames(2)
		check_eq(screen.seen.back().get(key), town, "that leads to the first")
		check(_shell._trail.is_empty(), "in one press")
	# A battle's headline and the war it belongs to are about one thing.
	check(_shell._same_subject({"war": &"w1"}, {"war": &"w1", "event": &"e1"}), "a war's own news")
	check(not _shell._same_subject({"war": &"w1"}, {"event": &"e1"}), "news of something else")


func _back_undoes_one_thing_at_a_time() -> void:
	_shell._on_dock("chronicle")
	await _frames(3)
	_shell.reveal(_living_person())
	await _frames(4)
	_shell.show_help()
	await _wait(0.3)
	_shell._news._queue({"weight": NewsFeed.Weight.MAJOR, "label": "王都制圧",
		"colour": Palette.DANGER, "glyph": &"flame", "tab": "incidents", "subject": &"",
		"year": 60, "text": "試しの破局"})
	await _wait(1.1)
	check(_shell._news.has_banner(), "a rupture should take the screen")
	var other := _living_person(_shell._screens["lineage"]._graph.selected_id)
	_shell._screens["lineage"]._graph.selected_id = other
	_shell._screens["lineage"]._show_detail(other)

	await _back()
	await _wait(0.3)
	check(_open_sheets() == 0, "back should close the sheet on top first")
	check(_shell._news.has_banner(), "and nothing but that")
	await _back()
	check(not _shell._news.has_banner(), "then the card")
	check(_shell._screens["lineage"]._detail.visible, "and nothing but that")
	await _back()
	check(not _shell._screens["lineage"]._detail.visible, "then the record the reader opened")
	check_eq(_shell.current_tab(), "lineage", "without leaving the tree")
	await _back()
	await _frames(3)
	check_eq(_shell.current_tab(), "chronicle", "then the step that was followed")
	_shell._screens["chronicle"]._open_picker()
	await _back()
	check(_open_sheets() == 0, "a list of families counts as open")
	await _back()
	await _frames(3)
	check_eq(_shell.current_tab(), "map", "then home to the map")
	check(not is_instance_valid(_shell._exit), "all without a word about leaving")

	# The naming sheet lies over the town's record.
	var map: Control = _shell._screens["map"]
	for id: StringName in GameState.world.settlements:
		map._on_tapped((GameState.world.settlements[id] as SettlementState).position * map.MAP_SIZE)
		break
	await _frames(3)
	map._on_rename_pressed()
	await _frames(2)
	check(map._rename_dialog.is_open(), "the naming box should open")
	await _back()
	check(not map._rename_dialog.is_open(), "back should close it")
	check(map._detail.visible, "and leave the town's record")
	await _back()
	check(not map._detail.visible, "which goes next")

	# While the clock runs ahead, back is a touch like any other.
	_shell.begin_seek(&"turning")
	await _back()
	check(not SimClock.seeking, "back should stop a seek")
	check(not is_instance_valid(_shell._exit), "and no more than that")


## Whatever a screen had opened over itself is put away when the reader leaves it, by
## any road still in reach beside the sheet: left there, the finger of the god would
## lie over the next town looked at, and act on the last.
func _a_sheet_goes_with_its_screen() -> void:
	var map: Control = _shell._screens["map"]
	var towns: Array = GameState.world.settlements.keys()
	var roads: Dictionary[String, Callable] = {
		"the might in the status bar": func() -> void: _shell._status.oracle_requested.emit(),
		"a headline": func() -> void: _shell._news.follow({"tab": "power", "subject": &""}),
		"the way back": func() -> void: _shell._back_chip.pressed.emit(),
		"the dock": func() -> void: _shell._on_dock("power"),
	}
	for road: String in roads:
		_shell._on_dock("chronicle")
		await _frames(2)
		_shell.reveal({"tab": "map", "settlement": towns[0]})
		await _frames(4)
		map._open_hand()
		await _frames(2)
		check_eq(_open_sheets(), 1, "the finger of the god is over the town")
		roads[road].call()
		check(_shell.current_tab() != "map", "%s leads away" % road)
		check_eq(_open_sheets(), 0, "and leaves no sheet behind (%s)" % road)
		_shell.reveal({"tab": "map", "settlement": towns[1]})
		await _wait(0.3)
		check(map.find_children("*", "Sheet", true, false).is_empty(), "nor over the next town (%s)" % road)
	await _a_sheet_goes_with_its_subject(map, towns[0], towns[1])
	# What only comes to the same town, or to the same screen, closes nothing.
	map._open_hand()
	var here: StringName = map._selected_id
	for road: Dictionary in [{"tab": "map"}, {"tab": "map", "settlement": here}, {"tab": "map", "settlement": &"nowhere"}]:
		_shell.reveal(road)
		await _frames(3)
		check_eq(map._selected_id, here, "still on the town")
		check_eq(_open_sheets(), 1, "staying on it leaves its sheet be: %s" % road)
	_shell._on_dock("map")
	check_eq(_open_sheets(), 0, "but its own tab puts it away")
	await _wait(0.3)
	map.go_back(false)


## Nor does a sheet stay over another town when a road beside it leads there without
## leaving the map: the seven, or the naming of the first, would act on the first.
func _a_sheet_goes_with_its_subject(map: Control, first: StringName, second: StringName) -> void:
	var there := HistoryEvent.new()
	there.payload = {"settlement_id": String(first)}
	var roads: Dictionary[String, Callable] = {
		"a headline": func() -> void: _shell._news.follow({"tab": "map", "subject": &"", "source": there}),
		"the way back": func() -> void: _shell._back_chip.pressed.emit(),
		"a link": func() -> void: _shell.reveal({"tab": "map", "settlement": first}),
	}
	for road: String in roads:
		for opened: Callable in [map._open_hand, map._on_rename_pressed]:
			_shell._on_dock("map")
			_shell.reveal({"tab": "map", "settlement": first})
			await _frames(3)
			_shell.reveal({"tab": "map", "settlement": second})
			await _frames(3)
			opened.call()
			check_eq(_open_sheets(), 1, "a sheet is open over the second town")
			roads[road].call()
			await _frames(3)
			check_eq(_shell.current_tab(), "map", "%s stays on the map" % road)
			check_eq(map._selected_id, first, "and leads to the first town (%s)" % road)
			check_eq(_open_sheets(), 0, "without the sheet of the second (%s)" % road)
	# With the record shut, what the sheet was about is gone as well.
	_shell.reveal({"tab": "map", "settlement": second})
	await _frames(3)
	map._open_hand()
	_shell.reveal({"tab": "map", "overlay": "unrest"})
	await _frames(3)
	check(not map._detail.visible, "news of the whole land shuts the town's record")
	check_eq(_open_sheets(), 0, "and the sheet over it")
	map._on_overlay(0)
	_shell.reveal({"tab": "map", "settlement": first})
	await _wait(0.3)


func _leaving_is_asked_about() -> void:
	await _back()
	check(is_instance_valid(_shell._exit), "from the bare map, back should ask about leaving")
	await _back()
	await _frames(2)
	check(not is_instance_valid(_shell._exit), "a second press is a change of mind, not a yes")
	# Escape does what the button does.
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	_host.get_viewport().push_input(key)
	check(is_instance_valid(_shell._exit), "Escape should be the keyboard's back button")
	_shell._exit.answer(false)
	await _frames(2)

	# Under the title the shell is hidden, and back still has to answer.
	_shell.visible = false
	await _back()
	check(is_instance_valid(_shell._exit), "back on the title should ask as well")
	var card: Control = _shell._exit.get_child(0)
	check(card.is_visible_in_tree(), "where it can be seen")
	_shell._exit.answer(false)
	await _frames(2)
	var sheet := Sheet.open(_title_stand_in(), "題")
	await _frames(2)
	await _back()
	check(not sheet.is_in_group(Sheet.GROUP), "a sheet on the title should be closed first")
	check(not is_instance_valid(_shell._exit), "before leaving is brought up")
	await _wait(0.3)
	_shell.visible = true


func _title_stand_in() -> Control:
	var out := Control.new()
	_host.add_child(out)
	return out


## As the phone sends it: a notification down the tree.
func _back() -> void:
	_host.get_tree().root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _host.get_tree().process_frame


func _open_sheets() -> int:
	return _host.get_tree().get_nodes_in_group(Sheet.GROUP).size()


func _living_person(but: StringName = &"") -> StringName:
	for id: StringName in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.is_alive() and id != but and not p.children_ids.is_empty():
			return id
	return &""


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame

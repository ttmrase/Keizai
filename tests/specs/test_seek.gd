extends Spec

## 「次の転機まで」: the clock runs ahead and stops where it should.
##
## Two promises. The world after a seek is the world the same number of plain
## ticks would have made — running ahead skips the waiting and nothing else. And
## a seek is never a door the reader is shut behind: it ends on the first thing
## worth stopping for, on a touch, on a quiet century, on the phone being put
## away, always on a whole season and always with the clock stopped.

const SEED := 41

var _host: Node
var _ended: Array = []
var _ticks_seen: Array[int] = []


func run() -> void:
	ContentRegistry.ensure_loaded()
	EventBus.seek_changed.connect(_note_seek)
	EventBus.tick_advanced.connect(_note_tick)
	_turning_points_are_read_from_events()
	_same_world_as_plain_ticks()
	_limit_and_cancel()
	_stops_mid_tick_on_a_whole_one()
	_normal_play_keeps_its_count()
	_every_target_is_described()


func run_in_tree(host: Node) -> void:
	_host = host
	await _through_the_shell()
	EventBus.seek_changed.disconnect(_note_seek)
	EventBus.tick_advanced.disconnect(_note_tick)
	finish()


func _note_seek(active: bool, reason: String) -> void:
	if not active:
		_ended.append(reason)


func _note_tick(tick: int) -> void:
	_ticks_seen.append(tick)


# ------------------------------------------------------------------ the clock

func _state() -> String:
	return JSON.stringify([GameState.to_dict(), RngService.to_dict(), HistoryLog.total_recorded])


## Frames by hand, so the spec does not depend on how fast they really come.
func _run_frames(most: int = 5000) -> int:
	var frames := 0
	while SimClock.seeking and frames < most:
		SimClock._process(0.033)
		frames += 1
	return frames


func _same_world_as_plain_ticks() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(40)
	SimClock.set_time_scale(4.0)
	SimClock.begin_seek(&"turning", 90)
	check(SimClock.seeking, "a seek should begin")
	check_eq(SimClock.time_scale, 0.0, "the ordinary clock should be stopped during a seek")
	_ticks_seen.clear()
	_run_frames()
	check_eq(SimClock.current_tick, 130, "a seek nobody ends should run exactly to its limit")
	check_eq(_ticks_seen.size(), 90, "every tick should be played")
	var in_order := true
	for i in _ticks_seen.size():
		in_order = in_order and _ticks_seen[i] == 41 + i
	check(in_order, "and in order, none twice")
	check_eq(_ended.back(), "limit", "the end of the century should say so")
	check(SimClock.is_paused(), "the clock should be left stopped")
	var sought := _state()
	var after := _continued(30)

	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(130)
	check(_state() == sought, "the world after a seek should be the one plain ticks make")
	check(_continued(30) == after, "and should go on the same way")


func _continued(ticks: int) -> String:
	SimTestHarness.advance(ticks)
	return _state()


func _limit_and_cancel() -> void:
	SimTestHarness.fresh_world(SEED)
	SimClock.begin_seek(&"turning")
	check_eq(SimClock.seek_limit_tick, 100 * SimConfig.TICKS_PER_YEAR,
		"a seek should give up after a century")
	SimClock._process(0.033)
	var at := SimClock.current_tick
	check_gt(float(at), 0.0, "a frame of seeking should run at least one tick")
	SimClock.end_seek("cancelled")
	check(not SimClock.seeking, "a cancelled seek should end at once")
	check_eq(SimClock.current_tick, at, "cancelling should not run another tick")
	SimClock._process(1.0)
	check_eq(SimClock.current_tick, at, "the clock should stay stopped after a cancelled seek")

	SimClock.begin_seek(&"turning")
	SimClock.set_time_scale(2.0)
	check(not SimClock.seeking, "taking hold of the clock should end a seek")
	check_eq(SimClock.time_scale, 2.0, "and give the clock over")
	SimClock.set_time_scale(0.0)

	SimClock.begin_seek(&"turning")
	SimTestHarness.fresh_world(SEED)
	check(not SimClock.seeking, "a new world should not inherit a seek")

	# The phone being put away: the seek stops, and what is saved is still.
	SimClock.begin_seek(&"turning")
	SimClock._process(0.033)
	at = SimClock.current_tick
	var seeking_when_saved := [true]
	var on_save := func(_slot: int): seeking_when_saved[0] = SimClock.seeking
	EventBus.save_completed.connect(on_save)
	SimClock.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	EventBus.save_completed.disconnect(on_save)
	check_eq(_ended.back(), "app_paused", "putting the phone away should end a seek")
	check(not seeking_when_saved[0], "and end it before the world is saved")
	SimClock._process(5.0)
	check_eq(SimClock.current_tick, at, "and nothing should run on afterwards")
	SaveManager.delete_save(SaveManager.AUTOSAVE_SLOT)


## The news that ends a seek is heard while its season is still being worked
## out. That season is finished before the seek ends.
func _stops_mid_tick_on_a_whole_one() -> void:
	SimTestHarness.fresh_world(SEED)
	var asked_at := [-1]
	var still_seeking := [false]
	var stopper := func(e: HistoryEvent):
		if asked_at[0] < 0:
			asked_at[0] = e.tick
			SimClock.end_seek("found")
			still_seeking[0] = SimClock.seeking
	EventBus.event_recorded.connect(stopper)
	_ticks_seen.clear()
	SimClock.begin_seek(&"turning")
	_run_frames()
	EventBus.event_recorded.disconnect(stopper)
	check(asked_at[0] > 0, "something should happen in a century")
	check(still_seeking[0], "a seek asked to end inside a tick should wait for it")
	check_eq(SimClock.current_tick, asked_at[0], "and stop on that very tick")
	check_eq(_ticks_seen.back(), asked_at[0], "which should have been played to its end")
	check_eq(_ended.back(), "found", "for the reason it was given")


## A frame spends a budget rather than a number of ticks, and what it still owes
## is played in the frames after it.
func _normal_play_keeps_its_count() -> void:
	SimTestHarness.fresh_world(SEED)
	SimClock.set_time_scale(4.0)
	_ticks_seen.clear()
	SimClock._process(5.0)
	check(not _ticks_seen.is_empty(), "a frame that owes ticks should play at least one")
	var guard := 0
	while guard < 100:
		SimClock._process(0.0)
		guard += 1
	check_eq(_ticks_seen.size(), 20, "five seconds at 4x should be twenty ticks however many frames")
	SimClock._process(1000.0)
	for i in 100:
		SimClock._process(0.0)
	check_eq(_ticks_seen.size(), 20 + SimConfig.MAX_TICKS_PER_FRAME,
		"a hopeless backlog should be dropped, not compounded")
	SimClock.set_time_scale(4.0)
	_ticks_seen.clear()
	var stopper := func(_tick: int): SimClock.set_time_scale(0.0)
	EventBus.tick_advanced.connect(stopper)
	SimClock._process(5.0)
	EventBus.tick_advanced.disconnect(stopper)
	check_eq(_ticks_seen.size(), 1, "a tick that stops the clock should be the last")


# ----------------------------------------------------------- what it stops for

func _item(type: HistoryEvent.EventType, payload: Dictionary, org: StringName = &"") -> Dictionary:
	var e := HistoryEvent.new()
	e.event_type = type
	e.payload = payload
	e.subject_org_id = org
	return NewsFeed.classify(e)


func _turning_points_are_read_from_events() -> void:
	SimTestHarness.fresh_world(SEED)
	var state: Organization = GameState.organizations_of_kind(
		Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var house: Organization = GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	const T := HistoryEvent.EventType
	for item: Dictionary in [_item(T.INCIDENT, {"incident_kind": "capital_seizure"}),
			_item(T.GREATNESS, {}), _item(T.DOCTRINE, {"action": "born"}),
			_item(T.DOCTRINE, {"action": "adopted"}), _item(T.SUCCESSION, {}, state.org_id),
			_item(T.OFFICE, {"action": "hereditary", "office": "regent",
				"house": String(house.org_id)})]:
		check(NewsFeed.is_turning_point(item), "%s should be a turning point" % item.get("label"))
	# Works are common: a ruler's counts, and a town's first (test_deeds). A death does
	# whichever of them it is.
	for seat: String in ["ruler", "head", ""]:
		var work := _item(T.DEED, {"kind": "build", "seat": seat, "landmark": "橋", "thing": "bridge"})
		check_eq(NewsFeed.is_turning_point(work), seat == "ruler", "a work by '%s'" % seat)
		var fallen := _item(T.DEED, {"kind": "hunt", "seat": seat, "dead": true})
		check_eq(NewsFeed.is_turning_point(fallen), seat != "", "'%s' killed by a beast" % seat)
	for item: Dictionary in [_item(T.BIRTH, {}), _item(T.SUCCESSION, {"contested": true}, house.org_id),
			_item(T.POWER_TRANSFER, {"honour": true}, house.org_id),
			_item(T.POWER_TRANSFER, {"war_id": "w", "battle": {}}),
			_item(T.DISASTER_OCCURRED, {"definition_id": "plague"}),
			_item(T.OFFICE, {"action": "hereditary", "office": "treasurer",
				"house": String(house.org_id)})]:
		check(not NewsFeed.is_turning_point(item),
			"%s should not be a turning point" % item.get("label", "a birth"))

	var fall := _item(T.INCIDENT, {"incident_kind": "capital_seizure"})
	var great := _item(T.GREATNESS, {})
	var told := {"weight": NewsFeed.Weight.NOTABLE, "oracle": "resolved"}
	var near := {"weight": NewsFeed.Weight.NOTABLE, "oracle": "nearing"}
	var late := {"weight": NewsFeed.Weight.NOTABLE, "oracle": "pressing"}
	for target: Dictionary in NewsFeed.SEEK_TARGETS:
		check(NewsFeed.stops_seek(target["id"], fall), "a rupture should stop any seek")
		check(NewsFeed.stops_seek(target["id"], told), "a settled prophecy should stop any seek")
	check(NewsFeed.stops_seek(&"turning", great), "a turning point should stop the usual seek")
	check(NewsFeed.stops_seek(&"turning", late), "a prophecy running out should stop it too")
	check(not NewsFeed.stops_seek(&"turning", near), "a prophecy drawing near should not")
	check(not NewsFeed.stops_seek(&"major", great), "a turning point is not a great event")
	check(not NewsFeed.stops_seek(&"major", late), "nor is a deadline")
	check(NewsFeed.stops_seek(&"oracle", near), "the oracle's seek stops for a prophecy nearing")
	check(not NewsFeed.stops_seek(&"oracle", great), "and not for somebody else's story")


func _every_target_is_described() -> void:
	for target: Dictionary in NewsFeed.SEEK_TARGETS:
		for key: String in ["label", "button", "hint", "running", "quiet"]:
			check(not String(target.get(key, "")).is_empty(), "%s should say its %s" % [target["id"], key])
	check_eq(NewsFeed.seek_target_named(&"no_such_thing")["id"], &"turning",
		"a target this version does not know should fall back to the usual one")


# ------------------------------------------------------------ through the shell

func _through_the_shell() -> void:
	# Where the first turning point is, found by playing it plainly first.
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(60)
	var first := [-1]
	var finder := func(e: HistoryEvent):
		if first[0] < 0 and NewsFeed.is_turning_point(NewsFeed.classify(e)):
			first[0] = e.tick
	EventBus.event_recorded.connect(finder)
	while first[0] < 0 and SimClock.current_tick < 460:
		SimTestHarness.advance(1)
	EventBus.event_recorded.disconnect(finder)
	check(first[0] > 0, "there should be a turning point to find")
	var plain := _state()

	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(60)
	UiSettings.set_seek_target(&"turning")
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	_host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	shell.show_tab("chronicle")
	await _frames(2)

	# With the shell listening, by the button, in real frames.
	var chronicle: Control = shell._screens["chronicle"]
	var rebuilt := [0]
	chronicle._list.child_entered_tree.connect(func(_n: Node): rebuilt[0] += 1)
	shell._news_bar._skip.chosen.emit()
	check(SimClock.seeking, "the button in the news bar should start a seek")
	check(shell._seek.visible, "the overlay should be up")
	check(not chronicle.is_visible_in_tree(), "the open screen should be put away")
	var before_end := [0]
	var counter := func(_tick: int): before_end[0] = rebuilt[0]
	EventBus.tick_advanced.connect(counter)
	var guard := 0
	while SimClock.seeking and guard < 3000:
		await _frames(1)
		guard += 1
	EventBus.tick_advanced.disconnect(counter)
	check_eq(SimClock.current_tick, first[0],
		"the seek should stop on the first turning point and no earlier")
	check(_state() == plain, "with every screen listening, the world is still the plain one")
	check_eq(before_end[0], 0, "no screen should have been rebuilt while the clock ran ahead")
	check_gt(float(rebuilt[0]), 0.0, "the open screen should be brought up to date at the end")
	check(SimClock.is_paused(), "the clock should be left stopped")
	check(chronicle.is_visible_in_tree(), "the world should be back")
	check(shell._news.has_banner(), "and a card should say what happened")
	await _late_touches_land_on_nothing(shell)

	# On from the card; a touch stops it, wherever it lands.
	shell._news._close_banner(0.0)
	shell._news.seek_again.emit()
	check(SimClock.seeking, "the card should be able to run on")
	_touch(shell.get_global_rect().get_center(), true)
	check(not SimClock.seeking, "a touch should stop a seek")
	check_eq(_ended.back(), "cancelled", "as a cancelled one")
	check(not shell._news.has_banner(), "with nothing to announce")
	check(not shell._seek.visible, "and no wait before the world can be touched")
	_touch(shell.get_global_rect().get_center(), false)

	# A century in which nothing happened is said to have been one.
	SimClock.begin_seek(&"turning")
	SimClock.end_seek("limit")
	check(shell._news.has_banner(), "a quiet century should be told")
	check(_text_of(shell._news._banner).contains("百年、大きな転機はなかった"),
		"in so many words")
	shell._news.dismiss()

	# Small news on the way goes to the bar, the last of it only.
	shell._news_bar._waiting.clear()
	SimClock.begin_seek(&"turning")
	for i in 9:
		shell._news._queue({"weight": NewsFeed.Weight.NOTABLE, "label": "分家",
			"colour": Palette.HOUSE, "glyph": &"tree", "tab": "lineage", "subject": &"",
			"year": 60, "text": "通り過ぎた見出し その%d" % i})
	check(SimClock.seeking, "small news should not stop a seek")
	check(shell._news_bar._waiting.is_empty(), "nor crowd the bar while it runs")
	SimClock.end_seek("cancelled")
	check_eq(shell._news_bar._waiting.size(), NewsFeed.PASSED_KEEP,
		"the last few should be told once it ends")

	# A rupture and something smaller in one season: one card, the rupture's.
	SimClock.begin_seek(&"turning")
	shell._news._found.append({"weight": NewsFeed.Weight.NOTABLE, "label": "小", "colour": Palette.ACCENT,
		"glyph": &"scroll", "tab": "god", "subject": &"", "year": 60, "text": "小さい方"})
	shell._news._found.append({"weight": NewsFeed.Weight.MAJOR, "label": "王都制圧",
		"colour": Palette.DANGER, "glyph": &"flame", "tab": "incidents", "subject": &"",
		"year": 60, "text": "大きい方"})
	SimClock.end_seek("found")
	var told := _text_of(shell._news._banner)
	check(told.contains("大きい方") and told.contains("小さい方"), "both should be on the card")
	check(told.find("大きい方") < told.find("小さい方"), "the rupture first")
	# What it stopped for is also the last thing the bar tells, as it would have
	# been had the clock run at its ordinary pace.
	var texts: Array = shell._news_bar._waiting.map(func(item: Dictionary): return item["text"])
	check(not texts.is_empty() and texts.back() == "小さい方",
		"the bar should come to rest on what the seek stopped for")
	check(not texts.has("大きい方"), "a rupture is told on its card alone")
	shell._news.dismiss()

	await _every_rupture_is_read_in_peace(shell._news)

	# Nothing foretold: there is no such news to run to.
	Oracle.prophecies.clear()
	shell.begin_seek(&"oracle")
	check_eq(SimClock.seek_target, &"turning", "without a prophecy the usual seek is run instead")
	check_eq(UiSettings.seek_target(), &"oracle", "and the reader's choice is kept")
	check_eq(NewsFeed.seek_target_in_effect(&"oracle"), &"turning", "the button says so too")
	check_eq(NewsFeed.seek_target_in_effect(&"major"), &"major", "other choices stand")
	# The choice that is greyed out is still part of the glass that stops it.
	SimClock.running = false
	await _frames(2)
	_tap(shell._seek._pills.get_child(2).get_global_rect().get_center())
	check(not SimClock.seeking, "a touch on a choice that cannot be made should stop the seek")
	SimClock.running = true
	SimClock.end_seek("cancelled")
	UiSettings.set_seek_target(&"turning")

	shell.queue_free()
	await _frames(2)


## Several ruptures in one season: the clock runs under none of them, and picks up at
## the reader's own speed when the last has been read — or never stops, if they have
## asked for that.
func _every_rupture_is_read_in_peace(news: NewsFeed) -> void:
	SimClock.running = false
	var had := UiSettings.auto_pause()
	for pauses: bool in [true, false]:
		UiSettings.set_value("auto_pause", pauses)
		for count: int in [2, 3]:
			news._clear()
			await _frames(1)
			SimClock.set_time_scale(4.0)
			for i in count:
				news._queue({"weight": NewsFeed.Weight.MAJOR, "label": "破局%d" % i, "colour": Palette.DANGER,
					"glyph": &"flame", "tab": "incidents", "subject": &"", "year": 60, "text": "その%d" % i})
			for i in count:
				var guard := 0
				while not news.has_banner() and guard < 3000:
					news._since_last = 99.0
					await _frames(1)
					guard += 1
				check(news.has_banner(), "card %d of %d should come up" % [i + 1, count])
				check_eq(SimClock.time_scale, 0.0 if pauses else 4.0, "the clock under card %d of %d" % [i + 1, count])
				check_eq(news._pause_note.visible, pauses, "and the card should say so")
				news.dismiss()
				# Before the next has come up, too.
				check_eq(SimClock.time_scale, 0.0 if pauses and i < count - 1 else 4.0,
					"the clock after card %d of %d" % [i + 1, count])
	# A speed pressed between two of them: the second stops the clock as the first did,
	# and hands back the speed that was asked for.
	UiSettings.set_value("auto_pause", true)
	news._clear()
	await _frames(1)
	SimClock.set_time_scale(4.0)
	for i in 2:
		news._queue({"weight": NewsFeed.Weight.MAJOR, "label": "破局%d" % i, "colour": Palette.DANGER,
			"glyph": &"flame", "tab": "incidents", "subject": &"", "year": 60, "text": "その%d" % i})
	for i in 2:
		var guard := 0
		while not news.has_banner() and guard < 3000:
			news._since_last = 99.0
			await _frames(1)
			guard += 1
		check_eq(SimClock.time_scale, 0.0, "the clock under card %d, a speed having been pressed" % i)
		check(news._pause_note.visible, "and the card says that it has stopped")
		news.dismiss()
		if i == 0:
			SimClock.set_time_scale(1.0)
	check_eq(SimClock.time_scale, 1.0, "the speed the reader asked for between the cards")
	UiSettings.set_value("auto_pause", had)
	SimClock.set_time_scale(0.0)
	SimClock.running = true


## A seek that ends by itself brings back the screens under a finger that was on
## its way to stop it. That touch is about the seek, not about what it now hits.
func _late_touches_land_on_nothing(shell: Control) -> void:
	await _frames(1)
	check(shell._seek.settling(), "the glass should stay deaf for a moment")
	var tab: String = shell.current_tab()
	var tick := SimClock.current_tick
	shell._news_bar._current = {"weight": NewsFeed.Weight.NOTABLE, "label": "旧",
		"colour": Palette.HOUSE, "glyph": &"tree", "tab": "power", "subject": &"", "year": 1, "text": "前の見出し"}
	var card: Array[Node] = shell._news._banner.find_children("*", "Button", true, false)
	check_eq(card.size(), 3, "a card a seek stopped on should offer three answers")
	var places: Array[Control] = [shell._news_bar._text, shell._news_bar._skip,
		shell._dock.get_child(0), shell._status._speed_buttons[3]]
	for button: Node in card:
		places.append(button as Control)
	for place in places:
		_tap(place.get_global_rect().get_center())
	shell.go_back()
	check(shell._news.has_banner(), "a late touch should not take the card away")
	check(not SimClock.seeking and SimClock.is_paused(), "nor start the clock")
	check_eq(shell.current_tab(), tab, "nor change the screen")
	var guard := 0
	while shell._seek.settling() and guard < 600:
		await _frames(1)
		guard += 1
	check(not shell._seek.visible, "and then the glass should be gone")
	check_eq(SimClock.current_tick, tick, "with the world where it was")
	_tap((card.back() as Button).get_global_rect().get_center())
	check(SimClock.seeking, "from then on a touch on the card should count")
	SimClock.end_seek("cancelled")
	await _frames(2)


func _tap(at: Vector2) -> void:
	_touch(at, true)
	_touch(at, false)


func _touch(at: Vector2, down: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = down
	click.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	click.position = at
	click.global_position = at
	_host.get_viewport().push_input(click, true)


func _text_of(node: Node) -> String:
	var out := ""
	if node is Label:
		out += (node as Label).text + "\n"
	for child in node.get_children():
		out += _text_of(child)
	return out


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame

extends Spec

## What the chronicle puts on a page: the turning points alone, the ordinary
## years folded, one affair under one headline, one family's story whole — and
## what an event came out of. Then the screen itself: that a followed event is
## brought to the reader, and that the page is not pulled away while it is read.

const TICKS := 1600

var _host: Node


func run() -> void:
	SimTestHarness.eventful_world(43, TICKS)
	_check_turning_points()
	_check_nothing_is_lost()
	_check_folds()
	_check_first_day()
	_check_affairs()
	_check_one_story()
	_check_stretch_of_years()
	_check_causes()
	_check_reading_changes_nothing()


func run_in_tree(host: Node) -> void:
	_host = host
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	shell.show_tab("chronicle")
	await _frames(4)
	var page: Control = shell._screens["chronicle"]
	await _screen_opens_on_turning_points(page)
	await _screen_follows(shell, page)
	await _screen_keeps_still(shell, page)
	# The years just played left ruptures waiting to be announced.
	shell._news._clear()
	await _screen_shows_causes(shell, page)
	await _screen_timeline(shell, page)
	shell.queue_free()
	await _frames(2)
	finish()


# ===================================================================== the page

func _rows(query: Dictionary, length := 100000) -> Array:
	return ChroniclePage.read(query, length)["rows"]


## Every event a list of rows shows, once for each time it is shown.
func _events_in(rows: Array) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	for row: Dictionary in rows:
		match row["row"]:
			"line":
				out.append(row["event"])
			"card":
				out.append(row["event"])
				out.append_array(row["members"])
			"fold":
				out.append_array(row["events"])
	return out


func _check_turning_points() -> void:
	# Held against the news itself, asked about every event there is.
	var expected := {}
	for e in HistoryLog.buffer:
		if NewsFeed.is_turning_point(NewsFeed.classify(e)):
			expected[e.event_id] = true
			check(ChroniclePage.is_turning(e), "%s should count as a turning point" % e.type_name())
		elif ChroniclePage.is_turning(e):
			check(e.event_type == HistoryEvent.EventType.FOUNDING and e.tick == 0, "only the first day is added to them")
	check_gt(float(expected.size()), 10.0, "a world of four centuries should have turning points")
	var shown := {}
	for row: Dictionary in _rows({"turning": true}):
		check(row["row"] in ["year", "card"], "turning points are told as cards")
		if row["row"] != "card":
			continue
		var among: Array = [row["event"]]
		among.append_array(row["members"])
		check(among.any(func(e: HistoryEvent) -> bool: return ChroniclePage.is_turning(e)), "a card without one")
		for e: HistoryEvent in among:
			shown[e.event_id] = true
	for id: StringName in expected:
		check(shown.has(id), "%s should be on the page" % HistoryLog.find_event(id).description)
	# Added to as time passes, the list is what a first reading would find.
	SimTestHarness.advance(60)
	var kept := ChroniclePage._turning_places().duplicate()
	ChroniclePage._turning_cursor = RecordCursor.new()
	check_eq(ChroniclePage._turning_places(), kept, "the list kept up should be the list read afresh")


func _check_nothing_is_lost() -> void:
	var seen := {}
	for query: Dictionary in [{}, {"kind": &"service"}]:
		var last := 1 << 40
		var rows := _rows(query)
		for e in _events_in(rows):
			check(not seen.has(e.event_id), "%s should be told once" % e.description)
			seen[e.event_id] = true
		for row: Dictionary in rows:
			if row["row"] == "year" and int(row["year"]) > -9999:
				check(int(row["year"]) < last, "the years should run backwards, each once")
				last = int(row["year"])
	var missing := 0
	for e in HistoryLog.buffer:
		if not seen.has(e.event_id) and not e.description.strip_edges().is_empty():
			missing += 1
	check_eq(missing, 0, "every line of the record should be on one page or the other")
	# In parts, the same rows as in one piece.
	var whole := _rows({})
	var part := ChroniclePage.read({}, 50)
	check(part["more"], "there should be more than a page of it")
	check((part["rows"] as Array).size() >= 50, "a page should be full")
	check_eq(_events_in(part["rows"]).size(), _events_in(whole.slice(0, (part["rows"] as Array).size())).size(),
		"and end with a whole year")


func _check_folds() -> void:
	var folds := 0
	for row: Dictionary in _rows({}):
		if row["row"] != "fold" or not String(row["id"]).begins_with("year:"):
			continue
		folds += 1
		var counts := [0, 0, 0]
		for e: HistoryEvent in row["events"]:
			check(e.event_type in [HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.MARRIAGE,
				HistoryEvent.EventType.DEATH], "only births, marriages and deaths are folded")
			counts[[HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.MARRIAGE,
				HistoryEvent.EventType.DEATH].find(e.event_type)] += 1
			if e.event_type == HistoryEvent.EventType.DEATH:
				check(not GameState.get_person(e.subject_person_id).ever_held_office(),
					"the death of somebody who held a seat is not folded away")
		var parts: Array[String] = []
		for i in 3:
			if counts[i] > 0:
				parts.append("%s%d" % [["誕生", "婚姻", "死没"][i], counts[i]])
		check_eq(row["title"], "・".join(parts), "a fold should say what is in it")
	check_gt(float(folds), 100.0, "most years should have a fold")
	# What never is a turning point is not offered among them.
	var possible := {}
	for e in HistoryLog.buffer:
		if ChroniclePage.is_turning(e):
			for kind: Dictionary in ChroniclePage.KINDS:
				if ChroniclePage.is_of_kind(e, kind["id"]):
					possible[kind["id"]] = true
	check(HistoryLog.buffer.any(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.DISASTER_OCCURRED), "this world should have had a calamity")
	for kind: Dictionary in ChroniclePage.KINDS:
		if kind.get("quiet", false):
			check(not possible.has(kind["id"]), "%s should never be a turning point" % kind["label"])
	for id: StringName in [&"reign", &"strife", &"branch", &"rank"]:
		check(possible.has(id), "%s should have been one in four centuries" % id)
	for kind: StringName in [&"life", &"branch"]:
		check(_rows({"kind": kind}).all(func(row: Dictionary) -> bool: return row["row"] != "fold"),
			"what was asked for by kind is not folded")


func _check_first_day() -> void:
	var rows := _rows({})
	var at := -1
	for i in rows.size():
		if rows[i]["row"] == "year" and int(rows[i]["year"]) == 0:
			at = i
	var day := rows.slice(at)
	var by_uji := day.filter(func(row: Dictionary) -> bool: return String(row.get("id", "")).begins_with("uji:"))
	check_eq(by_uji.size(), HouseNaming.all_uji().size(), "the first houses should be told by 氏")
	for row: Dictionary in by_uji:
		check((row["events"] as Array).size() > 1, "each with those who serve it")
	check(day.any(func(row: Dictionary) -> bool: return row["row"] == "card" and row["news"]["label"] == "建国"),
		"the founding of the state should stand out")
	check(day.size() < 30, "the first day should fit a screen or two (%d rows)" % day.size())
	check_eq(rows.back()["id"], "before", "and the founders' own lives come last")
	check_eq(_rows({"turning": true}).back()["news"]["label"], "建国", "the turning points begin with it")


func _check_affairs() -> void:
	var quarrels := 0
	var ends := 0
	var crowns := 0
	for row: Dictionary in _rows({}):
		if row["row"] != "card":
			continue
		var e: HistoryEvent = row["event"]
		for m: HistoryEvent in row["members"]:
			check_eq(m.tick, e.tick, "what is told together happened together")
		match e.event_type:
			HistoryEvent.EventType.INTRIGUE:
				quarrels += 1
				for other in HistoryLog.buffer:
					if other.payload.get("intrigue", "") == e.payload["id"] and other.tick == e.tick \
							and not other.description.is_empty():
						check((row["members"] as Array).has(other), "what a quarrel cost should be under it: %s" % other.description)
			HistoryEvent.EventType.DISSOLVED:
				ends += (row["members"] as Array).size()
			HistoryEvent.EventType.SUCCESSION:
				if row["news"]["label"] == "国の長" and HistoryLog.find_event(e.origin_event_id).tick == e.tick \
						and HistoryLog.find_event(e.origin_event_id).event_type == HistoryEvent.EventType.DEATH:
					crowns += 1
					check((row["members"] as Array).has(HistoryLog.find_event(e.origin_event_id)),
						"a ruler's death should be under the one who followed")
	check_gt(float(quarrels), 0.0, "there should have been quarrels")
	check_gt(float(ends), 0.0, "and houses whose end brought something with it")
	check_gt(float(crowns), 0.0, "and crowns passed on")

	# By hand: a war's first day, with a name.
	var split := _event(HistoryEvent.EventType.SCHISM, 9000, {"schism_kind": "civil_war",
		"organization": {"org_id": "org_x", "kind": "POLITICAL_SYSTEM"}}, &"org_x")
	split.subject_org_id = GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).org_id
	var war := _event(HistoryEvent.EventType.CONFLICT_DECLARED, 9000, {"event_name": "レス岬の乱",
		"war": {"side_a": "a", "side_b": String(split.subject_org_id), "cause": "split"}}, &"a")
	var general := _event(HistoryEvent.EventType.OFFICE, 9000, {"action": "appoint", "office": "general",
		"war_id": String(war.event_id)}, &"a")
	var birth := _event(HistoryEvent.EventType.BIRTH, 9000, {}, &"")
	var told := ChroniclePage.affairs_of([split, war, general, birth] as Array[HistoryEvent])
	check_eq(told.size(), 1, "a country's split, its war and its generals are one affair")
	check_eq(told[0]["event"], war, "told as the event that has a name")
	check_eq(told[0]["news"]["name"], "レス岬の乱", "by that name")
	check_eq(told[0]["members"], [split, general], "with the rest in the order they came")


var _made := 0

func _event(type: HistoryEvent.EventType, tick: int, payload: Dictionary, org: StringName) -> HistoryEvent:
	_made += 1
	var e := HistoryEvent.new()
	e.event_id = StringName("made_%d" % _made)
	e.event_type = type
	e.tick = tick
	e.payload = payload
	e.subject_org_id = org
	e.description = "手で書いた行%d。" % _made
	return e


func _check_one_story() -> void:
	var house := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	var rows := _rows({"org": house.org_id})
	check(rows.all(func(row: Dictionary) -> bool: return row["row"] != "fold"), "one family's story is not folded")
	var events := _events_in(rows)
	check_gt(float(events.size()), 5.0, "a family should have a story")
	for e in events:
		check(ChroniclePage.concerns_org(e, house.org_id), "and nothing else in it: %s" % e.description)
	var uji := _events_in(_rows({"org": house.uji_id, "uji": true}))
	check(uji.size() >= events.size(), "a 氏 has every story of its houses")
	var ruler := GameState.get_current_leader(GameState.organizations_of_kind(
		Organization.OrgKind.POLITICAL_SYSTEM)[0].org_id)
	var life := _events_in(_rows({"person": ruler.person_id}))
	check(life.any(func(e: HistoryEvent) -> bool: return e.event_type == HistoryEvent.EventType.BIRTH), "a life has its beginning")
	check(life.any(func(e: HistoryEvent) -> bool: return e.event_type == HistoryEvent.EventType.SUCCESSION), "and its height")


func _check_stretch_of_years() -> void:
	var from := 100 * SimConfig.TICKS_PER_YEAR
	var until := 150 * SimConfig.TICKS_PER_YEAR - 1
	for turning: bool in [true, false]:
		var events := _events_in(_rows({"turning": turning, "from": from, "until": until}))
		check_gt(float(events.size()), 0.0, "something should have happened in fifty years")
		check(events.all(func(e: HistoryEvent) -> bool: return e.tick >= from and e.tick <= until), "and all of it in them")
		var by_hand := _events_in(_rows({"turning": turning})).filter(
			func(e: HistoryEvent) -> bool: return e.tick >= from and e.tick <= until)
		check_eq(events.size(), by_hand.size(), "with nothing left out")


func _check_causes() -> void:
	var with_some := 0
	var of_all := 0
	for e in HistoryLog.buffer:
		if not ChroniclePage.is_turning(e):
			continue
		of_all += 1
		var links := CauseThread.of(e)
		check_eq(links.is_empty(), not CauseThread.has_any(e), "the button should be there exactly when there is something")
		check(links.size() <= CauseThread.LONGEST, "a thread should be short enough to read")
		var last: HistoryEvent = null
		for link in links:
			var cause: HistoryEvent = link["event"]
			check(ChroniclePage._before(cause, e), "a cause should come before what it caused")
			check(last == null or ChroniclePage._before(last, cause), "oldest first, none twice")
			check(not String(link["why"]).is_empty(), "with a word on what it was")
			last = cause
		if not links.is_empty():
			with_some += 1
	check_gt(float(with_some), of_all * 0.8, "nearly every turning point should have come from something (%d of %d)"
		% [with_some, of_all])
	# The first of all thoughts has none before it, but it was written of its times.
	var thought := Doctrine.new()
	thought.doctrine_id = &"doc_first"
	thought.name = "初めの論"
	GameState.doctrines[thought.doctrine_id] = thought
	var fall: HistoryEvent = HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool: return ChroniclePage.is_turning(e))[-1]
	var first := _event(HistoryEvent.EventType.DOCTRINE, SimClock.current_tick + 1,
		{"action": "born", "doctrine_id": "doc_first"}, &"")
	first.origin_event_id = fall.event_id
	check(CauseThread.of(first).any(func(l: Dictionary) -> bool: return l["event"] == fall),
		"a thought with no forerunner should lead back to what it was written under")
	GameState.doctrines.erase(thought.doctrine_id)
	# A quarrel goes back to how it began, and to the grudge it began with.
	for e in HistoryLog.buffer:
		if e.event_type == HistoryEvent.EventType.INTRIGUE and String(e.payload.get("action", "")) == "resolve" \
				and int(e.payload.get("motive_since", 0)) > 0:
			var stages := CauseThread.of(e).map(func(l: Dictionary) -> String: return l["why"])
			check(stages.has("この政争の始まり"), "a quarrel should lead back to its beginning")
			check(stages.has("遺恨のもと"), "and to what it was about")
			break


func _check_reading_changes_nothing() -> void:
	var before := var_to_bytes([GameState.to_dict(), RngService.to_dict(), HistoryLog.total_recorded])
	ChroniclePage.read({"turning": true}, 40)
	ChroniclePage.read({}, 40)
	for e in HistoryLog.buffer.slice(-400):
		CauseThread.of(e)
	check(var_to_bytes([GameState.to_dict(), RngService.to_dict(), HistoryLog.total_recorded]) == before,
		"reading should leave the world as it was")


# =================================================================== the screen

func _screen_opens_on_turning_points(page: Control) -> void:
	check_eq(page._mode, &"turning", "the chronicle should open on the turning points")
	check(not page._written.is_empty(), "and have some")
	page.open_mode(&"all")
	await _frames(2)
	var fold: Dictionary = _rows({}, 40).filter(func(row: Dictionary) -> bool: return row["row"] == "fold")[0]
	var inside: HistoryEvent = fold["events"][0]
	check(not page._written.has(inside.event_id), "a fold should open shut")
	page._toggle(fold["id"])
	await _frames(2)
	check(page._written.has(inside.event_id), "and unfold where it stands")
	page._toggle(fold["id"])
	await _frames(2)
	check(not page._written.has(inside.event_id), "and shut again")
	page._on_kind(&"heaven")
	check_eq(page._written.size(), 2, "a kind should show itself alone")
	page.open_mode(&"turning")
	check_eq(page._kind, &"", "one that is never a turning point is let go of among them")
	for i in ChroniclePage.KINDS.size():
		if ChroniclePage.KINDS[i]["id"] == &"heaven":
			check(not (page._kinds.get_child(i) as Control).visible, "and not offered there")
	page._until = 0
	page._from = 1
	page._rebuild()
	check(not (page._list.get_child(0) as Control).find_children("*", "Button", true, false).is_empty(),
		"an empty page should offer a way out")
	page._forget_span()


func _screen_follows(shell: Control, page: Control) -> void:
	# A headline from long ago, on another screen.
	shell._on_dock("map")
	var old: HistoryEvent = null
	for e in HistoryLog.buffer:
		if e.tick > 200 and ChroniclePage.is_turning(e):
			old = e
			break
	shell.reveal({"tab": "chronicle", "event": old.event_id})
	await _frames(8)
	check_eq(page._mode, &"turning", "a turning point is found among the turning points")
	_in_view(page, old, "a followed event")
	check_eq(page.current_focus().get("event"), old.event_id, "and is what the page is then about")
	# An ordinary death of the same time, folded among many.
	var quiet: HistoryEvent = null
	for e in HistoryLog.buffer:
		if e.tick > 260 and ChroniclePage.is_routine(e) and not Retainers.is_service_household_event(e):
			quiet = e
			break
	shell.reveal({"tab": "chronicle", "event": quiet.event_id})
	await _frames(8)
	check_eq(page._mode, &"all", "an ordinary line is found in the whole record")
	_in_view(page, quiet, "with its year unfolded, it")
	check(page._span_button.visible, "the page says it is open in the past")
	shell.go_back()
	await _frames(8)
	_in_view(page, old, "one step back, the first")
	# Somebody in service.
	for e in HistoryLog.buffer:
		if e.tick > 300 and e.event_type == HistoryEvent.EventType.BIRTH and Retainers.is_service_household_event(e):
			shell.reveal({"tab": "chronicle", "event": e.event_id})
			await _frames(8)
			_in_view(page, e, "a birth in a household in service")
			break
	await _screen_lands_everywhere(page)
	page._forget_span()
	check(not page._span_button.visible, "and can be brought back to the present")

	var house := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	shell.reveal({"tab": "chronicle", "org": house.org_id})
	await _frames(4)
	check_eq(page._org, house.org_id, "a house that is followed becomes what the page is about")
	page._scroll.scroll_vertical = 300
	await _frames(2)
	var at: int = page._scroll.scroll_vertical
	shell.reveal(house.org_id)
	await _frames(4)
	shell.step_back()
	await _frames(4)
	check_eq(page._org, house.org_id, "and still is on the way back")
	check(absi(page._scroll.scroll_vertical - at) <= 2, "at the same place")
	var person := GameState.get_person(house.leader_person_id)
	shell.reveal({"tab": "chronicle", "person": person.person_id})
	await _frames(4)
	check_eq([page._person, page._org], [person.person_id, &""], "or a person")
	page._on_follow_button()
	check_eq(page._person, &"", "until it is let go")
	shell.reveal({"tab": "chronicle", "event": &"evt_none", "org": &"org_none"})
	await _frames(4)
	check_eq(page._org, &"", "ids that name nothing are ignored")


## Wherever a link leads — among the households in service, where a year alone can
## fill a page, or in the thick of one 氏's story — the event is on the page.
func _screen_lands_everywhere(page: Control) -> void:
	# The most crowded there are: the last lines of the busiest years.
	var most: Array[HistoryEvent] = []
	var in_year := {}
	for e in HistoryLog.buffer:
		if e.tick > 0 and Retainers.is_service_household_event(e):
			var year := ChronicleText.year_of(e.tick)
			if not in_year.has(year):
				in_year[year] = []
			in_year[year].append(e)
	var years := in_year.keys()
	years.sort_custom(func(a: int, b: int) -> bool:
		return in_year[a].size() > in_year[b].size() if in_year[a].size() != in_year[b].size() else a < b)
	for year: int in years.slice(0, 12):
		# The years after this one are what would crowd it off the page.
		for near: int in [year - 3, year - 1, year]:
			if in_year.has(near):
				most.append(in_year[near][0])
	for e in most:
		page.focus_on({"event": e.event_id})
		check(page._written.has(e.event_id), "a link should land on its event: %s %s"
			% [ChronicleText.year(e.tick), e.description])
	# Whichever 氏 of this world has the most told of it.
	var uji: StringName = &""
	var its: Array[HistoryEvent] = []
	for candidate: StringName in HouseNaming.all_uji():
		var told := HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool:
			return ChroniclePage.matches(e, {"org": candidate, "uji": true}))
		if told.size() > its.size():
			uji = candidate
			its = told
	check_gt(float(its.size()), 400.0, "a 氏 should have a long story")
	for i in range(0, its.size(), maxi(1, its.size() / 60)):
		page.follow_org(uji, true)
		page.focus_on({"event": its[i].event_id})
		check(page._org == uji and page._written.has(its[i].event_id), "and in one 氏's story: %s %s"
			% [ChronicleText.year(its[i].tick), its[i].description])
	page._on_follow_button()
	await _frames(2)


func _in_view(page: Control, e: HistoryEvent, what: String) -> void:
	check(page._written.has(e.event_id), "%s should be on the page" % what)
	if not page._written.has(e.event_id):
		return
	var entry: Control = page._written[e.event_id]
	var window: Rect2 = page._scroll.get_global_rect()
	check(window.has_point(entry.global_position + Vector2(8, 8)), "%s should be in view" % what)


func _screen_keeps_still(shell: Control, page: Control) -> void:
	page.open_mode(&"all")
	await _frames(3)
	page._scroll.scroll_vertical = 500
	await _frames(2)
	var first: Node = page._list.get_child(0)
	SimTestHarness.advance(8)
	page._since_refresh = 9.0
	await _frames(3)
	check(page._list.get_child(0) == first and page._scroll.scroll_vertical == 500,
		"what is being read should not be rewritten under the reader")
	check(page._news_pill.visible, "but they should be told there is more")
	await _fold_opens_in_place(page)
	# Gone to another screen for a while: what was missed is counted on return.
	var counted: int = page._fresh
	first = page._list.get_child(0)
	shell._on_dock("map")
	SimTestHarness.advance(12)
	await _frames(2)
	shell._on_dock("chronicle")
	await _frames(3)
	check(page._list.get_child(0) == first, "coming back should find the page as it was left")
	check_gt(float(page._fresh), float(counted), "and be told of what happened meanwhile")
	var query: Dictionary = page._query()
	var missed := HistoryLog.buffer.slice(ChroniclePage.place_after(page._as_of)).filter(
		func(e: HistoryEvent) -> bool: return ChroniclePage.matches(e, query))
	check_eq(page._fresh, missed.size(), "of all of it")
	check(page._news_pill.visible and page._news_pill.text.contains(str(missed.size())), "in so many words")
	# Scrolled up by hand, with the clock stopped, it takes it in by itself.
	page._scroll.scroll_vertical = 0
	page._since_refresh = 9.0
	await _frames(3)
	check(page._list.get_child(0) != first and page._fresh == 0, "at the top nothing should be left out of date")
	page._scroll.scroll_vertical = 500
	await _frames(2)
	first = page._list.get_child(0)
	SimTestHarness.advance(8)
	page._since_refresh = 9.0
	await _frames(3)
	page._news_pill.pressed.emit()
	await _frames(3)
	check(page._list.get_child(0) != first and page._scroll.scroll_vertical == 0, "and be able to go to it")
	check(not page._news_pill.visible, "after which it is not new")
	# At the top the page keeps up.
	first = page._list.get_child(0)
	SimTestHarness.advance(8)
	page._since_refresh = 9.0
	await _frames(3)
	check(page._list.get_child(0) != first, "at the top the page should keep up by itself")
	# Away from the screen nothing is written until it is come back to.
	shell._on_dock("map")
	first = page._list.get_child(0)
	SimTestHarness.advance(8)
	await _frames(3)
	check(page._list.get_child(0) == first, "a page nobody is looking at should not be rewritten")
	shell._on_dock("chronicle")
	check(page._list.get_child(0) != first, "until somebody does")


## A fold far down the page, opened after years have passed since it was written.
func _fold_opens_in_place(page: Control) -> void:
	SimTestHarness.advance(40)
	page._since_refresh = 9.0
	await _frames(2)
	var fresh: int = page._fresh
	check_gt(float(fresh), 0.0, "something should have happened in ten years")
	var query: Dictionary = page._query()
	query["as_of"] = page._as_of
	var folds: Array = ChroniclePage.read(query, page._shown)["rows"].filter(
		func(row: Dictionary) -> bool: return row["row"] == "fold" and not page._open.get(row["id"], false))
	# One that can be told by its title from all the others.
	folds = folds.filter(func(row: Dictionary) -> bool:
		return page._list.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
			return b.text.begins_with(row["title"] + "　")).size() == 1)
	var fold: Dictionary = folds[mini(2, folds.size() - 1)]
	var inside: HistoryEvent = fold["events"][0]
	var button := _button_saying(page, fold["title"])
	page._scroll.scroll_vertical = int(button.global_position.y - page._list.global_position.y) - 200
	await _frames(2)
	# Within the page: the screen itself may still be sliding in.
	var at: float = button.global_position.y - page._scroll.global_position.y
	button.pressed.emit()
	await _frames(3)
	check(page._written.has(inside.event_id), "a fold should open though time has passed")
	check_near(_button_saying(page, fold["title"]).global_position.y - page._scroll.global_position.y, at, 0.5, "where it stands")
	check(page._fresh == fresh and page._news_pill.visible, "with what is new still to be announced")
	var oldest: int = page._written.size()
	page._on_more()
	await _frames(3)
	check(page._written.size() > oldest and page._fresh == fresh, "nor should reading further back bring it in")
	check_near(_button_saying(page, fold["title"]).global_position.y - page._scroll.global_position.y, at, 0.5, "or move the page")


func _button_saying(page: Control, title: String) -> Button:
	for button: Button in page._list.find_children("*", "Button", true, false):
		if button.text.begins_with(title + "　"):
			return button
	return null


func _screen_shows_causes(shell: Control, page: Control) -> void:
	page.open_mode(&"turning")
	await _frames(3)
	var told: HistoryEvent = null
	for e in HistoryLog.buffer:
		if ChroniclePage.is_turning(e) and CauseThread.of(e).size() >= 2:
			told = e
	var links := CauseThread.of(told)
	var sheet: Sheet = page.show_causes(told)
	await _frames(3)
	check(sheet.is_in_group(Sheet.GROUP), "what led to an event should open as a sheet")
	check(sheet.body.get_child_count() > links.size(), "with every step, and the event itself")
	shell.go_back()
	await _frames(2)
	check(not sheet.is_in_group(Sheet.GROUP), "that the back button closes")


func _screen_timeline(shell: Control, page: Control) -> void:
	page.open_mode(&"timeline")
	await _frames(5)
	var panel: TimelinePanel = page._timeline
	var canvas := panel.canvas
	check(panel.is_visible_in_tree() and not page._scroll.is_visible_in_tree(), "the 年表 should take the page")
	check(canvas.shows_all(), "and open on all of history")
	check_eq(canvas.years_shown(), Vector2i(0, SimClock.year()), "from the first year to this one")
	for band in canvas.bands:
		var box := canvas._box_of(band)
		if box.position.y > TimelineCanvas.RULER and box.end.y < canvas.size.y - TimelineCanvas.GRAPH:
			var hit := canvas.band_at(box.get_center())
			check(hit["group"] == band["group"] and hit["lane"] == band["lane"], "%s should answer where it is drawn" % band["label"])
	_a_finger_finds_a_band(canvas)
	panel._on_span(1)
	await _frames(2)
	check_near(canvas.years_shown().y - canvas.years_shown().x, 100, 5, "a century should be a century")
	var tall := canvas._box_of(canvas.bands[0]).size.y
	canvas.set_zoom_about(canvas.view_zoom * 2.0, canvas.size * 0.5)
	check_near(canvas._box_of(canvas.bands[0]).size.y, tall, 0.01, "coming closer should not change the rows")
	canvas._pan_by(Vector2(90000, 90000))
	canvas._clamp_view()
	check(canvas.x_of(0) <= TimelineCanvas.PAD + 0.5 and canvas.view_offset.y <= 0.0, "history cannot be dragged off the screen")
	canvas._pan_by(Vector2(-900000, 0))
	canvas._clamp_view()
	check(canvas.x_of(canvas.now) >= canvas.size.x - TimelineCanvas.PAD - 0.5, "at either end")

	# The three ways of looking each light their own button.
	for i in 3:
		panel._on_span(i)
		await _frames(2)
		check_eq(panel._spans.map(func(b: Button) -> bool: return b.button_pressed), [i == 0, i == 1, i == 2],
			"the button that was pressed should be the one that is lit")
	check_near(canvas.years_shown().x, SimClock.year() - TimelineCanvas.LATELY, 1, "今 should be the latest years")
	check_eq(canvas.years_shown().y, SimClock.year(), "up to this one")
	panel._on_span(0)
	await _a_chosen_band_stays_in_sight(panel)
	shell._news._clear()

	# A band, what it was, and the way there and back.
	var band: Dictionary = canvas.bands.filter(func(b: Dictionary) -> bool: return b["group"] == &"rule")[0]
	panel.choose(band)
	await _frames(2)
	check(panel._record.visible, "a chosen band should say what it was")
	shell.reveal({"tab": "chronicle", "event": band["event"]})
	await _frames(8)
	_in_view(page, HistoryLog.find_event(band["event"]), "the news of that time")
	shell.go_back()
	await _frames(8)
	check_eq(page._mode, &"timeline", "and back should lead to the 年表")
	check_eq(canvas.chosen.get("event"), band["event"], "with the band still chosen")
	shell._on_dock("chronicle")
	shell.go_back()
	await _frames(2)
	check(canvas.chosen.is_empty(), "back puts the band away before leaving")
	check_eq(shell.current_tab(), "chronicle", "without leaving")
	# Another world.
	panel.choose(canvas.bands[0])
	SimTestHarness.fresh_world(9)
	EventBus.world_reset.emit()
	await _frames(4)
	check(canvas.chosen.is_empty() and canvas.now == 0, "a new world should start a new 年表")
	SimTestHarness.advance(5 * SimConfig.TICKS_PER_YEAR)
	panel.refresh()
	await _frames(2)
	check_gt(canvas.x_of(canvas.now) - canvas.x_of(0), canvas.size.x * 0.4, "five years should fill half of it, not a corner")
	# Nor is a page of the last world left standing for being scrolled down.
	page.open_mode(&"all")
	page._scroll.scroll_vertical = 500
	await _frames(2)
	var left: Node = page._list.get_child(0)
	shell._on_dock("map")
	SimTestHarness.fresh_world(10)
	EventBus.world_reset.emit()
	shell._on_dock("chronicle")
	await _frames(3)
	check(not is_instance_valid(left) and page._scroll.scroll_vertical == 0, "a page of another world should be gone")


## A finger a little above or below a band means it, unless it is on another.
func _a_finger_finds_a_band(canvas: TimelineCanvas) -> void:
	var kept := canvas.bands
	var ink := Palette.ACCENT
	var one := {"group": &"noble", "lane": 0, "start": 0, "end": canvas.now, "colour": ink, "event": &"one"}
	var two := {"group": &"noble", "lane": 1, "start": canvas.now / 2, "end": canvas.now, "colour": ink, "event": &"two"}
	canvas.bands = [one, two] as Array[Dictionary]
	var box := canvas._box_of(one)
	var below := box.end.y + 9.0
	check_eq(canvas.band_at(Vector2(box.position.x + 20.0, below)).get("event"), &"one", "with nothing below, the one above")
	check_eq(canvas.band_at(Vector2(box.end.x - 20.0, below)).get("event"), &"two", "or else the one that is touched")
	check(canvas.band_at(Vector2(box.position.x + 20.0, below + 20.0)).is_empty(), "and none far from both")
	canvas.bands = kept


## The card of a band takes room from the rows; the band must not go under for it.
func _a_chosen_band_stays_in_sight(panel: TimelinePanel) -> void:
	var canvas := panel.canvas
	var height := canvas.size.y
	for band in canvas.bands:
		if not band["group"] in [&"noble", &"great", &"state"]:
			continue
		panel.choose({})
		canvas.view_offset.y = 0.0
		await _frames(1)
		# Brought just above the graph by hand, where a finger can reach it.
		canvas.view_offset.y = minf(0.0, canvas._rows_space() - canvas._top_of(band) - 30.0)
		canvas._clamp_view()
		panel.choose(band)
		await _frames(3)
		var box := canvas._box_of(band)
		check(box.position.y >= TimelineCanvas.RULER and box.end.y <= canvas.size.y - TimelineCanvas.GRAPH,
			"%s should still be seen once chosen (%s of %s)" % [band["label"], box, canvas.size])
	check(canvas.size.y < height, "the card should have been taller than the numbers")
	# A year going by does not take the card's buttons from under the finger.
	var living: Dictionary = canvas.bands.filter(func(b: Dictionary) -> bool:
		return b["group"] == &"state" and int(b["end"]) < 0)[0]
	panel.choose({})
	panel.choose(living)
	var button: Node = panel._record.find_children("*", "Button", true, false)[1]
	var said: String = panel._record_detail.text
	SimTestHarness.advance(8)
	panel.refresh()
	await _frames(2)
	check(is_instance_valid(button) and button.is_inside_tree(), "the card should not be made again every year")
	check(panel._record_detail.text != said, "though it goes on counting")
	panel.choose({})


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame

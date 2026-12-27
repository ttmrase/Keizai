extends Spec

## 見守る: the reader's list of whom to follow.
##
## Three promises. It is only a way of looking: a world lives the same life with
## somebody watched in it as without. It belongs to its world: saved with it, gone
## with it, empty in a save from before. And it brings news without a flood of it:
## what is near to somebody watched always comes, what is not is told now and then,
## and neither pushes the other off the bar.

const SLOT := 9
const SEED := 42

var _host: Node


func run() -> void:
	ContentRegistry.ensure_loaded()
	_who_can_be_watched()
	_saved_with_its_world()
	_an_old_save_has_nobody()
	_whose_news_it_is()
	_a_deed_of_theirs()
	_the_world_does_not_know()
	_nor_what_it_is_called()
	_no_flood()
	_what_it_says_of_them()
	_the_seek()
	SaveManager.delete_save(SLOT)


func run_in_tree(host: Node) -> void:
	_host = host
	await _in_the_shell()
	await _fits_over_every_world()
	Watchlist.forget()
	finish()


func _nobles() -> Array[Organization]:
	return GameState.organizations_of_kind(Organization.OrgKind.HOUSE).filter(
		func(house: Organization) -> bool: return house.is_noble())


func _state() -> Organization:
	return GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]


# -------------------------------------------------------------------- the list

func _who_can_be_watched() -> void:
	SimTestHarness.fresh_world(SEED)
	check(Watchlist.entries.is_empty(), "a new world has nobody watched in it")
	var houses := _nobles()
	check(not Watchlist.watch(_state().org_id), "a state is not somebody to watch")
	check(not Watchlist.watch(&"nobody"), "nor is somebody there never was")
	for i in Watchlist.MAX:
		check(Watchlist.watch(houses[i].org_id), "there should be room for the %dth" % (i + 1))
	check(Watchlist.watch(houses[0].org_id), "watching somebody twice is no matter")
	check_eq(Watchlist.entries.size(), Watchlist.MAX, "and puts them there once")
	check(Watchlist.is_full(), "five is all")
	check(not Watchlist.watch(houses[5].org_id), "a sixth has to wait")

	# Whoever is gone keeps a place only until it is wanted.
	var gone := houses[1]
	_end(gone)
	check(Watchlist.is_watched(gone.org_id), "a house that ended should stay on the list")
	check(Watchlist.has_ended(gone.org_id), "as one that has")
	check_eq(Watchlist.kept.size(), 1, "and its end should be kept")
	check(Watchlist.watch(houses[5].org_id), "its place can be taken")
	check(not Watchlist.is_watched(gone.org_id), "by whoever is watched next")
	check(not Farewells.of_subject(gone.org_id).is_empty(), "and its farewell read all the same")

	Watchlist.unwatch(houses[5].org_id)
	check(not Watchlist.is_watched(houses[5].org_id), "a mark can be taken off")
	var heir := houses[6]
	_end(houses[2])
	check(Watchlist.pass_on(houses[2].org_id, heir.org_id), "the watch can be handed on")
	check_eq(Watchlist.entries[1]["id"], heir.org_id, "in the same place")
	check(not Watchlist.pass_on(houses[2].org_id, houses[7].org_id), "but only by somebody who has it")

	SimTestHarness.fresh_world(SEED + 1)
	check(Watchlist.entries.is_empty() and Watchlist.kept.is_empty(), "another world has a list of its own")


func _end(house: Organization) -> HistoryEvent:
	return HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, SimClock.current_tick,
		"%sは絶えた。" % house.formal_name(), {"founding_house": true}, house.org_id)


func _saved_with_its_world() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(40)
	var house := _nobles()[0]
	Watchlist.watch(house.org_id)
	Watchlist.watch(house.leader_person_id)
	_end(_nobles()[3])
	Watchlist.kept.append({"event": &"e9", "id": house.org_id, "since": 7})
	Watchlist.leave_unread(&"e9")
	var before := Watchlist.to_dict()
	check(SaveManager.save_game(SLOT), "saving should succeed")
	SimTestHarness.fresh_world(7)
	check(Watchlist.unread.is_empty(), "nothing should be left of the last world's")
	check(SaveManager.load_game(SLOT), "loading should succeed")
	check_eq(Watchlist.to_dict(), before, "whom the reader watched should come back with the world")
	check(Watchlist.entries[0]["since"] is int, "with their seasons whole numbers")
	# Through JSON, which knows no whole numbers and no names.
	Watchlist.from_dict(JSON.parse_string(JSON.stringify(before)))
	check_eq(Watchlist.to_dict(), before, "and through JSON too")
	check(Watchlist.entries[0]["since"] is int and Watchlist.entries[0]["id"] is StringName, "settled again")


func _an_old_save_has_nobody() -> void:
	Watchlist.from_dict({})
	check(Watchlist.entries.is_empty() and Watchlist.kept.is_empty() and Watchlist.unread.is_empty(),
		"a save from before has nobody on the list")
	Watchlist.from_dict({"entries": [{"id": "nobody", "since": 3.0}, 5, null], "kept": "?", "unread": null})
	check(Watchlist.entries.is_empty(), "and what cannot be read is left out")


# ------------------------------------------------------------------- matching

func _event(type: HistoryEvent.EventType, payload: Dictionary, org: StringName, person: StringName,
		related: Array[StringName] = []) -> HistoryEvent:
	var e := HistoryEvent.new()
	e.event_id = &"made_up"
	e.event_type = type
	e.tick = SimClock.current_tick
	e.payload = payload
	e.subject_org_id = org
	e.subject_person_id = person
	e.related_person_ids = related
	e.description = "作り事。"
	return e


func _whose_news_it_is() -> void:
	SimTestHarness.fresh_world(SEED)
	const T := HistoryEvent.EventType
	var house := _nobles()[0]
	var other := _nobles()[1]
	var head := GameState.get_current_leader(house.org_id)
	var stranger := GameState.get_current_leader(other.org_id)
	check(Watching.whose(_event(T.DEATH, {}, &"", head.person_id)).is_empty(), "with nobody watched, nothing is theirs")
	Watchlist.watch(house.org_id)
	check_eq(Watching.whose(_event(T.DEATH, {}, &"", head.person_id)).get("id"), house.org_id,
		"the head's death is the house's news")
	check(Watching.whose(_event(T.DEATH, {}, &"", stranger.person_id)).is_empty(), "a stranger's is not")
	check(not Watching.whose(_event(T.INTRIGUE, {"action": "begin", "instigator": String(other.org_id),
		"target": String(house.org_id)}, other.org_id, stranger.person_id)).is_empty(), "nor does a quarrel go unheard by its target")
	check(not Watching.whose(_event(T.SUCCESSION, {"house": String(house.org_id)}, _state().org_id,
		head.person_id)).is_empty(), "a seat won for the house is its news")
	var quiet := _event(T.BIRTH, {}, &"", stranger.person_id)
	check_eq(int(Watching.mark(quiet, NewsFeed.classify(quiet))["weight"]), NewsFeed.Weight.NONE,
		"a stranger's child is no headline")

	# A daughter who has married away: news in the house she left, and in hers.
	SimTestHarness.advance(200)
	var seen := false
	for e in HistoryLog.buffer:
		if e.event_type != T.MARRIAGE or e.tick < 1:
			continue
		for id in e.related_person_ids:
			var p := GameState.get_person(id)
			if p.birth_house_org_id == &"" or Biography._house_before(p, e) != p.birth_house_org_id \
					or p.house_org_id == p.birth_house_org_id:
				continue
			Watchlist.forget()
			var left := GameState.get_organization(p.birth_house_org_id)
			if Watchlist.watch(left.org_id):
				check_eq(Watching.whose(e).get("id"), left.org_id, "a match is news in the house she left")
				seen = true
	check(seen, "somebody should have married out in fifty years")

	# Somebody watched: their child's death is theirs though it names only the child.
	for p in GameState.living_people():
		if p.children_ids.is_empty():
			continue
		Watchlist.forget()
		Watchlist.watch(p.person_id)
		var about := Watching.whose(_event(T.DEATH, {}, &"", p.children_ids[0]))
		check_eq(about.get("id"), p.person_id, "a child's death is their parent's news")
		break
	var told := Watching.mark(_event(T.OFFICE, {"action": "appoint", "office": "treasurer",
		"house": String(house.org_id)}, house.org_id, Watchlist.entries[0]["id"]), {"weight": NewsFeed.Weight.NONE})
	check_eq(int(told["weight"]), NewsFeed.Weight.NOTABLE, "an appointment nobody else hears of becomes a headline")
	check(told.has("watched"), "with the eye on it")


## Three answers, the one that holds is lit, and going by the speed can be gone back to.
func _when_a_ruler_dies(book: WatchSheet) -> void:
	var was: Variant = Watching.rulers_choice()
	for entry: Array in [WatchSheet.RULERS[1], WatchSheet.RULERS[2], WatchSheet.RULERS[0]]:
		var chips := book.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
			return WatchSheet.RULERS.any(func(one: Array) -> bool: return one[1] == b.text))
		check_eq(chips.size(), 3, "there are three answers")
		for chip: Button in chips:
			if chip.text == entry[1]:
				chip.button_pressed = not chip.button_pressed
				chip.pressed.emit()
		check_eq(Watching.rulers_choice(), entry[0], "%s is what was asked for" % entry[1])
		for chip: Button in chips:
			check_eq(chip.button_pressed, chip.text == entry[1], "and is the one that is lit")
		check(book.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == entry[2]), "with what it means")
	Watching.set_pauses_for_rulers(was)


## A deed of theirs is told as theirs: to their credit or not, with whoever did it, and
## leading to its article. Of a stranger it is told as it ever was.
func _a_deed_of_theirs() -> void:
	SimTestHarness.fresh_world(SEED)
	const T := HistoryEvent.EventType
	var house := _nobles()[0]
	var head := GameState.get_current_leader(house.org_id)
	var town: StringName = _ruled_by(house)[0]
	for told: Array in [["hunt", "slain", "武勲"], ["hunt", "fell", "魔物に倒れる"], ["open", "", "善行"], ["stay", "", "善行"],
			["hoard", "", "悪評"], ["flee", "", "悪評"], ["build", "", "事績"], ["harm", "", "領地の災い"]]:
		var doer: StringName = head.person_id if told[0] != "harm" else &""
		var e := _event(T.DEED, {"kind": told[0], "outcome": told[1], "settlement_id": String(town), "thing": "bridge"},
			house.org_id, doer)
		Watchlist.forget()
		var plain := Watching.mark(e, NewsFeed.classify(e))
		check(not plain.has("watched") and plain["label"] == Glyph.deed_look(e.payload)["label"], "a stranger's deed is what it was")
		for id: StringName in [house.org_id, head.person_id] if doer != &"" else [house.org_id]:
			Watchlist.forget()
			Watchlist.watch(id)
			var item := Watching.mark(e, NewsFeed.classify(e))
			check_eq(item.get("watched"), id, "%s is news of theirs" % told[0])
			check_eq(item["label"], told[2], "and is called what it is to them")
			check_eq(item["glyph"], Glyph.deed_look(e.payload)["glyph"], "under its own mark")
			check_eq(NewsFeed.face_of(item), doer, "with whoever did it")
			var focus := NewsFeed.focus_of(item)
			check(focus["tab"] == "chronicle" and focus["event"] == e.event_id, "and leads to its article: %s" % focus)
			check(not bool(item["slight"]), "it is no cousin's wedding")
	# Somebody avenged, though it was not they who did it.
	var other := GameState.get_current_leader(_nobles()[1].org_id)
	Watchlist.forget()
	Watchlist.watch(head.person_id)
	check_eq(Watching.whose(_event(T.DEED, {"kind": "hunt", "outcome": "slain", "avenged": String(head.person_id)},
		other.house_org_id, other.person_id)).get("id"), head.person_id, "to be avenged is news as well")
	Watchlist.forget()


## The same seasons with a list and without: the same world, down to the last bit,
## and the same chronicle.
func _the_world_does_not_know() -> void:
	SimTestHarness.eventful_world(SEED, 1200)
	var plain := _fingerprint()
	SimTestHarness.fresh_world(SEED)
	for house in _nobles().slice(0, 3):
		Watchlist.watch(house.org_id)
	Watchlist.watch(_state().leader_person_id)
	var told := {}
	var heard := [0]
	var reader := func(e: HistoryEvent):
		if Watching.mark(e, NewsFeed.classify(e), told).has("watched"):
			heard[0] += 1
		var farewell := Farewells.due(e)
		if not farewell.is_empty():
			Farewells.read(farewell)
	EventBus.event_recorded.connect(reader)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	SimTestHarness.advance(300)
	Watching.offers()
	GodPowerAPI.set_harvest_modifier(0.35)
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
	SimTestHarness.advance(300)
	GodPowerAPI.set_harvest_modifier(1.2)
	GodPowerAPI.set_ore_supply_rate(2.4)
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.2)
	SimTestHarness.advance(300)
	GodPowerAPI.set_monster_spawn_rate(0.4)
	SimTestHarness.advance(300)
	EventBus.event_recorded.disconnect(reader)
	check_gt(float(heard[0]), 50.0, "those watched should have had news")
	check(_fingerprint() == plain, "and the world should be the one nobody was watching")


## The same for everything else a reader does that is no act of the environment: towns
## and houses renamed, one of them to another's name, prophecies spoken, a world put
## away and its record thinned. Each renaming is an entry in the record and moves the id
## of every later one, so nothing may be decided by those, nor by what anything is
## called. Long enough for the country to go to war.
func _nor_what_it_is_called() -> void:
	# Which world goes to war in its first 160 years moves whenever the rules do: the
	# first there is from here on.
	var untouched := {}
	var world_seed := 40
	while untouched.is_empty() and world_seed < 60:
		world_seed += 1
		var lived := _lived(world_seed, false)
		if lived["war"]:
			untouched = lived
	check(not untouched.is_empty(), "there should be a world that goes to war, to be told of")
	if untouched.is_empty():
		return
	var read := _lived(world_seed, true)
	check_gt(float(read["spoken"]), 2.0, "there should have been something to foretell")
	check(read["war"], "and the war comes all the same")
	var told: Array = [untouched["told"], read["told"]]
	check_eq((told[1]["record"] as Array).size(), (told[0]["record"] as Array).size(), "as much should have happened")
	for i in mini(told[0]["record"].size(), told[1]["record"].size()):
		if told[0]["record"][i] != told[1]["record"][i]:
			check(false, "what the reader calls things changed the record: %s instead of %s" % [told[1]["record"][i], told[0]["record"][i]])
			break
	check(told[0]["world"] == told[1]["world"], "and the world should stand where it would have")


## 162 years of a world, left alone or with a reader renaming, watching and
## foretelling all the while: {told, spoken, war}.
func _lived(world_seed: int, reading: bool) -> Dictionary:
	var spoken := 0
	SimTestHarness.fresh_world(world_seed)
	for turn in 13:
		SimTestHarness.advance(50)
		if not reading:
			continue
		var houses := _nobles()
		check(NamingService.rename_settlement(GameState.world.settlements.keys()[turn % 8], "ヨミ%d谷" % turn), "a town is renamed")
		check(NamingService.rename_organization(houses[turn % houses.size()].org_id, "ヨミ%d" % turn), "and a house")
		if turn % 4 == 1:
			# Two families of one surname are two families.
			NamingService.rename_organization(houses[0].org_id, houses[1].display_name)
		Watchlist.watch(houses[turn % houses.size()].org_id)
		Oracle.might = 100.0
		if not Oracle.current_offers().is_empty():
			spoken += int(Oracle.declare(0))
		if turn == 9:
			HistoryLog.compact(SimClock.current_tick)
	return {"told": _all_but_the_names(), "spoken": spoken,
		"war": HistoryLog.backbone.any(func(e: HistoryEvent) -> bool: return e.payload.has("war"))}


## Every entry of the backbone but what it is told in, and the whole world with its
## dice: numbers, and ids other than those of entries. The stream names are drawn from
## is left out with the names.
func _all_but_the_names() -> Dictionary:
	var record: Array[String] = []
	for e in HistoryLog.backbone:
		record.append(var_to_str([e.type_name(), e.tick, e.subject_org_id, e.subject_person_id, _bare(e.payload)]))
	var state := GameState.to_dict()
	state.erase("next_event_seq")
	var dice := RngService.to_dict()
	(dice["streams"] if dice.has("streams") else dice).erase("naming")
	return {"record": record, "world": var_to_str(_bare([state, dice]))}


func _bare(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			if _is_plain(String(str(key))):
				out[str(key)] = _bare(value[key])
		return out
	if value is Array:
		return (value as Array).map(_bare)
	if value is String or value is StringName:
		return String(value) if _is_plain(String(value)) else ""
	return value


## Neither a name nor the id of an entry.
func _is_plain(word: String) -> bool:
	if word.contains("evt_"):
		return false
	for i in word.length():
		if word.unicode_at(i) > 126:
			return false
	return true


func _fingerprint() -> String:
	var told: Array[String] = []
	for e in HistoryLog.buffer:
		told.append("%s|%s|%s" % [e.event_id, e.description, var_to_str(e.payload)])
	return var_to_bytes([GameState.to_dict(), RngService.to_dict(), told]).hex_encode().sha256_text()


# ------------------------------------------------------------------ the flood

func _no_flood() -> void:
	SimTestHarness.fresh_world(41)
	for house in _nobles().slice(0, Watchlist.MAX):
		Watchlist.watch(house.org_id)
	var told := {}
	var last_slight := {}
	var headlines := [0]
	var close := [true]
	var listener := func(e: HistoryEvent):
		var item := Watching.mark(e, NewsFeed.classify(e), told)
		if not item.has("watched"):
			return
		headlines[0] += 1
		check(not String(item["text"]).is_empty() and not String(item["label"]).is_empty(), "a headline should say something")
		if bool(item["slight"]) and int(NewsFeed.classify(e)["weight"]) == NewsFeed.Weight.NONE:
			if e.tick - int(last_slight.get(item["watched"], -999)) < Watching.SLIGHT_GAP:
				close[0] = false
			last_slight[item["watched"]] = e.tick
	EventBus.event_recorded.connect(listener)
	SimTestHarness.advance(400)
	EventBus.event_recorded.disconnect(listener)
	print("    five houses, a century: %d headlines" % headlines[0])
	check(close[0], "a cousin's news should not come twice in five years")
	check_gt(float(headlines[0]), 60.0, "a century of five houses is full of news")
	check(headlines[0] < 500, "but not of more than can be read: %d" % headlines[0])


# --------------------------------------------------------------- how they are

func _what_it_says_of_them() -> void:
	SimTestHarness.eventful_world(41, 1600)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		var state := Watching.state_of(house.org_id)
		check(String(state[0]).length() in range(2, 9), "a house's state should fit its chip: %s" % state[0])
		check_eq(state[1] == Watching.GONE, not house.is_active(), "and say whether it still stands")
		if house.is_active() and GameState.house_members(house.org_id).size() == 1:
			check_eq(state[0], "あと1人", "the last of a house is what is said of it")
	var offers := Watching.offers()
	check(offers.size() <= Watching.OFFERS, "no more offers than can be weighed")
	for offer in offers:
		check(Watchlist.can_watch(offer["id"]), "whoever is offered can be watched")
		check(not String(offer["why"]).is_empty(), "with a reason")
	check(Watchlist.entries.is_empty(), "and nobody is put on the list by being offered")
	var kinds := {}
	for offer in offers:
		kinds[offer["kind"]] = int(kinds.get(offer["kind"], 0)) + 1
	check(kinds.values().all(func(n: int) -> bool: return n <= Watching.OF_ONE_KIND), "nor all for one reason")
	if not offers.is_empty():
		Watchlist.watch(offers[0]["id"])
		check(not Watching.offers().any(func(o: Dictionary) -> bool: return o["id"] == offers[0]["id"]),
			"whoever is watched already is not offered")


# -------------------------------------------------------------------- the seek

func _the_seek() -> void:
	SimTestHarness.fresh_world(SEED)
	check_eq(NewsFeed.seek_target_in_effect(&"watched"), &"turning", "with nobody watched the usual seek is run")
	var house := _nobles()[0]
	Watchlist.watch(house.org_id)
	check_eq(NewsFeed.seek_target_in_effect(&"watched"), &"watched", "with somebody, theirs")
	var near := {"weight": NewsFeed.Weight.NOTABLE, "watched": house.org_id, "slight": false}
	var slight := {"weight": NewsFeed.Weight.NOTABLE, "watched": house.org_id, "slight": true}
	check(NewsFeed.stops_seek(&"watched", near), "their news stops it")
	check(not NewsFeed.stops_seek(&"watched", slight), "a cousin's wedding does not")
	check(not NewsFeed.stops_seek(&"watched", {"weight": NewsFeed.Weight.NOTABLE}), "nor a stranger's")
	check(not NewsFeed.stops_seek(&"major", near), "and other seeks run past it")


# ------------------------------------------------------------------- on screen

func _in_the_shell() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(80)
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	_host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(6)
	var map: Control = shell._screens["map"]
	var strip: WatchStrip = map._watch
	var eye: HeadButton = map._watch_badge
	check(not strip.is_visible_in_tree(), "with nobody watched the strip takes no row of its own")
	check(eye.is_visible_in_tree() and eye.get_global_rect().end.x <= _wide(), "and the eye that leads to them is whole")
	var room: float = map._controls_end()
	var house := _nobles()[0]
	Watchlist.watch(house.org_id)
	await _frames(3)
	check_near(map._controls_end(), room, 0.5, "somebody watched takes no land away")
	eye.pressed.emit()
	await _frames(3)
	check(strip.is_visible_in_tree() and strip._chips.size() == 1, "the eye lets them down over the map")
	check_near(map._controls_end() - room, Palette.TOUCH_MIN, 0.5, "and the land makes room for them")
	check_eq(map._watched_seats().keys(), _ruled_by(house), "their land should be ringed")
	# Land changes hands, and the seat a family keeps from its founders does not.
	var town: SettlementState = GameState.world.settlements[_ruled_by(house)[0]]
	var taker := _nobles()[1]
	town.ruling_house_id = taker.org_id
	check(not map._watched_seats().has(town.id) or _ruled_by(house).is_empty(), "what another house rules is not theirs")
	Watchlist.unwatch(house.org_id)
	Watchlist.watch(taker.org_id)
	check(map._watched_seats().has(town.id), "but whoever has it now")
	Watchlist.unwatch(taker.org_id)
	town.ruling_house_id = house.org_id
	Watchlist.watch(house.org_id)
	await _frames(2)
	check_eq(strip._chips[0]["name"].text, house.short_name(), "by name")

	# A tap opens them.
	_tap(strip._chips[0]["chip"].get_global_rect().get_center())
	await _frames(6)
	check_eq(shell.current_tab(), "lineage", "a tap on them should open their record")
	var record: DetailSheet = shell._screens["lineage"]._detail
	check_eq(record.subject_id, house.org_id, "theirs and nobody else's")
	check(record._watch.visible, "with the eye on it")
	_tap(record._watch.get_global_rect().get_center())
	check(not Watchlist.is_watched(house.org_id), "which takes the mark off")
	_tap(record._watch.get_global_rect().get_center())
	check(Watchlist.is_watched(house.org_id), "and puts it back")
	shell.reveal(_state().org_id)
	await _frames(6)
	check(not record._watch.visible, "a state has no eye")

	# With five marked, a sixth asks which to give up.
	for other in _nobles().slice(1, Watchlist.MAX):
		Watchlist.watch(other.org_id)
	shell.reveal(_nobles()[6].org_id)
	await _frames(6)
	record._watch.pressed.emit()
	await _frames(4)
	var books := shell.find_children("*", "VBoxContainer", true, false).filter(
		func(n: Node) -> bool: return n is WatchSheet)
	check_eq(books.size(), 1, "a full list should be opened rather than silently refuse")
	if books.size() == 1:
		Watchlist.unwatch(house.org_id)
		await _frames(3)
		check(Watchlist.is_watched(_nobles()[6].org_id), "and room made there goes to whoever it was wanted for")
		(books[0] as WatchSheet)._sheet.close()
	await _wait(0.4)

	# The bar: strangers give way, the watched do not.
	var bar: NewsBar = shell._news_bar
	bar._waiting.clear()
	bar._current = {"text": "いまの見出し", "label": "", "colour": Palette.TEXT, "glyph": &"scroll"}
	bar._shown_for = 0.0
	for i in 5:
		bar.push(_headline("見守る者 %d" % i, true))
	for i in 12:
		bar.push(_headline("他人 %d" % i, false))
	var texts := bar._waiting.map(func(item: Dictionary) -> String: return item["text"])
	for i in 5:
		check(texts.has("見守る者 %d" % i), "news of the watched should not be pushed out (%d)" % i)
	check(texts.has("他人 11"), "and the latest of the rest is still told")
	check(texts.size() <= NewsBar.MAX_WAITING + 1, "without the bar filling up")
	for i in 8:
		bar.push(_headline("まだまだ %d" % i, true))
	check_eq(bar._waiting.filter(func(item: Dictionary) -> bool: return item.has("watched")).size(), 13,
		"however much of it there is")
	bar._waiting.clear()

	# What it told is told again word for word, and in full: not worked out anew from
	# how things stand by now.
	var news: NewsFeed = shell._news
	var given: Array[String] = []
	var listen := func(item: Dictionary): given.append("%s%s" % [item["label"], item["text"]])
	news.headline.connect(listen)
	var pausing := UiSettings.auto_pause()
	UiSettings.set_auto_pause(false)
	SimTestHarness.advance(240)
	UiSettings.set_auto_pause(pausing)
	news.headline.disconnect(listen)
	var book_of_news := WatchSheet.open(shell, &"news")
	var again := book_of_news.told_before()
	check_eq(again.size(), NewsFeed.HISTORY, "sixty years with five watched should fill it")
	var texts_again := again.map(func(item: Dictionary) -> String: return "%s%s" % [item["label"], item["text"]])
	for text in given.slice(-20):
		check(texts_again.has(text), "it should be there as it was told: %s" % text)
	for i in range(1, again.size()):
		check(int(again[i - 1]["year"]) >= int(again[i]["year"]), "the newest first")
	news._clear()
	news._told.clear()
	check(news.history.is_empty() and book_of_news.told_before().size() == NewsFeed.HISTORY,
		"and in a world just opened, what the record holds")
	book_of_news._sheet.close()
	await _wait(0.4)

	# What came before, at the end of the bar.
	check(bar._more.size.y >= Palette.TOUCH_MIN and bar._more.size.x >= 48.0, "the way to it can be hit")
	bar._more.pressed.emit()
	await _wait(0.3)
	var pages := shell.find_children("*", "VBoxContainer", true, false).filter(
		func(n: Node) -> bool: return n is WatchSheet and (n as WatchSheet)._sheet.is_in_group(Sheet.GROUP))
	check_eq(pages.size(), 1, "the bar should lead to what it told before")
	if pages.size() == 1:
		var book: WatchSheet = pages[0]
		for page: Dictionary in WatchSheet.PAGES:
			book.show_page(page["id"])
			await _frames(2)
			check_gt(float(book.get_child_count()), 0.0, "%s should have something on it" % page["label"])
			if page["id"] == &"watched":
				_when_a_ruler_dies(book)
		shell.go_back()
		await _wait(0.3)
	shell.queue_free()
	await _frames(2)


## Over worlds of six, eight and twelve regions no town, and no name of one, lies
## under the strip.
func _fits_over_every_world() -> void:
	for size: String in ["small", "medium", "large"]:
		WorldGenerator.generate(7001, {"size": size, "start": "normal"})
		SimClock.start(0)
		SimTestHarness.advance(60)
		for house in _nobles().slice(0, Watchlist.MAX):
			Watchlist.watch(house.org_id)
		var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
		_host.add_child(shell)
		shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await _frames(8)
		var map: Control = shell._screens["map"]
		var strip: WatchStrip = map._watch
		map._on_badge(&"watched")
		await _frames(4)
		var under := strip.get_global_rect()
		check(under.end.x <= _wide() and under.position.x >= 0.0, "the strip should fit the screen in a %s world: %s" % [size, under])
		check(strip.get_combined_minimum_size().x <= 700.0, "and the narrowest of screens")
		check_eq(strip._chips.size(), mini(Watchlist.MAX, _nobles().size()), "with everybody on it")
		# As narrow as a phone has it, whatever this window is.
		strip.set_anchors_preset(Control.PRESET_TOP_LEFT)
		strip.size.x = 700.0
		await _frames(3)
		_names_fit(strip)
		for id: StringName in GameState.world.settlements:
			var s: SettlementState = GameState.world.settlements[id]
			var at: Vector2 = map._canvas.get_global_transform() * map._canvas.to_screen(s.position * map.MAP_SIZE)
			check(at.y - 40.0 * map._canvas.view_zoom > under.end.y,
				"%s should be clear of the strip in a %s world" % [s.display_name, size])
		shell.queue_free()
		await _frames(2)


## A name cut short reads as somebody else's. What is on a chip is the name, or the
## part of it a family goes by; and one of five letters, as most are at the longest,
## is there whole.
func _names_fit(strip: WatchStrip) -> void:
	for chip in strip._chips:
		var label: Label = chip["name"]
		check(String(chip["called"]).contains(label.text), "a name should be the name: %s" % label.text)
		check_eq(label.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS, "and say so where it goes on")
		check_eq(WatchStrip.fitted("ヴァルエル", label.size.x, label), "ヴァルエル", "five letters fit (%d)" % label.size.x)
		check_eq(WatchStrip.fitted("レティ森のハトル家", label.size.x, label), "ハトル家", "a house keeps its own part")
		check(label.get_theme_font("font").get_string_size("ヴァルエル", HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x <= label.size.x,
			"in the room there is")


func _ruled_by(house: Organization) -> Array:
	return GameState.world.settlements.keys().filter(func(id: StringName) -> bool:
		return (GameState.world.settlements[id] as SettlementState).ruling_house_id == house.org_id)


func _wide() -> float:
	return _host.get_viewport().get_visible_rect().size.x + 0.5


func _headline(text: String, theirs: bool) -> Dictionary:
	var item := {"weight": NewsFeed.Weight.NOTABLE, "label": "試し", "colour": Palette.HOUSE,
		"glyph": &"tree", "tab": "lineage", "subject": &"", "year": 20, "text": text}
	if theirs:
		item["watched"] = &"x"
	return item


func _tap(at: Vector2) -> void:
	for down: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		click.position = at
		click.global_position = at
		_host.get_viewport().push_input(click, true)


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame

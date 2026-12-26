extends Spec

## 土地の物語: that the lords the record gives a place are the lords it had, and
## that what is printed of each adds up.


func run() -> void:
	for world_seed: int in [41, 42, 77, 5]:
		_check_lords(world_seed, false)
	for world_seed: int in [41, 7, 43, 45]:
		_check_lords(world_seed, true)
	_check_the_words()
	_check_nobody_left_to_have_it()
	_check_worked_out()
	finish()


func _at(id: StringName) -> SettlementState:
	return GameState.world.settlements[id]


## Who really held each place, season by season: place -> [[house, since], ...].
var _real := {}
## place -> how many times the written record says it was given away; and how many
## places the unwritten one could not tell.
var _given_at := {}
var _untold := 0


func _note() -> void:
	for id: StringName in GameState.world.settlements:
		var held: Array = _real.get_or_add(id, [])
		if held.is_empty() or held.back()[0] != _at(id).ruling_house_id:
			held.append([_at(id).ruling_house_id, SimClock.current_tick])


## Follows who really holds each place through six centuries, and holds the
## record's account against it: with every change of lord written down, and with
## the escheats taken out, as a save from before they were has it.
##
## Such a save was made when the land of the dead was given away at the reckoning,
## every two and a half years; today it goes the season after the house ends. What
## is worked out is therefore held to the houses and their order, and to the date
## within one reckoning. A place where a house was raised between the end and the
## old reckoning cannot be told on today's calendar at all: there may be one such
## in a world, and it is counted rather than read.
func _check_lords(world_seed: int, eventful: bool) -> void:
	SimTestHarness.fresh_world(world_seed)
	_real = {}
	_note()
	if eventful:
		GodPowerAPI.set_monster_spawn_rate(2.2)
	for t in 2400:
		if eventful and t == 800:
			GodPowerAPI.set_harvest_modifier(0.35)
			GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
		elif eventful and t == 1600:
			GodPowerAPI.set_harvest_modifier(1.2)
			GodPowerAPI.trigger_disaster(&"plague", &"", 1.2)
		SimTestHarness.advance(1)
		_note()
	var world := "seed %d%s" % [world_seed, " eventful" if eventful else ""]
	var escheats := HistoryLog.backbone.filter(func(e: HistoryEvent) -> bool: return _is_escheat(e))
	var given := _check_told(world, true)
	check_eq(given, escheats.size(), "%s: one entry for every place given away, and one place for every entry" % world)
	for e: HistoryEvent in escheats:
		_check_entry(e)
	var whole := [HistoryLog.buffer, HistoryLog.backbone]
	var without := func(e: HistoryEvent) -> bool: return not _is_escheat(e)
	HistoryLog.buffer = HistoryLog.buffer.filter(without)
	HistoryLog.backbone = HistoryLog.backbone.filter(without)
	check_eq(_check_told(world + ", as an old save has it", false), given, "%s: and as many worked out where none is written" % world)
	check(_untold <= 1, "%s: all but one place at most can be worked out, not %d" % [world, _untold])
	HistoryLog.buffer = whole[0]
	HistoryLog.backbone = whole[1]
	var changes := 0
	for id: StringName in _real:
		changes += (_real[id] as Array).size() - 1
	print("    %s: %d changes of lord, %d of them escheats" % [world, changes, escheats.size()])


static func _is_escheat(e: HistoryEvent) -> bool:
	return bool(e.payload.get("escheat", false))


## How an entry says a place changed hands, read off the entry.
static func _how_it_says(e: HistoryEvent) -> String:
	if e.event_type == HistoryEvent.EventType.FOUNDING:
		return "founding"
	for given: String in ["estate", "escheat"]:
		if bool(e.payload.get(given, false)):
			return given
	return String(e.payload.get("reason", ""))


## The same houses in the same order, each within one reckoning of the day it was.
static func _is_the_same_by_the_old_reckoning(told: Array, real: Array) -> bool:
	if told.size() != real.size():
		return false
	for i in told.size():
		if told[i][0] != real[i][0] or absi(int(told[i][1]) - int(real[i][1])) >= SimConfig.POWER_RECALC_EPOCH_TICKS:
			return false
	return true


## The account of every place against what was seen; how many of its lords had it
## of a house that ended.
func _check_told(world: String, written: bool) -> int:
	var given := 0
	_untold = 0
	var place_in := {}
	var changed_heads := {}
	for i in HistoryLog.backbone.size():
		var e := HistoryLog.backbone[i]
		place_in[e.event_id] = i
		if e.event_type == HistoryEvent.EventType.SUCCESSION:
			(changed_heads.get_or_add(e.subject_org_id, []) as Array).append(i)
	for id: StringName in GameState.world.settlements:
		var where := "%s, %s" % [world, _at(id).display_name]
		var lords := LandRecord.lords_of(id)
		check_eq(lords[0]["how"], "founding", "%s: from the first day" % where)
		# One replaced within the season it came is on record and was never seen.
		var stayed := lords.filter(func(l: Dictionary) -> bool: return l["until"] != l["tick"])
		var told: Array = stayed.map(func(l: Dictionary) -> Array: return [l["house"], l["tick"]])
		if written:
			check_eq(told, _real[id], where)
			_given_at[id] = lords.filter(func(l: Dictionary) -> bool: return l["how"] == "escheat").size()
		elif not _is_the_same_by_the_old_reckoning(told, _real[id]):
			_untold += 1
			given += int(_given_at.get(id, 0))
			continue
		for i in lords.size():
			var lord: Dictionary = lords[i]
			given += int(lord["how"] == "escheat")
			check(LandRecord.HOW_LABELS.has(lord["how"]) and lord["how"] != "unrecorded",
				"%s: how %s came by it is known" % [where, lord["house"]])
			if i > 0:
				check_eq(lord["from"], lords[i - 1]["house"], "%s: from the one before" % where)
				check_eq(lords[i - 1]["until"], lord["tick"], "%s: on the same day" % where)
			if written:
				var e := HistoryLog.find_event(lord["event"])
				check(e != null and e.tick == lord["tick"] and e.subject_org_id == lord["house"],
					"%s: and told in an entry of that season" % where)
				check_eq(lord["how"], _how_it_says(e), "%s: as that entry has it" % where)
				# The first of them, and everybody who followed until the next house came.
				var gone: int = place_in[lords[i + 1]["event"]] if i + 1 < lords.size() else HistoryLog.backbone.size()
				var heads := (changed_heads.get(lord["house"], []) as Array).filter(func(at: int) -> bool:
					return at > int(place_in[lord["event"]]) and at < gone).size() + 1
				check_eq(lord["heads"], heads, "%s: under so many heads of %s" % [where, lord["house"]])
			var line := RegionSheet.lord_line(lord, lord == lords.back())
			_check_years(line)
			check(not line.is_empty() and not line.contains("-") and not line.contains("記録なし"), "and reads: %s" % line)
			check(LandRecord.held_since(id, lord["house"]) != "", "and has words for the sheet of the house")
		# The chapters and the tombstones say the same.
		check_eq(EraBook.lords(id).map(func(l: Array) -> Array: return [l[1], l[0]]),
			lords.map(func(l: Dictionary) -> Array: return [l["house"], l["tick"]]), "%s: in the era book" % where)
		for i in (_real[id] as Array).size() - 1:
			var house := GameState.get_organization(_real[id][i][0])
			if house.dissolved_tick >= 0 and house.held_settlement_ids.has(id) and int(_real[id][i + 1][1]) >= house.dissolved_tick:
				check_eq(Farewells.lord_after(id, house), _real[id][i + 1][0], "%s: on the tombstone of %s" % [where, house.formal_name()])
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var held := house.held_settlement_ids.duplicate()
		var told: Array = GameState.world.settlements.keys().filter(func(id: StringName) -> bool:
			return LandRecord.lords_of(id).back()["house"] == house.org_id)
		for places: Array in [held, told]:
			places.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
		check_eq(held.map(func(id: StringName) -> String: return String(id)), told.map(func(id: StringName) -> String: return String(id)),
			"%s: %s holds what the record says it holds" % [world, house.formal_name()])
	return given


func _check_entry(e: HistoryEvent) -> void:
	var place := _at(StringName(e.payload["settlement_ids"][0]))
	var fallen := GameState.get_organization(StringName(e.payload["from_house_id"]))
	var taker := GameState.get_organization(e.subject_org_id)
	check(fallen != null and not fallen.is_active(), "the house it was had ended")
	check(fallen.held_settlement_ids.has(place.id), "and is still said to have ruled it to its end")
	var end := HistoryLog.find_event(e.origin_event_id)
	check(end != null and end.event_type == HistoryEvent.EventType.DISSOLVED and end.subject_org_id == fallen.org_id,
		"it comes of that house's end")
	for key: String in ["war_id", "house_rising", "regime_change", "estate"]:
		check(not e.payload.has(key), "it is no %s" % key)
	for name: String in [place.display_name, fallen.formal_name(), taker.formal_name()]:
		check(e.description.contains(name), "%s is named in: %s" % [name, e.description])
	check_eq(LandRecord.place_of(e), place.id, "it happened there")
	check(LifeIndex.events_of_house(taker.org_id).has(e) and LifeIndex.events_of_house(fallen.org_id).has(e),
		"it is in the story of both houses")
	check(Biography.annals_of_house(taker.org_id).any(func(row: Dictionary) -> bool:
		return row["tick"] == e.tick and (row["text"] as String).contains(place.display_name)), "a line in what the taker did")
	check_eq(CauseThread.causes(e).map(func(link: Dictionary) -> StringName: return link["event"].event_id),
		[end.event_id], "and what it came of can be followed")
	check(ChroniclePage.affairs_of([end, e] as Array[HistoryEvent]).all(func(row: Dictionary) -> bool:
		return row["event"] == end), "told under the end of the house, not over it")
	check(not ChroniclePage.is_turning(e), "it is no turning point")
	for house: Organization in [taker, fallen]:
		check(ChroniclePage.concerns_org(e, house.org_id), "it is found among the entries of %s" % house.formal_name())
	check(Grudges.live().all(func(g: Dictionary) -> bool: return String(g["cause"]) != String(e.event_id)),
		"the dead resent nobody")


## Every way of putting it, and the same words for the same entry each time.
func _check_the_words() -> void:
	SimTestHarness.fresh_world(42)
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	var a := houses[0]
	var b := houses[1]
	var place: SettlementState = GameState.world.settlements.values()[0]
	var said := {}
	for tick in 80:
		var text := ChronicleText.escheat(a, b, place, tick)
		check_eq(ChronicleText.escheat(a, b, place, tick), text, "the same words each time")
		said[text] = true
		check(not text.contains("{") and text.ends_with("。"), text)
	check_gt(float(said.size()), 1.0, "told in more than one way")


## With no noble house left the land goes to nobody, and that is told once.
func _check_nobody_left_to_have_it() -> void:
	SimTestHarness.fresh_world(41)
	SimTestHarness.advance(10)
	# Not the capital: who has that is news.
	var seat := CivilWar.capital_of(HouseRank.dominant_realm())
	var id: StringName = GameState.world.settlements.keys().filter(func(one: StringName) -> bool: return one != seat.id)[0]
	var s := _at(id)
	var lord := GameState.get_organization(s.ruling_house_id)
	var ranks := {}
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		ranks[house] = house.standing
		house.standing = Organization.Standing.COMMONER
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, 20, "絶えた。", {}, lord.org_id)
	RegionalStanding.refresh_all(20)
	var e: HistoryEvent = HistoryLog.buffer.back()
	check(_is_escheat(e) and e.subject_org_id == &"", "land nobody can take is on the record")
	check_eq(s.ruling_house_id, &"", "and has no lord")
	check(e.description.contains(s.display_name) and e.description.contains(lord.formal_name()), e.description)
	var told := HistoryLog.buffer.size()
	RegionalStanding.refresh_all(30)
	check_eq(HistoryLog.buffer.size(), told, "it is said once")
	check_eq(LandRecord.lords_of(id).back()["house"], &"", "the story of the place ends with nobody")
	check(not RegionSheet.lord_line(LandRecord.lords_of(id).back(), true).is_empty(), "and can be read")
	check_eq(int(NewsFeed.classify(e)["weight"]), NewsFeed.Weight.NONE, "no headline for it")
	for house: Organization in ranks:
		house.standing = ranks[house]
	RegionalStanding.refresh_all(40)
	var next: HistoryEvent = HistoryLog.buffer.back()
	check(_is_escheat(next) and s.ruling_house_id == next.subject_org_id and next.subject_org_id != &"",
		"and once there are nobles again it is given to one")
	check_eq(next.payload["from_house_id"], "", "from nobody")
	check_eq(LandRecord.heir_to(id, lord.org_id), next.subject_org_id, "who is the heir of the house that ended")
	check(not next.payload.has("capital"), "it is no capital")
	_check_the_news(id, lord, GameState.get_organization(next.subject_org_id))
	_check_a_capital(seat)


## Who is given the capital is a headline, and stays one when the people have since
## moved and another town is the greatest.
func _check_a_capital(seat: SettlementState) -> void:
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, 50, "絶えた。", {}, seat.ruling_house_id)
	RegionalStanding.refresh_all(50)
	var e: HistoryEvent = HistoryLog.buffer.filter(func(one: HistoryEvent) -> bool:
		return _is_escheat(one) and LandRecord.place_of(one) == seat.id).back()
	check(e != null and e.tick == 50 and bool(e.payload.get("capital", false)), "that it was the capital is written down")
	seat.population *= 0.01
	check(CivilWar.capital_of(HouseRank.dominant_realm()) != seat, "the seat has moved")
	Watchlist.forget()
	var item := Watching.mark(e, NewsFeed.classify(e))
	check_eq(item.get("label"), "都の領主", "the lord of the capital is news, whichever town is the capital now")
	check_eq(int(item["weight"]), NewsFeed.Weight.NOTABLE, "but not the greatest")
	check_eq(NewsFeed.focus_of(item).get("tab"), "map", "to be looked at on the map")
	check(not NewsFeed.is_turning_point(item), "and no turning point")


## Who has any other land is no headline, but for whoever watches one of the two
## houses or the head of the one that gains.
func _check_the_news(place: StringName, fallen: Organization, taker: Organization) -> void:
	Watchlist.forget()
	var head := taker.leader_person_id
	var tell := func() -> Dictionary:
		var e := HistoryEvent.new()
		e.event_type = HistoryEvent.EventType.POWER_TRANSFER
		e.subject_org_id = taker.org_id
		e.subject_person_id = head
		e.description = "領は移った。"
		e.payload = {"escheat": true, "settlement_ids": [String(place)], "from_house_id": String(fallen.org_id)}
		return Watching.mark(e, NewsFeed.classify(e))
	check_eq(int(tell.call()["weight"]), NewsFeed.Weight.NONE, "nobody is told of a small place")
	check(Watchlist.watch(taker.org_id), "the taker can be watched")
	check_eq(tell.call().get("label"), "加増", "and then its gain is told")
	check(Watchlist.watch(head), "and its head as well")
	check_eq(tell.call().get("label"), "加増", "as a gain, to whoever watches both")
	Watchlist.unwatch(taker.org_id)
	check_eq(tell.call().get("label"), "加増", "and to whoever watches the head alone")
	Watchlist.forget()
	Watchlist.entries.append({"id": fallen.org_id, "since": 0})
	check_eq(tell.call().get("label"), "遺領", "as is what became of a watched house's land")
	Watchlist.forget()


## The cases a record without escheats leaves to be worked out, one of each: a
## house that had land without a word, put down by a favourite who had it all.
func _check_worked_out() -> void:
	SimTestHarness.fresh_world(41)
	var ids: Array = GameState.world.settlements.keys()
	var first := GameState.get_organization(_at(ids[0]).ruling_house_id)
	var second := GameState.get_organization(_at(ids[1]).ruling_house_id)
	var servant: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.RETAINER and house.liege_house_id != first.org_id \
				and house.liege_house_id != second.org_id:
			servant = house
	# As it went before: the end of the first gives its land to the second.
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, 20, "絶えた。", {}, first.org_id)
	_at(ids[0]).ruling_house_id = second.org_id
	second.held_settlement_ids.append(ids[0])
	check_eq(_story(ids[0]), [[first.org_id, "founding", 0], [second.org_id, "escheat", 20]], "given to the second house, by the look of it now")
	# The favourite is given one place by name, and has the rest with it.
	HistoryLog.emit_event(HistoryEvent.EventType.POWER_TRANSFER, 33, "取り上げた。", {"house_rising": true,
		"seized_settlement": String(ids[1]), "from_house_id": String(second.org_id), "demote_source": true,
		"reason": "patronage"}, servant.org_id)
	check_eq(_at(ids[0]).ruling_house_id, servant.org_id, "the second place goes with the first")
	check_eq(_story(ids[0]), [[first.org_id, "founding", 0], [second.org_id, "escheat", 20],
		[servant.org_id, "patronage", 33]], "and the record has the house in between")
	check_eq(LandRecord.heir_to(ids[0], first.org_id), second.org_id, "which is the heir of the first")
	# And in a world where nothing gives it away, no date is made up.
	_at(ids[2]).ruling_house_id = servant.org_id
	check_eq(_story(ids[2]).back(), [servant.org_id, "unrecorded", -1], "what cannot be known is not told")


func _story(id: StringName) -> Array:
	return LandRecord.lords_of(id).map(func(l: Dictionary) -> Array: return [l["house"], l["how"], l["tick"]])


## "82年〜290年（208年）": a reader who takes one from the other must get the third.
func _check_years(line: String) -> void:
	var found := RegEx.create_from_string("^(\\d+)年〜(\\d*)年?（(\\d+)年）").search(line)
	if found == null:
		return
	var until := int(found.get_string(2)) if not found.get_string(2).is_empty() else SimClock.year()
	check_eq(int(found.get_string(3)), until - int(found.get_string(1)), "the years in: %s" % line)

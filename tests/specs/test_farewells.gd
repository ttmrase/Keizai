extends Spec

## 別れ: what is said when somebody is gone, and when.
##
## The words are read from the record, so they are held against it here: the land a
## reign is said to have won, the years a family is said to have been away. And
## the cards are held to their manners — one at a time, those of one season
## together, never a wall of them after the clock has run ahead, and never lost:
## what is not shown is waiting in 追憶.

var _host: Node


func run() -> void:
	ContentRegistry.ensure_loaded()
	SimTestHarness.eventful_world(42, 2400)
	_every_ending_that_matters()
	_how_a_house_ended()
	_they_read()
	_the_land_adds_up()
	_a_family_comes_back()
	_who_comes_after()
	_as_they_were()
	_what_they_did()
	_each_under_its_own()
	_the_deed_of_the_reign()
	for world_seed: int in [41, 42]:
		_whose_land_it_was(world_seed)


func run_in_tree(host: Node) -> void:
	_host = host
	await _on_the_screen()
	Watchlist.forget()
	finish()


# ------------------------------------------------------------------ which ends

## Every head of a state who is gone has one, and every house that ruled, was
## there from the first day or held land; and hearing of each as it happened
## gives the same ones as looking back.
func _every_ending_that_matters() -> void:
	var all := Farewells.all()
	var by_event := {}
	for farewell in all:
		check(not by_event.has(farewell["event"]), "no ending should be mourned twice")
		by_event[farewell["event"]] = farewell
	var reigns := 0
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for entry: Array in GameState.tenures_of(realm.org_id):
			var t: RoleTenure = entry[1]
			if t.end_tick >= 0:
				reigns += 1
				check(by_event.has(t.end_event_id), "every reign that ended should have its farewell")
	check_gt(float(reigns), 10.0, "there should have been rulers")
	for i in range(1, all.size()):
		check(all[i - 1]["tick"] >= all[i]["tick"], "the latest should come first")
	# Asked of the events themselves: the same, but for the greats, who are
	# mostly known for such only later.
	var heard := 0
	for e in HistoryLog.buffer:
		var due := Farewells.due(e)
		if due.is_empty():
			continue
		heard += 1
		check(by_event.has(due["event"]), "what was mourned then should be found now (%s)" % e.type_name())
		check_eq(by_event.get(due["event"], {}).get("kind"), due["kind"], "as the same kind of thing")
	check_eq(heard, all.size(), "and nothing should be found that was not")
	for farewell in all:
		if farewell["kind"] == Farewells.REIGN:
			check(farewell["pauses"], "a ruler's end stops the clock as a rupture does")
	for farewell in all:
		# A ruler put out of the seat who is still alive has no sheet of the dead yet;
		# the reign's card is read from the news and the record until they die.
		var whose := GameState.get_person(farewell["subject"])
		if whose != null and whose.is_alive():
			check_eq(farewell["kind"], Farewells.REIGN, "only a reign is mourned while its ruler lives")
			continue
		check(not Farewells.of_subject(farewell["subject"]).is_empty(), "each can be read from their own record")
	for p in GameState.living_people().slice(0, 20):
		check(Farewells.of_subject(p.person_id).is_empty(), "the living have no farewell")


## A house's end names a last person where a death left it without its own, and
## says who went out of it where nobody died that season: never a death of years
## ago by itself, and never one where its own blood walked out alive.
func _how_a_house_ended() -> void:
	var died := 0
	var left := 0
	for e in HistoryLog.buffer:
		var house := GameState.get_organization(e.subject_org_id)
		if e.event_type != HistoryEvent.EventType.DISSOLVED or house.kind != Organization.OrgKind.HOUSE:
			continue
		var last := GameState.get_person(StringName(e.payload.get("last_person", "")))
		var went := GameState.get_person(StringName(e.payload.get("left_person", "")))
		check(last != null or went != null, "somebody was the last of it: %s" % e.description)
		if last != null:
			died += 1
			check(last.death_tick == e.tick or went != null, "a death that did not end it is not all that is said: %s" % e.description)
		if went != null:
			left += 1
			check(went.is_alive() or went.death_tick >= e.tick, "who left was living")
			check(last == null or not HouseNaming.is_of_the_blood(went, house),
				"where one of its own went out alive no death ended it: %s" % e.description)
			var brief := GameState.organizations.has(house.org_id) and e.tick - house.founding_tick < SimConfig.TICKS_PER_YEAR
			check(brief or HouseNaming.founded_uji(house) and last == null
				or e.description.contains(went.given_name), "and is named: %s" % e.description)
	check_gt(float(died), 10.0, "houses died out")
	print("    %d houses ended by a death, %d with somebody going out of them" % [died, left])


func _they_read() -> void:
	for farewell in Farewells.all():
		var said := Farewells.read(farewell)
		check(not said.is_empty(), "each should be readable")
		for key: String in ["label", "title", "span", "prose"]:
			check(not String(said[key]).is_empty(), "%s should say its %s" % [farewell["event"], key])
		var text := "%s%s%s%s" % [said["title"], said["span"], said["prose"], said["note"]]
		for fact: Array in said["facts"]:
			check(not String(fact[0]).is_empty() and not String(fact[1]).is_empty(), "no line of it should be blank")
			text += "%s%s" % fact
		for one: Dictionary in said["after"]:
			check(GameState.get_person(one["id"]) != null or GameState.get_organization(one["id"]) != null,
				"whoever is named after them should be there")
			text += "%s%s" % [one["caption"], one["text"]]
		for broken: String in ["{", "}", "%", "null", "Null", "<", "。。", "　　"]:
			check(not text.replace("%増", "").replace("%減", "").contains(broken), "'%s' in: %s" % [broken, text])
		check((said["after"] as Array).size() <= 3, "and not a crowd of them")
		check(not text.contains("なお続いている") and not text.contains("なお根付いている"),
			"what was so when a great was recognised is not said to be so still: %s" % text)
		check(said.has("focus"), "each should lead somewhere")
		# On the row there is room for some thirty letters of the name, and a few more under it.
		var line := Farewells.line_of(farewell)
		check(not String(line["title"]).is_empty() and String(line["title"]).length() <= 28 and String(line["text"]).length() <= 32,
			"and fit on a line: %s／%s" % [line["title"], line["text"]])
	check(Farewells.read({"kind": Farewells.PERSON, "event": &"gone", "subject": &"", "tick": 0}).is_empty(),
		"an event that is not there reads as nothing")


## Who answered to which state, followed through the record, comes out where the
## world itself has it.
func _the_land_adds_up() -> void:
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		check_eq(Farewells.lands_of(realm.org_id, SimClock.current_tick, true), realm.governs_settlement_ids.size(),
			"the land of %s should add up" % realm.formal_name())
	check_eq(Farewells.lands_of(GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).org_id, 0, true),
		GameState.world.settlements.size(), "and the first state had all of it")


func _a_family_comes_back() -> void:
	var told := 0
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for entry: Dictionary in GameState.leader_roll(realm.org_id):
			var t: RoleTenure = entry["tenure"]
			var line := Farewells.return_of(entry["person"], t)
			if line.is_empty():
				continue
			told += 1
			var house := Farewells._house_of(entry["person"], t)
			var years := line.get_slice("が", line.get_slice_count("が") - 1).to_int()
			check(years >= Farewells.RETURN_YEARS, "only a long absence is worth saying: %s" % line)
			# Nobody of theirs in any highest seat in between.
			var before := false
			for other_realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
				for other: Array in GameState.tenures_of(other_realm.org_id):
					var held: RoleTenure = other[1]
					if held == t or Farewells._house_of(other[0], held) != house or held.start_tick > t.start_tick:
						continue
					before = true
					check(held.end_tick >= 0 and (t.start_tick - held.end_tick) / SimConfig.TICKS_PER_YEAR >= years,
						"and it has to be true: %s" % line)
			check(before, "of a family that had been there before")
	check_gt(float(told), 0.0, "somebody should have come back in six centuries")


## What is said of who came after does not change with the centuries; whom to
## watch next is always somebody there to be watched.
func _who_comes_after() -> void:
	for farewell in Farewells.all():
		var said := Farewells.read(farewell)
		var ended: int = farewell["tick"]
		for one: Dictionary in said["after"]:
			if one["caption"] in ["次の国の長", "跡を継いだ者"]:
				var p := GameState.get_person(one["id"])
				check(p.birth_tick <= ended + 400 and (p.is_alive() or p.death_tick >= ended),
					"whoever came next should have been there to come: %s" % one["text"])
		var heir: StringName = said["heir"]
		check(heir == &"" or Watchlist.can_watch(heir), "whoever could be watched next should be there now")
		check(heir != farewell["subject"], "and not be the one who is gone")


## The likeness on a card is of the day it is about, and the word for a reign is not
## given the lie by the line under it.
func _as_they_were() -> void:
	var outlived := 0
	for farewell in Farewells.all():
		if farewell["kind"] != Farewells.REIGN:
			continue
		var said := Farewells.read(farewell)
		var p := GameState.get_person(farewell["subject"])
		check_eq(said["age"], int((int(farewell["tick"]) - p.birth_tick) / SimConfig.TICKS_PER_YEAR),
			"%s should be as old as they were that year" % said["title"])
		if p.death_tick > int(farewell["tick"]) + SimConfig.TICKS_PER_YEAR:
			outlived += 1
		if farewell["fell"]:
			check(not said["word"] in ["静かな世", "栄えの世", "長き世"], "a reign that was brought down was not %s" % said["word"])
		if said["word"] == "静かな世":
			var t := Farewells._tenure_of(farewell)
			check(not LifeIndex.events_of_house(farewell["org"]).any(func(e: HistoryEvent) -> bool:
				return e.event_type == HistoryEvent.EventType.INCIDENT and e.tick > t.start_tick and e.tick <= t.end_tick),
				"nor quiet with a rupture in it")
	check_gt(float(outlived), 0.0, "somebody should have outlived their reign")
	# Greats are known for such only after they are gone: the news of it opens them.
	var news := NewsFeed.new()
	var lines: Array[Dictionary] = []
	news.headline.connect(func(item: Dictionary): lines.append(item))
	for e in HistoryLog.buffer.filter(func(one: HistoryEvent) -> bool:
			return one.event_type == HistoryEvent.EventType.GREATNESS):
		if not GameState.get_person(e.subject_person_id).is_alive():
			news._on_event(e)
			check(not lines.is_empty() and lines.back().has("remembered"), "a great's headline should lead to their life")
	check_gt(float(lines.size()), 0.0, "there should have been a great")
	news.free()
	Watchlist.unread.clear()


## A death by a deed is said to have been one, after which beast and what became of it;
## a reign says what was built, killed and lost in it, and a tombstone what still stands.
## All of it held against the record, read here the long way round.
func _what_they_did() -> void:
	var by_beast := 0
	for e in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEATH:
			continue
		var p := GameState.get_person(e.subject_person_id)
		var end := DeedTales.end_of(p)
		var cause := String(e.payload.get("cause", ""))
		check_eq(end != "", cause in ["beast", "vigil"], "only a death by a deed is told as one: %s" % e.description)
		if end == "":
			continue
		by_beast += 1
		var deed := HistoryLog.find_event(e.origin_event_id)
		var said := Farewells.read({"kind": Farewells.PERSON, "event": e.event_id, "subject": p.person_id, "org": &"", "tick": e.tick,
			"marked": false, "pauses": false, "fell": false})
		check((said["facts"] as Array).has(["最期", end]), "it is on their card")
		var line := String(Farewells.line_of({"kind": Farewells.PERSON, "event": e.event_id, "subject": p.person_id, "tick": e.tick,
			"marked": false})["text"])
		check(line.contains({"beast": "魔物", "vigil": "疫病"}[cause]), "and in the line of it, for what it was: %s" % line)
		if cause == "vigil":
			check(end.contains(GameState.world.settlements[StringName(deed.payload["settlement_id"])].display_name), "among whose sick: %s" % end)
			continue
		check(end.contains(String(deed.payload["beast"])), "after which beast: %s" % end)
		var later := HistoryLog.buffer.filter(func(o: HistoryEvent) -> bool:
			return o.event_type == HistoryEvent.EventType.DEED and o.tick > deed.tick and o.payload.get("beast", "") == deed.payload["beast"] \
				and int(o.payload["beast_since"]) == int(deed.payload["beast_since"]) and String(o.payload.get("outcome", "")) in ["slain", "both"])
		if String(deed.payload["outcome"]) == "fell":
			check_eq(end.contains("これを討った"), not later.is_empty(), "and whether anybody ended it: %s" % end)
			if not later.is_empty():
				check(end.contains(GameState.get_person(later[0].subject_person_id).given_name), "and who: %s" % end)
	check_gt(float(by_beast), 0.0, "somebody should have died of what they did")
	var states := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false)
	var lost := 0
	var weighed := 0
	for farewell in Farewells.all():
		var rows := {}
		for fact: Array in Farewells.read(farewell)["facts"]:
			rows[fact[0]] = fact[1]
		if farewell["kind"] == Farewells.HOUSE:
			var built: Array[String] = []
			for s: SettlementState in GameState.world.settlements.values():
				for l: Dictionary in s.landmarks:
					if l["house"] == String(farewell["subject"]):
						built.append(l["name"])
			check_eq(rows.has("遺した物"), not built.is_empty(), "what a house left standing is on its stone, if anything is")
			for name in built.slice(0, 3):
				check(String(rows["遺した物"]).contains(name), "by name: %s" % rows["遺した物"])
		if farewell["kind"] != Farewells.REIGN:
			continue
		var t := Farewells._tenure_of(farewell)
		# While there was one state everything done anywhere was done under it. Two at a
		# time are set up by themselves (_each_under_its_own).
		if states.any(func(other: Organization) -> bool:
				return other.org_id != t.org_id and other.founding_tick < t.end_tick \
					and (other.dissolved_tick < 0 or other.dissolved_tick > t.start_tick)):
			continue
		weighed += 1
		var slain := 0
		var villages: Array[String] = []
		for e in HistoryLog.buffer:
			if e.event_type != HistoryEvent.EventType.DEED or not DeedTales.comes_before(HistoryLog.find_event(t.start_event_id), e) \
					or not DeedTales.comes_before(e, HistoryLog.find_event(t.end_event_id)):
				continue
			slain += 1 if String(e.payload.get("outcome", "")) in ["slain", "both"] else 0
			if e.payload.has("village"):
				villages.append(e.payload["village"])
		check_eq(rows.has("滅んだ村"), not villages.is_empty(), "villages lost in a reign are on its card: %s" % [rows])
		check_eq(String(rows.get("魔物", "")).contains("討たれた"), slain > 0, "and beasts killed in it: %s" % [rows])
		if villages.size() > 2:
			check(String(rows["滅んだ村"]).contains("%d村" % villages.size()), "counted (%d): %s" % [villages.size(), rows["滅んだ村"]])
		lost += villages.size()
	print("    %d deaths by a deed, %d reigns weighed, %d villages" % [by_beast, weighed, lost])


## Two states side by side, with things built, killed and lost in the land of each: a
## ruler's card has what was done under them and nothing of the other's. One of them
## then falls, and what it left abroad is still said of whoever had it.
func _each_under_its_own() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(400)
	var first := HouseRank.dominant_realm()
	var claimant: Organization = GameState.organizations_of_kind(Organization.OrgKind.FACTION)[0]
	var ids := first.governs_settlement_ids.duplicate()
	var half := int(ids.size() / 2.0)
	CivilWar.split_country(first, {"org": claimant, "ground": "議会"},
		{"loyal": ids.slice(0, half), "rebel": ids.slice(half), "share": 0.5, "forced": false},
		PoliticalSystemAxes.LegitimacyBasis.ELECTED, PoliticalSystemAxes.DecisionStructure.ASSEMBLY, {}, SimClock.current_tick)
	var states := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	check_eq(states.size(), 2, "the country should be in two")
	var rulers: Array[NotableIndividual] = []
	for i in 2:
		# Somebody new in each, so that nothing built or killed before is in their reign: a
		# card names only the first two of what was built.
		var chosen := _somebody()
		HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが立った。" % chosen.full_name,
			{"title": states[i].leadership_title, "previous_leader_id": String(states[i].leader_person_id)},
			states[i].org_id, chosen.person_id)
		rulers.append(GameState.get_current_leader(states[i].org_id))
		check(rulers[i] != null and states[i].governs_settlement_ids.size() >= 2, "each with a ruler and land")
		SimClock.current_tick += 2
		var tick := SimClock.current_tick
		var town: SettlementState = GameState.world.settlements[states[i].governs_settlement_ids[0]]
		var other: SettlementState = GameState.world.settlements[states[i].governs_settlement_ids[1]]
		var lord := GameState.get_current_leader(town.ruling_house_id)
		Deeds._record({"kind": "harm", "settlement_id": String(town.id), "beast": "ためし牙%d" % i, "beast_since": tick, "new_beast": true,
			"loss": "village", "village": "ためし村%d" % i}, town, null, &"", tick)
		Deeds._record({"kind": "build", "settlement_id": String(town.id), "age": lord.age_years(tick), "seat": "head", "thing": "tower",
			"material": "ore", "landmark": "ためし塔%d" % i, "event_name": "ためし塔%d" % i}, town, lord, lord.birth_event_id, tick)
		Deeds._record({"kind": "hunt", "outcome": "slain", "settlement_id": String(other.id), "age": lord.age_years(tick), "seat": "head",
			"beast": "ためし爪%d" % i, "beast_since": tick, "new_beast": true, "dead": false}, other, lord, lord.birth_event_id, tick)
	SimClock.current_tick += 2
	_kill(rulers[0])
	SimClock.current_tick += 2
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, SimClock.current_tick, "%sはここに滅んだ。" % states[1].formal_name(),
		{"succeeded_by": String(states[0].org_id), "depose_ruler": true}, states[1].org_id, rulers[1].person_id)
	check_eq(states[0].governs_settlement_ids.size(), ids.size(), "the land of the fallen has gone to the other")
	for i in 2:
		var farewell: Array = Farewells.all().filter(func(f: Dictionary) -> bool: return f["org"] == states[i].org_id and f["subject"] == rulers[i].person_id)
		check_eq(farewell.size(), 1, "each reign has its card")
		var rows := {}
		for fact: Array in Farewells.read(farewell[0])["facts"]:
			rows[fact[0]] = fact[1]
		for row: Array in [["普請", "ためし塔"], ["滅んだ村", "ためし村"], ["魔物", "ためし爪"], ["魔物", "ためし牙"]]:
			var said := String(rows.get(row[0], ""))
			check(said.contains("%s%d" % [row[1], i]), "%s of its own land is on it: %s" % [row[1], rows])
			check(not said.contains("%s%d" % [row[1], 1 - i]), "and nothing of the other's: %s" % [rows])
		check(String(rows.get("魔物", "")).contains("ためし牙%dが野に残った" % i), "with the beast nobody killed left abroad: %s" % [rows])
	# And the word for a reign goes by the same counts.
	var still := {"people": 1.0, "war_years": 0, "wars": 0, "quarrels": 0, "ruptures": 0, "villages": 0, "beasts": 0, "fallen": 0}
	var ending := HistoryEvent.new()
	ending.event_type = HistoryEvent.EventType.DEATH
	check_eq(Farewells._reign_word(still, 20, ending), "静かな世", "a reign in which nothing happened was quiet")
	check(Farewells._reign_word(still.merged({"fallen": 1}, true), 20, ending) != "静かな世", "but not where beasts killed people")
	check_eq(Farewells._reign_word(still.merged({"people": 1.4}, true), 20, ending), "栄えの世", "one in which the people grew was rich")
	check_eq(Farewells._reign_word(still.merged({"people": 1.4, "villages": 4}, true), 20, ending), "魔物の世", "but not over four lost villages")


## The roll of reigns tells of a ruler what they did as one, however much larger a thing
## they did before; their own card has the largest of their life.
func _the_deed_of_the_reign() -> void:
	SimTestHarness.fresh_world(41)
	SimTestHarness.advance(80)
	var state := HouseRank.dominant_realm()
	var town: SettlementState = GameState.world.settlements.values()[1]
	var hero := _somebody()
	var facts := {"settlement_id": String(town.id), "age": hero.age_years(SimClock.current_tick), "seat": "", "dead": false}
	Deeds._record({"kind": "harm", "settlement_id": String(town.id), "beast": "ためし牙", "beast_since": SimClock.current_tick,
		"new_beast": true, "loss": "village", "village": "ためし村"}, town, null, &"", SimClock.current_tick)
	var harm := HistoryLog.buffer.back() as HistoryEvent
	SimClock.current_tick += 4
	Deeds._record(facts.merged({"kind": "hunt", "outcome": "slain", "beast": "ためし牙", "beast_since": harm.tick}), town, hero,
		harm.event_id, SimClock.current_tick)
	SimClock.current_tick += 4
	_kill(GameState.get_current_leader(state.org_id))
	HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % hero.full_name,
		{"title": state.leadership_title}, state.org_id, hero.person_id)
	var roll := GameState.leader_roll(state.org_id)
	check(not Farewells._in_the_roll(state, roll, roll.size() - 1).contains("ためし牙"), "what was done before the reign is not of it")
	SimClock.current_tick += 40
	Deeds._record(facts.merged({"kind": "build", "thing": "bridge", "material": "wood", "landmark": "ためし橋", "event_name": "ためし橋"}),
		town, hero, hero.birth_event_id, SimClock.current_tick)
	for alive: bool in [true, false]:
		if not alive:
			SimClock.current_tick += 40
			_kill(hero)
		roll = GameState.leader_roll(state.org_id)
		var line := Farewells._in_the_roll(state, roll, roll.size() - 1)
		check(line.contains("ためし橋") and not line.contains("ためし牙"), "what was done in it is: %s" % line)
	check((Farewells.read(Farewells.of_subject(hero.person_id))["facts"] as Array).any(func(fact: Array) -> bool:
		return fact[0] == "事績" and String(fact[1]).contains("ためし牙")), "and the card has the largest thing of the life")


## Follows who really holds each place, season by season, and holds the tombstones
## to it: every place a family ruled and none it did not, and whoever truly had the
## land next.
func _whose_land_it_was(world_seed: int) -> void:
	SimTestHarness.fresh_world(world_seed)
	var places: Dictionary = GameState.world.settlements
	var lords := {}        # place -> [[house, from]]
	for id: StringName in places:
		lords[id] = [[(places[id] as SettlementState).ruling_house_id, 0]]
	for season in 2400:
		SimTestHarness.advance(1)
		for id: StringName in places:
			var lord := (places[id] as SettlementState).ruling_house_id
			if lord != lords[id].back()[0]:
				lords[id].append([lord, SimClock.current_tick])
	var stones := 0
	var heirs := 0
	for farewell in Farewells.all():
		if farewell["kind"] == Farewells.REIGN and int(Farewells._tenure_of(farewell).start_tick) == 0 \
				and int(farewell["tick"]) > 20:
			check((Farewells.read(farewell)["facts"] as Array).any(func(fact: Array) -> bool: return fact[0] == "世の民"),
				"the first reign of all should be weighed like any other")
		if farewell["kind"] != Farewells.HOUSE:
			continue
		stones += 1
		var house := GameState.get_organization(farewell["subject"])
		var ruled: Array[String] = []
		var next := {}
		for id: StringName in places:
			var held: Array = lords[id]
			for i in held.size():
				if held[i][0] != house.org_id:
					continue
				if not ruled.has((places[id] as SettlementState).display_name):
					ruled.append((places[id] as SettlementState).display_name)
				if i + 1 < held.size() and int(held[i + 1][1]) >= house.dissolved_tick and held[i + 1][0] != &"":
					next[id] = held[i + 1][0]
		var said := Farewells.read(farewell)
		var told := ""
		for fact: Array in said["facts"]:
			if fact[0] == "治めた地":
				told = fact[1]
		check_eq(told, Farewells._some(ruled, 4, "地方"), "%s: the land it ruled" % house.formal_name())
		for id: StringName in places:
			if house.held_settlement_ids.has(id) or next.has(id):
				check_eq(Farewells.lord_after(id, house), next.get(id, &""), "%s: who had %s next" % [house.formal_name(), id])
		var heir := GameState.get_organization(said["heir"])
		if heir != null and Farewells._living_branch(house) != null:
			check_eq(heir.uji_id, house.uji_id, "%s: the watch goes on to its own blood" % house.formal_name())
		var named := ""
		for fact: Array in said["facts"]:
			if fact[0] == "ほかの領":
				named = fact[1]
		for one: Dictionary in said["after"]:
			if one["caption"] in ["血の残る分家", "同じ氏の家"]:
				var left := GameState.get_organization(one["id"])
				check_eq(left.uji_id, house.uji_id, "%s: %s is not of its 氏" % [house.formal_name(), one["text"]])
				# Up through every parting to the house itself, or not.
				while left != null and left.org_id != house.org_id and left.founding_tick > 0:
					left = GameState.get_organization(left.parent_org_id)
				check_eq(left == house, one["caption"] == "血の残る分家",
					"%s: %s is told as what it is" % [house.formal_name(), one["text"]])
			named += one["text"]
		for id: StringName in next:
			if house.held_settlement_ids.has(id):
				check(named.contains(GameState.get_organization(next[id]).formal_name()),
					"%s: whoever had %s next is named" % [house.formal_name(), id])
		for one: Dictionary in said["after"]:
			if String(one["caption"]).ends_with("を継いだ家"):
				heirs += 1
				check(next.values().has(one["id"]), "%s: %s did not have its land" % [house.formal_name(), one["text"]])
	print("    seed %d: %d tombstones, %d heirs to land" % [world_seed, stones, heirs])
	check_gt(float(heirs), 10.0, "most of those that end on their land leave it to somebody")


# ----------------------------------------------------------------- on the screen

func _on_the_screen() -> void:
	SimTestHarness.fresh_world(41)
	SimTestHarness.advance(80)
	SimClock.set_time_scale(0.0)
	var was := UiSettings.auto_pause()
	UiSettings.set_auto_pause(true)
	Watching.set_pauses(false)
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	_host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	var news: NewsFeed = shell._news

	# A ruler dies: the clock stops, and the card has their face and name.
	SimClock.running = false
	SimClock.set_time_scale(2.0)
	var state: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var ruler := GameState.get_current_leader(state.org_id)
	_kill(ruler)
	check_eq(SimClock.time_scale, 0.0, "the death of a ruler should stop the clock")
	await _until(func() -> bool: return news.has_banner())
	check(news.has_banner(), "and take the screen")
	check(_text_of(news._banner).contains(ruler.given_name), "by name")
	check(_text_of(news._banner).contains("治世の総評"), "with the reign weighed")
	check(news._banner.find_children("*", "Control", true, false).any(
		func(n: Node) -> bool: return n is FarewellSheet.Likeness), "and their face on it")
	check(Watchlist.unread.is_empty(), "read by being shown")
	news.dismiss()
	check_eq(SimClock.time_scale, 2.0, "putting it away sets the clock going again")
	await _wait(0.4)

	# Somebody only the reader cares for: the same card, and the clock runs on.
	var quiet := _somebody()
	Watchlist.watch(quiet.person_id)
	_kill(quiet)
	check_eq(SimClock.time_scale, 2.0, "somebody merely watched should not stop the clock")
	await _until(func() -> bool: return news.has_banner())
	check(_text_of(news._banner).contains(quiet.given_name), "but is seen off all the same")
	check(_text_of(news._banner).contains("見守りはじめて"), "as one who was watched")
	news._banner_age = NewsFeed.LINGER - 0.5
	var touch := InputEventMouseButton.new()
	touch.button_index = MOUSE_BUTTON_LEFT
	touch.pressed = true
	touch.position = Vector2(4, 4)
	_host.get_viewport().push_input(touch, true)
	await _frames(1)
	check(news._banner_age < 1.0, "a touch is somebody reading, and the card stays")
	news._banner_age = NewsFeed.LINGER
	await _frames(3)
	check(not news.has_banner(), "a card nobody touches withdraws while the world runs")
	check(Watchlist.unread.has(quiet.death_event_id), "and is left to be read")
	check_eq(shell._screens["map"]._watch._chips[0]["state"].text, "享年%d" % quiet.age_years(0), "their chip stays")
	Watching.set_pauses(true)
	var second := _somebody()
	Watchlist.watch(second.person_id)
	_kill(second)
	check_eq(SimClock.time_scale, 0.0, "unless the reader asked for it")
	Watching.set_pauses(false)
	await _until(func() -> bool: return news.has_banner())

	# Another season's ending waits behind the open card; the same season's joins it.
	SimClock.current_tick += 1
	var third := _somebody()
	Watchlist.watch(third.person_id)
	_kill(third)
	await _wait(NewsFeed.SPACING + 0.4)
	check(not _text_of(news._banner).contains(third.given_name), "another season's farewell should wait its turn")
	check_eq(news._waiting.size(), 1, "and not be lost")
	var fourth := _somebody()
	Watchlist.watch(fourth.person_id)
	_kill(fourth)
	news.dismiss()
	await _wait(NewsFeed.SPACING * 2.0 + 0.6)
	check(_text_of(news._banner).contains(third.given_name) and _text_of(news._banner).contains(fourth.given_name),
		"two of one season should be told on one card")
	check(news._waiting.is_empty(), "with nothing left over")
	news.dismiss()
	await _wait(0.4)

	# A family that only held land, and nobody was watching: a line in the bar that
	# opens the card, not the card itself.
	SimClock.set_time_scale(2.0)
	SimClock.current_tick += 1
	var lines: Array[Dictionary] = []
	var listen := func(item: Dictionary): lines.append(item)
	news.headline.connect(listen)
	var plain := _landed_house()
	var end := _dissolve(plain, {})
	check_eq(SimClock.time_scale, 2.0, "a landed house nobody watched should not stop the clock")
	check(news._waiting.is_empty(), "nor take the screen")
	check_eq(lines.size(), 1, "but be told in the bar")
	check(Watchlist.unread.has(end.event_id), "and be left to be read")
	news.follow(lines[0])
	await _frames(2)
	check(_open_sheets().any(func(n: Node) -> bool: return _text_of(n).contains(plain.formal_name())),
		"touching the line opens its farewell")
	check(not Watchlist.unread.has(end.event_id), "which has been read then")
	shell.go_back()
	await _wait(0.4)

	# A ruler, once the reader has asked for the clock to run on.
	var choice: Variant = Watching.rulers_choice()
	Watching.set_pauses_for_rulers(false)
	state = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var heir := _somebody()
	HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % heir.full_name,
		{"title": state.leadership_title}, state.org_id, heir.person_id)
	check_eq(state.leader_person_id, heir.person_id, "there should be a ruler to lose")
	SimClock.set_time_scale(2.0)
	news._waiting.clear()
	lines.clear()
	_kill(heir)
	check_eq(SimClock.time_scale, 2.0, "with the switch off a ruler's death lets the clock run")
	check(lines.size() == 1 and lines[0].has("farewell"), "and is a line that opens the reign")
	news.dismiss()
	# At the fastest the clock runs on by itself, until the reader has said what they
	# want, and never past the end of a ruler they are following.
	Watching.set_pauses_for_rulers(null)
	check_eq(Watching.rulers_choice(), null, "it goes by the speed until the reader says otherwise, and can again")
	for told: Array in [[4.0, null, false, 4.0], [2.0, null, false, 0.0], [4.0, true, false, 0.0], [4.0, null, true, 0.0], [2.0, false, true, 2.0]]:
		SimClock.current_tick += 1
		state = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
		heir = _somebody()
		HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % heir.full_name,
			{"title": state.leadership_title}, state.org_id, heir.person_id)
		Watching.set_pauses_for_rulers(told[1])
		if told[2]:
			Watchlist.watch(heir.person_id)
		news._waiting.clear()
		Watchlist.unread.clear()
		lines.clear()
		SimClock.set_time_scale(told[0])
		_kill(heir)
		check_eq(SimClock.time_scale, told[3], "a ruler's end at %s" % [told])
		if told[3] > 0.0 and not told[2]:
			check(lines.size() == 1 and lines[0].has("farewell"), "told in one line")
			check(Watchlist.unread.has(heir.death_event_id), "and waiting in 追憶")
			check(news._waiting.is_empty(), "with no card in the way")
	# Somebody who stands aside is no rupture either: one line, and not a second for the card.
	Watching.set_pauses_for_rulers(null)
	SimClock.current_tick += 1
	var first := _somebody()
	HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % first.full_name,
		{"title": state.leadership_title}, state.org_id, first.person_id)
	var next := GameState.living_people().filter(func(p: NotableIndividual) -> bool:
		return p != first and p.is_adult(SimClock.current_tick) and not Retainers.has_ruled(p))[0] as NotableIndividual
	news._waiting.clear()
	Watchlist.unread.clear()
	lines.clear()
	SimClock.current_tick += 1
	SimClock.set_time_scale(4.0)
	var passing := HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % next.full_name,
		{"title": state.leadership_title, "previous_leader_id": String(first.person_id)}, state.org_id, next.person_id)
	check_eq(SimClock.time_scale, 4.0, "a seat given up lets the fastest clock run")
	check(lines.size() == 1 and Watchlist.unread.has(passing.event_id), "and is one line, with the reign in 追憶 (%d)" % lines.size())
	news.follow(lines[0])
	await _frames(2)
	check(_open_sheets().any(func(n: Node) -> bool: return _text_of(n).contains("治世の総評") and _text_of(n).contains(first.given_name)),
		"which opens the reign")
	check(not Watchlist.unread.has(passing.event_id), "and it has been read then")
	shell.go_back()
	await _wait(0.4)
	# A ruler murdered: the rupture stops the clock at any speed and whatever was asked
	# for, and the reign is on its card. (The death is written first: see Incidents.)
	for asked: Variant in [null, false]:
		Watching.set_pauses_for_rulers(asked)
		news._clear()
		SimClock.current_tick += 1
		state = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
		heir = GameState.get_current_leader(state.org_id)
		if heir == null:
			heir = _somebody()
			HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % heir.full_name,
				{"title": state.leadership_title}, state.org_id, heir.person_id)
		news._clear()
		Watchlist.unread.clear()
		SimClock.set_time_scale(4.0)
		HistoryLog.emit_event(HistoryEvent.EventType.DEATH, SimClock.current_tick, "%sが凶刃に倒れた。" % heir.full_name,
			{"assassinated": true}, state.org_id, heir.person_id)
		Incidents._record(Incidents.KIND_ASSASSINATION, SimClock.current_tick, "%sが殺された。" % heir.full_name,
			{"victim_person_id": String(heir.person_id), "body_org_id": String(state.org_id)}, state.org_id, heir.person_id)
		check_eq(SimClock.time_scale, 0.0, "a murder stops the fastest clock")
		await _until(func() -> bool: return news.has_banner())
		await _wait(NewsFeed.SPACING + 0.4)
		check(not news._banner_item.has("farewell") and _text_of(news._banner).contains("殺された"), "with the murder on the card")
		check(_text_of(news._banner).contains("治世の総評"), "and the reign under it: %s" % _text_of(news._banner))
		news.dismiss()
		await _wait(0.4)
	Watching.set_pauses_for_rulers(choice)
	news._clear()
	news.headline.disconnect(listen)

	# In one season somebody watched and a house of the first day: the end that
	# stopped the clock heads the card, which says that it is stopped.
	SimClock.current_tick += 1
	SimClock.set_time_scale(2.0)
	Watchlist.unread.clear()
	var fifth := _somebody()
	Watchlist.watch(fifth.person_id)
	_kill(fifth)
	var grand := _landed_house()
	_dissolve(grand, {"once_ruled": true})
	await _until(func() -> bool: return news.has_banner())
	check_eq(news._banner_item["farewell"]["subject"], grand.org_id, "the great house should head the card")
	check(news._pause_note.visible, "and the card say the clock is stopped")
	await _wait(NewsFeed.SPACING + 0.4)
	check(_text_of(news._banner).contains(fifth.given_name), "with the other under it")
	check(Watchlist.unread.has(fifth.death_event_id), "to be read in full by whoever touches it")
	news.dismiss()
	await _wait(0.4)

	# Behind a card nobody closes, no more than a few wait; the rest can be read.
	UiSettings.set_auto_pause(false)
	SimClock.set_time_scale(0.0)
	Watchlist.unread.clear()
	news._queue(_rupture("開いたままの札"))
	await _until(func() -> bool: return news.has_banner())
	var gone: Array[NotableIndividual] = []
	for i in 8:
		SimClock.current_tick += 1
		var one := _somebody()
		gone.append(one)
		Watchlist.watch(one.person_id)
		_kill(one)
	await _wait(NewsFeed.SPACING + 0.6)
	check(news._waiting.size() <= NewsFeed.MOST_WAITING, "a card left open should not gather a wall behind it")
	check_eq(Watchlist.unread.size() + news._waiting.size(), 8, "but nobody should be forgotten")
	news._clear()
	await _frames(2)

	# Run ahead past a dozen endings: three are given, the rest are in 追憶.
	Watchlist.unread.clear()
	SimClock.running = true
	SimClock.begin_seek(&"major")
	SimClock.running = false
	gone.clear()
	for i in 9:
		SimClock.current_tick += 1
		var one := _somebody()
		gone.append(one)
		Watchlist.watch(one.person_id)
		_kill(one)
	check(SimClock.seeking, "farewells should not stop a seek for something else")
	check(not news.has_banner(), "nor cover it")
	SimClock.running = true
	SimClock.end_seek("cancelled")
	SimClock.running = false
	check_eq(news._waiting.size(), NewsFeed.FAREWELLS_AFTER_SEEK, "three of them should be given")
	check_eq(Watchlist.unread.size(), 9 - NewsFeed.FAREWELLS_AFTER_SEEK, "and the others left to be read")
	var listed := Farewells.all().map(func(f: Dictionary) -> StringName: return f["event"])
	for one in gone:
		check(listed.has(one.death_event_id), "every one of them should be in 追憶")
	var shown := 0
	while shown < 6 and not (news._waiting.is_empty() and not news.has_banner()):
		await _until(func() -> bool: return news.has_banner())
		shown += 1
		news.dismiss()
		await _frames(2)
	check_eq(shown, NewsFeed.FAREWELLS_AFTER_SEEK, "one after another")

	# Stopping on the season somebody watched dies: their card is the one it stops on.
	SimClock.running = true
	SimClock.begin_seek(&"watched")
	check(not SimClock.seeking or SimClock.seek_target == &"watched", "a seek for the watched")
	SimClock.running = false
	var last := _somebody()
	Watchlist.watch(last.person_id)
	SimClock._in_tick = true
	_kill(last)
	SimClock._in_tick = false
	SimClock.running = true
	SimClock.end_seek("found")
	check(news.has_banner() and _text_of(news._banner).contains(last.given_name), "should end on their farewell")
	check(_text_of(news._banner).contains("続けて進める"), "and offer to run on")
	news.dismiss()
	await _wait(0.4)

	# A stranger who ruled dies in the very season: still their card, and not his.
	SimClock.current_tick += 1
	state = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	heir = _somebody()
	HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "%sが継いだ。" % heir.full_name,
		{"title": state.leadership_title}, state.org_id, heir.person_id)
	news._clear()
	# Of no house and no blood of his, or his death would be news of theirs.
	Watchlist.forget()
	last = _somebody(heir)
	Watchlist.watch(last.person_id)
	SimClock.running = true
	SimClock.begin_seek(&"watched")
	SimClock.running = false
	SimClock._in_tick = true
	_kill(heir)
	news._queue({"weight": NewsFeed.Weight.NOTABLE, "watched": last.person_id, "slight": false, "label": "婚姻",
		"colour": Palette.HOUSE, "glyph": &"rings", "tab": "lineage", "subject": last.person_id,
		"year": SimClock.year(), "text": "%sが妻を迎えた。" % last.full_name})
	SimClock._in_tick = false
	SimClock.running = true
	SimClock.end_seek("found")
	check(news.has_banner() and not news._banner_item.has("farewell"), "what a seek stopped for should head its card")
	check(_text_of(news._banner).contains(heir.given_name), "and the ruler be told of under it")
	news.dismiss()
	await _wait(0.4)

	# Read again, from 追憶.
	var sheet := FarewellSheet.open(shell, Farewells.of_subject(ruler.person_id))
	await _frames(2)
	check(sheet != null and _text_of(sheet).contains(ruler.given_name), "a farewell can be read again")
	UiSettings.set_auto_pause(was)
	SimClock.set_time_scale(0.0)
	shell.queue_free()
	await _frames(2)


## A family risen to land since the first day: neither of the first houses nor one
## that ever gave a state its head.
func _landed_house() -> Organization:
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if not HouseNaming.founded_uji(house) and not Watchlist.is_watched(house.org_id):
			house.standing = Organization.Standing.NOBLE
			return house
	return null


func _dissolve(house: Organization, payload: Dictionary) -> HistoryEvent:
	return HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, SimClock.current_tick,
		"%sは絶えた。" % house.formal_name(), payload, house.org_id)


func _open_sheets() -> Array[Node]:
	return _host.get_tree().get_nodes_in_group(Sheet.GROUP)


func _rupture(text: String) -> Dictionary:
	return {"weight": NewsFeed.Weight.MAJOR, "label": "王都制圧", "colour": Palette.DANGER,
		"glyph": &"flame", "tab": "incidents", "subject": &"", "year": 20, "text": text}


## Somebody alive whom the histories would pass over, and whose going empties no
## list that is full. With `stranger_to`, of another house and no close kin.
func _somebody(stranger_to: NotableIndividual = null) -> NotableIndividual:
	for entry in Watchlist.entries.duplicate():
		if Watchlist.has_ended(entry["id"]) and Watchlist.entries.size() >= Watchlist.MAX:
			Watchlist.unwatch(entry["id"])
	for p in GameState.living_people():
		if not Retainers.has_ruled(p) and not Greatness.is_great(p.person_id) and p.is_adult(SimClock.current_tick) \
				and not Watchlist.is_watched(p.person_id) and (stranger_to == null
					or p != stranger_to and p.house_org_id != stranger_to.house_org_id and ChronicleText.kin(p, stranger_to) == ""):
			return p
	return null


func _kill(p: NotableIndividual) -> void:
	HistoryLog.emit_event(HistoryEvent.EventType.DEATH, SimClock.current_tick,
		"%sが没した。" % p.full_name, {}, &"", p.person_id)


func _text_of(node: Node) -> String:
	var out := ""
	if node is Label:
		out += (node as Label).text + "\n"
	elif node is Button:
		out += (node as Button).text + "\n"
	for child in node.get_children():
		out += _text_of(child)
	return out


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _until(ready: Callable) -> void:
	var until := Time.get_ticks_msec() + 4000
	while not ready.call() and Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame

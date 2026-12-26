extends Spec

## The god's side of the game: prophecies, might and feats.
##
## What matters most is what the oracle must not do — change the world's history
## by being asked something — and after that, that a prophecy which comes true
## is noticed, pays out, and is remembered across a save.

func run() -> void:
	SimTestHarness.fresh_world(808)
	SimTestHarness.advance(400)

	_might_accrues()
	_offers_are_real_and_harmless()
	_offers_fit_the_world()
	_a_date_draws_nearer_on_the_table()
	_a_title_waits_its_time()
	_declaring()
	_an_event_fulfils_a_prophecy()
	_a_deadline_fails_a_prophecy()
	_judging_reads_the_world()
	_calamities_cost_might()
	_the_oracle_survives_a_save()
	_the_history_reads_as_chapters()
	_a_prophecy_races_its_deadline()
	_a_clue_is_of_today()
	_portents_read_the_world()
	_kin_bear_the_same_arms()
	finish()


func _might_accrues() -> void:
	# A hundred years at a point a year, from sixty, against a ceiling of 150.
	check_near(Oracle.might, Oracle.MAX_MIGHT, 0.01, "might should build to its ceiling over a century")


func _offers_are_real_and_harmless() -> void:
	var world_before := JSON.stringify(GameState.to_dict())
	var rng_before := JSON.stringify(RngService.to_dict())
	var offers := Oracle.current_offers()
	check_gt(float(offers.size()), 1.0, "the oracle should offer more than one prophecy")
	var kinds := {}
	var steerable := false
	for offer in offers:
		kinds[offer["kind"]] = true
		steerable = steerable or Levers.only_by_hand(offer)
		check(not String(offer["text"]).is_empty(), "every offer should say what it foretells")
		check(not String(offer["hint"]).is_empty(), "every offer should say how it might come about")
		check_gt(float(offer["reward"]), 0.0, "every offer should be worth something")
		check_gt(float(offer["deadline"]), float(SimClock.current_tick), "every offer should lie in the future")
		check_eq(ProphecyBook.judge(offer, SimClock.current_tick), ProphecyBook.Verdict.PENDING,
			"an offer should not already be settled: %s" % offer["text"])
	check_eq(kinds.size(), offers.size(), "offers should be of different kinds")
	check(steerable, "at least one offer should be something the dials can reach")
	for draw in 30:
		var rng := RandomNumberGenerator.new()
		rng.seed = draw
		var table := ProphecyBook.offers(rng, SimClock.current_tick, [])
		var by_hand := table.filter(func(p: Dictionary) -> bool:
			return Levers.only_by_hand(p)).size()
		check(table.size() < 3 or by_hand <= 1, "a god who leaves the dials alone needs the other two (%d)" % by_hand)
	Oracle.reroll()
	check_eq(JSON.stringify(GameState.to_dict()), world_before,
		"asking for prophecies should not change the world")
	check_eq(JSON.stringify(RngService.to_dict()), rng_before,
		"asking for prophecies should not draw on the world's randomness")


## What is foretold of the world's numbers is measured by how it has been going, and
## a rupture still waiting for people to want it is not foretold at all.
func _offers_fit_the_world() -> void:
	var tick := SimClock.current_tick
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var world := GameState.world
	var now := world.global_population
	var kept := world.annals.duplicate(true)
	for entry: Array in [["growing by a tenth", now / 1.1], ["dwindling", now * 1.3], ["still", now]]:
		for row: Array in world.annals:
			row[Annals.POPULATION] = entry[1]
		var growth := ProphecyBook._candidate(ProphecyBook.GROWTH, rng, tick)
		var decline := ProphecyBook._candidate(ProphecyBook.DECLINE, rng, tick)
		check_eq(growth.is_empty(), entry[0] != "growing by a tenth", "more people, in a world %s" % entry[0])
		check_eq(decline.is_empty(), entry[0] != "dwindling", "fewer people, in a world %s" % entry[0])
		if not growth.is_empty():
			check(float(growth["param"]) > now and float(growth["param"]) <= now * 1.13,
				"no more than it has been growing by: %s of %d" % [growth["param"], now])
		if not decline.is_empty():
			check(float(decline["param"]) < now and float(decline["param"]) >= now * 0.8 - 100.0, "nor a collapse")
	world.annals = kept
	for i in 20:
		var incident := ProphecyBook._candidate(ProphecyBook.INCIDENT, rng, tick)
		if incident.is_empty():
			continue
		if String(incident["target"]) != String(Incidents.KIND_UPRISING):
			check_eq(int(incident["years"]), ProphecyBook._barred_years(incident, tick) + ProphecyBook.READY_COMES_IN,
				"one that waits only for its day is not given years to spare")
			check(not ProphecyBook.still_open(incident, tick + (ProphecyBook.READY_COMES_IN + 1) * SimConfig.TICKS_PER_YEAR),
				"nor left on the table until it has")
			check(int(incident["reward"]) < ProphecyBook._worth(ProphecyBook.EVEN), "nor paid for as if it were even odds")
		for entry: Dictionary in Incidents.pressures():
			if String(entry["kind"]) == String(incident["target"]):
				check(float(entry["ready"]) >= 1.0 or Levers.reach(incident) != Levers.Reach.NONE,
					"a rupture is foretold when it is ready or the dials reach it: %s" % incident["text"])


## What waits only for a date is given years past that date, counted when it is spoken
## and not when it was laid on the table.
func _a_date_draws_nearer_on_the_table() -> void:
	var tick := SimClock.current_tick
	var kind := Incidents.KIND_ASSASSINATION
	var ledger := Incidents._ledger()
	var kept := ledger.last_fired_tick.duplicate()
	ledger.last_fired_tick[Incidents._key(kind)] = tick
	var years := ProphecyBook._wait_for(kind, tick) + ProphecyBook.READY_COMES_IN
	check_gt(float(years), 10.0, "one just past does not come again soon")
	var offer := ProphecyBook._make(ProphecyBook.INCIDENT, String(kind), "", 0.0, tick, years, 21,
		"%d年のうちに、暗殺が起きる" % years, "")
	for lain: int in [0, 2]:
		var now := tick + lain * SimConfig.TICKS_PER_YEAR
		var said := ProphecyBook.with_term(offer, ProphecyBook.Term.PLAIN, now)
		check_eq([int(said["years"]), int(said["deadline"]), said["text"]], [years - lain, tick + years * SimConfig.TICKS_PER_YEAR,
			"%d年のうちに、暗殺が起きる" % (years - lain)], "the day is the same after %d years on the table" % lain)
	ledger.last_fired_tick = kept


## A family raised yesterday is nowhere near its next title, however it stands: the
## years it has to wait count, are told on the card, and nothing is offered that
## cannot come in good time.
func _a_title_waits_its_time() -> void:
	var tick := SimClock.current_tick
	var house: Organization = null
	for one in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if one.is_noble() and one.rank_tier < HouseRank.TIER_NAMES.size() - 1 and not HouseRank.is_royal(one):
			house = one
			break
	var kept := house.last_fired_tick.duplicate()
	var goal := house.rank_tier + 1
	var p := ProphecyBook._make(ProphecyBook.ASCENT, String(house.org_id), "", float(goal), tick, 50, 30, "", "")
	house.last_fired_tick.erase(HouseRank.LOST_LAND)
	house.last_fired_tick[HouseRank.OUTGROWN] = tick - HouseRank.PROVEN_FOR
	house.last_fired_tick[HouseRank.RANKED] = tick - 100 * SimConfig.TICKS_PER_YEAR
	check_near(ProphecyBook.closeness(p, tick), ProphecyBook._title_share(house, goal), 0.0001,
		"with nothing to wait for it is as near as its standing")
	check(not ProphecyBook.progress(p, tick).contains("早くとも"), "and the card names no date")
	house.last_fired_tick[HouseRank.RANKED] = tick
	var years := ceili(float(HouseRank.may_rise_from(house) - tick) / SimConfig.TICKS_PER_YEAR)
	check_eq(ProphecyBook._barred_years(p, tick), years, "a title is borne for a generation")
	check(ProphecyBook.closeness(p, tick) <= ProphecyBook.NOT_YET * 0.6, "which is far from the next: %f"
		% ProphecyBook.closeness(p, tick))
	check(ProphecyBook.progress(p, tick).contains("早くともあと%d年" % years), "and the card says how far: %s"
		% ProphecyBook.progress(p, tick))
	check(not ProphecyBook.terms(p, tick).has(ProphecyBook.Term.QUICK), "nor can it be foretold in a hurry")
	house.last_fired_tick = kept
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 20:
		var offer := ProphecyBook._candidate(ProphecyBook.ASCENT, rng, tick)
		check(offer.is_empty() or ProphecyBook._barred_years(offer, tick) * 2 <= int(offer["years"]),
			"a title that may come in half the years at the soonest")


func _declaring() -> void:
	var offers := Oracle.current_offers()
	var count := offers.size()
	check(Oracle.declare(0), "a prophecy should be declarable")
	check_eq(Oracle.prophecies.size(), 1, "the declared prophecy should be active")
	check_eq(Oracle.offers.size(), count - 1, "the declared offer should leave the offers")
	Oracle.prophecies.clear()


func _an_event_fulfils_a_prophecy() -> void:
	var tick := SimClock.current_tick
	var p := ProphecyBook._make(ProphecyBook.INCIDENT, "uprising", "民衆蜂起", 0.0, tick, 40, 70,
		"40年のうちに、民衆蜂起が起きる", "test")
	p["state"] = "active"
	Oracle.prophecies.append(p)
	Oracle.might = 10.0
	var unlocked := []
	var listener := func(feat: Dictionary): unlocked.append(feat["id"])
	Oracle.feat_unlocked.connect(listener)
	HistoryLog.emit_event(HistoryEvent.EventType.INCIDENT, tick, "民が立ち上がった。",
		{"incident_kind": "uprising"})
	Oracle.feat_unlocked.disconnect(listener)
	check(Oracle.prophecies.is_empty(), "a prophecy that came true should no longer be pending")
	check_eq(String(Oracle.record.back()["state"]), "fulfilled", "it should be recorded as fulfilled")
	check_near(Oracle.might, 80.0, 0.01, "a fulfilled prophecy should pay its reward in might")
	check(unlocked.has("uprising"), "witnessing an uprising should be a feat")
	check(unlocked.has("first_prophecy"), "a first fulfilled prophecy should be a feat")
	check(Oracle.is_unlocked("uprising"), "a feat should be kept once unlocked")


func _a_deadline_fails_a_prophecy() -> void:
	var tick := SimClock.current_tick
	var p := ProphecyBook._make(ProphecyBook.GROWTH, "", "", 1.0e9, tick, 1, 30, "test", "test")
	p["state"] = "active"
	Oracle.prophecies.append(p)
	var might := Oracle.might
	SimTestHarness.advance(20)
	check(Oracle.prophecies.is_empty(), "a prophecy past its deadline should be settled")
	check_eq(String(Oracle.record.back()["state"]), "failed", "it should be recorded as failed")
	check(Oracle.might <= might + 5.01, "a failed prophecy should pay nothing beyond the year's might")


func _judging_reads_the_world() -> void:
	var tick := SimClock.current_tick
	var ranked := PowerCalculator.ranked(-1)
	var first := ProphecyBook._make(ProphecyBook.HEGEMONY, String(ranked[0].org_id), "", 0.0,
		tick, 30, 30, "", "")
	check_eq(ProphecyBook.judge(first, tick), ProphecyBook.Verdict.FULFILLED,
		"the strongest organization should already hold first place")
	var second := ProphecyBook._make(ProphecyBook.HEGEMONY, String(ranked[1].org_id), "", 0.0,
		tick, 30, 30, "", "")
	check_eq(ProphecyBook.judge(second, tick), ProphecyBook.Verdict.PENDING,
		"the second strongest should not")
	var gone := ProphecyBook._make(ProphecyBook.EXTINCTION, "no_such_house", "", 0.0, tick, 30, 30, "", "")
	check_eq(ProphecyBook.judge(gone, tick), ProphecyBook.Verdict.FULFILLED,
		"a house that does not exist has died out")
	var shrink := ProphecyBook._make(ProphecyBook.DECLINE, "", "", GameState.world.global_population + 1.0,
		tick, 30, 30, "", "")
	check_eq(ProphecyBook.judge(shrink, tick), ProphecyBook.Verdict.FULFILLED,
		"a population already under the mark has fallen to it")
	for kind in ProphecyBook.KINDS:
		var line := ProphecyBook.progress(ProphecyBook._make(kind, "", "", 0.0, tick, 30, 30, "", ""), tick)
		check(line != null, "progress should read for %s" % kind)


func _calamities_cost_might() -> void:
	var free := Oracle.free_mode()
	Oracle.set_free_mode(false)
	Oracle.might = 10.0
	var running := GameState.world.active_disasters.size()
	check(not Oracle.call_down(&"plague"), "a plague should be out of reach with too little might")
	check_eq(GameState.world.active_disasters.size(), running, "an unpaid calamity should not happen")
	Oracle.might = 50.0
	check(Oracle.call_down(&"plague"), "a plague should be called down when it can be paid for")
	check_near(Oracle.might, 50.0 - Oracle.CALAMITY_COST[&"plague"], 0.01, "the plague should cost its price")
	Oracle.set_free_mode(true)
	Oracle.might = 0.0
	check(Oracle.call_down(&"blessed_grove"), "in free mode a calamity should cost nothing")
	Oracle.set_free_mode(free)


func _the_oracle_survives_a_save() -> void:
	Oracle.might = 42.0
	Oracle.current_offers()
	Oracle.declare(0)
	var before := Oracle.to_dict()
	var wire: Dictionary = JSON.parse_string(JSON.stringify(before))
	Oracle.from_dict(wire)
	check_eq(JSON.stringify(Oracle.to_dict()), JSON.stringify(before),
		"the oracle's state should come back from a save as it went in")
	check_eq(typeof(Oracle.prophecies[0]["deadline"]), TYPE_INT,
		"ticks should come back from a save as whole numbers")


func _the_history_reads_as_chapters() -> void:
	var chapters := EraBook.chapters()
	check_eq(chapters.size(), EraBook.current_index() + 1,
		"there should be a chapter for every fifty years so far, and the one being written")
	check(not chapters[0]["complete"], "the newest chapter should still be being written")
	for i in chapters.size():
		var chapter: Dictionary = chapters[i]
		check(not String(chapter["title"]).is_empty(), "every chapter should have a name")
		check(not chapter["lines"].is_empty(), "every chapter should say something about itself")
		check_eq(int(chapter["number"]), chapters.size() - i, "chapters should run newest first")
	var again := EraBook.chapters()
	for i in chapters.size():
		check_eq(again[i]["title"], chapters[i]["title"], "the same history should give the same book")


func _a_prophecy_races_its_deadline() -> void:
	var tick := SimClock.current_tick
	Oracle.prophecies.clear()
	for kind in ProphecyBook.KINDS:
		var near := ProphecyBook.closeness(ProphecyBook._make(kind, "", "", 0.0, tick, 30, 30, "", ""), tick)
		check(near >= -1.0 and near <= 1.0, "closeness should be a share or unknown for %s" % kind)
	var top := PowerCalculator.ranked(-1)[0]
	check_near(ProphecyBook.closeness(ProphecyBook._make(ProphecyBook.HEGEMONY, String(top.org_id),
		"", 0.0, tick, 30, 30, "", ""), tick), 1.0, 0.001, "the strongest stands at its own goal")
	check_eq(ProphecyBook.headline({"text": "30年のうちに、甲が乙となる"}), "甲が乙となる",
		"a headline should drop the deadline")
	check_eq(ProphecyBook.stars({"reward": 30}), 1, "a modest prophecy is one star")
	check_eq(ProphecyBook.stars({"reward": 120}), 3, "a bold prophecy is three")

	# Sixty people from a hundred toward the goal: past the first mark, not the second.
	var population := GameState.world.global_population
	var p := ProphecyBook._make(ProphecyBook.GROWTH, "", "", population + 40.0, tick, 40, 35,
		"40年のうちに、世の人口が増える", "test")
	p["state"] = "active"
	p["base"] = population - 60.0
	p["told"] = 0
	p["warned"] = false
	Oracle.prophecies.append(p)
	var nearing := [0]
	var pressing := [0]
	var on_near := func(_p: Dictionary, _c: float): nearing[0] += 1
	var on_press := func(_p: Dictionary, _y: int): pressing[0] += 1
	Oracle.prophecy_nearing.connect(on_near)
	Oracle.prophecy_pressing.connect(on_press)
	Oracle._watch_progress(tick)
	Oracle._watch_progress(tick)
	check_eq(nearing[0], 1, "drawing near should be said once, not every season")
	check_eq(pressing[0], 0, "forty years is not yet short of time")
	p["deadline"] = tick + 3 * SimConfig.TICKS_PER_YEAR
	Oracle._watch_progress(tick)
	Oracle._watch_progress(tick)
	check_eq(pressing[0], 1, "running short of time should be said once")
	Oracle.prophecy_nearing.disconnect(on_near)
	Oracle.prophecy_pressing.disconnect(on_press)
	Oracle.prophecies.clear()


## What stands in the way is said as it is now, on a card that hangs there for forty
## years, and not as it was when the prophecy was offered.
func _a_clue_is_of_today() -> void:
	var tick := SimClock.current_tick
	var p := ProphecyBook._make(ProphecyBook.INCIDENT, String(Incidents.KIND_UPRISING), "民衆蜂起", 0.0, tick, 40, 35,
		"40年のうちに、民衆蜂起が起きる", "その日の言葉")
	var was := {}
	for id: StringName in GameState.world.settlements:
		was[id] = (GameState.world.settlements[id] as SettlementState).unrest
	var clues: Array[String] = []
	for unrest: float in [0.0, 1.0]:
		for id: StringName in was:
			(GameState.world.settlements[id] as SettlementState).unrest = unrest
		var state := ""
		for entry: Dictionary in Incidents.pressures():
			if entry["kind"] == Incidents.KIND_UPRISING:
				state = entry["state"]
		clues.append(ProphecyBook.clue(p))
		check_eq(clues.back(), state, "the clue is what 事件 says of the same rupture")
		for card: Control in [ProphecyCard.active(p, tick), ProphecyCard.offer(p, tick, true, ProphecyBook.Term.PLAIN,
				func() -> void: pass, func(_t: int) -> void: pass, func(_s: bool) -> void: pass)]:
			check(card.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "手がかり　" + state),
				"and is on the card: %s" % state)
			card.free()
	check(clues[0] != clues[1], "it moves with the world")
	for id: StringName in was:
		(GameState.world.settlements[id] as SettlementState).unrest = was[id]
	var ranked := PowerCalculator.ranked(-1)
	var second := ProphecyBook._make(ProphecyBook.HEGEMONY, String(ranked[1].org_id), "", 0.0, tick, 30, 30, "", "その日の言葉")
	check(not ProphecyBook.clue(second).contains("その日"), "whom it has to pass is whoever is first now")
	var first := ProphecyBook._make(ProphecyBook.HEGEMONY, String(ranked[0].org_id), "", 0.0, tick, 30, 30, "", "その日の言葉")
	check(not ProphecyBook.clue(first).contains("との差"), "and nobody has to pass themselves")
	for kind in ProphecyBook.KINDS:
		check_eq(ProphecyBook.clue(ProphecyBook._make(kind, "gone", "", 0.0, tick, 30, 30, "", "その日の言葉")), "その日の言葉",
			"where nothing is there to be read, what was stored with it is said (%s)" % kind)


func _portents_read_the_world() -> void:
	var tick := SimClock.current_tick
	var world_before := JSON.stringify(GameState.to_dict())
	var rng_before := JSON.stringify(RngService.to_dict())
	Oracle.prophecies.clear()
	Oracle.record.clear()
	var portents := Portents.current(tick)
	check(not portents.is_empty(), "there is always something to say about the world")
	check_eq(String(portents[0]["tab"]), "god",
		"a god who has foretold nothing is first told to foretell something")
	for i in portents.size():
		var item: Dictionary = portents[i]
		check(not String(item["title"]).is_empty(), "every portent should say what it is")
		check(not String(item["tab"]).is_empty(), "every portent should say where to look")
		if i > 0:
			check(float(portents[i - 1]["weight"]) >= float(item["weight"]),
				"portents should run most pressing first")
	check(portents.size() <= Portents.MAX_ITEMS, "the list should stay short enough to read")
	check_eq(JSON.stringify(GameState.to_dict()), world_before, "reading portents should not change the world")
	check_eq(JSON.stringify(RngService.to_dict()), rng_before,
		"reading portents should not draw on the world's randomness")

	Oracle.current_offers()
	Oracle.declare(0)
	var spoken := Portents.current(tick)
	var found := false
	for item in spoken:
		found = found or (String(item["label"]) == "神託" and String(item["title"])
			== ProphecyBook.headline(Oracle.prophecies[0]))
	check(found, "a spoken prophecy should be among the portents")
	Oracle.prophecies.clear()


func _kin_bear_the_same_arms() -> void:
	var founders := {}
	var cadets := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		# A great house of the first day founded a 氏, and one brought low since did too.
		if (house.is_noble() or HouseNaming.founded_uji(house)) and house.founding_tick == 0:
			founders["%d/%s" % [Crest.device_of(house), Crest.metal_of(house).to_html()]] = true
		var parent := GameState.get_organization(house.parent_org_id)
		if house.founding_tick > 0 and parent != null and parent.kind == Organization.OrgKind.HOUSE:
			cadets += 1
			check_eq(Crest.device_of(house), Crest.device_of(parent),
				"%s should bear the device of the house it left" % house.display_name)
			check(Crest.are_kin(house, parent), "a cadet and its parent are of one line")
	# Families raised to the peerage since the founding bring arms of their own
	# as well, so there may be more than there were founders — never fewer.
	check(founders.size() >= WorldGenerator.SETTLEMENT_COUNT,
		"each founding house should have arms of its own (%d kinds)" % founders.size())
	check_gt(float(cadets), 0.0, "the test world should have cadet houses to check")

extends Spec

## 討伐・普請・飢饉 — the prophecies about what people do when the times come to
## their door. That what is offered is really there; that each is settled by the
## deed it names and by no other, checked against the record and not against the
## judge's own word; that an offer is withdrawn when its event has happened or its
## person is gone; that odds and years come from the rules the deeds run on; and
## that one running survives a save, and one from before a kind existed carries on.

const SLOT := 7
const YEAR := SimConfig.TICKS_PER_YEAR
## Of each kind, fulfilled and failed, that the record has to bear out. How often a
## deed is done is no business of this spec's, so worlds are gone through until
## there are that many, up to this many worlds.
const ENOUGH := 10
const WORLDS := 24

var _live: Array[Dictionary] = []
var _settled: Array[Dictionary] = []


func run() -> void:
	Oracle.set_free_mode(false)
	EventBus.event_recorded.connect(_notice)
	EventBus.power_recalculated.connect(_judge)
	_against_the_record()
	EventBus.event_recorded.disconnect(_notice)
	EventBus.power_recalculated.disconnect(_judge)
	_the_world_never_knows()
	_the_offer_and_its_odds()
	_withdrawn()
	_one_lord_and_no_other()
	_a_beast_forgotten()
	_nobody_after_it()
	_in_its_last_season()
	_terms_that_can_be_kept()
	_levers_name_the_place()
	_told()
	_feats()
	_saved()
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SaveManager.AUTOSAVE_SLOT)
	finish()


# --------------------------------------------------------------- the record

func _notice(e: HistoryEvent) -> void:
	for p in _live:
		if not ProphecyBook.is_decided(p):
			ProphecyBook.notice(p, e)


func _judge(tick: int) -> void:
	for p in _live.duplicate():
		var verdict := ProphecyBook.judge(p, tick)
		# The standings are weighed before the season's deeds: like the Oracle, no
		# giving up in the last season until it is over.
		if verdict == ProphecyBook.Verdict.FAILED and tick == int(p["deadline"]):
			continue
		if verdict != ProphecyBook.Verdict.PENDING:
			_live.erase(p)
			p["fulfilled"] = verdict == ProphecyBook.Verdict.FULFILLED
			p["resolved"] = tick
			_settled.append(p)


## Worlds in which the times are hard enough for each, and everything that may be
## foretold in them spoken every other year.
func _against_the_record() -> void:
	for kind: String in [ProphecyBook.HUNT, ProphecyBook.BUILD, ProphecyBook.HUNGER]:
		_settled.clear()
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for world_seed: int in range(41, 41 + WORLDS):
			_live.clear()
			SimTestHarness.fresh_world(world_seed)
			SimTestHarness.advance(80)
			match kind:
				ProphecyBook.HUNT:
					GodPowerAPI.set_monster_spawn_rate(3.0)
				ProphecyBook.BUILD:
					GodPowerAPI.set_ore_supply_rate(3.0)
					GodPowerAPI.set_wood_supply_rate(3.0)
				ProphecyBook.HUNGER:
					GodPowerAPI.set_harvest_modifier(0.5)
			for step in 100:
				for s: SettlementState in GameState.world.settlements.values():
					check_eq(DeedOdds.wants(s).is_empty(), Deeds._prospers(s) and Deeds._has_material(s),
						"what a town lacks is what the rule for deeds asks of it: %s %s" % [s.display_name, DeedOdds.wants(s)])
				var p := ProphecyBook._candidate(kind, rng, SimClock.current_tick)
				if not p.is_empty() and not _live.any(func(q: Dictionary) -> bool: return q["target"] == p["target"]):
					check(ProphecyBook.still_open(p, SimClock.current_tick), "what is offered may be spoken: %s" % p["text"])
					_live.append(p)
				SimTestHarness.advance(2 * YEAR)
			var told := {true: 0, false: 0}
			for p in _settled:
				told[p["fulfilled"]] += 1
				if not p.has("checked"):
					p["checked"] = true
					check_eq(p["fulfilled"], _is_on_record(p), "the record should say the same of 「%s」 (%d to %d)"
						% [p["text"], p["declared"], p["resolved"]])
			if told[true] >= ENOUGH and told[false] >= ENOUGH:
				break
		var kept := _settled.filter(func(p: Dictionary) -> bool: return p["fulfilled"]).size()
		print("    %s: %d fulfilled, %d failed" % [kind, kept, _settled.size() - kept])
		check(kept >= ENOUGH, "%s: ten should have come true to be checked, not %d" % [kind, kept])
		check(_settled.size() - kept >= ENOUGH, "%s: and ten failed, not %d" % [kind, _settled.size() - kept])


## What the chronicle says, read afresh: the prophecy's own words taken apart.
func _is_on_record(p: Dictionary) -> bool:
	var target := String(p["target"]).split("|")
	for e: HistoryEvent in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEED or e.tick < int(p["declared"]) or e.tick > int(p["deadline"]) \
				or e.payload["settlement_id"] != target[0]:
			continue
		match String(p["kind"]):
			ProphecyBook.HUNT:
				if e.payload.get("beast", "") == p["target_name"] and e.payload.get("outcome", "") in ["slain", "both"]:
					return true
			ProphecyBook.BUILD:
				if e.payload.has("landmark"):
					return true
			ProphecyBook.HUNGER:
				if e.payload["kind"] == target[2] and String(e.subject_person_id) == target[1] \
						and e.payload["trouble"] == "famine":
					return true
	return false


## Two histories from one seed under the same hard times: in one of them everything
## that can be foretold of the people in it is, plainly and under oath.
func _the_world_never_knows() -> void:
	var worlds: Array[String] = []
	var spoken := 0
	for foretelling: bool in [false, true]:
		SimTestHarness.fresh_world(43)
		SimTestHarness.advance(80)
		GodPowerAPI.set_monster_spawn_rate(3.0)
		GodPowerAPI.set_harvest_modifier(0.6)
		GodPowerAPI.set_ore_supply_rate(3.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for step in 60:
			for kind: String in [ProphecyBook.HUNT, ProphecyBook.BUILD, ProphecyBook.HUNGER]:
				if foretelling and Oracle.prophecies.size() < Oracle.MAX_ACTIVE:
					Oracle.offers = [ProphecyBook._candidate(kind, rng, SimClock.current_tick)]
					Oracle.might = 100.0
					spoken += int(not Oracle.offers[0].is_empty() and Oracle.declare(0, step % 2 == 0))
			SimTestHarness.advance(2 * YEAR)
		worlds.append(var_to_bytes([GameState.to_dict(), RngService.to_dict()]).hex_encode().sha256_text())
	check_gt(float(spoken), 10.0, "there should have been something to foretell")
	check_eq(worlds[1], worlds[0], "and the world should be the same for it")


# ---------------------------------------------------------------- the offers

func _town(i := 0) -> SettlementState:
	return GameState.world.settlements.values()[i]


func _lord(tag: StringName, i := 0) -> NotableIndividual:
	var p := GameState.get_current_leader(_town(i).ruling_house_id)
	p.personality_tags = [tag] as Array[StringName]
	p.birth_tick = SimClock.current_tick - 40 * YEAR       # neither a child nor past it
	return p


func _starve(i: int) -> void:
	_town(i).starving = true
	_town(i).food_stock = 0.0


## Rich, peopled, fed and on an open road, with timber lying about: all that Deeds
## asks of a place where something is to be built.
func _with_means(i: int) -> void:
	var s := _town(i)
	s.wealth = 100.0 * Deeds.RICH_WEALTH
	s.starving = false
	s.local_wood = s.population
	GameState.world.trade_flows.clear()
	check(DeedOdds.wants(s).is_empty(), "%s wants for nothing" % s.display_name)


func _everybody_plain() -> void:
	for p in GameState.living_people():
		p.personality_tags = [&"loyal"] as Array[StringName]


func _offer(kind: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	return ProphecyBook._candidate(kind, rng, SimClock.current_tick)


func _sky() -> Dictionary:
	return {"here": {}, "raid": 0.0, "from": {}}


## The first town with a beast abroad, and a lord who would go after it.
func _a_beast() -> SettlementState:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(80)
	_everybody_plain()
	_lord(&"martial")
	Deeds._harm(_town(), {}, _sky(), SimClock.current_tick, RngService.stream(&"deeds"))
	return _town()


func _the_offer_and_its_odds() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(80)
	_everybody_plain()
	var tick := SimClock.current_tick
	for kind: String in [ProphecyBook.HUNT, ProphecyBook.BUILD, ProphecyBook.HUNGER]:
		check(_offer(kind).is_empty(), "%s should not be offered where nobody would do it" % kind)
	var s := _a_beast()
	var hunt := _offer(ProphecyBook.HUNT)
	check_eq([hunt["target"], hunt["target_name"]], [String(s.id), String(s.beast["name"])], "the beast that is abroad")
	# Only the lord to go: they do or they do not, and only one of them comes back.
	for p in DeedOdds.hunters_of(s, tick):
		if p != GameState.get_current_leader(s.ruling_house_id):
			p.deeds.append({"kind": "hunt", "tick": tick})
	check_eq(DeedOdds.hunters_of(s, tick).size(), 1, "one hunter")
	# Each year they go, or stay and may not be there to go the next.
	var yearly := Deeds.BEAST_CHANCE * Deeds.KNOWN_BEAST
	var stays := (1.0 - yearly) * (1.0 - DeedOdds.HUNTERS_LOST)
	var goes := yearly * (1.0 - pow(stays, 10.0)) / (1.0 - stays)
	GodPowerAPI.set_monster_spawn_rate(3.0)
	check_near(DeedOdds.of_hunt(s, tick, 10.0), goes * (1.0 - Deeds.HUNT_FELL), 0.0001,
		"odds should be what the rule for deeds makes them")
	var pressed := DeedOdds.of_hunt(s, tick, 10.0)
	check_eq(int(Levers.find(Levers.of(hunt), Levers.DIAL, &"monster").get("dir", 0)), -1, "fewer monsters serve it")
	GodPowerAPI.set_monster_spawn_rate(0.0)
	GameState.world.global_monster_threat_level = 0.0
	check_near(DeedOdds.of_hunt(s, tick, 10.0), goes * (1.0 - Deeds.HUNT_FELL * Deeds.LONE_BEAST), 0.0001,
		"a beast that is known is gone after though nothing presses")
	check(pressed < DeedOdds.of_hunt(s, tick, 10.0), "and more fall to it where the god sends more")
	check(Levers.find(Levers.of(hunt), Levers.DIAL, &"monster").is_empty(), "where none press there are no fewer to be had")
	for p in GameState.house_members(s.ruling_house_id):
		p.deeds.clear()
	check(DeedOdds.of_hunt(s, tick, 10.0) < 1.0 - pow(1.0 - DeedOdds.yearly_kill(false), 10.0) + 0.0001,
		"and never more than if there were always another to go")
	s.beast["called"] = true
	check(_offer(ProphecyBook.HUNT).is_empty(), "one that was called down draws nobody, and is not foretold")

	var builder := _lord(&"scholarly", 1)
	_with_means(1)
	var build := _offer(ProphecyBook.BUILD)
	check_eq(build["target"], String(_town(1).id), "a work is foretold where a learned lord sits")
	check_near(DeedOdds.of_building(_town(1), tick, float(build["years"])), 1.0 - pow(1.0 - Deeds.BUILD_CHANCE,
		float(build["years"])), 0.0001, "at the odds the rule makes them")
	check(DeedOdds.of_building(_town(1), tick, float(build["years"])) < 0.7, "in too few years to be sure of it")
	check(Levers.of(build).is_empty() and not Levers.only_by_hand(build), "nothing hurries a lord who has the means")
	_town(1).local_ore = 0.0
	_town(1).local_wood = 0.0
	build = _offer(ProphecyBook.BUILD)
	check(Levers.only_by_hand(build), "without stone or timber nothing comes of it by itself")
	check_eq(int(Levers.find(Levers.of(build), Levers.DIAL, &"ore").get("dir", 0)), 1, "and ore brings it")
	check(DeedOdds.of_building(_town(1), tick, float(build["years"]), true) < DeedOdds.SUREST,
		"but not in years enough to be sure of it, for ore is free: %d" % build["years"])
	check_eq(ProphecyBook.terms(build, tick), [ProphecyBook.Term.PLAIN], "as surely in a hurry as not")
	check(ProphecyBook.progress(build, tick).contains("石と材"), "which the card says: %s" % ProphecyBook.progress(build, tick))
	_with_means(1)
	_town(1).starving = true
	check(_offer(ProphecyBook.BUILD).is_empty(), "nothing is said of a town that starves")
	_town(1).starving = false
	_town(1).last_deeds["build"] = tick
	check(_offer(ProphecyBook.BUILD).is_empty(), "and not where one has only just been built")
	builder.personality_tags = [&"loyal"] as Array[StringName]

	var lord := _lord(&"greedy", 2)
	_starve(2)
	var hunger := _offer(ProphecyBook.HUNGER)
	check_eq(hunger["target"], "%s|%s|hoard" % [_town(2).id, lord.person_id], "a greedy lord will buy it up")
	check_eq(ProphecyBook.subject_of(hunger), lord.person_id, "the prophecy is about the lord")
	lord.personality_tags = [&"pious"] as Array[StringName]
	check(String(_offer(ProphecyBook.HUNGER)["target"]).ends_with("|open"), "and a pious one open the granary")
	check(not Levers.only_by_hand(_offer(ProphecyBook.HUNGER)), "where they starve already it comes of itself")
	_town(2).starving = false
	_town(2).food_stock = _town(2).food_use() * 3 * YEAR
	_town(2).grown = 0.0
	_town(2).relief = 0.0
	check(_town(2).years_of_store() < INF, "a store that is being eaten")
	hunger = _offer(ProphecyBook.HUNGER)
	check(Levers.only_by_hand(hunger), "is no hunger yet, and mostly comes to none unless the god sees to it")
	check(String(hunger["hint"]).contains("持ち直す"), "which the card says: %s" % hunger["hint"])
	_town(2).food_stock = _town(2).granary()
	_town(2).grown = 2.0
	_town(2).industry = Industry.FARMING
	check(_offer(ProphecyBook.HUNGER).is_empty(), "nothing is said of hunger where there is none to come")


# --------------------------------------------------------- offers withdrawn

func _withdrawn() -> void:
	var s := _a_beast()
	var tick := SimClock.current_tick
	var hunt := _offer(ProphecyBook.HUNT)
	check(ProphecyBook.still_open(hunt, tick), "a hunt lies on the table")
	Oracle.offers = [hunt]
	Deeds._hunt(s, GameState.get_current_leader(s.ruling_house_id), s.beast, "slain", _sky(), tick)
	check(not ProphecyBook.still_open(hunt, tick), "and is taken off it when the beast is dead")
	check(not Oracle.declare(0), "nor may it be spoken")

	var builder := _lord(&"scholarly", 1)
	_with_means(1)
	var build := _offer(ProphecyBook.BUILD)
	check(ProphecyBook.still_open(build, tick), "a work lies on the table")
	_town(1).local_wood = 0.0
	_town(1).local_ore = 0.0
	check(not ProphecyBook.still_open(build, tick), "but not while there is nothing to build with")
	var bare := _offer(ProphecyBook.BUILD)
	_with_means(1)
	check(int(bare["years"]) > int(build["years"]) and not ProphecyBook.still_open(bare, tick),
		"nor are the years it takes to bring that given once it is there")
	Deeds._record({"kind": "build", "settlement_id": String(_town(1).id), "age": 40, "seat": "head", "thing": "bridge",
		"material": "wood", "landmark": "甲橋"}, _town(1), builder, &"", tick)
	check(not ProphecyBook.still_open(build, tick), "until it stands")

	var lord := _lord(&"just", 2)
	_starve(2)
	var hunger := _offer(ProphecyBook.HUNGER)
	check(ProphecyBook.still_open(hunger, tick), "an answer lies on the table")
	lord.personality_tags = [&"loyal"] as Array[StringName]
	check(not ProphecyBook.still_open(hunger, tick), "until there is nobody to give it")
	Oracle.offers = [hunger]
	Oracle.offers_tick = tick
	check(not Oracle.current_offers().has(hunger), "and the table is laid again without it")


# ----------------------------------------------------------- how they end

func _speak(offer: Dictionary, term := ProphecyBook.Term.PLAIN) -> Dictionary:
	Oracle.prophecies.clear()
	Oracle.offers = [offer]
	check(Oracle.declare(0, false, term), "it should be spoken: %s" % offer.get("text", "nothing"))
	return Oracle.prophecies.back() if not Oracle.prophecies.is_empty() else {}


## The lord foretold dies before the hunger: another's answer is not theirs.
func _one_lord_and_no_other() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(80)
	_everybody_plain()
	var tick := SimClock.current_tick
	var lord := _lord(&"just")
	_starve(0)
	var p := _speak(_offer(ProphecyBook.HUNGER))
	Demography._record_death(lord, tick, lord.age_years(tick))
	Oracle._judge_all(tick)
	check_eq(String(Oracle.record.back()["state"]), "failed", "the prophecy should die with its lord")
	check_eq(String(p["end"]), HistoryLog.find_event(lord.death_event_id).description, "and end with the death")

	# Known for it already, by another town's hunger.
	var other := _lord(&"greedy", 1)
	_starve(1)
	_town().starving = false
	p = _speak(_offer(ProphecyBook.HUNGER))
	Deeds._record({"kind": "hoard", "settlement_id": String(_town(2).id), "age": 40, "seat": "head",
		"trouble": "famine"}, _town(2), other, &"", tick)
	check_eq(String(p["state"]), "active", "a deed done elsewhere is not the one foretold")
	Oracle._judge_all(tick)
	check_eq(String(p["state"]), "failed", "but there will be no second")
	var pious := _lord(&"pious", 3)
	_town(1).starving = false
	_starve(3)
	p = _speak(_offer(ProphecyBook.HUNGER))
	_town(3).starving = false
	Deeds._hunger(_town(3), {"here": {&"drought": true}, "raid": 0.0, "from": {}, &"drought": 1.0}, tick)
	while not Deeds.has_done(pious, "open"):
		Deeds._hunger(_town(3), {"here": {&"drought": true}, "raid": 0.0, "from": {}, &"drought": 1.0}, tick)
	check_eq(String(p["state"]), "active", "nor is an answer to a drought where nobody starves")
	Oracle._judge_all(tick)
	check_eq(String(p["state"]), "active", "nor the end of it: what is done under a call is not their answer")
	check(not DeedOdds.has_answered(pious), "which they have still to give")
	check(ProphecyBook.clue(p).contains("数えられない"),
		"and the reader is told a call will not bring it: %s" % ProphecyBook.clue(p))
	# The town's own hunger, when it comes, is answered once more, and that is the one.
	_starve(3)
	while not DeedOdds.has_answered(pious):
		Deeds._hunger(_town(3), _sky(), tick)
	Oracle._judge_all(tick)
	check_eq(String(p["state"]), "fulfilled", "the answer to the town's own hunger is the one foretold")


func _a_beast_forgotten() -> void:
	var s := _a_beast()
	var tick := SimClock.current_tick
	var p := _speak(_offer(ProphecyBook.HUNT))
	Deeds._hunt(s, GameState.get_current_leader(s.ruling_house_id), s.beast, "fell", _sky(), tick)
	Oracle._judge_all(tick)
	check_eq(String(p["state"]), "active", "a hunter lost is not the end of it: another may go")
	s.beast["last"] = tick - (Deeds.BEAST_FORGOTTEN_YEARS + 1) * YEAR
	Oracle._judge_all(tick)
	check_eq(String(p["state"]), "failed", "a beast nobody hears of any more is never brought down")
	check(String(p["end"]).contains(String(p["target_name"])), "and the story says so: %s" % p["end"])
	check(ProphecyTale.lines(p).any(func(line: Dictionary) -> bool: return line["kind"] == "world"),
		"with the hunter who did not come back in it")


## One called down on the place and driven off draws nobody out of themselves, and
## one nobody has met for long will not be spoken of to the end of a long term.
func _nobody_after_it() -> void:
	var s := _a_beast()
	var tick := SimClock.current_tick
	GodPowerAPI.set_monster_spawn_rate(3.0)
	var hunt := _offer(ProphecyBook.HUNT)
	check(not ProphecyBook.progress(hunt, tick).contains("再び"), "a beast anybody would go after")
	var sky := _sky()
	sky["here"] = {&"monster_incursion": true}
	Deeds._hunt(s, GameState.get_current_leader(s.ruling_house_id), s.beast, "driven", sky, tick)
	check(ProphecyBook.progress(hunt, tick).contains("進んで追う者はまずいない"),
		"once driven off under a call it is left alone, and the card says so: %s" % ProphecyBook.progress(hunt, tick))
	check_eq(ProphecyBook.glance(hunt, tick), "討ち手なし" if DeedOdds.hunters_of(s, tick).is_empty() else "追う者なし",
		"and so does the strip")
	check(not ProphecyBook.still_open(hunt, tick), "and an offer of it is withdrawn")
	# Whoever drove it off has had their hunt; another may still be sent after it.
	check(not ProphecyBook.progress(hunt, tick).contains("討ち手が立つ") or not DeedOdds.hunters_of(s, tick).is_empty(),
		"nobody is promised where there is nobody")
	for p in GameState.house_members(s.ruling_house_id):
		p.deeds.clear()
	check(ProphecyBook.progress(hunt, tick).contains("再びこの地に下せば討ち手が立つ"), "but where there is, the way is told")
	check_eq(ProphecyBook.glance(hunt, tick), "追う者なし", "and the strip says nobody goes of themselves")
	check_eq(Levers.of(hunt).map(func(l: Dictionary) -> String: return l["kind"]), [Levers.CALAMITY],
		"nor is a dial named that would do nothing for it")
	_everybody_plain()
	for p in DeedOdds.hunters_of(s, tick):
		p.deeds.append({"kind": "hunt", "tick": tick})
	check(Levers.of(hunt).is_empty(), "and where nobody could go nothing is")

	s = _a_beast()
	tick = SimClock.current_tick
	hunt = _offer(ProphecyBook.HUNT)
	check_eq(ProphecyBook.terms(hunt, tick), [ProphecyBook.Term.PLAIN], "the beast sets the years")
	s.beast["last"] = tick - (Deeds.BEAST_FORGOTTEN_YEARS - ProphecyBook.HUNT_LEAST - 1) * YEAR
	var late := _offer(ProphecyBook.HUNT)
	check_eq(int(late["years"]), mini(int(hunt["years"]), ProphecyBook.HUNT_LEAST + 1), "no longer than it is spoken of")
	# As the odds are, the full term is no longer than the rumour lasts; if it were, less time would have to pay more.
	check(int(late["reward"]) > int(hunt["reward"]) or late["reward"] == hunt["reward"] and late["years"] == hunt["years"],
		"and priced by those years: %d for %d, %d for %d" % [late["reward"], late["years"], hunt["reward"], hunt["years"]])
	check(ProphecyBook.progress(late, tick).contains("噂はあと%d年" % (ProphecyBook.HUNT_LEAST + 1)), "which the card tells")
	s.beast["last"] = tick - (Deeds.BEAST_FORGOTTEN_YEARS - ProphecyBook.HUNT_LEAST + 1) * YEAR
	check(_offer(ProphecyBook.HUNT).is_empty(), "one all but forgotten is not foretold")


## A deed done in the last season counts; one done the season after is too late,
## however long it is until the standings are weighed.
func _in_its_last_season() -> void:
	for late: bool in [false, true]:
		var s := _a_beast()
		GodPowerAPI.set_monster_spawn_rate(0.0)
		# Between two weighings, so that nothing but the deadline can settle it.
		_everybody_plain()
		SimTestHarness.advance(1)
		_lord(&"martial")
		var p := _speak(_offer(ProphecyBook.HUNT))
		# And nobody to go of themselves, whatever season the town is looked at in.
		for hunter in DeedOdds.hunters_of(s, SimClock.current_tick):
			hunter.deeds.append({"kind": "hunt", "tick": SimClock.current_tick})
		var due := SimClock.current_tick + 3
		p["deadline"] = due
		SimTestHarness.advance(2 if not late else 3)
		var lord := GameState.get_current_leader(s.ruling_house_id)
		if late:
			check_eq(String(p["state"]), "failed", "a prophecy ends with its last season")
			check_eq(int(p["resolved"]), due, "and not when the standings are next weighed")
			var copy := p.duplicate(true)
			Deeds._hunt(s, lord, s.beast, "slain", _sky(), due + 1)
			ProphecyBook.notice(copy, HistoryLog.buffer.back())
			check(not copy["met"], "what comes a season late does not fulfil it")
		else:
			Oracle._on_epoch(due)
			check_eq(String(p["state"]), "active", "the last season is not over when the standings are weighed in it")
			Deeds._hunt(s, lord, s.beast, "slain", _sky(), due)
			check_eq(String(p["state"]), "fulfilled", "a deed done in the last season is in time")


## A short term is not offered where the thing could not come in it.
func _terms_that_can_be_kept() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(80)
	_everybody_plain()
	var tick := SimClock.current_tick
	var quick := ProphecyBook.Term.QUICK
	_lord(&"just")
	_starve(0)
	check(ProphecyBook.terms(_offer(ProphecyBook.HUNGER), tick).has(quick), "a town already starving may be answered soon")
	_town().starving = false
	_town().food_stock = _town().food_use() * 5 * YEAR
	var fed := ProphecyBook._make(ProphecyBook.HUNGER, "%s|x|open" % _town().id, "", 0.0, tick, 10, 30, "", "")
	check(not ProphecyBook.terms(fed, tick).has(quick), "one with five years in store will not be hungry in four")
	fed["years"] = 5
	check(not ProphecyBook.still_open(fed, tick), "nor in five")
	# What the dials bring they bring at once or not at all: hurry is no wager there.
	var rising := ProphecyBook._make(ProphecyBook.INCIDENT, String(Incidents.KIND_UPRISING), "", 0.0, tick, 40, 50, "", "")
	check_eq(ProphecyBook.terms(rising, tick), [ProphecyBook.Term.PLAIN], "a rising has one term")


# ------------------------------------------------------------------- levers

func _levers_name_the_place() -> void:
	var s := _a_beast()
	var before := var_to_bytes([GameState.to_dict(), RngService.to_dict()])
	var hunt := _offer(ProphecyBook.HUNT)
	var call := Levers.find(Levers.of(hunt), Levers.CALAMITY, &"monster_incursion")
	check_eq(StringName(call.get("place", "")), s.id, "a call that serves it is a call on that place")
	check_eq(ProphecyBook.subject_of(hunt), s.id, "a hunt is about the place")
	check(ProphecyCard.can_follow(s.id) and ProphecyCard.follow_words(s.id) == "地図で見る", "which the map can open")
	for kind: String in [ProphecyBook.HUNT, ProphecyBook.BUILD, ProphecyBook.HUNGER]:
		check(not ProphecyBook.not_sworn_because(ProphecyBook._make(kind, "%s|x|open" % s.id, "", 0.0,
			SimClock.current_tick, 10, 30, "", ""), SimClock.current_tick).contains("理だけで"),
			"what waits on somebody is not forced by a dial: %s" % kind)
		check(ProphecyBook.glance(ProphecyBook._make(kind, "%s|x|open" % s.id, "", 0.0, SimClock.current_tick, 10, 30,
			"", ""), SimClock.current_tick) != "", "%s should have a word for the strip" % kind)
	check(var_to_bytes([GameState.to_dict(), RngService.to_dict()]) == before, "and reading all this changes nothing")


# ------------------------------------------------------------ told and kept

func _told() -> void:
	var s := _a_beast()
	var tick := SimClock.current_tick
	Oracle.record.clear()
	_speak(_offer(ProphecyBook.HUNT))
	Deeds._hunt(s, GameState.get_current_leader(s.ruling_house_id), s.beast, "both", _sky(), tick)
	check(Oracle.prophecies.is_empty(), "a hunt should be settled the moment it is done")
	var p: Dictionary = Oracle.record.back()
	check_eq(String(p["state"]), "fulfilled", "and one the hunter did not survive brought the beast down all the same")
	check_eq(String(p["end"]), String(HistoryLog.find_event(StringName(p["by_event"])).description),
		"its story should end in the chronicle's words")


func _feats() -> void:
	var kept := Oracle.annals_path
	Oracle.use_annals("user://test_foretold_annals.cfg")
	DirAccess.remove_absolute(Oracle.annals_path)
	var s := _a_beast()
	var tick := SimClock.current_tick
	var lord := GameState.get_current_leader(s.ruling_house_id)
	var done := {
		"beast_slain": func() -> void: Deeds._hunt(s, lord, s.beast, "slain", _sky(), tick),
		"named_work": func() -> void: Deeds._record({"kind": "build", "settlement_id": String(s.id), "age": 40, "seat": "head",
			"thing": "bridge", "material": "wood", "landmark": "甲橋"}, s, lord, &"", tick),
		"open_granary": func() -> void: Deeds._record({"kind": "open", "settlement_id": String(s.id), "age": 40, "seat": "head",
			"trouble": "famine"}, s, lord, &"", tick),
	}
	for id: String in done:
		check(not Feats.find(id).is_empty() and not Oracle.is_unlocked(id), "%s should be a feat, not yet witnessed" % id)
		(done[id] as Callable).call()
		check(Oracle.is_unlocked(id), "and %s one witnessed once it is done" % id)
	DirAccess.remove_absolute(Oracle.annals_path)
	Oracle.use_annals(kept)


func _saved() -> void:
	_a_beast()
	_lord(&"just", 1)
	_starve(1)
	GodPowerAPI.set_monster_spawn_rate(3.0)
	var hunt := _offer(ProphecyBook.HUNT)
	Oracle.chain = 2
	var p := _speak(_offer(ProphecyBook.HUNGER), ProphecyBook.Term.QUICK)
	Oracle.offers = [hunt]
	check(Oracle.declare(0), "and a hunt beside it")
	check(ProphecyBook.risks_the_run(p), "a short term is a wager")
	SimTestHarness.advance(8)
	check(SaveManager.save_game(SLOT), "saving")
	var before := var_to_bytes(Oracle.to_dict())
	SimTestHarness.advance(200)
	var straight := var_to_bytes(Oracle.to_dict())
	check(SaveManager.load_game(SLOT), "loading")
	check(var_to_bytes(Oracle.to_dict()) == before, "one that is running should come back as it was")
	SimTestHarness.advance(200)
	check(var_to_bytes(Oracle.to_dict()) == straight, "and end as it would have")
	check(Oracle.prophecies.is_empty(), "within its years")
	_from_before_deeds()


## What a save from before there were deeds has of the oracle: a prophecy with only
## what they had then, no run, no dials seen.
func _from_before_deeds() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(80)
	var p := ProphecyBook._make(ProphecyBook.INCIDENT, String(Incidents.KIND_UPRISING), "", 0.0, SimClock.current_tick,
		10, 50, "10年のうちに、民が蜂起する", "")
	p["state"] = "active"
	p["id"] = 3
	var old := Oracle.to_dict()
	for key: String in ["chain", "dials_seen"]:
		old.erase(key)
	old["prophecies"] = [p]
	old["record"] = []
	Oracle.from_dict(JSON.parse_string(JSON.stringify(old)))
	check_eq(Oracle.prophecies.size(), 1, "one spoken before there were deeds should be there")
	SimTestHarness.advance(10 * YEAR - 1)
	check_eq(Oracle.prophecies.size() + Oracle.record.size(), 1, "and carry on")
	SimTestHarness.advance(2)
	check(Oracle.prophecies.is_empty() and Oracle.record.size() == 1, "to the end of its years")
	var told: Dictionary = Oracle.record.back()
	check(int(told["id"]) == 3 and String(told["state"]) in ["fulfilled", "failed"], "and be judged: %s" % told["state"])
	check(not ProphecyTale.lines(told).is_empty(), "with a story to read")

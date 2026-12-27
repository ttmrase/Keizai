extends Spec

## The god's wager: terms, oaths, the run of them, what a reward pays, and the
## story each prophecy leaves behind.
##
## Two things matter above the arithmetic. The world must not be able to tell a
## sworn prophecy from a plain one, or from none. And every word of the
## bookkeeping has to come back from a save as it went in, from a save of today
## and from one made before any of it existed.

const SLOT := 8

var _host: Node


func run() -> void:
	Oracle.set_free_mode(false)
	_the_world_never_knows()
	_grown(808, 400)
	_terms()
	_swearing()
	_what_may_not_be_sworn()
	_nothing_already_come()
	_decided_by_its_own_event()
	_no_free_hand_under_oath()
	_the_run()
	_over_the_brim()
	_the_gods_acts()
	_levers()
	_every_kind_has_a_look()
	_a_tale_outlives_the_chronicle()
	_saves()


func run_in_tree(host: Node) -> void:
	_host = host
	await _the_desk()
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SaveManager.AUTOSAVE_SLOT)
	finish()


## A world so many seasons old, or a little older: one where the people have not
## just risen, or nothing could be foretold of their rising.
func _grown(world_seed: int, ticks: int) -> void:
	SimTestHarness.fresh_world(world_seed)
	SimTestHarness.advance(ticks)
	while Incidents.open_again(Incidents.KIND_UPRISING) > SimClock.current_tick:
		SimTestHarness.advance(4)


func _clear() -> void:
	Oracle.prophecies.clear()
	Oracle.record.clear()
	Oracle.offers.clear()
	Oracle.chain = 0
	Oracle.might = 100.0


## Puts one made-up offer on the table and speaks it.
func _speak(kind: String, reward: int, sworn: bool, target := "", param := 0.0, years := 40,
		term: int = ProphecyBook.Term.PLAIN) -> Dictionary:
	Oracle.offers = [ProphecyBook._make(kind, target, "甲", param, SimClock.current_tick, years, reward,
		"%d年のうちに、試みが成る" % years, "試し")]
	if not Oracle.declare(0, sworn, term):
		return {}
	return Oracle.prophecies.back()


## A family nobody would crown: what is foretold of it may have any term, and does
## not come true by accident.
func _a_small_house() -> String:
	var least := ""
	var power := INF
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if not house.is_noble() and house.member_count > 3 and house.power_score < power:
			power = house.power_score
			least = String(house.org_id)
	return least


func _rise() -> void:
	HistoryLog.emit_event(HistoryEvent.EventType.INCIDENT, SimClock.current_tick, "民が立ち上がった。",
		{"incident_kind": "uprising"})


# ------------------------------------------------------------------ the world

func _the_world_never_knows() -> void:
	var worlds: Array[String] = []
	for how: String in ["silent", "plain", "sworn"]:
		_grown(4711, 240)
		_clear()
		if how != "silent":
			check(not _speak(ProphecyBook.INCIDENT, 60, how == "sworn", "uprising", 0.0, 30).is_empty(),
				"the prophecy should be spoken")
			_speak(ProphecyBook.HEGEMONY, 60, false, String(PowerCalculator.ranked(-1)[3].org_id))
			_speak(ProphecyBook.BRANCH, 60, how == "sworn", String(PowerCalculator.ranked(-1)[1].org_id))
		SimTestHarness.advance(200)
		worlds.append(var_to_bytes([GameState.to_dict(), RngService.to_dict()]).hex_encode().sha256_text())
	check_eq(worlds[1], worlds[0], "a world should not be changed by being foretold")
	check_eq(worlds[2], worlds[0], "nor by an oath about it")


# -------------------------------------------------------------- terms and oaths

func _terms() -> void:
	_clear()
	var tick := SimClock.current_tick
	var offer := ProphecyBook._make(ProphecyBook.THRONE, "x", "甲", 0.0, tick, 60, 50, "60年のうちに、甲が座に就く", "")
	var quick := ProphecyBook.with_term(offer, ProphecyBook.Term.QUICK, tick)
	var slow := ProphecyBook.with_term(offer, ProphecyBook.Term.SLOW, tick)
	check_eq([quick["years"], quick["reward"], quick["text"]], [24, 90, "24年のうちに、甲が座に就く"], "a short term")
	check_eq([slow["years"], slow["reward"], slow["text"]], [90, 45, "90年のうちに、甲が座に就く"], "a long term")
	check_eq(int(quick["deadline"]), tick + 24 * SimConfig.TICKS_PER_YEAR, "the deadline should follow the term")
	check_eq(ProphecyBook.stars(quick), ProphecyBook.stars(offer), "a term does not make a prophecy bolder")
	check_eq(int(offer["years"]), 60, "the offer itself should stay as it was")
	for kind: String in ProphecyBook.ONE_TERM + ProphecyBook.FORCED_BY_DIALS:
		check_eq(ProphecyBook.terms(ProphecyBook._make(kind, "x", "", 0.0, tick, 13, 50, "", ""), tick),
			[ProphecyBook.Term.PLAIN], "%s should have only the years its subject gives it" % kind)
	# A doctrine that takes a lifetime to be forgotten is not forgotten in half of one.
	for d in Doctrines.living():
		if d.adopted_by().is_empty() and ProphecyBook._years_to_fade(d, tick) > 20.0:
			check(not ProphecyBook.terms(ProphecyBook._make(ProphecyBook.DOCTRINE_FADE, String(d.doctrine_id), "", 0.0,
				tick, ProphecyBook.FADE_YEARS, 40, "", ""), tick).has(ProphecyBook.Term.QUICK), "%s will not fade so soon" % d.name)
	var someone := GameState.living_people()[0]
	Oracle.offers = [ProphecyBook._make(ProphecyBook.LONGEVITY, String(someone.person_id), "", 999.0, tick, 13, 50, "", "")]
	check(not Oracle.declare(0, false, ProphecyBook.Term.SLOW), "a term that is not offered should be refused")
	check(Oracle.declare(0), "and the one that is should be taken")
	var realm := HouseRank.dominant_realm()
	var before: int = realm.last_fired_tick.get(&"regime_shift", -999999)
	# Its rest is the longest it can be less something told from the day, so this is
	# barred for twenty years at the most.
	realm.last_fired_tick[&"regime_shift"] = tick - RegimeShift.COOLDOWN_TICKS + 20 * SimConfig.TICKS_PER_YEAR
	var regime := ProphecyBook._make(ProphecyBook.REGIME, "", "", 0.0, tick, 50, 50, "", "")
	check(ProphecyBook.still_open(regime, tick), "twenty years of fifty barred leave thirty")
	# Whatever this world has been through, nothing has been overturned lately.
	realm.last_fired_tick[&"regime_shift"] = -999999
	# An offer whose event came while it lay on the table is no offer: the next
	# of its kind is barred for longer than its years.
	check(ProphecyBook.still_open(regime, tick), "an offer nothing bars should stand")
	realm.last_fired_tick[&"regime_shift"] = tick - 2 * SimConfig.TICKS_PER_YEAR
	check(not ProphecyBook.still_open(regime, tick), "an offer barred for all its years should be withdrawn")
	Oracle.offers = [regime]
	var might := Oracle.might
	check(not Oracle.declare(0, true), "and should not be sworn")
	check_eq(Oracle.might, might, "nor cost anything")
	realm.last_fired_tick[&"regime_shift"] = before


func _swearing() -> void:
	_clear()
	var p := _speak(ProphecyBook.INCIDENT, 50, true, "uprising")
	check_eq(int(p["stake"]), 28, "an oath should stake more than half of the reward")
	check_near(Oracle.might, 72.0, 0.01, "and take it at once")
	check_eq(Oracle.promised(p), 100, "for twice the reward")
	# What the oath adds is worth its stake at a little over one chance in two.
	var adds := float(Oracle.promised(p) - 50)
	check(0.5 * adds < float(p["stake"]) and 0.6 * adds > float(p["stake"]), "an even chance is not worth an oath")
	_rise()
	check_eq(Oracle.record.size(), 1, "the oath should be settled")
	check_near(Oracle.might, 172.0, 0.01, "an oath kept should pay double")
	check_eq(int(Oracle.record[0]["paid"]), 100, "what was paid should be on record")

	_clear()
	Oracle.chain = 3
	_speak(ProphecyBook.INCIDENT, 50, true, "uprising", 0.0, 1)
	SimTestHarness.advance(10)
	check_eq(String(Oracle.record.back()["state"]), "failed", "an oath past its term should be broken")
	check(Oracle.might < 100.0 - 28.0 + 4.0, "a broken oath should keep the stake")
	check_eq(Oracle.chain, 0, "and end the run")

	_clear()
	Oracle.chain = 3
	_speak(ProphecyBook.INCIDENT, 50, false, "uprising", 0.0, 1)
	check_near(Oracle.might, 100.0, 0.01, "a plain prophecy should stake nothing")
	SimTestHarness.advance(10)
	check_eq(Oracle.chain, 3, "a plain prophecy that fails should not end the run")

	# A short term is a wager without an oath.
	_clear()
	Oracle.chain = 3
	var hurried := _speak(ProphecyBook.THRONE, 50, false, _a_small_house(), 0.0, 3, ProphecyBook.Term.QUICK)
	check_eq(int(hurried["stake"]), 0, "a word in a hurry stakes no might")
	SimTestHarness.advance(10)
	check_eq(String(hurried["state"]), "failed", "but if it does not come")
	check_eq(Oracle.chain, 0, "the run is over")
	check(ProphecyTale.outcome(hurried).contains("連なり"), "and the story says so: %s" % ProphecyTale.outcome(hurried))
	var card := ProphecyCard.past(hurried)
	check(card.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text.contains("連なり3が途切れる")),
		"and so does its card in the book")
	card.free()
	var news := NewsFeed.new()
	news._on_prophecy(hurried)
	check(not news.history.is_empty() and String(news.history.back()["text"]).contains("連なり3が途切れた"),
		"and the news of it")
	news.free()
	_clear()
	Oracle.chain = 3
	hurried = _speak(ProphecyBook.THRONE, 50, false, _a_small_house(), 0.0, 3, ProphecyBook.Term.QUICK)
	hurried.erase("risks")
	SimTestHarness.advance(10)
	check_eq(Oracle.chain, 3, "one spoken before that was the rule does not end it")


func _what_may_not_be_sworn() -> void:
	_clear()
	var tick := SimClock.current_tick
	for kind: String in ProphecyBook.FORCED_BY_DIALS:
		check(not ProphecyBook.not_sworn_because(ProphecyBook._make(kind, "", "", 1.0e9, tick, 30, 30, "", ""),
			tick).is_empty(), "%s should not be sworn" % kind)
	var second := PowerCalculator.ranked(-1)[1]
	var first := PowerCalculator.ranked(-1)[0]
	var kept := second.power_score
	var near := ProphecyBook._make(ProphecyBook.HEGEMONY, String(second.org_id), "", 0.0, tick, 30, 50, "", "")
	second.set("power_score", first.power_score * 0.9)
	Oracle.offers = [near]
	check(not Oracle.declare(0, true), "what is all but come should not be sworn")
	check_eq(Oracle.offers.size(), 1, "and the offer should stay on the table")
	second.set("power_score", first.power_score * 0.5)
	check(Oracle.oath_refused(near).is_empty(), "what is far off may be")
	second.set("power_score", kept)
	var far := ProphecyBook._make(ProphecyBook.THRONE, _a_small_house(), "", 0.0, tick, 30, 50, "", "")
	Oracle.might = 27.0
	check(not Oracle.oath_refused(far).is_empty(), "nobody stakes what they do not have")
	Oracle.might = 29.0
	check(Oracle.oath_refused(far).is_empty(), "and may stake the last of it")
	check(not Oracle.oath_refused(far, ProphecyBook.Term.QUICK).is_empty(), "a shorter term asks a larger stake")
	Oracle.set_free_mode(true)
	check(not Oracle.oath_refused(far).is_empty(), "where might is free there is nothing to stake")
	Oracle.set_free_mode(false)


## The years go on while an offer lies on the table; what has come true meanwhile,
## or been ruled out, is no prophecy.
func _nothing_already_come() -> void:
	_clear()
	var tick := SimClock.current_tick
	var ruling := String(ProphecyBook._ruling_house())
	Oracle.offers = [ProphecyBook._make(ProphecyBook.THRONE, ruling, "甲", 0.0, tick, 60, 60, "", "")]
	for sworn: bool in [true, false]:
		check(not Oracle.declare(0, sworn), "a house that already rules should not be foretold to")
	check_near(Oracle.might, 100.0, 0.01, "and nothing be staked or paid")
	check(Oracle.record.is_empty() and Oracle.prophecies.is_empty(), "nor written down")
	Oracle.offers = [ProphecyBook._make(ProphecyBook.INCIDENT, "uprising", "", 0.0,
		tick - Oracle.OFFER_SHELF_LIFE - 1, 40, 50, "", "")]
	check(not Oracle.declare(0), "an offer from another age should be refused")
	check(not Oracle.current_offers().any(func(o: Dictionary) -> bool: return o["text"] == ""), "and be replaced")
	check(not ProphecyBook.still_open(ProphecyBook._make(ProphecyBook.QUARREL, "over|x", "", 0.0, tick, 5, 40, "", ""),
		tick), "a quarrel that is over is not foretold")
	check(not ProphecyBook.still_open(ProphecyBook._make(ProphecyBook.CREED, "none", "", 0.0, tick, 60, 40, "", ""),
		tick), "nor a doctrine that is no more")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for kind: String in ProphecyBook.KINDS:
		var fresh := ProphecyBook._candidate(kind, rng, tick)
		check(fresh.is_empty() or ProphecyBook.still_open(fresh, tick), "what is offered now may be spoken now: %s" % kind)


## A quarrel can be settled against the prophecy, which no other event may then
## be taken for.
func _decided_by_its_own_event() -> void:
	_clear()
	var p := ProphecyBook._make(ProphecyBook.QUARREL, "quarrel_x|house_a", "甲", 0.0, SimClock.current_tick, 5, 40,
		"5年のうちに、乙との政争に甲が勝つ", "")
	p.merge({"sworn": true, "stake": 16}, true)
	Oracle.prophecies.append(p)
	HistoryLog.emit_event(HistoryEvent.EventType.INTRIGUE, SimClock.current_tick, "乙は甲の企てを退けた。",
		{"action": "resolve", "id": "quarrel_x", "outcome": "backfired", "instigator": "house_a", "target": "house_b"})
	check(Oracle.prophecies.is_empty(), "a quarrel lost should be settled there and then")
	HistoryLog.emit_event(HistoryEvent.EventType.CONFLICT_DECLARED, SimClock.current_tick, "よそで争いが起きた。", {})
	SimTestHarness.advance(6)
	var told: Dictionary = Oracle.record.back()
	check_eq(String(told["state"]), "failed", "against the prophecy")
	check_eq(String(told["end"]), "乙は甲の企てを退けた。", "and its story should end with the quarrel, not with what came after")
	check(not ProphecyTale.outcome(told).contains("連なり"), "with no run there is none to be ended")


func _no_free_hand_under_oath() -> void:
	_clear()
	_speak(ProphecyBook.INCIDENT, 50, true, "uprising")
	check(not Oracle.set_free_mode(true) and not Oracle.free_mode(), "calamities should not become free under an oath")
	# Switched on in another world, and this one come back to.
	var kept := Oracle.to_dict()
	Oracle.prophecies.clear()
	check(Oracle.set_free_mode(true) and Oracle.free_mode(), "with no oath they may")
	Oracle.from_dict(kept)
	check(not Oracle.free_mode(), "and should cost again where an oath is running")
	_rise()
	check(Oracle.free_mode(), "until it is settled")
	Oracle.set_free_mode(false)


func _the_run() -> void:
	_clear()
	Oracle.might = 0.0
	var paid: Array[int] = []
	for i in 6:
		_speak(ProphecyBook.INCIDENT, 20, false, "uprising")
		_rise()
		paid.append(int(Oracle.record.back()["paid"]))
	check_eq(paid, [20, 22, 24, 26, 28, 28], "each kept in a row should add a tenth, up to four")
	# The run is a share of the reward, not of what an oath adds to it.
	Oracle.might = 100.0
	var p := _speak(ProphecyBook.INCIDENT, 20, true, "uprising")
	check_eq(Oracle.promised(p), 48, "under oath it adds no more than without")
	_rise()
	check(ProphecyTale.outcome(Oracle.record.back()).contains("+8"), "and what it added is told")
	Oracle.chain = 6
	check_eq(Oracle.chain, 6, "the run should go on being counted")


func _over_the_brim() -> void:
	_clear()
	Oracle.might = Oracle.MAX_MIGHT
	_speak(ProphecyBook.INCIDENT, 45, false, "uprising")
	_rise()
	check_near(Oracle.might, 195.0, 0.01, "a reward should be worth something at full might")
	SimTestHarness.advance(12)
	check_near(Oracle.might, 195.0, 0.01, "time should neither add to an overfull vessel nor empty it")
	Oracle.might = 280.0
	Oracle.chain = 0
	_speak(ProphecyBook.INCIDENT, 45, false, "uprising")
	_rise()
	var p: Dictionary = Oracle.record.back()
	check_eq([int(p["paid"]), int(p["spilled"])], [20, 25], "what does not fit should be told apart from what was gained")
	check_near(Oracle.might, Oracle.OVERFLOW_MIGHT, 0.01, "and the vessel should end full")
	check(ProphecyTale.outcome(p).contains("+20") and ProphecyTale.outcome(p).contains("25"),
		"the reader should be told both: %s" % ProphecyTale.outcome(p))


# --------------------------------------------------------------- what the god did

func _the_gods_acts() -> void:
	_clear()
	GodPowerAPI.set_harvest_modifier(1.0)
	GodPowerAPI.set_monster_spawn_rate(1.0)
	SimTestHarness.advance(4)
	GodPowerAPI.set_ore_supply_rate(2.0)          # before anything was foretold
	var p := _speak(ProphecyBook.INCIDENT, 50, false, "capital_seizure")
	SimTestHarness.advance(2)
	check_eq(p["acts"], [], "what was turned before it was spoken is no part of it")
	GodPowerAPI.set_harvest_modifier(0.5)
	SimTestHarness.advance(1)
	GodPowerAPI.set_harvest_modifier(0.2)
	SimTestHarness.advance(1)
	check_eq((p["acts"] as Array).size(), 1, "a dial brought round over a year is one turn")
	check_eq([p["acts"][0]["id"], p["acts"][0]["from"], p["acts"][0]["to"]], ["harvest", 100, 20],
		"from where it stood to where it came to rest")
	GodPowerAPI.trigger_disaster(&"drought")
	check_eq(String(p["acts"].back()["id"]), "drought", "a calamity should be noted, whoever's screen sent it")
	GodPowerAPI.set_monster_spawn_rate(3.0)
	SimTestHarness.advance(1)
	GodPowerAPI.set_monster_spawn_rate(1.0)
	SimTestHarness.advance(1)
	check_eq((p["acts"] as Array).size(), 2, "a dial turned and turned back is no turn")
	SimTestHarness.advance(40)
	check_gt(float((p["trail"] as Array).size()), 3.0, "how near it stood should be noted as it goes")
	HistoryLog.emit_event(HistoryEvent.EventType.INCIDENT, SimClock.current_tick, "門が開かれた。",
		{"incident_kind": "capital_seizure"})
	var told := ProphecyTale.lines(Oracle.record.back())
	check_eq(told[0]["kind"], "spoken", "the story should open with the god's words")
	check_eq(told.back()["kind"], "end", "and close with the end")
	check_eq(told.back()["text"], "門が開かれた。", "in the chronicle's own words")
	for i in range(1, told.size()):
		check(int(told[i]["tick"]) >= int(told[i - 1]["tick"]), "in the order it happened")
	check(told.any(func(line: Dictionary) -> bool: return line["text"] == "干魃を下した"), "with what the god sent")
	GodPowerAPI.set_harvest_modifier(1.0)
	GodPowerAPI.set_ore_supply_rate(1.0)


## A tale keeps its words after the chronicle has folded the event away, and
## takes the chronicle's when it has changed its mind.
func _a_tale_outlives_the_chronicle() -> void:
	_clear()
	var house := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	_speak(ProphecyBook.INCIDENT, 50, false, "uprising")
	Oracle.prophecies[0]["target"] = "uprising"
	var e := HistoryLog.emit_event(HistoryEvent.EventType.CONFLICT_DECLARED, SimClock.current_tick,
		"二つの国が争いはじめた。", {}, house.org_id)
	_rise()
	var p: Dictionary = Oracle.record.back()
	var said := func() -> bool: return ProphecyTale.lines(p).any(
		func(line: Dictionary) -> bool: return line["text"] == "二つの国が争いはじめた。")
	check(said.call(), "the hinges of the age should be in the story")
	HistoryLog.buffer.erase(e)
	HistoryLog.backbone.erase(e)
	HistoryLog._forget_by_id()
	check(said.call(), "and stay in it when the chronicle has let them go")


# ----------------------------------------------------------------------- levers

func _levers() -> void:
	var before := var_to_bytes([GameState.to_dict(), RngService.to_dict()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var tick := SimClock.current_tick
	for kind: String in ProphecyBook.KINDS:
		for p: Dictionary in [ProphecyBook._candidate(kind, rng, tick),
				ProphecyBook._make(kind, "", "", 0.0, tick, 30, 30, "", "")]:
			if p.is_empty():
				continue
			var levers := ProphecyBook.levers(p)
			check(levers.size() <= Levers.MOST, "%s should not name every tool there is" % kind)
			check_eq(levers.is_empty(), Levers.reach(p) == Levers.Reach.NONE, "a reach needs a lever: %s" % kind)
			for lever in levers:
				if lever["kind"] == Levers.DIAL:
					check(Levers.DIAL_FIELDS.has(lever["id"]) and absi(int(lever["dir"])) == 1, "a dial and a way to turn it")
					check(String(Levers.DIAL_FIELDS[lever["id"]]) in GameState.world, "the dial should exist")
				else:
					check(Oracle.CALAMITY_COST.has(lever["id"]), "a calamity should be one of the seven")
			check(ProphecyBook.closeness(p, tick) <= 1.0, "closeness is a share: %s" % kind)
	for kind: String in [ProphecyBook.THRONE, ProphecyBook.REGENT, ProphecyBook.HEIR, ProphecyBook.CREED]:
		check(ProphecyBook.levers(ProphecyBook._make(kind, "", "", 0.0, tick, 30, 30, "", "")).is_empty(),
			"%s is people's own business" % kind)
	# A lever is named only while what it moves is what is wanting.
	var world := GameState.world
	var harvest := world.global_harvest_modifier
	for entry: Array in [[1.0, false, false], [0.7, true, false], [0.4, true, true]]:
		world.global_harvest_modifier = entry[0]
		for i in 2:
			var kind: String = [ProphecyBook.GROWTH, ProphecyBook.LONGEVITY][i]
			check_eq(not Levers.find(ProphecyBook.levers(ProphecyBook._make(kind, "", "", 0.0, tick, 30, 30, "", "")),
				Levers.DIAL, &"harvest").is_empty(), entry[i + 1], "the harvest for %s at %.1f" % [kind, entry[0]])
	world.global_harvest_modifier = harvest
	_who_would_seize_the_capital()
	check(var_to_bytes([GameState.to_dict(), RngService.to_dict()]) == before, "reading the levers should change nothing")


## The dials bring a seizure the people's anger, and are named for that alone.
func _who_would_seize_the_capital() -> void:
	var seizure := ProphecyBook._make(ProphecyBook.INCIDENT, "capital_seizure", "", 0.0, SimClock.current_tick, 40, 60, "", "")
	var realm := HouseRank.dominant_realm()
	var body := GameState.organizations_of_kind(Organization.OrgKind.GUILD)[0]
	var was := [realm.legitimacy, body.power_score, body.ideology.militarism_pacifism]
	var unrest := {}
	for id: StringName in GameState.world.settlements:
		unrest[id] = GameState.world.settlements[id].unrest
		GameState.world.settlements[id].unrest = 0.1
	realm.legitimacy = 0.4
	body.ideology.militarism_pacifism = 0.9
	body.power_score = realm.power_score * 3.0
	check(not ProphecyBook.levers(seizure).is_empty(), "when only the people are wanting, the dials reach it")
	for id: StringName in unrest:
		GameState.world.settlements[id].unrest = 0.9
	check(ProphecyBook.levers(seizure).is_empty(), "when they are angry enough, no more")
	for id: StringName in unrest:
		GameState.world.settlements[id].unrest = 0.1
	var strength := {}
	for kind: Organization.OrgKind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
		for org in GameState.organizations_of_kind(kind):
			strength[org] = org.power_score
			org.power_score = 0.0
	check_eq(Levers.reach(seizure), Levers.Reach.NONE, "and with nobody to try it, it is people's own business")
	for org: Organization in strength:
		org.power_score = strength[org]
	realm.legitimacy = was[0]
	body.power_score = was[1]
	body.ideology.militarism_pacifism = was[2]
	for id: StringName in unrest:
		GameState.world.settlements[id].unrest = unrest[id]


func _every_kind_has_a_look() -> void:
	var labels := {}
	for kind: String in ProphecyBook.KINDS:
		check(ProphecyCard.LOOKS.has(kind), "%s should have a look of its own" % kind)
		labels[ProphecyCard.look({"kind": kind})[0]] = true
	check_eq(labels.size(), ProphecyBook.KINDS.size(), "and a name of its own")
	var quarrel := ProphecyBook._make(ProphecyBook.QUARREL, "intrigue_7|org_12", "", 0.0, 0, 5, 40, "", "")
	check_eq(ProphecyBook.subject_of(quarrel), &"org_12", "a quarrel is about the house, not the quarrel")
	_clear()
	Oracle.prophecies.append(quarrel)
	check(Oracle.is_foretold(&"org_12"), "and the house should be marked as foretold")
	for group in Feats.grouped():
		check(group["title"] != "そのほか", "every feat should have its place in the record")


# ------------------------------------------------------------------------ saves

func _saves() -> void:
	SimTestHarness.fresh_world(909)
	SimTestHarness.advance(200)
	_clear()
	_speak(ProphecyBook.INCIDENT, 50, true, "uprising")
	_rise()
	check(not _speak(ProphecyBook.THRONE, 45, true, _a_small_house(), 0.0, 50, ProphecyBook.Term.SLOW).is_empty(),
		"an oath to be saved")
	GodPowerAPI.set_harvest_modifier(0.35)
	GodPowerAPI.trigger_disaster(&"wildfire")
	SimTestHarness.advance(30)
	var before := var_to_bytes(Oracle.to_dict())
	Oracle.reroll()
	check(not Oracle.offers.is_typed(), "offers should be kept as a save gives them back")
	before = var_to_bytes(Oracle.to_dict())
	check(SaveManager.save_game(SLOT), "saving")
	SimTestHarness.advance(120)
	var straight := var_to_bytes(Oracle.to_dict())
	check(SaveManager.load_game(SLOT), "loading")
	check(var_to_bytes(Oracle.to_dict()) == before, "the god's book should come back as it went in")
	SimTestHarness.advance(120)
	check(var_to_bytes(Oracle.to_dict()) == straight, "and go on as it would have")

	var whole := JSON.stringify(Oracle.to_dict())
	Oracle.from_dict(JSON.parse_string(whole))
	check_eq(JSON.stringify(Oracle.to_dict()), whole, "and through the older kind of save, number for number")

	# From before terms, oaths and tales.
	var old := {"might": 88.0, "offers": [], "record": [{"kind": "growth", "target": "", "target_name": "",
		"param": 9000.0, "text": "40年のうちに、世の人口が9000に達する", "hint": "", "declared": 40.0,
		"deadline": 200.0, "years": 40.0, "reward": 35.0, "state": "fulfilled", "met": false, "resolved": 120.0,
		"id": 1.0, "base": 7000.0}],
		"prophecies": [{"kind": "new_faith", "target": "", "target_name": "", "param": 0.0,
			"text": "50年のうちに、新たな信仰が生まれる", "hint": "", "declared": float(SimClock.current_tick),
			"deadline": float(SimClock.current_tick + 200), "years": 50.0, "reward": 45.0, "state": "active",
			"met": false, "resolved": -1.0, "id": 2.0, "told": 0.0, "warned": false, "base": 0.0}]}
	Oracle.from_dict(old)
	check_eq([Oracle.chain, Oracle.prophecies.size(), Oracle.record.size()], [0, 1, 1], "an old book should open")
	check_eq(ProphecyTale.paid(Oracle.record[0]), 35, "what was paid then is what was promised")
	check_eq(ProphecyTale.lines(Oracle.record[0]).size(), 2, "of an old prophecy there is the beginning and the end")
	check(ProphecyTale.lines(Oracle.record[0]).all(func(line: Dictionary) -> bool: return line["text"] != ""),
		"and both should say something")
	check_eq(Oracle.promised(Oracle.prophecies[0]), 45, "an old prophecy pays what it promised")
	SimTestHarness.advance(20)
	check(not (Oracle.prophecies.is_empty() and Oracle.record.size() < 2), "and is carried on")
	HistoryLog.emit_event(HistoryEvent.EventType.SCHISM, SimClock.current_tick, "新たな教えが興った。",
		{"schism_kind": "revelation"})
	check_eq(String(Oracle.record.back()["end"]), "新たな教えが興った。", "to an end with a story")


# -------------------------------------------------------------------- the desk

func _the_desk() -> void:
	# A world with no uprising behind it, or one could not be foretold.
	SimTestHarness.fresh_world(909)
	SimTestHarness.advance(200)
	SimClock.set_time_scale(0.0)
	# The offers below are of an uprising, which must neither be at the door already
	# nor have happened so lately that it cannot again: whether it is, or has,
	# depends on what this seed's world has come to.
	for s: SettlementState in GameState.world.settlements.values():
		s.unrest = 0.1
	for kind: StringName in Incidents.KIND_LABELS:
		Incidents._ledger().last_fired_tick.erase(Incidents._key(kind))
	_clear()
	_speak(ProphecyBook.INCIDENT, 45, true, "uprising", 0.0, 50)
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	_host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	shell.show_tab("god")
	await _frames(4)
	var panel: Control = shell._screens["god"]
	check(not panel._strip.visible, "the page of prophecies needs no strip of them")
	for title: String in panel.PAGES:
		panel.open_page(title)
		await _frames(3)
		check_eq(panel._strip.visible, title in [panel.DIALS, panel.CALAMITIES],
			"the goal should be in sight where the levers are, and there only: %s" % title)
		if panel._strip.visible:
			check(panel._scroll.global_position.y >= panel._strip.get_global_rect().end.y - 1.0,
				"and should cover nothing: %s" % title)

	panel._go_to_lever({"kind": Levers.CALAMITY, "id": &"plague", "dir": 1})
	await _frames(6)
	check_eq(panel.page, panel.CALAMITIES, "a lever should lead to its page")
	panel._go_to_lever({"kind": Levers.DIAL, "id": &"monster", "dir": 1})
	await _frames(6)
	check_eq(panel.page, panel.DIALS, "whichever it is")

	panel.open_page(panel.RECORDS)
	check(panel._settings._free.locked, "under an oath the cost of might should not be to be had off")
	Oracle.prophecies.clear()
	Oracle.prophecies_changed.emit()
	check(not panel._settings._free.locked, "and be when it is over")

	await _the_table_moves_on(panel)

	# From an offer to an oath by the way a finger would go.
	panel.open_page(panel.ORACLE)
	Oracle.prophecies.clear()
	Oracle.offers = [ProphecyBook._make(ProphecyBook.THRONE, _a_small_house(), "乙", 0.0,
		SimClock.current_tick, 40, 50, "40年のうちに、乙の者が座に就く", "人しだい")]
	Oracle.offers_tick = SimClock.current_tick
	panel._open_offers()
	await _frames(3)
	panel._choose(0, ProphecyBook.Term.SLOW)
	await _frames(3)
	check(_button(panel._sheet, "誓う") != null, "an open offer should ask whether to swear it")
	_button(panel._sheet, "誓う").pressed.emit()
	await _frames(3)
	check_eq(Oracle.prophecies.size(), 1, "and the oath should be taken")
	check(bool(Oracle.prophecies[0]["sworn"]) and int(Oracle.prophecies[0]["years"]) == 60, "for the term chosen")

	# The news of it leads to its story.
	var items: Array[Dictionary] = []
	Oracle.prophecies[0]["deadline"] = SimClock.current_tick
	shell._news.rupture.connect(func(item: Dictionary): items.append(item))
	Oracle._judge_all(SimClock.current_tick)
	await _host.get_tree().create_timer(1.2).timeout
	check_eq(items.size(), 1, "a broken oath should have a moment of its own")
	if not items.is_empty():
		check_eq(items[0]["label"], "誓い破れる", "and be called what it is")
		shell._news._close_banner(0.0)
		shell._news.follow(items[0])
		await _frames(8)
		check(is_instance_valid(panel._sheet) and panel._sheet.is_in_group(Sheet.GROUP),
			"its news should open its story")
	shell.queue_free()
	await _frames(3)


## The sheet of offers left open while the world goes on.
func _the_table_moves_on(panel: Control) -> void:
	panel.open_page(panel.ORACLE)
	_clear()
	var tick := SimClock.current_tick
	var ruling := ProphecyBook._ruling_house()
	var other: Organization
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and house.org_id != ruling:
			other = house
			break
	Oracle.offers = [ProphecyBook._make(ProphecyBook.THRONE, String(other.org_id), "甲", 0.0, tick, 60, 60,
			"60年のうちに、甲の者が座に就く", "人しだい"),
		ProphecyBook._make(ProphecyBook.THRONE, _a_small_house(), "乙", 0.0, tick, 40, 50,
			"40年のうちに、乙の者が座に就く", "人しだい")]
	Oracle.offers_tick = tick
	panel._open_offers()
	panel._choose(1, ProphecyBook.Term.SLOW)
	EventBus.power_recalculated.emit(tick)
	await _frames(3)
	check_eq([panel._open_offer, panel._open_term], [1, ProphecyBook.Term.SLOW],
		"an offer that still stands should stay open as it was")
	panel._choose(0, ProphecyBook.Term.QUICK)
	await _frames(3)
	var swear := _button(panel._sheet, "誓う")
	check(swear != null, "the throne should be there to be sworn")
	# The house comes to the throne before the god has made up its mind.
	var ruler := GameState.get_current_leader(HouseRank.dominant_realm().org_id)
	var born := ruler.house_org_id
	ruler.house_org_id = other.org_id
	swear.pressed.emit()
	await _frames(3)
	check_near(Oracle.might, 100.0, 0.01, "an oath on what has just happened should be refused")
	check(is_instance_valid(panel._sheet) and panel._offers_moved, "and the sheet say that the offers have changed")
	for offer: Dictionary in Oracle.offers:
		check(ProphecyBook.still_open(offer, tick), "with what is past off the table")
	ruler.house_org_id = born
	panel._sheet.close()
	await _frames(3)


func _button(under: Node, starts: String) -> Button:
	for node in under.find_children("*", "Button", true, false):
		if (node as Button).text.begins_with(starts):
			return node
	return null


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame

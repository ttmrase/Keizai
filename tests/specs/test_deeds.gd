extends Spec

## 逸話 — that the times make a deed possible and the person makes it: none where
## nothing presses, the doer always of the nature the deed asks for, the same call
## answered otherwise by another lord; that each leaves what other screens cite, in
## small and fading sums; and that all of it survives a save and repeats.

const SEED := 42


func run() -> void:
	_check_a_quiet_world()
	_check_monsters()
	_check_every_town_has_its_season()
	_check_a_grown_world()
	_check_the_gauge()
	_check_it_repeats()
	_check_the_person_decides()
	_check_nobody_goes()
	_check_a_call_kills_nobody()
	_check_a_call_moves_no_standing()
	_check_a_called_hunger_uses_up_nothing()
	_check_no_town_has_a_dial_of_its_own()
	_check_a_village_is_lost_once()
	_check_a_beast_has_a_story()
	_check_what_it_is_worth()
	_check_the_town()
	_check_landmarks()
	_check_words()
	_check_readers()
	_check_saved()
	_check_the_record_is_bounded()
	finish()


func _deeds(kind := "") -> Array[HistoryEvent]:
	return HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.DEED and (kind == "" or e.payload["kind"] == kind))


func _town(i := 0) -> SettlementState:
	return GameState.world.settlements.values()[i]


## A town whose lord is grown, made of one nature.
func _lord(tag: StringName, i := 0) -> NotableIndividual:
	var p := GameState.get_current_leader(_town(i).ruling_house_id)
	p.personality_tags = [tag] as Array[StringName]
	return p


func _sky() -> Dictionary:
	return {"here": {}, "raid": 0.0, "from": {}}


func _hunt(p: NotableIndividual, outcome: String, i := 0) -> HistoryEvent:
	Deeds._hunt(_town(i), p, Deeds.beast_at(_town(i), SimClock.current_tick), outcome, _sky(), SimClock.current_tick)
	return _deeds("hunt").back()


# -------------------------------------------------------------- the conditions

func _check_a_quiet_world() -> void:
	var told := 0
	var built := 0
	for world_seed: int in [41, SEED]:
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(2400)
		var all := _deeds().size()
		told += all
		check(all >= 25 and all <= 60, "a reader who touches nothing should meet a deed every ten or twenty years: %d" % all)
		built += _deeds("build").size()
		check(_deeds("build").size() * 3 > all, "many of them something built: %d" % _deeds("build").size())
		check(_deeds("hunt").size() <= 18, "and now and then a beast: %d" % _deeds("hunt").size())
		check_eq(_deeds("harm").size(), 0, "that does no harm where nothing drives it")
		check_eq(_deeds("stay").size() + _deeds("flee").size(), 0, "nobody answers a plague that never came")
		var dead := _deeds().filter(func(e: HistoryEvent) -> bool: return bool(e.payload.get("dead", false))).size()
		check(dead <= 6, "nor does more than one a century die of a deed: %d" % dead)
	check_gt(float(told), 59.0, "two quiet worlds together see sixty in six hundred years")
	# Not in each: a world with fewer lords of learning has as many hunts as works.
	check(built * 2 > told, "most of them something built: %d" % built)


## Two hundred quiet years first: by then the people are so many, and so well
## guarded, that no number of monsters is a threat to them all together. The dial —
## from where its card first says 多い — and the great calamities have to be answered
## there as well.
func _check_a_grown_world() -> void:
	for lever: String in ["monster dial", "monster dial at 多い", "incursions"]:
		SimTestHarness.fresh_world(41)
		SimTestHarness.advance(800)
		var before := _deeds("hunt").size() + _deeds("harm").size()
		check(before <= 4, "few came before they were sent: %d" % before)
		if lever == "monster dial":
			GodPowerAPI.set_monster_spawn_rate(2.2)
		elif lever == "monster dial at 多い":
			GodPowerAPI.set_monster_spawn_rate(DialCard.DIALS[3]["bands"][2])
		for turn in 10:
			if lever == "incursions":
				GodPowerAPI.trigger_disaster(&"monster_incursion", &"", 1.0)
			SimTestHarness.advance(40)
		check_gt(float(_deeds("hunt").size() + _deeds("harm").size() - before), 3.0, "%s in a grown world should be answered" % lever)
		if lever != "incursions":
			check(not GameState.world.monsters_high(), "small as the threat is")
			check(Deeds.are_monsters_about(_town(), SimClock.current_tick), "and a sheet may say what is abroad")
			GodPowerAPI.set_monster_spawn_rate(1.0)
			_town().beast = {}
			check(not Deeds.are_monsters_about(_town(), SimClock.current_tick), "and no more when they are called off")


## The gauge of the world and that of a place, against what is really out there.
func _check_the_gauge() -> void:
	SimTestHarness.fresh_world(41)
	SimTestHarness.advance(800)
	var s := _town()
	var tick := SimClock.current_tick
	for other: SettlementState in GameState.world.settlements.values():
		other.beast = {}
	check(Wilds.of_the_world(tick) < 0.05, "a grown and quiet world reads nothing")
	for rate: float in [1.4, 1.8, 2.2, 3.0]:
		GodPowerAPI.set_monster_spawn_rate(rate)
		check(Deeds.are_monsters_about(s, tick), "at %.1f they are about" % rate)
		check_near(Wilds.of_the_world(tick), (rate - 1.0) / 2.0, 0.05, "and the gauge says how thick")
		check_eq(Wilds.at(s, tick), Wilds.of_the_world(tick), "the same as the sheet of a town")
	# The portent of it: where they are thick, though no threat to the people.
	for rate: float in [1.8, 2.0]:
		GodPowerAPI.set_monster_spawn_rate(rate)
		check(GameState.world.global_monster_threat_level < Portents.THREAT_ALARM, "the people are in no danger")
		check_eq(Portents.current(tick, 40).any(func(item: Dictionary) -> bool:
			return item["title"] == "魔物が野に溢れている"), rate == 2.0, "at %.1f" % rate)
	GodPowerAPI.set_monster_spawn_rate(1.0)
	s.beast = {"name": "x", "since": tick, "last": tick, "event": "", "fell": [], "called": false}
	check_gt(Wilds.of_the_world(tick), 0.02, "one beast with a name is something to the world")
	check(Wilds.at(s, tick) >= Wilds.BEAST and Wilds.at(_town(1), tick) < 0.05, "and more where it is")
	s.beast["called"] = true
	check(Wilds.at(s, tick) < 0.05 and Deeds.beast_abroad(s, tick).is_empty(),
		"one called down there is a story once the call is over")
	check_near(Wilds.at(s, tick, 0.6), 0.6, 0.05, "and a danger while it lasts")
	GodPowerAPI.trigger_disaster(&"monster_incursion", &"", 1.0)
	check_near(Wilds.of_the_world(tick), Wilds.INCURSION, 0.05, "a great incursion is on the gauge from its first day")


func _check_monsters() -> void:
	SimTestHarness.fresh_world(SEED)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	SimTestHarness.advance(1600)
	check_gt(float(_deeds("hunt").size()), 5.0, "a world overrun should have its hunters")
	check_gt(float(_deeds("harm").size()), 2.0, "and its losses")
	for e in _deeds("hunt"):
		var p := GameState.get_person(e.subject_person_id)
		check(p.has_tag(&"martial") or e.payload["seat"] == "body", "%s is a hunter by nature or by office" % p.full_name)
		check(int(e.payload["age"]) >= SimConfig.ADULT_AGE_YEARS, "and grown")
		check_eq(p.deeds.filter(func(d: Dictionary) -> bool: return d["kind"] == "hunt").size(), 1, "and goes once")
		if bool(e.payload["dead"]):
			var death := HistoryLog.find_event(p.death_event_id)
			check_eq(p.death_tick, e.tick, "who fell is dead")
			check_eq(String(death.payload.get("cause", "")), "beast", "of the beast")
			check_eq(death.origin_event_id, e.event_id, "and the death came of the deed")
			check(death.description.contains("魔物"), "as its sentence says: %s" % death.description)
	var beasts := {}
	for e in _deeds("hunt"):
		if e.payload["outcome"] != "fell":
			check(not beasts.has(e.payload["beast"]), "a beast dies once: %s" % e.payload["beast"])
			beasts[e.payload["beast"]] = true


## Each town is looked at once a year, whichever season that is, so the news of a
## troubled country is spread over the year; and a calamity called on one town lasts
## until that town's season has come, whenever it was called.
func _check_every_town_has_its_season() -> void:
	SimTestHarness.fresh_world(SEED)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	SimTestHarness.advance(1200)
	var seasons := {}
	for e in _deeds():
		(seasons.get_or_add(e.payload["settlement_id"], {}) as Dictionary)[e.tick % SimConfig.TICKS_PER_YEAR] = true
	check(seasons.size() >= 6, "most towns should have a tale: %d" % seasons.size())
	var taken := {}
	for id: String in seasons:
		check_eq((seasons[id] as Dictionary).size(), 1, "%s has its deeds in one season" % id)
		taken.merge(seasons[id])
	check(taken.size() >= 3, "and the towns share the year between them: %s" % [taken.keys()])
	for definition: StringName in [&"monster_incursion", &"plague", &"drought"]:
		for called: int in SimConfig.TICKS_PER_YEAR:
			for s: SettlementState in GameState.world.settlements.values():
				GameState.world.active_disasters.clear()
				GodPowerAPI.trigger_disaster(definition, s.id, 1.0)
				var from := SimClock.current_tick + called
				GameState.world.active_disasters[0].start_tick = from
				var met := 0
				for tick in range(from, from + ContentRegistry.get_disaster(definition).duration_ticks):
					if not Phase.due(s.id, tick, SimConfig.TICKS_PER_YEAR):
						continue
					var sky: Dictionary = Deeds._calamities(tick).get(s.id, _sky())
					match definition:
						&"monster_incursion":
							met += int(float(sky["raid"]) >= Deeds.PRESS_RAID)
						&"plague":
							met += int(Deeds._is_sick(s, sky))
						&"drought":
							met += int(Deeds._is_parched(s, sky))
				check(met >= 2, "%s called on %s is met in two of its years at least: %d" % [definition, s.id, met])


func _check_it_repeats() -> void:
	var told: Array = []
	for turn in 2:
		SimTestHarness.fresh_world(77)
		GodPowerAPI.set_monster_spawn_rate(2.2)
		SimTestHarness.advance(300)
		GodPowerAPI.trigger_disaster(&"plague", &"", 1.5)
		GodPowerAPI.set_harvest_modifier(0.35)
		SimTestHarness.advance(300)
		told.append(_deeds().map(func(e: HistoryEvent) -> String: return "%d %s" % [e.tick, e.description]))
	check_gt(float(told[0].size()), 3.0, "there should be deeds to compare")
	check_eq(told[0], told[1], "the same seed should tell the same deeds")


## The god calls the same calamity on the same town, as the hand on the map does.
## Everything else is the lord's.
func _check_the_person_decides() -> void:
	var expected := {&"just": "stay", &"pious": "stay", &"cautious": "flee", &"greedy": "flee",
		&"scholarly": "", &"ambitious": "", &"martial": ""}
	for definition: StringName in [&"plague", &"drought", &"monster_incursion"]:
		if definition == &"drought":
			expected = {&"just": "open", &"pious": "open", &"greedy": "hoard", &"cautious": "", &"scholarly": "",
				&"ambitious": "", &"martial": ""}
		if definition == &"monster_incursion":
			expected = {&"just": "", &"pious": "", &"greedy": "", &"cautious": "", &"scholarly": "",
				&"ambitious": "", &"martial": "hunt"}
		for tag: StringName in expected:
			var found := {}
			for world_seed: int in [3, 5, 8, 13, 21, 34]:
				SimTestHarness.fresh_world(world_seed)
				SimTestHarness.advance(9)
				var lord := _lord(tag)
				GodPowerAPI.trigger_disaster(definition, _town().id, 1.0)
				SimTestHarness.advance(16)
				for e in _deeds():
					if e.payload["settlement_id"] == String(_town().id) and e.subject_person_id == lord.person_id:
						found[e.payload["kind"]] = true
						# By way of the beast's last tale, if it has had one.
						var source := HistoryLog.find_event(e.origin_event_id)
						while source.event_type == HistoryEvent.EventType.DEED:
							source = HistoryLog.find_event(source.origin_event_id)
						check_eq(source.event_type, HistoryEvent.EventType.DISASTER_OCCURRED, "the deed came of what was called down")
						check(not bool(e.payload.get("dead", false)) and lord.is_alive(), "and cost nobody their life")
			var wanted: Array = [] if expected[tag] == "" else [expected[tag]]
			check_eq(found.keys(), wanted, "%s under %s" % [tag, definition])


## Monsters called down on a town: somebody of a martial nature goes, or the town
## is struck, and which is no choice of the god's.
func _check_nobody_goes() -> void:
	for martial: bool in [true, false]:
		var hunts := 0
		var harms := 0
		for world_seed: int in [3, 5, 8, 13, 21, 34]:
			SimTestHarness.fresh_world(world_seed)
			SimTestHarness.advance(9)
			var tags: Array[StringName] = [&"martial" if martial else &"pious"]
			for p in GameState.house_members(_town().ruling_house_id):
				p.personality_tags = tags.duplicate()
			_town().dominant_guild_id = &""
			for guild in GameState.organizations_of_kind(Organization.OrgKind.GUILD):
				guild.dynasty_seat_settlement_id = &""
			GodPowerAPI.trigger_disaster(&"monster_incursion", _town().id, 1.0)
			SimTestHarness.advance(16)
			# Those called down here: one may have strayed in elsewhere.
			var called := _deeds().filter(func(e: HistoryEvent) -> bool: return e.payload.has("called"))
			for e: HistoryEvent in called:
				hunts += int(e.payload["kind"] == "hunt")
				harms += int(e.payload["kind"] == "harm")
		check(hunts > 0 if martial else hunts == 0, "hunters where there are some: %s %d" % [martial, hunts])
		check(harms > 0 if not martial else harms == 0, "and harm where there are none: %s %d" % [martial, harms])


## What lord a town has and what they are like can be read off its sheet, so a call on
## one place that could kill them would be a way to choose who dies.
func _check_a_call_kills_nobody() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var s := _town()
	var called := {"here": {&"monster_incursion": true, &"plague": true}, "raid": 0.6, "from": {},
		&"monster_incursion": 1.0, &"plague": 1.0}
	# The same with the world overrun besides: being called on does not add to it.
	for rate: float in [1.0, 3.0]:
		GodPowerAPI.set_monster_spawn_rate(rate)
		var outcomes := {}
		for turn in 200:
			for p in GameState.house_members(s.ruling_house_id):
				p.deeds.clear()
			_lord(&"martial")
			Deeds._beast(s, called, SimClock.current_tick)
			_lord(&"just")
			s.last_deeds.clear()
			Deeds._plague(s, called, SimClock.current_tick)
		for e in _deeds():
			outcomes[e.payload["outcome"] if e.payload["kind"] == "hunt" else e.payload["kind"]] = true
			check(not bool(e.payload.get("dead", false)), "nobody dies of a call on one place: %s" % e.description)
		check(outcomes.has("slain") and outcomes.has("driven") and outcomes.has("stay"), "though they answer it: %s" % outcomes)
	check((s.beast.get("fell", []) as Array).is_empty(), "and no beast has anybody's blood on it")
	# Nor does the beast left behind draw the house out once the call is over.
	GodPowerAPI.set_monster_spawn_rate(3.0)
	s.beast = {"name": "x", "since": 0, "last": SimClock.current_tick, "event": "", "fell": [], "called": true}
	s.last_deeds = {"beast": SimClock.current_tick}
	var told := _deeds().size()
	for turn in 200:
		Deeds._beast(s, _sky(), SimClock.current_tick)
	check_eq(_deeds().size(), told, "a place that was called on is left its years of rest")
	# What lies on the whole world does take people.
	var dead := 0
	var sick := _sky().merged({&"plague": 1.0})
	var p := _lord(&"just")
	for turn in 400:
		if not p.is_alive():
			break
		p.deeds.clear()
		s.last_deeds.clear()
		Deeds._plague(s, sick, SimClock.current_tick)
		dead += int(not p.is_alive())
	check_eq(dead, 1, "a plague over the world may take who stays")


## Nor to choose who falls: what a lord does under a call on their place alone is told
## and remembered, and is worth nothing to their house or to those who serve it. The
## same under what lies on the whole world is.
func _check_a_call_moves_no_standing() -> void:
	for told: Array in [["plague", &"cautious", "flee"], ["plague", &"just", "stay"], ["drought", &"greedy", "hoard"],
			["drought", &"pious", "open"], ["monster_incursion", &"martial", "hunt"], ["store", &"greedy", "hoard"]]:
		for called: bool in [true, false]:
			SimTestHarness.fresh_world(SEED)
			SimTestHarness.advance(9)
			var s := _town()
			var tick := SimClock.current_tick
			var p := _lord(told[1])
			for q in GameState.house_members(s.ruling_house_id):
				if q != p:
					q.personality_tags.clear()
			for guild in GameState.organizations_of_kind(Organization.OrgKind.GUILD):
				guild.dynasty_seat_settlement_id = &""
			s.dominant_guild_id = &""
			var house := GameState.get_organization(p.house_org_id)
			var calamity := StringName(told[0])
			var sky := _sky().merged({calamity: 1.0})
			if called and told[0] != "store":
				sky["here"] = {calamity: true}
				sky["raid"] = 0.6 if calamity == &"monster_incursion" else 0.0
			# The world's hunger, or one that a call left behind it.
			s.starving = told[2] in ["hoard", "open"]
			s.hunger_called = called and s.starving
			for turn in 400:
				if not _deeds(told[2]).is_empty() or not p.is_alive():
					break
				s.last_deeds.clear()
				match told[2]:
					"hunt":
						Deeds._beast(s, sky, tick)
					"flee", "stay":
						Deeds._plague(s, sky, tick)
					_:
						Deeds._hunger(s, sky, tick)
			var what := "%s under %s, called %s" % [told[2], told[0], called]
			check_eq(_deeds(told[2]).size(), 1, "%s should be done once" % what)
			var e: HistoryEvent = _deeds(told[2])[0]
			check_eq(e.payload.has("called"), called, "and the record say whether it was called: %s" % what)
			check(Deeds.has_done(p, told[2]), "it is on their record: %s" % what)
			check(Biography.life_of(p.person_id).contains(s.display_name), "and in their life: %s" % what)
			check_eq(HouseRank._deed_ground(house, tick).is_empty(), called, "what it is worth to the house: %s" % what)
			if told[0] == "plague":
				check_eq(is_zero_approx(Deeds.servants_regard(house, tick)), called, "and to those who serve: %s" % what)
			# And through a save.
			var kept: Array = JSON.parse_string(JSON.stringify(p.to_dict()))["deeds"]
			check_eq(bool(kept.back().get("called", false)), called, "which is saved: %s" % what)
	# The mood such a deed leaves is the call's too, and it takes back no more than that.
	var s := _town()
	s.unrest = 0.3
	s.stirred = 0.0
	Deeds._felt(s, "open", true)
	check_near(s.unrest, 0.3, 0.0001, "a calamity does not calm a place below what it was")
	Deeds._felt(s, "flee", true)
	check_near(s.unrest - s.stirred, 0.3, 0.0001, "what a lord's flight stirs up was called down")
	Deeds._felt(s, "open", true)
	check_near(s.unrest, 0.3, 0.0001, "and can be calmed again")


## A lord answers one hunger in a life and a town hears of one in forty years. One that
## a call brought takes away neither, or a god could strike the neighbours of a good lord
## and leave the town's own hunger with nobody to answer it.
func _check_a_called_hunger_uses_up_nothing() -> void:
	for told: Array in [[&"just", "open"], [&"greedy", "hoard"]]:
		SimTestHarness.fresh_world(SEED)
		SimTestHarness.advance(9)
		var s := _town()
		var tick := SimClock.current_tick
		var p := _lord(told[0])
		s.starving = true
		# The call, and the call again; then the town's own hunger, though the call still
		# lies there, and that again; then the call once more.
		for step: Array in [[true, 1], [true, 1], [false, 2], [false, 2], [true, 2]]:
			s.hunger_called = step[0]
			var sky := _sky()
			sky["here"] = {&"drought": true}
			sky[&"drought"] = 1.0
			s.unrest = 0.4
			s.stirred = 0.0
			for turn in 200:
				Deeds._hunger(s, sky, tick)
			check_eq(_deeds(told[1]).size(), step[1], "%s %s" % [told, step])
			tick += 1
		var own: HistoryEvent = _deeds(told[1])[1]
		check(not own.payload.has("called") and own.payload.has("again"), "the second is the lord's own: %s" % own.payload)
		check(own.description.contains("ふたたび") or own.description.contains("もう一度")
			or own.description.contains("またも") or own.description.contains("このたびも"), "and told as such: %s" % own.description)
		var life := Biography.life_of(p.person_id)
		check(life.contains("ふたたび倉を" if told[1] == "open" else "またも穀を"), "in their life too: %s" % life)
		check(not HouseRank._deed_ground(GameState.get_organization(p.house_org_id), tick).is_empty(), "and weighs what it would have")
		var back := SettlementState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
		check(back.last_deeds == s.last_deeds and back.hunger_called, "both are saved")
		check_eq(NotableIndividual.from_dict(JSON.parse_string(JSON.stringify(p.to_dict()))).deeds, p.deeds, "on both records")
	# It calms the town as it would have, however little of the trouble was the call's.
	var s := _town()
	s.unrest = 0.4
	s.stirred = 0.0
	Deeds._felt(s, "open")
	check_near(s.unrest, 0.28, 0.0001, "bread in the town's own hunger is felt")


## Each town is asked in a season of its own, so a dial turned for one season must be
## the same dial to all of them.
func _check_no_town_has_a_dial_of_its_own() -> void:
	SimTestHarness.fresh_world(SEED)
	# From the turn of a year.
	SimTestHarness.advance(200 * SimConfig.TICKS_PER_YEAR - 1)
	for turned: int in SimConfig.TICKS_PER_YEAR:
		var asked := {}
		for t in 3 * SimConfig.TICKS_PER_YEAR:
			var next := SimClock.current_tick + 1
			GodPowerAPI.set_monster_spawn_rate(3.0 if next % SimConfig.TICKS_PER_YEAR == turned else 1.0)
			SimTestHarness.advance(1)
			var skies := Deeds._of_the_year(next)
			for s: SettlementState in GameState.world.settlements.values():
				if Phase.due(s.id, next, SimConfig.TICKS_PER_YEAR):
					var pressed := Deeds._monsters_press(s, skies[&""])
					check_eq(Deeds._monsters_rampage(s, skies[&""]), pressed, "a dial is one dial")
					(asked.get_or_add(s.id, []) as Array).append(pressed)
		var first: Array = asked.values()[0]
		check_eq(first.size(), 3, "every town is asked once a year")
		check(asked.values().all(func(answers: Array) -> bool: return answers == first),
			"and all answer alike to a dial turned in season %d only: %s" % [turned, asked])
	# Kept across a save made after the dial was turned, and in an old one read as it stands.
	GodPowerAPI.set_monster_spawn_rate(1.0)
	SimTestHarness.advance(4)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(GameState.world.to_dict()))
	check_near(WorldState.from_dict(saved).monsters_this_year, 1.0, 0.0001, "the year's dial is saved")
	saved.erase("monsters_this_year")
	check_near(WorldState.from_dict(saved).monsters_this_year, 2.2, 0.0001, "and in an old save it is the dial")


func _check_a_village_is_lost_once() -> void:
	SimTestHarness.fresh_world(SEED)
	var s := _town()
	var sieges := 0
	for turn in 60:
		Deeds._harm(s, Deeds.beast_at(s, turn), _sky(), turn, RngService.stream(&"deeds"))
	var lost := {}
	for e in _deeds("harm"):
		if e.payload["loss"] == "siege":
			sieges += 1
			continue
		check(not lost.has(e.payload["village"]), "%s is lost once" % e.payload["village"])
		lost[e.payload["village"]] = true
	check_eq(lost.size(), 8, "and in time all of them")
	check_eq(sieges, 52, "after which it is the town that is struck")
	check_eq(s.villages_lost.size(), 8, "which the place remembers")
	# Two picks for one sentence do not settle each other.
	var pairs := {}
	for tick in 200:
		pairs[[ChronicleText.variant_apart(2, tick, s.id, "a"), ChronicleText.variant_apart(4, tick, s.id, "b")]] = true
	check_eq(pairs.size(), 8, "every ending should be met with every beginning")


func _check_a_beast_has_a_story() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var father: NotableIndividual = null
	var child: NotableIndividual = null
	for p in GameState.living_people():
		for q in GameState.children_of(p.person_id):
			if father == null and p.is_adult(SimClock.current_tick) and q.is_adult(SimClock.current_tick):
				father = p
				child = q
	if father == null:
		# The founders' children are young: make one of them older.
		for p in GameState.living_people():
			if father == null and not GameState.children_of(p.person_id).is_empty():
				father = p
				child = GameState.children_of(p.person_id)[0]
				child.birth_tick = SimClock.current_tick - 80
	check(father != null, "there should be a parent and a child")
	var first := _hunt(father, "fell")
	var s := _town()
	check_eq(Deeds.beast_at(s, SimClock.current_tick)["name"], first.payload["beast"], "the beast is still out there")
	check_eq(s.beast["fell"], [String(father.person_id)], "with somebody's blood on it")
	check(not father.is_alive(), "who is dead")
	SimClock.current_tick += 40
	var second := _hunt(child, "slain")
	check_eq(second.payload["beast"], first.payload["beast"], "the next one goes after the same beast")
	check_eq(String(second.payload.get("avenged", "")), String(father.person_id), "which killed their father or mother")
	check(second.description.contains("仇"), "and it is told: %s" % second.description)
	check(Biography.life_of(child.person_id).contains("仇"), "in their life too: %s" % Biography.life_of(child.person_id))
	check_eq(second.origin_event_id, first.event_id, "as having come of the first")
	check(LifeIndex.events_of_person(father.person_id).has(second), "it is part of the father's story too")
	check(s.beast.is_empty(), "and the beast is dead")
	var third := _hunt(GameState.living_people()[3], "slain")
	check(third.payload["beast"] != first.payload["beast"], "the next beast is another one")
	var names := {}
	for n in 64:
		names[ChronicleText.beast_name(s, n)] = true
	check_eq(names.size(), 64, "sixty-four beasts have sixty-four names")
	s.beast = {"name": "x", "since": 0, "last": SimClock.current_tick - 4000, "event": "", "fell": []}
	check(Deeds.beast_at(s, SimClock.current_tick).is_empty(), "one unheard of for a thousand years is not out there")


# ------------------------------------------------------------- what is left

func _check_what_it_is_worth() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var tick := SimClock.current_tick
	var p := _lord(&"martial")
	var house := GameState.get_organization(p.house_org_id)
	check(HouseRank._deed_ground(house, tick).is_empty(), "no deed, no ground")
	_hunt(p, "slain")
	var ground := HouseRank._deed_ground(house, tick)
	check_near(ground["value"], HouseRank.DEED["slain"], 0.001, "a beast killed is a ground of rank")
	check(HouseRank.grounds_of(house, HouseRank.context(true)).any(func(g: Dictionary) -> bool:
		return g["kind"] == "deed" and g["label"] == "武勲（魔物討ち）"), "and is listed among them")
	check(float(HouseRank._deed_ground(house, tick + 160)["value"]) < 0.06, "that fades in a generation or two")
	check(HouseRank._deed_ground(house, tick + 480).is_empty(), "and is gone in time")
	for i in 9:
		house.merits.append({"deed": "build", "result": "", "tick": tick, "event_id": ""})
	check_near(HouseRank._deed_ground(house, tick)["value"], HouseRank.DEED_CAP, 0.001, "however many, it stays small")
	# Loyalty, by the head who stayed and the head who fled.
	check_eq(Deeds.servants_regard(house, tick), 0.0, "a hunt is nothing to those who serve")
	p.deeds.append({"kind": "stay", "tick": tick})
	check_gt(Deeds.servants_regard(house, tick), 0.1, "a head who stayed with the sick is thought well of")
	p.deeds[-1]["kind"] = "flee"
	check(Deeds.servants_regard(house, tick) < -0.1, "one who fled is not")
	check_eq(Deeds.servants_regard(house, tick + 120), 0.0, "and both are forgotten")


func _check_the_town() -> void:
	SimTestHarness.fresh_world(SEED)
	var s := _town()
	for how: String in Deeds.UNREST:
		s.unrest = 0.3
		Deeds._felt(s, how)
		check((s.unrest > 0.3) == (Deeds.UNREST[how] > 0.0) and absf(s.unrest - 0.3) < 0.15, "%s is felt, a little" % how)
		s.unrest = SimConfig.HARDSHIP_CEILING - 0.01
		Deeds._felt(s, how)
		check(s.unrest <= SimConfig.HARDSHIP_CEILING, "%s does not bring a town to rise" % how)
		s.unrest = 0.9
		Deeds._felt(s, how)
		check(s.unrest <= 0.9, "nor calm one that would" if Deeds.UNREST[how] > 0.0 else "%s calms" % how)
	var people := s.population
	Deeds._harm(s, {}, _sky(), 100, RngService.stream(&"deeds"))
	check(s.population < people and s.population > people * 0.9, "a lost village is people lost, not a town")


func _check_landmarks() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var s := _town()
	var p := _lord(&"scholarly")
	s.wealth = 9000.0
	s.local_wood = s.population * 2.0
	check(Deeds._prospers(s) and Deeds._has_material(s), "a rich town with timber can build")
	var tick := SimClock.current_tick
	for year in 400:
		if s.landmarks.is_empty():
			Deeds._build(s, tick)
	check_eq(s.landmarks.size(), 1, "its learned lord does, in time, once")
	for year in 400:
		Deeds._build(s, tick + 4000)
	check_eq(s.landmarks.size(), 1, "and only once")
	var l: Dictionary = s.landmarks[0]
	check(String(l["name"]).contains(p.given_name), "it bears the builder's name: %s" % l["name"])
	check_eq(StringName(l["person"]), p.person_id, "and remembers who that was")
	check(ChronicleText.landmark_name(s, p, l["thing"], tick) != l["name"], "no two are called the same")
	var e := HistoryLog.find_event(StringName(l["event"]))
	check(e.description.contains(l["name"]), "the entry names it")
	check(e.is_lineage_critical, "and is kept")
	check_eq(EventNames.of_event(e), l["name"], "by the name the event goes by")
	check(LandRecord.events_at(s.id, 5).has(e), "it is part of the place's story")
	p.personality_tags = [&"greedy"] as Array[StringName]
	s.landmarks.clear()
	s.last_deeds.clear()
	p.deeds.clear()
	for year in 400:
		Deeds._build(s, tick)
	check(s.landmarks.is_empty(), "a lord of another nature never builds")
	# Where six stand already the oldest is built anew, once it is old enough.
	p.personality_tags = [&"scholarly"] as Array[StringName]
	for i in Deeds.MAX_LANDMARKS:
		s.landmarks.append({"name": "橋%d" % i, "thing": "tower" if i == 0 else "bridge", "tick": tick + i, "person": "", "house": "", "event": ""})
	var worn := tick + Deeds.WORN_YEARS * SimConfig.TICKS_PER_YEAR
	for year in 100:
		Deeds._build(s, worn - 4)
	check_eq(s.landmarks[0]["name"], "橋0", "what is not worn out is left standing")
	for year in 100:
		Deeds._build(s, worn)
	check_eq(s.landmarks.size(), Deeds.MAX_LANDMARKS, "a town has no more than so many")
	check_eq(s.landmarks[0]["name"], "橋1", "the oldest is gone")
	check_eq([s.landmarks.back()["thing"], s.landmarks.back()["person"]], ["tower", String(p.person_id)],
		"and another like it stands under the name of whoever built it")
	# A town no richer than most, or without timber, has nothing to build with.
	s.wealth = 0.0
	check(not Deeds._prospers(s), "a poor town does not prosper")
	s.local_wood = 0.0
	s.local_ore = 0.0
	check(not Deeds._has_material(s), "nor has an empty yard timber")


# ------------------------------------------------------------------ the words

func _check_words() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var s := _town()
	var base := {"settlement_id": String(s.id), "age": 30, "seat": "head", "beast": ChronicleText.beast_name(s, 0),
		"beast_since": 0, "landmark": "カマズ橋", "thing": "bridge", "material": "ore", "trouble": "famine",
		"village": "峠の村"}
	var kinds := [["hunt", "slain", "martial"], ["hunt", "both", "martial"], ["hunt", "driven", "martial"], ["hunt", "fell", "martial"],
		["harm", "village", ""], ["harm", "siege", ""], ["open", "", "just"], ["hoard", "", "greedy"],
		["stay", "", "pious"], ["flee", "", "cautious"], ["build", "", "scholarly"]]
	for entry: Array in kinds:
		var openings := {}
		var p := _lord(StringName(entry[2])) if entry[2] != "" else null
		for tick in range(0, 400):
			var facts := base.merged({"kind": entry[0], "outcome": entry[1], "loss": entry[1], "trait": entry[2]}, true)
			facts["beast_since"] = 0 if tick % 2 == 0 else tick
			var text := ChronicleText.deed(facts, s, p, tick)
			for mark: String in ["{", "}", "<null>", "。。", "、、", "、。", "%"]:
				check(not text.contains(mark), "nothing should be left unfilled: %s" % text)
			check(text.ends_with("。") and text.length() < 140, "a deed is told in whole sentences, briefly: %s" % text)
			check(text.contains(s.display_name), "and says where: %s" % text)
			var bare := text
			if p != null:
				check(text.contains(p.given_name), "and who: %s" % text)
				for way: String in ChronicleText._DEED_TRAITS[StringName(entry[2])]:
					bare = bare.replace(ChronicleText._doer(p, way), "").replace(way, "")
				bare = bare.replace(ChronicleText._doer(p), "")
			for name: String in [base["beast"], ChronicleText.beast_short(base["beast"]), s.display_name]:
				bare = bare.replace(name, "")
			openings[bare.replace("人であった。", "").left(9)] = true
		check(openings.size() >= 4, "%s %s should be told in at least four ways: %s" % [entry[0], entry[1], openings.keys()])


# ------------------------------------------------------------------ the readers

func _check_readers() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	# Somebody of no seat at all.
	var girl: NotableIndividual = null
	for p in GameState.living_people():
		if girl == null and p.is_adult(SimClock.current_tick) and p.role_history.is_empty() and p.office_history.is_empty():
			girl = p
	check_eq(Biography.epithet_word(girl.person_id), "", "nobody yet")
	for p in GameState.living_people():
		if p != girl and p.is_adult(SimClock.current_tick) and p.role_history.is_empty() and p.office_history.is_empty() \
				and ChronicleText.kin(p, girl) == "":
			_hunt(p, "fell")
			check_eq(Biography.epithet_word(p.person_id), "", "a beast that won gives nobody a name")
			break
	var hunt := _hunt(girl, "slain")
	check_eq(Biography.epithet_of(girl.person_id), "魔物殺しの" + girl.given_name, "a beast that had killed, killed, is a name earned")
	check(Biography.life_of(girl.person_id).contains(hunt.payload["beast"]), "and the thing her life tells: %s"
		% Biography.life_of(girl.person_id))
	check(Biography.annals_of(girl).any(func(r: Dictionary) -> bool: return String(r["text"]).begins_with("事績：")),
		"with a line of the 経歴")
	check(Biography.annals_of_house(girl.house_org_id).any(func(r: Dictionary) -> bool:
		return String(r["text"]).contains(hunt.payload["beast"])), "and one in her house's")
	check(ChroniclePage.is_of_kind(hunt, &"deeds"), "it is found under 逸話")
	check_eq(NewsFeed.classify(hunt)["label"], "魔物討ち", "it is news")
	check(not ChroniclePage.is_turning(hunt), "but no turning point")
	check_eq(NewsFeed.focus_of(NewsFeed.classify(hunt))["person"], girl.person_id, "the headline leads to her")
	var lord := _lord(&"martial", 1)
	check(ChroniclePage.is_turning(_hunt(lord, "both", 1)), "the head of a great house dying of it is one")
	var other := _lord(&"scholarly", 2)
	for year in 400:
		if _town(2).landmarks.is_empty():
			Deeds._build(_town(2), SimClock.current_tick)
	var first: HistoryEvent = _deeds("build").back()
	check(ChroniclePage.is_turning(first), "and so is the first landmark a town ever had")
	for year in 4000:
		if _town(2).landmarks.size() < 2:
			other.deeds.clear()
			_town(2).last_deeds.clear()
			Deeds._build(_town(2), SimClock.current_tick)
	var second: HistoryEvent = _deeds("build").back()
	check(second != first and NewsFeed.classify(second)["label"] == "普請", "the next is news")
	check(not ChroniclePage.is_turning(second), "but no turning point")
	_town(2).landmarks.pop_front()
	check(ChroniclePage.is_turning(first) and not ChroniclePage.is_turning(second), "though the first no longer stands")
	check(Biography.epithet_word(other.person_id) in ["橋を架けた", "堤を築いた", "塔を建てた"], "whose builder is known by it")
	Deeds._harm(_town(3), {}, _sky(), SimClock.current_tick, RngService.stream(&"deeds"))
	var harm: HistoryEvent = _deeds("harm").back()
	check(not ChroniclePage.is_turning(harm), "a village lost is news and no more")
	check_eq(NewsFeed.classify(harm)["tab"], "map", "and leads to the place")
	check_eq(LandRecord.losses_of(_town(3).id), [harm] as Array[HistoryEvent], "which keeps count of its losses")
	check_eq(LandRecord.place_of(harm), _town(3).id, "and knows it for its own")


# ------------------------------------------------------------------- the saves

## Everything saved that a deed writes, floats and ints told apart.
func _of_deeds() -> String:
	var out: Array = []
	for id: StringName in GameState.people:
		if not GameState.people[id].deeds.is_empty():
			out.append([id, GameState.people[id].deeds])
	for s: SettlementState in GameState.world.settlements.values():
		out.append([s.landmarks, s.beast, s.beasts_seen, s.last_deeds, s.villages_lost])
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		out.append(house.merits)
	return var_to_str(out)


func _check_saved() -> void:
	SimTestHarness.fresh_world(SEED)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	SimTestHarness.advance(600)
	var s := _town()
	_hunt(GameState.house_members(s.ruling_house_id)[0], "fell")
	s.villages_lost.append("峠の村")
	s.landmarks.append({"name": "カマズ橋", "thing": "bridge", "tick": 9, "person": "", "house": "", "event": ""})
	var whole := GameState.to_dict()
	var before := _of_deeds()
	var settled: Dictionary = JSON.parse_string(JSON.stringify(whole))
	GameState.from_dict(settled)
	check_eq(_of_deeds(), before, "a world with deeds in it should come back the same, by way of JSON")
	check(GameState.world.settlements[s.id].beast["last"] is int, "with its ticks whole numbers")
	# A save from before there were deeds.
	for id: String in settled["people"]:
		(settled["people"][id] as Dictionary).erase("deeds")
	for id: String in settled["world"]["settlements"]:
		for key: String in ["landmarks", "beast", "beasts_seen", "last_deeds", "villages_lost"]:
			(settled["world"]["settlements"][id] as Dictionary).erase(key)
	GameState.from_dict(settled)
	check(GameState.living_people()[0].deeds.is_empty() and _town().landmarks.is_empty() and _town().beast.is_empty(),
		"an old save has none")
	var loaded := SimClock.current_tick
	SimTestHarness.advance(200)
	check(_deeds().any(func(e: HistoryEvent) -> bool: return e.tick > loaded), "but people in it go on to do some")


func _check_the_record_is_bounded() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(9)
	var nobody: NotableIndividual = null
	var kin: NotableIndividual = null
	for p in GameState.living_people():
		for q in GameState.living_people():
			if nobody == null and not p.ever_held_office() and not q.ever_held_office() and p.is_adult(SimClock.current_tick) \
					and ChronicleText.kin(q, p) != "":
				nobody = p
				kin = q
	_hunt(kin, "fell")
	check(not _hunt(nobody, "slain").is_lineage_critical, "the deed of somebody of no seat may be folded away")
	check(_hunt(_lord(&"martial", 1), "slain", 1).is_lineage_critical, "a head's is kept")
	SimTestHarness.advance(SimConfig.HISTORY_HOT_WINDOW_TICKS + 100)
	HistoryLog.compact(SimClock.current_tick)
	check_eq(Biography.epithet_of(nobody.person_id), "仇を討った" + nobody.given_name,
		"but the name stays when the entry is gone")
	check(HistoryLog.buffer.any(func(e: HistoryEvent) -> bool: return e.description.contains("逸話が")),
		"and the summary says what was folded")

extends Spec

## 神の指 — a calamity laid on one place: that it bites there, that the rest of
## the world and the people with names do not feel it, that the oracle prices,
## counts and refuses it, and that it goes on exactly across a save.

const SLOT := 9
const SEED := 2031
const QUIET_TICKS := 240


func run() -> void:
	Oracle.set_free_mode(false)
	_check_drought_stays_where_it_falls()
	_check_drought_brings_hunger()
	_check_plague_takes_the_nameless()
	_check_monsters_raid_one_place()
	_check_blessings()
	_check_nothing_piles_up()
	_check_brink()
	_check_an_emptied_granary()
	_check_the_last_of_the_store()
	_check_a_blow_on_the_brink()
	_check_pressure_is_a_share()
	_check_the_door()
	_check_the_record()
	_check_the_era_book()
	_check_oracle()
	_check_feats()
	_check_saved()
	_check_old_save()
	SaveManager.delete_save(SLOT)
	finish()


func _world() -> StringName:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(QUIET_TICKS)
	# A country at ease with its state: where nobody believes in it the towns are
	# restless already, and a calamity has little to add.
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		polity.legitimacy = 0.9
	for id: StringName in GameState.world.settlements:
		GameState.world.settlements[id].unrest = 0.0
	return _farm()


func _farm() -> StringName:
	for id in GameState.world.settlements:
		if GameState.world.settlements[id].industry == Industry.FARMING:
			return id
	return GameState.world.settlements.keys()[0]


func _at(id: StringName) -> SettlementState:
	return GameState.world.settlements[id]


## The same world lived twice, once with the call and once without, `ticks` on:
## [struck, untouched], each a dictionary of settlement id -> its numbers.
func _twice(definition: StringName, ticks: int, everywhere := false) -> Array:
	var out: Array = []
	for called: bool in [true, false]:
		var id := _world()
		if called:
			GodPowerAPI.trigger_disaster(definition, &"" if everywhere else id, 1.0)
		SimTestHarness.advance(ticks)
		var numbers := {}
		for other in GameState.world.settlements:
			numbers[other] = GameState.world.settlements[other].to_dict()
		numbers["harvest"] = GameState.world.global_harvest_modifier
		numbers["monsters"] = GameState.world.global_monster_population
		numbers["mortality"] = Demography._mortality_modifier()
		out.append(numbers)
	return out


func _check_drought_stays_where_it_falls() -> void:
	var both := _twice(&"drought", 14)
	var id := _farm()
	check(float(both[0][id]["food_stock"]) < float(both[1][id]["food_stock"]) * 0.93,
		"a drought here should eat into the stores (%.0f against %.0f)"
			% [both[0][id]["food_stock"], both[1][id]["food_stock"]])
	check_gt(float(both[0][id]["unrest"]), float(both[1][id]["unrest"]) + 0.2,
		"and the place should feel it")
	check_eq(both[0]["harvest"], both[1]["harvest"], "the harvest of the world should be as it was")
	for other: StringName in GameState.world.settlements:
		if other != id:
			check_near(float(both[0][other]["unrest"]), float(both[1][other]["unrest"]), 0.02,
				"%s should hardly notice" % _at(other).display_name)


## In a grown and quiet world, where every other granary is full: the realm helps,
## and the struck town goes hungry all the same. A call that takes no bread away
## brings none either.
func _check_drought_brings_hunger() -> void:
	var hungry := {}
	var people := {}
	var stores := {}
	for called: StringName in [&"", &"drought", &"blessed_grove"]:
		SimTestHarness.fresh_world(41)
		SimTestHarness.advance(240 * SimConfig.TICKS_PER_YEAR)
		var s: SettlementState = null
		for id: StringName in GameState.world.settlements:
			if s == null and _at(id).industry == Industry.FORESTRY:
				s = _at(id)
		if called != &"":
			GodPowerAPI.trigger_disaster(called, s.id, 1.0)
		hungry[called] = 0
		for i in 40:
			SimTestHarness.advance(1)
			hungry[called] += int(s.starving)
		people[called] = s.population
		stores[called] = s.food_stock
	check_eq(hungry[&""], 0, "left alone the town is fed")
	check_gt(float(hungry[&"drought"]), 2.0, "a drought on it alone should bring hunger: %s" % hungry)
	check(float(people[&"drought"]) < float(people[&""]) * 0.97, "and cost it people: %s" % people)
	check_near(float(stores[&"blessed_grove"]) / float(stores[&""]), 1.0, 0.03,
		"a blessing on its woods should not open the realm's granaries: %s" % stores)


func _check_plague_takes_the_nameless() -> void:
	var both := _twice(&"plague", 10)
	var id := _farm()
	check(float(both[0][id]["population"]) < float(both[1][id]["population"]) * 0.985,
		"a plague here should thin the town")
	for other: StringName in GameState.world.settlements:
		if other != id:
			check_near(float(both[0][other]["population"]) / float(both[1][other]["population"]), 1.0,
				0.01, "%s should be spared" % _at(other).display_name)
	# Asked in one world, a season apart: the call itself must not move it.
	id = _world()
	var before := Demography._mortality_modifier()
	GodPowerAPI.trigger_disaster(&"plague", id, 3.0)
	check_eq(Demography._mortality_modifier(), before,
		"a plague on one place should not shorten the lives of the named")
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
	check_gt(Demography._mortality_modifier(), before, "a plague on the world still does")


func _check_monsters_raid_one_place() -> void:
	var both := _twice(&"monster_incursion", 6)
	var id := _farm()
	check_gt(float(both[0][id]["unrest"]), float(both[1][id]["unrest"]) + 0.08,
		"monsters called down on a place should frighten it")
	check(float(both[0][id]["population"]) < float(both[1][id]["population"]), "and kill there")
	check_near(float(both[0]["monsters"]), float(both[1]["monsters"]), 1.0,
		"and leave the wilds of the world as they were")


func _check_blessings() -> void:
	var id := _farm()
	var both := _twice(&"mineral_strike", 24)
	check_gt(float(both[0][id]["local_ore"]), float(both[1][id]["local_ore"]), "a strike should yield ore")
	check_gt(float(both[0][id]["wealth"]), float(both[1][id]["wealth"]), "and make the place richer")
	both = _twice(&"blessed_grove", 24)
	check_gt(float(both[0][id]["local_wood"]), float(both[1][id]["local_wood"]), "a grove should yield wood")
	# A good harvest is a mercy: an angry place calms sooner under it.
	var calmed: Array[float] = []
	for blessed: bool in [true, false]:
		id = _world()
		_at(id).unrest = 0.7
		if blessed:
			GodPowerAPI.trigger_disaster(&"bountiful_harvest", id, 1.0)
		SimTestHarness.advance(12)
		calmed.append(_at(id).unrest)
	check(calmed[0] < calmed[1] - 0.1, "a blessed harvest should calm an angry place (%.2f against %.2f)"
		% [calmed[0], calmed[1]])
	# And a calamity never does, unless its lord opens the granaries (see Deeds): this
	# one is of no nature to.
	for struck: bool in [true, false]:
		id = _world()
		GameState.get_current_leader(_at(id).ruling_house_id).personality_tags.clear()
		_at(id).unrest = 0.95
		if struck:
			GodPowerAPI.trigger_disaster(&"drought", id, 1.0)
		SimTestHarness.advance(12)
		calmed.append(_at(id).unrest)
	check(calmed[2] >= calmed[3], "a drought should never calm a place faster than nothing would")


func _check_nothing_piles_up() -> void:
	var id := _world()
	for i in 3:
		GodPowerAPI.trigger_disaster(&"wildfire", id, 3.0)
	GodPowerAPI.trigger_disaster(&"drought", id, 3.0)
	SimTestHarness.advance(1)
	var here: Dictionary = GameState._disaster_modifiers(SimClock.current_tick)["regions"][id]
	check(float(here["wood"]) >= 0.0 and float(here["harvest"]) >= 0.0,
		"however hard a place is struck, it never yields less than nothing")
	var once: Dictionary = {}
	GameState.world.active_disasters = GameState.world.active_disasters.slice(0, 1)
	once = GameState._disaster_modifiers(SimClock.current_tick)["regions"][id]
	check_near(float(here["hardship"]), float(once["hardship"]), 0.0001,
		"three fires on one place should be felt as one")


## A calamity on one place brings it to the brink of rising; only what the place
## itself suffers takes it over.
func _check_brink() -> void:
	check_gt(Incidents.UPRISING_UNREST, SimConfig.HARDSHIP_CEILING,
		"hardship alone should not make a place rise")
	var reached := {}
	for how: String in ["untouched", "struck", "struck and starving"]:
		var id := _world()
		if how != "untouched":
			GodPowerAPI.trigger_disaster(&"drought", id, 3.0)
		GodPowerAPI.set_harvest_modifier(0.0 if how == "struck and starving" else 1.0)
		# What is its own hunger takes it there at its own pace, whatever was called.
		for t in 40 if how != "struck and starving" else 70:
			# Its people have a fear of their own already, well short of the line.
			GameState.world.global_monster_threat_level = 0.6
			# The realm feeds its own, so hunger here is hunger everywhere.
			for other in GameState.world.settlements:
				_at(other).food_stock = 0.0 if how == "struck and starving" else 5000.0
			GameState.step_resources(SimClock.current_tick + 1)
		reached[how] = _at(id).unrest
	check(float(reached["struck"]) > float(reached["untouched"]) + 0.05,
		"a tense place should be brought nearer the line: %s" % reached)
	check(float(reached["struck"]) < Incidents.UPRISING_UNREST, "but not over it while it is fed: %s" % reached)
	check_gt(float(reached["struck and starving"]), Incidents.UPRISING_UNREST, "hunger does take it over")
	# But not the hunger that was called down: in lean years, with every granary
	# empty, a town whose last fields are dried up is hungry on the god's account.
	var lean := {}
	for struck: bool in [false, true]:
		var id := _world()
		GodPowerAPI.set_harvest_modifier(0.6)
		if struck:
			GodPowerAPI.trigger_disaster(&"drought", id, 1.0)
			GodPowerAPI.trigger_disaster(&"monster_incursion", id, 1.0)
		var worst := 0.0
		for t in 60:
			for other in GameState.world.settlements:
				_at(other).food_stock = 0.0
			GameState.step_resources(SimClock.current_tick + 1 + t)
			worst = maxf(worst, _at(id).unrest)
		lean[struck] = worst
	check(float(lean[true]) >= float(lean[false]), "a drought makes a lean year no better: %s" % lean)
	check(float(lean[true]) < Incidents.UPRISING_UNREST, "nor brings anybody to rise by the hunger it makes: %s" % lean)


## The hunger a call leaves behind it is the call's too. When the harvests end a town
## lives on what it has laid by; droughts called down on it before that have eaten it,
## and it comes to rise when it would have, not years before — nor is it kept from it
## for ever.
func _check_an_emptied_granary() -> void:
	var rose := {}
	var emptied := {}
	var fed := {}
	for struck: bool in [false, true]:
		var id := _world()
		GodPowerAPI.set_harvest_modifier(0.8)
		for other in GameState.world.settlements:
			_at(other).food_stock = 9.0 * _at(other).food_use()
		for t in 200:
			SimClock.current_tick += 1
			if struck and t in [20, 50, 80]:
				GodPowerAPI.trigger_disaster(&"drought", id, 3.0)
			if t == 100:
				GodPowerAPI.set_harvest_modifier(0.0)
			for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
				polity.legitimacy = 0.9
			GameState.step_resources(SimClock.current_tick)
			if _at(id).starving and not emptied.has(struck):
				emptied[struck] = t
			if _at(id).unrest >= Incidents.UPRISING_UNREST and not rose.has(struck):
				rose[struck] = t
			if struck and t == 30:
				# Those who feed it give more for its sake, and that is remembered as well.
				fed = GameState.world.settlements.values().reduce(func(sum: Dictionary, s: SettlementState) -> Dictionary:
					sum[s.id] = s.withheld
					return sum, {})
				var back := SettlementState.from_dict(JSON.parse_string(JSON.stringify(_at(id).to_dict())))
				check_near(back.withheld, _at(id).withheld, 0.001, "what was withheld is saved")
				check_near(back.stirred, _at(id).stirred, 0.001, "and what was stirred up")
		if struck:
			check_gt(float(fed[id]), 1.0, "a drought keeps bread from the store: %s" % fed)
			check_eq(_at(id).withheld, 0.0, "until it would have been eaten anyway")
			check_near(SettlementState.from_dict({"population": 9.0, "unrest": 0.5}).stirred, 0.0, 0.0001,
				"a save from before knows of neither")
		else:
			check(GameState.world.settlements.values().all(func(s: SettlementState) -> bool:
				return s.withheld == 0.0 and s.stirred == 0.0), "where nothing was called nothing is the god's doing")
	check(emptied.has(true) and emptied.has(false) and int(emptied[true]) < int(emptied[false]) - 3,
		"the drought should empty the granary early: %s" % emptied)
	check(rose.has(false) and rose.has(true), "a land with no harvest rises in the end: %s, its stores empty at %s" % [rose, emptied])
	check(int(rose.get(true, 0)) >= int(rose.get(false, 0)) - 2, "but no sooner for having been struck: %s" % rose)
	check(int(rose.get(true, 999)) <= int(rose.get(false, 0)) + 30, "and hardly later: %s" % rose)


## In the season the granary would have come out even, nothing is left to be withheld,
## and the hunger is the call's all the same.
func _check_the_last_of_the_store() -> void:
	for struck: bool in [false, true]:
		var id := _world()
		GodPowerAPI.trigger_disaster(&"drought", id if struck else &"", 1.0)
		for t in 6:
			GameState.step_resources(SimClock.current_tick + 1 + t)
		for s: SettlementState in GameState.world.settlements.values():
			s.food_stock = 0.0
			s.withheld = 0.0
			s.stirred = 0.0
		GameState.step_resources(SimClock.current_tick + 7)
		var s := _at(id)
		check(s.starving, "with nothing in store a drought is hunger")
		check_eq(s.hunger_called, struck, "the god's, if it was called down there")
		check_eq(s.stirred > 0.0, struck, "and so is what it stirs up")
		var back := SettlementState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
		check_eq(back.hunger_called, struck, "which is saved")


## A town brought to the brink by a call is not pushed over by the next bad news, if
## that alone would not have done it; and where it would have, the call is no shelter.
func _check_a_blow_on_the_brink() -> void:
	for own: float in [0.2, 0.5]:
		var id := _world()
		var tick := SimClock.current_tick
		GodPowerAPI.trigger_disaster(&"drought", id, 3.0)
		for t in 22:
			GameState.step_resources(tick + 1 + t)
		check_near(_at(id).unrest, SimConfig.HARDSHIP_CEILING, 0.02, "a great drought brings it to the brink")
		_at(id).stirred = _at(id).unrest - own
		# As a murder at court does (see Incidents).
		_at(id).unrest += 0.2
		GameState.step_resources(tick + 23)
		check_eq(_at(id).unrest >= Incidents.UPRISING_UNREST, own == 0.5, "of itself at %.1f, struck and shaken: %.2f"
			% [own, _at(id).unrest])


func _check_pressure_is_a_share() -> void:
	var id := _world()
	var towns := float(GameState.world.settlements.size())
	var before := GameState.world.recent_disaster_pressure
	GodPowerAPI.trigger_disaster(&"drought", id, 1.0)
	check_near(GameState.world.recent_disaster_pressure - before, 1.0 / towns, 0.0001,
		"one place's calamity weighs one place's share")
	SimTestHarness.advance(10)
	check(GameState.world.peak_disaster_magnitude <= 1.0 / towns + 0.0001 \
		and GameState.world.peak_disaster_magnitude > 0.0, "and so does its magnitude")
	before = GameState.world.recent_disaster_pressure
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.0)
	check_near(GameState.world.recent_disaster_pressure - before, 1.0, 0.0001,
		"a world-wide one weighs what it always did")


func _check_the_door() -> void:
	_world()
	var before := HistoryLog.total_recorded
	check(GodPowerAPI.trigger_disaster(&"drought", &"no_such_place", 1.0) == null,
		"a place that does not exist should be refused")
	check_eq(HistoryLog.total_recorded, before, "and leave nothing in the record")
	check(GameState.world.active_disasters.is_empty(), "or in the world")


func _check_the_record() -> void:
	for definition in GodPowerAPI.available_disasters():
		var id := _world()
		var e := GodPowerAPI.trigger_disaster(definition.definition_id, id, 1.0)
		check(definition.targeted, "%s should be able to be aimed" % definition.display_name)
		check(e.description.begins_with(_at(id).display_name),
			"%s should be told of the place: %s" % [definition.display_name, e.description])
		check(not e.description.contains("世界") and not e.description.contains("{"),
			"and of nowhere else: %s" % e.description)
		check_eq(LandRecord.place_of(e), id, "the record should say where")
		check(LandRecord.events_at(id, 3).has(e), "and the place should remember it")
		var item := NewsFeed.classify(e)
		check_eq(NewsFeed.focus_of(item).get("settlement"), id, "the headline should lead there")
		e = GodPowerAPI.trigger_disaster(definition.definition_id, &"", 1.0)
		check(e.description.contains("世界"), "without a place it is still the world's")
		check(not e.payload.has("target_settlement_id"), "and its record is what it was")
	# It ends when it said it would.
	var id := _world()
	GodPowerAPI.trigger_disaster(&"wildfire", id, 1.0)
	SimTestHarness.advance(ContentRegistry.get_disaster(&"wildfire").duration_ticks + 1)
	check(GameState.world.active_disasters.is_empty(), "a fire should burn out in its time")


## Told by the name of the place, once however often it was struck, and never as
## something that befell the world or that names the age.
func _check_the_era_book() -> void:
	var id := _world()
	EraBook._cache.clear()
	for i in 2:
		GodPowerAPI.trigger_disaster(&"drought", id, 1.0)
	var lines: Array = EraBook.chapter(EraBook.current_index())["lines"]
	var said := "%sの干魃があった" % _at(id).display_name
	check("".join(lines).contains(said), "the age should tell of it: %s" % [lines])
	check(not "".join(lines).contains("世を襲った"), "and not as the world's: %s" % [lines])
	EraBook._cache.clear()
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
	lines = EraBook.chapter(EraBook.current_index())["lines"]
	check("".join(lines).contains("世を襲った"), "a world-wide one still is: %s" % [lines])
	EraBook._cache.clear()


func _check_oracle() -> void:
	var id := _world()
	var ids := GameState.world.settlements.keys()
	var other: StringName = ids[0] if ids[0] != id else ids[1]
	var third: StringName = ids[2] if ids[2] != id and ids[2] != other else ids[3]
	for definition: StringName in Oracle.CALAMITY_COST:
		var share := float(Oracle.REGIONAL_COST[definition]) / float(Oracle.CALAMITY_COST[definition])
		check_near(share, 0.6, 0.02, "%s on one place should cost six tenths" % definition)

	Oracle.might = 10.0
	check(Oracle.why_not_upon(&"drought", id).contains("足りない"), "too little might should be said")
	check(not Oracle.call_down_upon(&"drought", id), "and refused")
	check_near(Oracle.might, 10.0, 0.0001, "a refusal costs nothing")
	check(GameState.world.active_disasters.is_empty(), "and does nothing")

	Oracle.might = 100.0
	check(Oracle.call_down_upon(&"drought", id), "with might enough it should be called down")
	check_near(Oracle.might, 82.0, 0.0001, "at its price")
	check(not Oracle.why_not_upon(&"drought", id).is_empty(), "not twice on the same place")
	check(not Oracle.call_down_upon(&"drought", id), "however it is asked")
	check(Oracle.call_down_upon(&"plague", other), "a second place can be struck")
	var why := Oracle.why_not_upon(&"wildfire", third)
	check(why.contains(_at(id).display_name) and why.contains(_at(other).display_name),
		"a third is refused, by the names of the two: %s" % why)
	check(not Oracle.call_down_upon(&"wildfire", third), "and does not happen")
	Oracle.set_free_mode(true)
	check(not Oracle.call_down_upon(&"wildfire", third), "nor when calamities are free")
	SimTestHarness.advance(30)
	Oracle.might = 0.0
	check(Oracle.call_down_upon(&"wildfire", third), "once those have ended it can be, for nothing")
	Oracle.set_free_mode(false)
	check(Oracle.why_not_upon(&"no_such", id) != "" and Oracle.why_not_upon(&"drought", &"nowhere") != "",
		"what is not there is refused too")
	# The world-wide calls are not held to the two places.
	Oracle.might = 100.0
	check(Oracle.call_down(&"drought"), "a world-wide call goes by its own rules")


func _check_feats() -> void:
	Oracle.use_annals("user://test_regional_annals.cfg")
	DirAccess.remove_absolute("user://test_regional_annals.cfg")
	Oracle.use_annals("user://test_regional_annals.cfg")
	_world()
	var ids := GameState.world.settlements.keys()
	var i := 0
	for definition: StringName in Oracle.REGIONAL_COST:
		Oracle.might = 100.0
		check(Oracle.call_down_upon(definition, ids[i % ids.size()]), "calling %s" % definition)
		GameState.world.active_disasters.clear()
		i += 1
	check(Oracle.is_unlocked("seven_calamities"), "all seven laid on single places are still all seven")
	check(not Oracle.is_unlocked("wrath"), "but they are not a god's wrath against the world")
	check_eq(Oracle.last_call_tick, SimClock.current_tick, "and the god has not been idle")
	for n in 4:
		Oracle.might = 100.0
		Oracle.call_down(&"blessed_grove")
	check(Oracle.is_unlocked("wrath"), "four on the whole world are")


## Straight on, or saved and loaded half-way through it: the same world.
func _check_saved() -> void:
	var id := _world()
	Oracle.might = 100.0
	Oracle.call_down_upon(&"drought", id)
	SimTestHarness.advance(7)
	check(SaveManager.save_game(SLOT), "saving under a drought")
	SimTestHarness.advance(120)
	var straight := _fingerprint()
	WorldGenerator.generate(5)
	check(SaveManager.load_game(SLOT), "loading under it")
	check_eq(Oracle.regional_running().size(), 1, "the drought should still be running")
	check_eq(Oracle.regional_running()[0].target_settlement_id, id, "where it was")
	SimTestHarness.advance(120)
	check_eq(_fingerprint(), straight, "and go on to the very same world")


func _fingerprint() -> String:
	return var_to_bytes([GameState.to_dict(), RngService.to_dict(), Oracle.to_dict()]) \
		.hex_encode().sha256_text()


func _check_old_save() -> void:
	var inst := DisasterInstance.from_dict({"definition_id": "drought", "magnitude": 1.0,
		"start_tick": 3.0, "duration_ticks": 28.0})
	check_eq(inst.target_settlement_id, &"", "a calamity saved without a place is the world's")

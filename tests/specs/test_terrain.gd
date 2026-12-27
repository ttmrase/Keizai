extends Spec

## 風土: places that differ — in what they yield, in how many people they carry,
## and so in what becomes of them.

const SEEDS: Array[int] = [41, 43]
const YEARS := 300


func run() -> void:
	_check_dealt()
	_check_cast_untouched()
	_check_places_differ()
	_check_ground_bounds_people()
	_check_hunger_answers_the_dial()
	_check_hunger_ebbs()
	_check_a_hardship_passes()
	_check_a_young_country_comes_back()
	_check_quiet_towns()
	_check_monsters_do_not_freeze_a_world()
	_check_saves()
	_check_drivers_vary()
	finish()


func _check_dealt() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var first := GameState.world.to_dict()
	var rooms := {}
	for id: StringName in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		check(Terrain.LAND.has(s.terrain), "every town should stand on some ground")
		check_eq(s.terrain, Terrain.BY_NAME[s.display_name.right(1)], "%s: the ground its name says" % s.display_name)
		check(s.capacity >= 1000.0 and s.capacity < SimConfig.MAX_POPULATION, "with room for a town, not a world")
		check(s.fertility > 0.6 and s.fertility < 1.5, "and yields within reason")
		rooms[snappedf(s.capacity, 1.0)] = true
	check_eq(rooms.size(), GameState.world.settlements.size(), "no two places should have the same room")
	SimTestHarness.fresh_world(SEEDS[0])
	check_eq(GameState.world.to_dict(), first, "one seed deals one land")
	for suffix: String in NameGenerator._PLACE_SUFFIX:
		check(Terrain.BY_NAME.has(suffix), "a place called …%s should have a ground of its own" % suffix)


## The land is dealt from a stream of its own, so nothing else is drawn differently.
func _check_cast_untouched() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var names: Array = GameState.people.values().map(
		func(p: NotableIndividual) -> String: return p.full_name)
	var before := RngService.stream(&"worldgen").state
	Terrain.deal(GameState.world)
	check_eq(RngService.stream(&"worldgen").state, before, "dealing the land should draw nothing from the world's stream")
	SimTestHarness.fresh_world(SEEDS[0])
	check_eq(GameState.people.values().map(func(p: NotableIndividual) -> String: return p.full_name),
		names, "nor change who is born")


## The flat world this replaced: every town but the mines with the same people
## and the same wealth, and the mines dying with nobody to send them bread.
func _check_places_differ() -> void:
	for world_seed in SEEDS:
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(YEARS * SimConfig.TICKS_PER_YEAR)
		var people: Array[float] = []
		var wealth: Array[float] = []
		for id: StringName in GameState.world.settlements:
			var s: SettlementState = GameState.world.settlements[id]
			people.append(s.population)
			wealth.append(s.wealth)
			check(s.wealth < SimConfig.MAX_WEALTH * 0.6, "nobody's wealth should lie against the rail")
			check(s.population > 600.0, "%s (%s) should not have dwindled in quiet years: %d people"
				% [s.display_name, Industry.label(s.industry), int(s.population)])
			check(s.population < s.capacity * 1.1, "nor any place hold more than it can feed")
		check_gt(people.max(), float(people.min()) * 2.0, "the greatest town should be twice the least")
		check_gt(wealth.max(), float(wealth.min()) * 1.5, "and the richest well above the poorest")


func _check_ground_bounds_people() -> void:
	var reached: Array[float] = []
	for room: float in [2000.0, 8000.0]:
		SimTestHarness.fresh_world(SEEDS[0])
		var s: SettlementState = GameState.world.settlements.values()[0]
		for id: StringName in GameState.world.settlements.keys().slice(1):
			GameState.world.settlements.erase(id)
		Trade._roads_of = null
		GameState.world.global_monster_population = 0.0
		s.industry = Industry.FARMING
		s.capacity = room
		s.population = room * 1.4
		s.food_stock = s.granary()
		for tick in range(1, 2400):
			GameState.world.monster_suppression = 100.0
			GameState.step_resources(tick)
		reached.append(s.population / room)
	for share in reached:
		check_near(share, 1.0, 0.06, "a fed town should come to rest at what its land carries")


## A grown world, then the harvest dial turned down for forty years.
func _check_hunger_answers_the_dial() -> void:
	var hungry := {}
	for harvest: float in [1.0, 0.75, 0.35]:
		SimTestHarness.fresh_world(SEEDS[0])
		SimTestHarness.advance(YEARS * SimConfig.TICKS_PER_YEAR)
		GodPowerAPI.set_harvest_modifier(harvest)
		var seasons := 0
		for i in 160:
			SimTestHarness.advance(1)
			for id: StringName in GameState.world.settlements:
				seasons += int(GameState.world.settlements[id].is_starving())
		hungry[harvest] = float(seasons) / float(160 * GameState.world.settlements.size())
	check_eq(hungry[1.0], 0.0, "nobody should starve in ordinary years: %s" % hungry)
	check_gt(hungry[0.75], 0.05, "a moderate cut should be felt somewhere: %s" % hungry)
	check(hungry[0.75] < 0.8, "but not everywhere: %s" % hungry)
	check_gt(hungry[0.35], 0.8, "and a hard one everywhere: %s" % hungry)


## A lean century is worst at its start: the towns that cannot live on such a
## harvest shrink to what they are sent, and hunger ebbs. It must not be kept up by
## people raising children on the last of the store.
func _check_hunger_ebbs() -> void:
	for world_seed: int in [41, 45]:
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(YEARS * SimConfig.TICKS_PER_YEAR)
		GodPowerAPI.set_harvest_modifier(0.75)
		var hungry: Array[float] = []
		for century in 2:
			var seasons := 0
			for i in 100 * SimConfig.TICKS_PER_YEAR:
				SimTestHarness.advance(1)
				for s: SettlementState in GameState.world.settlements.values():
					seasons += int(s.is_starving())
			hungry.append(float(seasons) / (100.0 * SimConfig.TICKS_PER_YEAR * GameState.world.settlements.size()))
		check(hungry[0] > 0.2 and hungry[0] < 0.75, "%d: a lean century is felt: %s" % [world_seed, hungry])
		check(hungry[1] < hungry[0] * 0.75, "%d: and the next one less: %s" % [world_seed, hungry])


## A town emptied to a fiftieth of what its ground carries. In sixty years of food
## and peace an old country's has half its ground peopled again, and a young one's,
## where no town has filled its ground yet, most of what it would have had.
func _check_a_hardship_passes() -> void:
	for year: int in [200, 400]:
		var untouched := {}
		for strike: bool in [false, true]:
			SimTestHarness.fresh_world(SEEDS[0])
			SimTestHarness.advance(year * SimConfig.TICKS_PER_YEAR)
			var struck := GameState.world.settlements.values().slice(0, 3)
			var held := {}
			for s: SettlementState in struck:
				held[s.id] = s.peak
				check(s.peak >= s.population, "%s knows the most it has held" % s.display_name)
				if strike:
					s.population = s.capacity * 0.02
					s.food_stock = s.food_use() * 8.0
			SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
			for s: SettlementState in struck:
				if not strike:
					untouched[s.id] = s.fullness()
					continue
				var wanted := 0.5 if year == 400 else 0.6 * float(untouched[s.id])
				check(s.fullness() >= wanted, "%s, struck in year %d, should have climbed back: %.2f of %.2f, and %.2f untouched"
					% [s.display_name, year, s.fullness(), wanted, untouched[s.id]])
				if year == 200:
					check(s.peak > float(held[s.id]) * 1.1, "%s is held to what it would have grown to: %d, from %d"
						% [s.display_name, int(s.peak), int(held[s.id])])
				check(s.peak <= maxf(s.capacity, held[s.id]), "and to no more than its ground carries")


## A whole country brought low in its first centuries by thirty years without a
## harvest to speak of, against the same country left alone: sixty years later it is
## well on its way, and does not merely grow at the pace it first grew at. Seed 46,
## half of whose towns buy their bread, falls among the furthest.
func _check_a_young_country_comes_back() -> void:
	const AFTER := 60 * SimConfig.TICKS_PER_YEAR
	for from: int in [40, 150]:
		for world_seed: int in [SEEDS[1], 46]:
			var people: Array[Array] = []
			for hungry: bool in [false, true]:
				SimTestHarness.fresh_world(world_seed)
				SimTestHarness.advance(from * SimConfig.TICKS_PER_YEAR)
				if hungry:
					GodPowerAPI.set_harvest_modifier(0.35)
				SimTestHarness.advance(30 * SimConfig.TICKS_PER_YEAR)
				GodPowerAPI.set_harvest_modifier(1.0)
				var counts := [GameState.world.global_population]
				SimTestHarness.advance(AFTER)
				counts.append(GameState.world.global_population)
				people.append(counts)
			var fell: float = people[1][0] / people[0][0]
			var stands: float = people[1][1] / people[0][1]
			check(fell < 0.55, "%d: a famine from year %d halves a country: %.2f" % [world_seed, from, fell])
			check(stands >= 0.6, "%d: and sixty years on it is back to %.3f of its twin" % [world_seed, stands])


## Untouched worlds with towns that buy their bread. In peace nobody in them goes
## hungry, and none of them dwindles, though the country's granaries were fuller while
## it was growing. What a war does, or a border, that shuts such a town off, is not
## told of here, nor the ten years after one; and a world that spent most of its time
## divided gives way to one like it.
func _check_quiet_towns() -> void:
	for first_seed: int in [42, 43, 46]:
		var spans := 0
		for world_seed in SimTestHarness.alike(first_seed):
			spans = _quiet_spans(world_seed)
			if spans >= 6:
				break
		check(spans >= 6, "%d: most of the time is peace, here or in a world like it: %d" % [first_seed, spans])


## Holds one world to it, and says how many times thirty quiet years went by.
func _quiet_spans(world_seed: int) -> int:
	const SPAN := 30 * SimConfig.TICKS_PER_YEAR
	const AFTERMATH := 10 * SimConfig.TICKS_PER_YEAR
	SimTestHarness.fresh_world(world_seed)
	var hungry := 0
	var before := {}
	var at_peace := AFTERMATH
	var spans := 0
	for i in 450 * SimConfig.TICKS_PER_YEAR:
		if i % SPAN == 0:
			before.clear()
			for s: SettlementState in GameState.world.settlements.values():
				before[s.id] = s.population
		SimTestHarness.advance(1)
		at_peace = at_peace + 1 if SimTestHarness.undivided() else 0
		if at_peace >= SPAN + AFTERMATH and i % SPAN == SPAN - 1:
			spans += 1
			for s: SettlementState in GameState.world.settlements.values():
				check(s.population > float(before[s.id]) * 0.95, "%d: %s (%s) loses nobody to speak of in thirty years of peace: %d of %d, year %d"
					% [world_seed, s.display_name, Industry.label(s.industry), int(s.population), int(before[s.id]), SimClock.year()])
		for s: SettlementState in GameState.world.settlements.values():
			hungry += int(s.is_starving() and at_peace >= AFTERMATH)
	check_eq(hungry, 0, "%d: nobody goes hungry in quiet years, however fast a town fills" % world_seed)
	for s: SettlementState in GameState.world.settlements.values() if at_peace >= SPAN else []:
		check(s.population > 1000.0 and s.population < 15000.0, "%d: %s is a town and no more: %d people"
			% [world_seed, s.display_name, int(s.population)])
	return spans


## The dial hurts; it does not wear a world down to nothing.
func _check_monsters_do_not_freeze_a_world() -> void:
	var people := {}
	for rate: float in [1.0, 2.2]:
		SimTestHarness.fresh_world(SEEDS[1])
		GodPowerAPI.set_monster_spawn_rate(rate)
		var counts: Array[float] = []
		for century in 2:
			SimTestHarness.advance(100 * SimConfig.TICKS_PER_YEAR)
			counts.append(GameState.world.global_population)
		people[rate] = counts
	check_gt(people[2.2][1], people[2.2][0] * 1.1, "a world under monsters should still grow: %s" % people)
	check(people[2.2][1] < people[1.0][1] * 0.75, "but be much the smaller for them: %s" % people)


func _check_saves() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var s: SettlementState = GameState.world.settlements.values()[0]
	s.reach = 0.25
	s.peak = 1234.5
	var saved := s.to_dict()
	var again := SettlementState.from_dict(saved)
	check_eq(again.to_dict(), saved, "the ground should survive a save")
	# Against the town itself: what is not written down is missing from both of those.
	for key: String in ["terrain", "fertility", "ore_vein", "timber", "capacity", "reach", "peak"]:
		check_eq(again.get(key), s.get(key), "with its %s" % key)
		saved.erase(key)
	var old := SettlementState.from_dict(saved)
	for key: String in ["fertility", "ore_vein", "timber"]:
		check_eq(old.get(key), 1.0, "a town saved before places differed yields what it did: %s" % key)
	check_near(old.land_feeds(), 3000.0, 0.001, "and carries as many people as it did")
	check_eq(old.terrain_label(), "", "and is not said to stand on ground nobody dealt it")
	check_eq(old.reach, 1.0, "with its roads open")
	check_eq(old.peak, old.population, "and has never held more than it does, as far as anybody knows")


## Influence drawn from the world's wealth and numbers should go on moving long
## after the first century, when it used to stand at its full weight for good.
func _check_drivers_vary() -> void:
	var paths := ["global_wealth", "global_population", "trade_volume"]
	var levels := {}
	SimTestHarness.fresh_world(SEEDS[0])
	for century: int in [1, 3, 6]:
		SimTestHarness.advance((century * 100 - SimClock.year()) * SimConfig.TICKS_PER_YEAR)
		for file in DirAccess.get_files_at("res://data/power_profiles"):
			for driver in ContentRegistry.get_power_profile(StringName(file.get_basename())).drivers:
				if String(driver.world_var_path) in paths:
					var key := "%s of %s" % [driver.world_var_path, file]
					var level := driver.evaluate(WorldStateQuery.get_value(driver.world_var_path)) / driver.weight
					(levels.get_or_add(key, []) as Array).append(level)
	check(levels.size() >= 6, "there should be such drivers")
	for key: String in levels:
		var seen: Array = levels[key]
		check(seen[2] < 0.97, "%s should have room left at year 600: %s" % [key, seen])
		check_gt(seen[1], float(seen[0]) + 0.05, "%s should have grown from year 100 to 300: %s" % [key, seen])

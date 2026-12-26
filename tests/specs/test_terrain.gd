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
## and peace an old country's has half of that again, and a young one's half as much
## of its ground as the country has of all of it.
func _check_a_hardship_passes() -> void:
	for year: int in [200, 400]:
		SimTestHarness.fresh_world(SEEDS[0])
		SimTestHarness.advance(year * SimConfig.TICKS_PER_YEAR)
		var struck := GameState.world.settlements.values().slice(0, 3)
		for s: SettlementState in struck:
			s.population = s.capacity * 0.02
			s.food_stock = s.food_use() * 8.0
		SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
		var room := 0.0
		for s: SettlementState in GameState.world.settlements.values():
			room += s.capacity
		var wanted := 0.5 if year == 400 else 0.5 * GameState.world.global_population / room
		for s: SettlementState in struck:
			check(s.fullness() >= wanted, "%s, struck in year %d, should have climbed back: %.2f of %.2f"
				% [s.display_name, year, s.fullness(), wanted])


## Untouched worlds with towns that buy their bread and never fill their ground.
func _check_quiet_towns() -> void:
	for world_seed: int in [42, 46]:
		SimTestHarness.fresh_world(world_seed)
		var hungry := 0
		for i in 450 * SimConfig.TICKS_PER_YEAR:
			SimTestHarness.advance(1)
			for s: SettlementState in GameState.world.settlements.values():
				hungry += int(s.is_starving())
		check_eq(hungry, 0, "%d: nobody goes hungry in quiet years, however fast a town fills" % world_seed)
		for s: SettlementState in GameState.world.settlements.values():
			check(s.population > 1000.0 and s.population < 15000.0, "%d: %s is a town and no more: %d people"
				% [world_seed, s.display_name, int(s.population)])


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
	var saved := s.to_dict()
	check_eq(SettlementState.from_dict(saved).to_dict(), saved, "the ground should survive a save")
	for key: String in ["terrain", "fertility", "ore_vein", "timber", "capacity", "reach"]:
		saved.erase(key)
	var old := SettlementState.from_dict(saved)
	check_eq(old.fertility, 1.0, "a town saved before places differed yields what it did")
	check_near(old.land_feeds(), 3000.0, 0.001, "and carries as many people as it did")
	check_eq(old.terrain_label(), "", "and is not said to stand on ground nobody dealt it")
	check_eq(old.reach, 1.0, "with its roads open")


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
